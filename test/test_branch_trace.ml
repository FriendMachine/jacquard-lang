open Jacquard
module T = Branch_trace

(* a world that answers each `ask(key)` with one of three choices at site `key`, and a body that
   asks twice: nine executions, two calls each *)
let setup () =
  let store, ctx = Eval_support.make_prelude_ctx () in
  ignore
    (Eval_support.put_src store (Store.names_view store)
       "(defeffect svc () (op svc.ask ((tref text)) (tref int)))");
  let value source =
    match Eval_support.eval_with ctx store source with
    | Ok v -> v
    | Error e -> Alcotest.failf "setup: %s" (Runtime_err.to_string e)
  in
  let world =
    value
      "(lam ((pvar body)) (handle (app (var body)) (ret (pvar v) (var v)) (opclause svc.ask ((pvar \
       key)) k (app (var k) (app (var explore.branch) (var key) (app (var cons) (lit 1) (app (var \
       cons) (lit 2) (app (var cons) (lit 3) (var nil)))))))))"
  in
  (ctx, world, value)

let both =
  "(lam () (app (var add) (app (var svc.ask) (lit \"a\")) (app (var svc.ask) (lit \"b\"))))"

let explore ?limits ?chooser ctx ~world ~body =
  match T.explore ?limits ?chooser ctx ~world ~body with
  | Ok tree -> tree
  | Error e -> Alcotest.failf "explore: %s" (Runtime_err.to_string e)

let labels (execution : T.execution) = String.concat "," (List.map T.label execution.choices)

let show (execution : T.execution) =
  Printf.sprintf "%s|%s|%s" (labels execution)
    (match execution.leaf with T.Returned v -> Observation.render v | leaf -> T.leaf_name leaf)
    (String.concat ";"
       (List.map
          (fun (e : T.event) ->
            Printf.sprintf "%s(%s)=%s" e.name
              (String.concat "," (List.map Observation.render e.arguments))
              (match e.response with T.Answered v -> Observation.render v | T.Abandoned -> "-"))
          execution.events))

let test_complete () =
  let ctx, world, value = setup () in
  let tree = explore ctx ~world ~body:(value both) in
  Alcotest.(check bool) "complete" true (tree.status = T.Complete);
  Alcotest.(check (list string))
    "every execution, depth first, with its own trace"
    [
      "a=0,b=0|2|svc.ask(\"a\")=1;svc.ask(\"b\")=1";
      "a=0,b=1|3|svc.ask(\"a\")=1;svc.ask(\"b\")=2";
      "a=0,b=2|4|svc.ask(\"a\")=1;svc.ask(\"b\")=3";
      "a=1,b=0|3|svc.ask(\"a\")=2;svc.ask(\"b\")=1";
      "a=1,b=1|4|svc.ask(\"a\")=2;svc.ask(\"b\")=2";
      "a=1,b=2|5|svc.ask(\"a\")=2;svc.ask(\"b\")=3";
      "a=2,b=0|4|svc.ask(\"a\")=3;svc.ask(\"b\")=1";
      "a=2,b=1|5|svc.ask(\"a\")=3;svc.ask(\"b\")=2";
      "a=2,b=2|6|svc.ask(\"a\")=3;svc.ask(\"b\")=3";
    ]
    (List.map show tree.executions);
  let first = List.hd tree.executions in
  Alcotest.(check (list (option int)))
    "each choice names the call it answers" [ Some 0; Some 1 ]
    (List.map (fun (c : T.choice) -> c.asked_by) first.choices)

let limits n = { T.default_limits with max_executions = n }

let test_caps () =
  let ctx, world, value = setup () in
  let body = value both in
  let capped = explore ~limits:(limits 4) ctx ~world ~body in
  Alcotest.(check bool) "capped at the limit" true (capped.status = T.Capped T.Executions);
  Alcotest.(check (list string))
    "keeps the executions it finished, in order"
    [ "a=0,b=0"; "a=0,b=1"; "a=0,b=2"; "a=1,b=0" ]
    (List.map labels capped.executions);
  let exact = explore ~limits:(limits 9) ctx ~world ~body in
  Alcotest.(check bool) "ending exactly at the limit is complete" true (exact.status = T.Complete);
  let events = explore ~limits:{ T.default_limits with max_events = 1 } ctx ~world ~body in
  Alcotest.(check bool) "event limit" true (events.status = T.Capped T.Events);
  Alcotest.(check int) "no execution is kept with a cut trace" 0 (List.length events.executions);
  let bytes = explore ~limits:{ T.default_limits with max_bytes = 20 } ctx ~world ~body in
  Alcotest.(check bool) "byte limit" true (bytes.status = T.Capped T.Bytes);
  Alcotest.(check bool) "fewer than all" true (List.length bytes.executions < 9);
  (* by hand: an execution records two calls (a one-byte text argument, 64 + 1, and an Int
     response, 64), two choices (64, a one-byte site, three Int outcomes) and an Int result *)
  let one = (2 * (65 + 64)) + (2 * (64 + 1 + (3 * 64))) + 64 in
  let at = explore ~limits:{ T.default_limits with max_bytes = 9 * one } ctx ~world ~body in
  Alcotest.(check bool) "ending exactly at the byte limit is complete" true (at.status = T.Complete);
  let under =
    explore ~limits:{ T.default_limits with max_bytes = (9 * one) - 1 } ctx ~world ~body
  in
  Alcotest.(check bool) "one byte less is capped" true (under.status = T.Capped T.Bytes);
  Alcotest.(check int) "with the eight executions that fit" 8 (List.length under.executions)

