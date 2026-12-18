open Jacquard

let rec rm_rf path =
  if Sys.file_exists path then
    if Sys.is_directory path then (
      Array.iter (fun entry -> rm_rf (Filename.concat path entry)) (Sys.readdir path);
      Unix.rmdir path)
    else Sys.remove path

let with_temp_store f =
  let base =
    match Sys.getenv_opt "TMPDIR" with
    | Some d when d <> "" -> d
    | _ -> Filename.get_temp_dir_name ()
  in
  let dir =
    Filename.concat base
      (Printf.sprintf "jacquard-lean-export-%d-%06x" (Unix.getpid ())
         (Random.bits () land 0xffffff))
  in
  Unix.mkdir dir 0o755;
  Fun.protect
    ~finally:(fun () -> rm_rf dir)
    (fun () ->
      match Store.open_store dir with
      | Error ds ->
          Alcotest.fail ("open_store failed: " ^ String.concat "\n" (List.map Diag.to_string ds))
      | Ok store -> (
          let prelude_dir = if Sys.file_exists "prelude" then "prelude" else "../prelude" in
          match Prelude.load store ~dir:prelude_dir with
          | Error ds ->
              Alcotest.fail
                ("Prelude.load failed: " ^ String.concat "\n" (List.map Diag.to_string ds))
          | Ok _ -> f store dir))

let export_source ?(module_name = "TestMod") ~file source =
  with_temp_store (fun store _dir ->
      let decls = ref [] in
      let hashes = ref [] in
      match
        Frontend.walk ~coalesce_names:true ~syntax:Frontend.Auto ~file store source
          ~before_resolve:(function
            | Kernel.Decl _ -> Ok ()
            | Kernel.Expr _ -> Alcotest.fail "unexpected top-level expression")
          ~on_installed:(fun d h ->
            decls := d :: !decls;
            hashes := h.Canon.decl_hash :: !hashes;
            Ok ())
      with
      | Error ds ->
          Alcotest.fail ("Frontend.walk failed: " ^ String.concat "\n" (List.map Diag.to_string ds))
      | Ok () -> (
          match Frontend.make_checker store with
          | Error ds ->
              Alcotest.fail
                ("make_checker failed: " ^ String.concat "\n" (List.map Diag.to_string ds))
          | Ok cctx ->
              List.iter
                (fun d ->
                  match Check.check_top cctx (Kernel.Decl d) with
                  | Ok _ -> ()
                  | Error ds ->
                      Alcotest.fail
                        ("check_top failed: " ^ String.concat "\n" (List.map Diag.to_string ds)))
                (List.rev !decls);
              let options = { Lean_export.module_name; source_label = Some file } in
              Lean_export.export_decls cctx ~options ~roots:(List.rev !hashes)))

let contains ~sub s =
  let sl = String.length sub and l = String.length s in
  if sl = 0 then true
  else if sl > l then false
  else
    let rec loop i =
      if i > l - sl then false else if String.sub s i sl = sub then true else loop (i + 1)
    in
    loop 0

let expect_ok = function
  | Ok s -> s
  | Error ds ->
      Alcotest.fail ("expected Ok, got errors:\n" ^ String.concat "\n" (List.map Diag.to_string ds))

let expect_error_code expected_code = function
  | Ok _ -> Alcotest.fail (Printf.sprintf "expected Error %s, got Ok" expected_code)
  | Error ds ->
      let codes = List.filter_map Diag.code ds in
      if not (List.mem expected_code codes) then
        Alcotest.fail
          (Printf.sprintf "expected diagnostic code %s, got [%s]:\n%s" expected_code
             (String.concat ", " codes)
             (String.concat "\n" (List.map Diag.to_string ds)))

let test_pure_adts_and_hashes () =
  let src =
    {|
type Side =
  | Yes
  | No

payoff : (Side, Real) ->{} Real
payoff(side, notional) =
  match side {
    | Yes -> notional
    | No -> 0.0
  }
|}
  in
  let out = expect_ok (export_source ~module_name:"PureContract" ~file:"pure.jac" src) in
  Alcotest.(check bool) "has namespace" true (contains ~sub:"namespace PureContract" out);
  Alcotest.(check bool) "has inductive Side" true (contains ~sub:"inductive Side where" out);
  Alcotest.(check bool) "has HASH_V0 comment" true (contains ~sub:"HASH_V0: #" out);
  Alcotest.(check bool) "has def payoff" true (contains ~sub:"def payoff" out);
  Alcotest.(check bool) "has exact rational zero" true (contains ~sub:"JReal.mkNorm 0 1" out)