let test_fuel () =
  let ctx, world, value = setup () in
  let body = value both in
  let full =
    Eval.with_invocation ~fuel:1_000_000 ctx (fun invocation ->
        ignore (explore ctx ~world ~body);
        Eval.fuel_used invocation)
  in
  let tree = Eval.with_invocation ~fuel:(full / 2) ctx (fun _ -> explore ctx ~world ~body) in
  (match tree.status with
  | T.Capped (T.Fuel _) -> ()
  | _ -> Alcotest.fail "running out of fuel caps the tree");
  let kept = List.length tree.executions in
  Alcotest.(check bool) "keeps what it finished" true (kept > 0 && kept < 9)

let test_failure_is_one_leaf () =
  let ctx, world, value = setup () in
  let body =
    value "(lam () (app (var div) (lit 6) (app (var sub) (app (var svc.ask) (lit \"a\")) (lit 2))))"
  in
  let tree = explore ctx ~world ~body in
  Alcotest.(check (list string))
    "the failing execution is a leaf; its siblings run"
    [
      "a=0|-6|svc.ask(\"a\")=1";
      "a=1|failed code=uncoded|svc.ask(\"a\")=2";
      "a=2|6|svc.ask(\"a\")=3";
    ]
    (List.map show tree.executions)

let test_chooser () =
  let ctx, world, value = setup () in
  let body = value both in
  let script ~site ~occurrence:_ ~outcomes:_ = if site = "a" then T.Take 2 else T.Take 0 in
  let tree = explore ~chooser:script ctx ~world ~body in
  Alcotest.(check (list string))
    "one scripted execution" [ "a=2,b=0" ] (List.map labels tree.executions);
  let refuse ~site ~occurrence ~outcomes:_ =
    if site = "b" then T.Refuse (Printf.sprintf "no answer for %s#%d" site occurrence) else T.Take 0
  in
  (match T.explore ~chooser:refuse ctx ~world ~body with
  | Error e ->
      Alcotest.(check bool)
        "the refusal names the choice" true
        (Str.string_match (Str.regexp ".*no answer for b#1") (Runtime_err.to_string e) 0)
  | Ok _ -> Alcotest.fail "a refused choice stops the exploration");
  match T.explore ~chooser:(fun ~site:_ ~occurrence:_ ~outcomes:_ -> T.Take 7) ctx ~world ~body with
  | Error _ -> ()
  | Ok _ -> Alcotest.fail "an outcome the choice does not have is refused"

let policy ?(arguments = Observation_policy.All_arguments) () =
  match
    Observation_policy.make ~result:Observation_policy.Compare ~field_bytes:4096
      ~unlisted:
        (Some { Observation_policy.arguments; result = Compare; output = Observation_policy.Ignore })
      ~interface:None []
  with
  | Ok policy -> policy
  | Error _ -> Alcotest.fail "policy"

let contains needle text =
  match Str.search_forward (Str.regexp_string needle) text 0 with
  | _ -> true
  | exception Not_found -> false

let test_serialize () =
  let ctx, world, value = setup () in
  let body = value both in
  let once = T.serialize (policy ()) (explore ctx ~world ~body) in
  let again = T.serialize (policy ()) (explore ctx ~world ~body) in
  Alcotest.(check string) "the same exploration gives the same bytes" once again;
  Alcotest.(check bool) "names its format" true (contains "exploration-trace-v1\n" once);
  Alcotest.(check bool) "records a compared argument" true (contains "\"b\"" once);
  let hidden =
    T.serialize (policy ~arguments:Observation_policy.No_arguments ()) (explore ctx ~world ~body)
  in
  Alcotest.(check bool) "an excluded argument is not written" false (contains "argument" hidden);
  let capped = T.serialize (policy ()) (explore ~limits:(limits 4) ctx ~world ~body) in
  Alcotest.(check bool)
    "a capped tree says so" true
    (contains "status capped executions\nexecutions 4\n" capped)

(* an execution's choices are its replay: scripted with them, the exploration runs exactly that
   execution again, and its record serializes to the same bytes *)