let test_reader_effects_and_dist () =
  let src =
    {|
type OracleStatus =
  | Healthy
  | Outage

type Settlement =
  | PayYes
  | PayNo
  | SplitHalf
  | VoidRefund

multi effect GpuOracle where {
  h100-spot : () -> Real
  oracle-status : () -> OracleStatus
}

kalshi-settle : (Real) ->{GpuOracle} Settlement
kalshi-settle(strike) =
  match oracle-status() {
    | Outage -> VoidRefund
    | Healthy ->
        match real.gte?(h100-spot(), strike) {
          | True -> PayYes
          | False -> PayNo
        }
  }

polymarket-settle : (Real) ->{GpuOracle} Settlement
polymarket-settle(strike) =
  match oracle-status() {
    | Outage -> SplitHalf
    | Healthy ->
        match real.gte?(h100-spot(), strike) {
          | True -> PayYes
          | False -> PayNo
        }
  }

settlement-payout : (Settlement) ->{} Real
settlement-payout(s) =
  match s {
    | PayYes -> 1.0
    | PayNo -> 0.0
    | SplitHalf -> 0.5
    | VoidRefund -> 0.0
  }

kalshi-payout : (Real) ->{GpuOracle} Real
kalshi-payout(strike) = settlement-payout(kalshi-settle(strike))

polymarket-payout : (Real) ->{GpuOracle} Real
polymarket-payout(strike) = settlement-payout(polymarket-settle(strike))

eval-kalshi-snapshot : (Real, Real, OracleStatus) ->{} Real
eval-kalshi-snapshot(spot, strike, status) =
  handle kalshi-payout(strike) {
    | return v -> v
    | h100-spot() resume k -> k(spot)
    | oracle-status() resume k -> k(status)
  }

gpu-spot-dist : () ->{} Distribution(Real)
gpu-spot-dist() =
  Categorical([
    MkPair(1.80, 0.25),
    MkPair(2.20, 0.50),
    MkPair(2.80, 0.25)
  ])

kalshi-scenario : (Real) ->{Dist} Real
kalshi-scenario(strike) = {
  let spot = `op:sample`(gpu-spot-dist())
  let is-outage = `op:sample`(Bernoulli(0.10))
  let status = match is-outage {
    | True -> Outage
    | False -> Healthy
  }
  eval-kalshi-snapshot(spot, strike, status)
}
|}
  in
  let out = expect_ok (export_source ~module_name:"GpuContracts" ~file:"gpu.jac" src) in
  Alcotest.(check bool) "has Gpu_oracleEff" true (contains ~sub:"structure Gpu_oracleEff where" out);
  Alcotest.(check bool) "has JDist return type" true (contains ~sub:": JDist JReal :=" out);
  Alcotest.(check bool) "has JDist.bind" true (contains ~sub:"JDist.bind" out);
  (* End-to-end Lean 4 verification if elan + v4.36.0 is installed locally *)
  let home = Option.value (Sys.getenv_opt "HOME") ~default:"" in
  let elan = Filename.concat home ".elan/bin/elan" in
  if Sys.file_exists elan then
    with_temp_store (fun _store dir ->
        let lean_file = Filename.concat dir "gpu_proofs.lean" in
        let proofs =
          {|
section Proofs
open GpuContracts

theorem healthy_platforms_agree (w : Gpu_oracleEff) (strike : JReal)
    (h : w.oracle_status () = Oracle_status.healthy) :
    kalshi_payout w strike = polymarket_payout w strike := by
  simp [kalshi_payout, polymarket_payout, kalshi_settle, polymarket_settle, h]

theorem polymarket_dominates_kalshi (w : Gpu_oracleEff) (strike : JReal) :
    JReal.le (kalshi_payout w strike) (polymarket_payout w strike) = true := by
  unfold kalshi_payout polymarket_payout kalshi_settle polymarket_settle
  cases h : w.oracle_status ()
  · cases JReal.ge (w.h100_spot ()) strike <;> decide
  · simp; decide

theorem outage_basis_is_half (w : Gpu_oracleEff) (strike : JReal)
    (h : w.oracle_status () = Oracle_status.outage) :
    JReal.sub (polymarket_payout w strike) (kalshi_payout w strike) = JReal.mkNorm 1 2 := by
  simp [kalshi_payout, polymarket_payout, kalshi_settle, polymarket_settle, settlement_payout, h]
  decide

theorem kalshi_expected_payout_at_2 :
    JDist.expect id (kalshi_scenario (JReal.ofInt 2)) = JReal.mkNorm 27 40 := by
  decide

end Proofs
|}
        in
        let oc = open_out lean_file in
        output_string oc out;
        output_string oc proofs;
        close_out oc;
        let cmd =
          Printf.sprintf "%s run leanprover/lean4:v4.36.0 lean %s" (Filename.quote elan)
            (Filename.quote lean_file)
        in
        match Sys.command cmd with
        | 0 -> ()
        | code -> Alcotest.fail (Printf.sprintf "Lean 4 verification failed with exit %d" code))

let test_refuse_quote () =
  let src = {|
(defterm ((binding bad-quote () (lam ((pvar x)) (quote (lit 1))))))
|} in
  expect_error_code "E1401" (export_source ~file:"quote.jqd" src)

let test_refuse_host_effect () =
  let src = {|
noisy : (Text) ->{Console} ()
noisy(msg) = print(msg)
|} in
  expect_error_code "E1402" (export_source ~file:"host.jac" src)

let test_refuse_non_tail_resumptive_handler () =
  let src =
    {|
multi effect PickInt where {
  pick-int : () -> Int
}

double-resume : () ->{} Int
double-resume() =
  handle pick-int() {
    | return x -> x
    | pick-int() resume k -> add(k(1), k(2))
  }
|}
  in
  expect_error_code "E1403" (export_source ~file:"multi.jac" src)

let test_refuse_unsupported_builtin () =
  let src = {|
inspect-int : (Int) ->{} Text
inspect-int(x) = debug.inspect(x)
|} in
  expect_error_code "E1404" (export_source ~file:"builtin.jac" src)

let () =
  Random.self_init ();
  Alcotest.run "lean_export"
    [
      ( "tier1",
        [
          Alcotest.test_case "pure ADTs, rationals, and HASH_V0" `Quick test_pure_adts_and_hashes;
          Alcotest.test_case "reader effects, dist, and Lean 4 GPU contract proofs" `Slow
            test_reader_effects_and_dist;
          Alcotest.test_case "refuse quote (E1401)" `Quick test_refuse_quote;
          Alcotest.test_case "refuse host effect (E1402)" `Quick test_refuse_host_effect;
          Alcotest.test_case "refuse non-tail-resumptive handler (E1403)" `Quick
            test_refuse_non_tail_resumptive_handler;
          Alcotest.test_case "refuse unsupported builtin (E1404)" `Quick
            test_refuse_unsupported_builtin;
        ] );
    ]