let test_replay () =
  let ctx, world, value = setup () in
  let body = value both in
  let tree = explore ctx ~world ~body in
  List.iter
    (fun (execution : T.execution) ->
      let script ~site ~occurrence ~outcomes:_ =
        match
          List.find_opt
            (fun (c : T.choice) -> c.site = site && c.occurrence = occurrence)
            execution.choices
        with
        | Some choice -> T.Take choice.index
        | None -> T.Refuse "not in the script"
      in
      let again = explore ~chooser:script ctx ~world ~body in
      Alcotest.(check string)
        ("replay of " ^ labels execution)
        (T.serialize (policy ()) { T.executions = [ execution ]; status = T.Complete })
        (T.serialize (policy ()) again))
    tree.executions

(* a secret that crosses the boundary is recorded as a marker: neither the record nor its
   serialization holds the bytes. The world's own result is kept as the value it is. *)
let test_secret () =
  let ctx, world, value = setup () in
  let sensitive = "hunter2-never-printed" in
  let make = value "(lam ((pvar s)) (lam () (app (var svc.ask) (var s))))" in
  let body =
    match Eval.call ctx make [ Value.VSecret (Secret.of_string sensitive) ] with
    | Ok body -> body
    | Error e -> Alcotest.failf "body: %s" (Runtime_err.to_string e)
  in
  let echo =
    value
      "(lam ((pvar body)) (handle (app (var body)) (ret (pvar v) (var v)) (opclause svc.ask ((pvar \
       key)) k (app (var k) (var key)))))"
  in
  let tree = explore ctx ~world:echo ~body in
  (match tree.executions with
  | [ execution ] ->
      Alcotest.(check string)
        "argument, response and value are markers" "|<secret>|svc.ask(<secret>)=<secret>"
        (show execution);
      Alcotest.(check bool)
        "the world's result is the value itself" true
        (match execution.result with Some (Value.VSecret _) -> true | _ -> false)
  | _ -> Alcotest.fail "one execution");
  Alcotest.(check bool)
    "the serialization does not hold the bytes" false
    (contains sensitive (T.serialize (policy ()) tree));
  ignore world

(* the world's result: present when the machine returned, with or without the entry call's value *)
let test_result () =
  let ctx, _, value = setup () in
  let world =
    value
      "(lam ((pvar body)) (handle (app (var body)) (ret (pvar v) (tuple (var v) (lit \"kept\"))) \
       (opclause svc.ask ((pvar key)) k (app (var explore.branch) (var key) (app (var cons) (lit \
       1) (app (var cons) (lit 2) (var nil)))))))"
  in
  let tree = explore ctx ~world ~body:(value "(lam () (app (var svc.ask) (lit \"a\")))") in
  Alcotest.(check (list string))
    "a world that never resumes: stopped, and its own value is the result"
    [ "stopped:1"; "stopped:2" ]
    (List.map
       (fun (e : T.execution) ->
         Printf.sprintf "%s:%s" (T.leaf_name e.leaf)
           (match e.result with Some v -> Value.display v | None -> "none"))
       tree.executions);
  let failing = explore ctx ~world ~body:(value "(lam () (app (var div) (lit 1) (lit 0)))") in
  Alcotest.(check (list bool))
    "a failed execution has no result" [ true ]
    (List.map (fun (e : T.execution) -> e.result = None) failing.executions)

(* a hidden field is the marker in the record and in its serialization; the others are kept *)
let test_hidden () =
  let ctx, world, value = setup () in
  let body = value both in
  let hidden ~effect_:_ ~name field = name = "svc.ask" && field = Some 0 in
  let tree =
    match T.explore ~hidden ctx ~world ~body with
    | Ok tree -> tree
    | Error e -> Alcotest.failf "explore: %s" (Runtime_err.to_string e)
  in
  Alcotest.(check string)
    "the argument is withheld, the response is not"
    "a=0,b=0|2|svc.ask(<withheld>)=1;svc.ask(<withheld>)=1"
    (show (List.hd tree.executions));
  Alcotest.(check bool)
    "nor is it serialized" false
    (contains "\"b\"" (T.serialize (policy ()) tree));
  let responses ~effect_:_ ~name:_ field = field = None in
  match T.explore ~hidden:responses ctx ~world ~body with
  | Ok { executions = first :: _; _ } ->
      Alcotest.(check string)
        "a withheld response" "a=0,b=0|2|svc.ask(\"a\")=<withheld>;svc.ask(\"b\")=<withheld>"
        (show first)
  | _ -> Alcotest.fail "explore"

let suite =
  [
    Alcotest.test_case "hidden fields" `Quick test_hidden;
    Alcotest.test_case "replay from choices" `Quick test_replay;
    Alcotest.test_case "secret" `Quick test_secret;
    Alcotest.test_case "world result" `Quick test_result;
    Alcotest.test_case "complete tree" `Quick test_complete;
    Alcotest.test_case "limits" `Quick test_caps;
    Alcotest.test_case "fuel" `Quick test_fuel;
    Alcotest.test_case "failure leaf" `Quick test_failure_is_one_leaf;
    Alcotest.test_case "chooser" `Quick test_chooser;
    Alcotest.test_case "serialization" `Quick test_serialize;
  ]
