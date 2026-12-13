open Jacquard
module R = Branch_review
module T = Branch_trace

(* The fixtures of docs/designs/observable-branches.md §9: one effect, an eager and a lazy model of
   the payment service, and the versions the design compares. Every expected count below is the
   design's, worked out there by hand. *)

let library =
  {|type Reply = | Accepted | Rejected | Timeout
type Standing = | Applied | NotApplied
multi effect Pay where {
  pay : (Text) -> Reply
  lookup : (Text) -> Standing
}
type Hidden = | Done | Refused | LostBefore | LostAfter
reply-of(h) = match h { | Done -> Accepted | Refused -> Rejected | LostBefore -> Timeout | LostAfter -> Timeout }
applies?(h) = match h { | Done -> True | LostAfter -> True | Refused -> False | LostBefore -> False }
standing-of(known, key) = match known {
  | Nil -> None
  | Cons((k, s), rest) -> if text.eq?(k, key) then Some(s) else standing-of(rest, key)
}
eager(site, body) = (handle body() {
  | return v -> fn (applied) -> (v, applied)
  | pay(key) resume k -> fn (applied) -> {
      let h = explore.branch(site(key), [Done, Refused, LostBefore, LostAfter])
      k(reply-of(h))(if applies?(h) then Cons(key, applied) else applied)
    }
  | lookup(key) resume k -> fn (applied) ->
      k(if list.contains?(applied, key, text.eq) then Applied else NotApplied)(applied)
})([])
lazy(body) = (handle body() {
  | return v -> fn (known) -> v
  | pay(key) resume k -> fn (known) -> {
      let r = explore.branch($"pay:{key}", [Accepted, Rejected, Timeout])
      k(r)(match r { | Accepted -> Cons((key, Applied), known) | Rejected -> Cons((key, NotApplied), known) | Timeout -> known })
    }
  | lookup(key) resume k -> fn (known) ->
      match standing-of(known, key) {
        | Some(s) -> k(s)(known)
        | None -> { let s = explore.branch($"settled:{key}", [Applied, NotApplied]); k(s)(Cons((key, s), known)) }
      }
})([])
keyed(key) = $"pay:{key}"
unkeyed(key) = "pay"
eager-keyed(body) = eager(keyed, body)
eager-unkeyed(body) = eager(unkeyed, body)
-- a model that offers fewer outcomes for the same choice: a conflict with the eager model
narrow(body) = handle body() {
  | return v -> v
  | pay(key) resume k -> k(reply-of(explore.branch($"pay:{key}", [Done, Refused])))
  | lookup(key) resume k -> k(Applied)
}
-- a model that stops, excludes or breaks, by the first choice
ending(body) = handle body() {
  | return v -> Some(v)
  | pay(key) resume k -> match explore.branch($"how:{key}", [1, 2, 3]) {
      | 1 -> k(Accepted)
      | 2 -> None
      | _ -> k(explore.branch("never", list.take([Accepted], 0)))
    }
  | lookup(key) resume k -> k(Applied)
}
|}

let old_body =
  {|charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
|}

let new_body =
  {|charge(key) = match pay(key) {
  | Accepted -> "paid"
  | Rejected -> "declined"
  | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> "declined" }
}
|}

let regress_body =
  {|charge(key) = match pay(key) {
  | Accepted -> "paid"
  | Rejected -> "paid"
  | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> "declined" }
}
|}

let retry_body =
  {|attempt(key, left) = match pay(key) {
  | Accepted -> "paid"
  | Rejected -> "declined"
  | Timeout -> if eq(left, 0) then "unknown" else attempt(key, int.sub(left, 1))
}
charge(key) = attempt(key, 1)
|}

let early_body =
  {|charge(key) = if text.eq?(key, "") then "invalid" else match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
|}

let failing_body =
  {|charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> text.from-int(div(1, 0)) | Timeout -> "unknown" }
|}

let both_old =
  old_body ^ {|both(a, b) = { let x = charge(a); let y = charge(b); $"{a}:{x} {b}:{y}" }
|}

let both_new =
  old_body ^ {|both(a, b) = { let y = charge(b); let x = charge(a); $"{a}:{x} {b}:{y}" }
|}

let both_swap =
  old_body ^ {|both(a, b) = { let y = charge(b); let x = charge(a); $"{a}:{y} {b}:{x}" }
|}

let cases = {|case-k1() = charge("k1")
case-empty() = charge("")
|}

let two_cases = {|case-ab() = both("a", "b")
|}

type version = { ctx : Eval.ctx; term : string -> Value.t; operation : string -> Hash.t }

let fail_diags what diagnostics =
  Alcotest.failf "%s: %s" what (String.concat "; " (List.map Diag.to_string diagnostics))

let load source =
  let root = Eval_support.fresh_dir () in
  match
    Frontend.check ~prelude_dir:"../prelude" ~root ~syntax:Frontend.Auto ~file:"v.jac" source
  with
  | Error diagnostics -> fail_diags "check" diagnostics
  | Ok (Frontend.Recovered { diagnostics; _ }) -> fail_diags "check" diagnostics
  | Ok (Frontend.Checked artifact) ->
      let _store, ctx =
        match Frontend.open_session ~prelude_dir:"../prelude" ~root with
        | Ok session -> session
        | Error diagnostics -> fail_diags "session" diagnostics
      in
      let find name kind =
        match Interface.find (Frontend.Checked.interface artifact) name kind with
        | Some export -> export.Interface.hash
        | None -> Alcotest.failf "no %s in the fixture" name
      in
      {
        ctx;
        term =
          (fun name ->
            match
              Eval.run_expr ctx
                Kernel.{ it = Ref (find name Resolve.KTerm, Term); meta = Meta.empty }
            with
            | Ok value -> value
            | Error error -> Alcotest.failf "%s: %s" name (Runtime_err.to_string error));
        operation = (fun name -> find name Resolve.KOp);
      }

let version ?(cases = cases) body = load (library ^ body ^ cases)

let tree ?limits ?chooser version ~world ~case =
  match
    R.explore ?limits ?chooser ~fuel:5_000_000
      { R.ctx = version.ctx; world = version.term world; body = version.term case }
  with
  | Ok tree -> tree
  | Error error -> Alcotest.failf "explore: %s" (Runtime_err.to_string error)

let policy = Observation_policy.default

let summary (case : R.case) =
  let c = R.counts case in
  let total =
    c.agree + c.allowed + c.differ_decision + c.differ_effect + c.differ_failure + c.failed
    + c.excluded + c.unmatched_ambiguous + c.unmatched_excluded + c.inconclusive_conflict
    + c.inconclusive_unsupported
  in
  (* the design's identity: every pair has exactly one verdict *)
  Alcotest.(check int) "pairs = the sum of the verdict counts" (List.length case.pairs) total;
  let part name n = if n = 0 then [] else [ Printf.sprintf "%s=%d" name n ] in
  String.concat " "
    ([
       Printf.sprintf "old=%d new=%d pairs=%d"
         (List.length case.old_tree.executions)
         (List.length case.new_tree.executions)
         (List.length case.pairs);
     ]
    @ part "agree" c.agree @ part "allowed" c.allowed @ part "decision" c.differ_decision
    @ part "effect" c.differ_effect @ part "failure" c.differ_failure @ part "failed" c.failed
    @ part "excluded" c.excluded
    @ part "ambiguous" c.unmatched_ambiguous
    @ part "excluded-one-side" c.unmatched_excluded
    @ part "conflict" c.inconclusive_conflict
    @ part "unsupported" c.inconclusive_unsupported
    @ [
        "status=" ^ R.status_name case.status;
        ("covered=" ^ match case.covered with Some share -> R.Share.to_string share | None -> "-");
      ]
    @ List.map
        (fun (side, share) -> Printf.sprintf "unexplored-%s=%s" side (R.Share.to_string share))
        case.unexplored)

(* an independent count of the conditions: every assignment of an outcome to each choice identity
   that either tree asks about selects one execution per tree; the pairs are the distinct
   selections *)
let brute_force (old_tree : T.tree) (new_tree : T.tree) =
  let identities =
    List.sort_uniq compare
      (List.concat_map
         (fun (tree : T.tree) ->
           List.concat_map
             (fun (execution : T.execution) ->
               List.map
                 (fun (choice : T.choice) ->
                   ((choice.site, choice.occurrence), List.length choice.outcomes))
                 execution.choices)
             tree.executions)
         [ old_tree; new_tree ])
  in
  let rec worlds = function
    | [] -> [ [] ]
    | (identity, size) :: rest ->
        List.concat_map
          (fun world -> List.init size (fun index -> (identity, index) :: world))
          (worlds rest)
  in
  let selected (tree : T.tree) world =
    let fits (execution : T.execution) =
      List.for_all
        (fun (choice : T.choice) ->
          List.assoc (choice.site, choice.occurrence) world = choice.index)
        execution.choices
    in
    let rec find index = function
      | [] -> None
      | execution :: rest -> if fits execution then Some index else find (index + 1) rest
    in
    find 0 tree.executions
  in
  List.sort_uniq compare
    (List.filter_map
       (fun world ->
         match (selected old_tree world, selected new_tree world) with
         | Some a, Some b -> Some (a, b)
         | _ -> None)
       (worlds identities))

let check_pairs_against_brute_force (case : R.case) =
  Alcotest.(check (list (pair int int)))
    "the pairs are the conditions an independent enumeration finds"
    (brute_force case.old_tree case.new_tree)
    (List.map (fun (pair : R.pair) -> (pair.old_execution, pair.new_execution)) case.pairs)

let shares (case : R.case) =
  String.concat " " (List.map (fun (pair : R.pair) -> R.Share.to_string pair.share) case.pairs)

let verdicts (case : R.case) =
  List.map
    (fun (pair : R.pair) ->
      Printf.sprintf "%d~%d %s" pair.old_execution pair.new_execution (R.verdict_name pair.verdict))
    case.pairs

let review ?max_pairs ?(scope = R.no_scope) ?(policy = policy) ?limits ~world ?(case = "case-k1")
    old_version new_version =
  R.compare ?max_pairs ~policy scope ~old_tree:(tree old_version ~world ~case)
    ~new_tree:(tree ?limits new_version ~world ~case)

let text value = Observation_transcript.render_data (Observation.Text value)

(* the exceptions of fixture A': the new lookup, and the two values it turns "unknown" into *)
let fix_scope version =
  {
    R.no_scope with
    allow =
      [
        R.Insert { side = R.New; operation = version.operation "lookup"; condition = None };
        R.Value { old_value = text "unknown"; new_value = text "declined"; condition = None };
        R.Value { old_value = text "unknown"; new_value = text "paid"; condition = None };
      ];
  }

let test_a_identical () =
  let old_version = version old_body in
  let case = review ~world:"eager-keyed" old_version (version old_body) in
  Alcotest.(check string) "A" "old=4 new=4 pairs=4 agree=4 status=complete covered=1" (summary case);
  Alcotest.(check string) "each pair is a quarter" "1/4 1/4 1/4 1/4" (shares case);
  Alcotest.(check int) "exit" 0 (R.exit_status [ case ]);
  check_pairs_against_brute_force case

let test_a_prime_fix () =
  let old_version = version old_body and new_version = version new_body in
  let case = review ~world:"eager-keyed" old_version new_version in
  Alcotest.(check (list string))
    "A': Done and Refused agree, both timeouts change the decision"
    [ "0~0 agree"; "1~1 agree"; "2~2 differ kind=decision"; "3~3 differ kind=decision" ]
    (verdicts case);
  Alcotest.(check string)
    "A'" "old=4 new=4 pairs=4 agree=2 decision=2 status=complete covered=1" (summary case);
  Alcotest.(check int) "exit" 1 (R.exit_status [ case ]);
  let allowed =
    review ~scope:(fix_scope new_version) ~world:"eager-keyed" old_version new_version
  in
  Alcotest.(check string)
    "A' with its exceptions" "old=4 new=4 pairs=4 agree=2 allowed=2 status=complete covered=1"
    (summary allowed);
  Alcotest.(check (list int)) "each exception and the pairs that used it" [ 2; 1; 1 ] allowed.uses;
  Alcotest.(check int) "exit" 0 (R.exit_status [ allowed ]);
  (* the insert alone does not account for the changed value *)
  let partial =
    review
      ~scope:{ R.no_scope with allow = [ List.hd (fix_scope new_version).allow ] }
      ~world:"eager-keyed" old_version new_version
  in
  Alcotest.(check string)
    "an exception that covers part of a difference allows nothing"
    "old=4 new=4 pairs=4 agree=2 decision=2 status=complete covered=1" (summary partial);
  Alcotest.(check (list int)) "and is counted as unused" [ 0 ] partial.uses

let test_a_prime_condition () =
  let old_version = version old_body and new_version = version new_body in
  let lost_after = Observation_transcript.render_data in
  ignore lost_after;
  let outcome name =
    (* the outcome as the tree renders it *)
    let tree = tree old_version ~world:"eager-keyed" ~case:"case-k1" in
    let choice = List.hd (List.hd tree.executions).choices in
    Observation_transcript.render_data
      (List.find
         (fun value ->
           match value with
           | Observation.Constructor { name = n; _ } -> String.equal n name
           | _ -> false)
         choice.outcomes)
  in
  let scope =
    {
      R.no_scope with
      allow =
        [
          R.Insert { side = R.New; operation = new_version.operation "lookup"; condition = None };
          R.Value
            {
              old_value = text "unknown";
              new_value = text "paid";
              condition = Some { R.site = "pay:k1"; occurrence = 1; outcome = outcome "lost-after" };
            };
        ];
    }
  in
  let case = review ~scope ~world:"eager-keyed" old_version new_version in
  Alcotest.(check (list string))
    "a `when` limits an exception to the pairs that took that outcome"
    [ "0~0 agree"; "1~1 agree"; "2~2 differ kind=decision"; "3~3 allowed" ]
    (verdicts case)

let test_b_split () =
  let case = review ~world:"lazy" (version old_body) (version new_body) in
  Alcotest.(check string)
    "B" "old=3 new=4 pairs=4 agree=2 decision=2 status=complete covered=1" (summary case);
  Alcotest.(check string) "the old timeout stands for both answers" "1/3 1/3 1/6 1/6" (shares case);
  Alcotest.(check (list string))
    "pairs in order"
    [ "0~0 agree"; "1~1 agree"; "2~2 differ kind=decision"; "2~3 differ kind=decision" ]
    (verdicts case);
  check_pairs_against_brute_force case

let test_c_unrelated_edit () =
  let old_version = version old_body and new_version = version regress_body in
  let case = review ~scope:(fix_scope new_version) ~world:"eager-keyed" old_version new_version in
  Alcotest.(check (list string))
    "C: the exceptions do not hide the rejected payment that became paid"
    [ "0~0 agree"; "1~1 differ kind=decision"; "2~2 allowed"; "3~3 allowed" ]
    (verdicts case);
  Alcotest.(check int) "exit" 1 (R.exit_status [ case ])

let test_d_ambiguous () =
  let old_version = version ~cases:two_cases both_old in
  let new_version = version ~cases:two_cases both_new in
  let unkeyed = review ~world:"eager-unkeyed" ~case:"case-ab" old_version new_version in
  Alcotest.(check string)
    "D, site without the key" "old=16 new=16 pairs=16 ambiguous=16 status=complete covered=1"
    (summary unkeyed);
  Alcotest.(check int) "exit" 2 (R.exit_status [ unkeyed ]);
  let keyed = review ~world:"eager-keyed" ~case:"case-ab" old_version new_version in
  Alcotest.(check string)
    "D, key in the site: only the order differs"
    "old=16 new=16 pairs=16 effect=16 status=complete covered=1" (summary keyed);
  check_pairs_against_brute_force keyed;
  let correlated =
    review
      ~scope:{ R.no_scope with correlate = [ (new_version.operation "pay", 0) ] }
      ~world:"eager-keyed" ~case:"case-ab" old_version new_version
  in
  Alcotest.(check string)
    "D, correlated by key" "old=16 new=16 pairs=16 agree=16 status=complete covered=1"
    (summary correlated)

let test_d_hidden_key () =
  (* the policy hides the key; the swapped version charges b first and labels each result with the
     other key, so every recorded value and trace equals the old version's *)
  let old_version = version ~cases:two_cases both_old in
  let new_version = version ~cases:two_cases both_swap in
  let hiding =
    match
      Observation_policy.make ~result:Observation_policy.Compare ~field_bytes:4096
        ~unlisted:
          (Some
             {
               Observation_policy.arguments = Observation_policy.No_arguments;
               result = Observation_policy.Compare;
               output = Observation_policy.Ignore;
             })
        ~interface:None []
    with
    | Ok policy -> policy
    | Error diagnostics -> fail_diags "policy" diagnostics
  in
  let case = review ~policy:hiding ~world:"eager-unkeyed" ~case:"case-ab" old_version new_version in
  Alcotest.(check string)
    "the same-question rule reads the key the policy hides"
    "old=16 new=16 pairs=16 ambiguous=16 status=complete covered=1" (summary case);
  (* what the report would say had the rule skipped the hidden argument: the recorded sides agree
     in the worlds where both keys got the same reply *)
  let skipping =
    review ~policy:hiding
      ~scope:{ R.no_scope with skip = [ (new_version.operation "pay", 0) ] }
      ~world:"eager-unkeyed" ~case:"case-ab" old_version new_version
  in
  Alcotest.(check bool)
    "a declared skip is what turns the rule off" true
    ((R.counts skipping).unmatched_ambiguous = 0)

let test_e_retry_and_cap () =
  let old_version = version old_body and new_version = version retry_body in
  let case = review ~world:"eager-keyed" old_version new_version in
  Alcotest.(check string)
    "E" "old=4 new=10 pairs=10 agree=2 decision=4 effect=4 status=complete covered=1" (summary case);
  check_pairs_against_brute_force case;
  let capped =
    review
      ~limits:{ T.default_limits with max_executions = 8 }
      ~world:"eager-keyed" old_version new_version
  in
  Alcotest.(check string)
    "E, the retrying tree capped at 8"
    "old=4 new=8 pairs=8 agree=2 decision=4 effect=2 status=incomplete covered=7/8 \
     unexplored-new=1/8"
    (summary capped);
  Alcotest.(check int) "a difference found under a cap stands" 1 (R.exit_status [ capped ]);
  let exact =
    review
      ~limits:{ T.default_limits with max_executions = 10 }
      ~world:"eager-keyed" old_version new_version
  in
  Alcotest.(check string)
    "a search that ends exactly at the limit is complete"
    "old=4 new=10 pairs=10 agree=2 decision=4 effect=4 status=complete covered=1" (summary exact)

let test_f_early_exit () =
  let case =
    review ~world:"eager-keyed" ~case:"case-empty" (version old_body) (version early_body)
  in
  Alcotest.(check string)
    "F: one new execution merges four old ones"
    "old=4 new=1 pairs=4 decision=4 status=complete covered=1" (summary case);
  Alcotest.(check string) "shares" "1/4 1/4 1/4 1/4" (shares case)

let test_pair_limit () =
  let old_version = version old_body and new_version = version retry_body in
  let case = review ~max_pairs:3 ~world:"eager-keyed" old_version new_version in
  Alcotest.(check string)
    "the first pairs in order are kept"
    "old=4 new=10 pairs=3 agree=2 decision=1 status=incomplete covered=9/16 unexplored-pairs=7/16"
    (summary case);
  Alcotest.(check (list string))
    "which ones"
    [ "0~0 agree"; "1~1 agree"; "2~2 differ kind=decision" ]
    (verdicts case);
  let exact = review ~max_pairs:10 ~world:"eager-keyed" old_version new_version in
  Alcotest.(check string)
    "exactly at the pair limit is complete" "complete" (R.status_name exact.status)

let test_conflict () =
  let old_version = version old_body in
  let case =
    R.compare ~policy R.no_scope
      ~old_tree:(tree old_version ~world:"eager-keyed" ~case:"case-k1")
      ~new_tree:(tree old_version ~world:"narrow" ~case:"case-k1")
  in
  Alcotest.(check string)
    "one choice identity, two outcome lists"
    "old=4 new=2 pairs=2 conflict=2 status=inconclusive reason=conflict covered=-" (summary case);
  Alcotest.(check (list (pair string int)))
    "the conflicted identity"
    [ ("pay:k1", 1) ]
    case.conflicted;
  Alcotest.(check int) "exit" 2 (R.exit_status [ case ])

let test_leaves () =
  let old_version = version old_body and failing = version failing_body in
  let ended = review ~world:"ending" old_version (version old_body) in
  Alcotest.(check (list string))
    "returned and stopped agree with themselves; excluded is its own verdict"
    [ "0~0 agree"; "1~1 agree"; "2~2 excluded" ]
    (verdicts ended);
  Alcotest.(check int) "excluded pairs do not fail a review" 0 (R.exit_status [ ended ]);
  let one_side = review ~world:"eager-keyed" old_version failing in
  Alcotest.(check (list string))
    "a failure on one side"
    [ "0~0 agree"; "1~1 differ kind=failure"; "2~2 agree"; "3~3 agree" ]
    (verdicts one_side);
  let both_fail = review ~world:"eager-keyed" failing (version failing_body) in
  Alcotest.(check (list string))
    "a failure on both sides is not agreement"
    [ "0~0 agree"; "1~1 failed"; "2~2 agree"; "3~3 agree" ]
    (verdicts both_fail);
  Alcotest.(check int) "exit" 2 (R.exit_status [ both_fail ])

let test_sampled () =
  let old_version = version old_body and new_version = version new_body in
  let world index =
    let chooser = R.sample_chooser ~seed:7 ~world:index in
    ( tree ~chooser old_version ~world:"lazy" ~case:"case-k1",
      tree ~chooser new_version ~world:"lazy" ~case:"case-k1" )
  in
  let worlds = List.init 12 world in
  let case = R.compare_sampled ~policy R.no_scope worlds in
  Alcotest.(check int) "one pair per sampled world" 12 (List.length case.pairs);
  Alcotest.(check string) "status" "sampled" (R.status_name case.status);
  Alcotest.(check bool) "no covered sum is claimed" true (case.covered = None);
  (* both versions met the same world: every pair is compatible, and each is the verdict the
     exhaustive review gives that condition *)
  let exhaustive = review ~world:"lazy" old_version new_version in
  List.iteri
    (fun index (pair : R.pair) ->
      let old_execution = List.nth case.old_tree.executions index in
      let new_execution = List.nth case.new_tree.executions index in
      let labels (execution : T.execution) = List.map T.label execution.choices in
      let same =
        List.find
          (fun (candidate : R.pair) ->
            labels (List.nth exhaustive.old_tree.executions candidate.old_execution)
            = labels old_execution
            && labels (List.nth exhaustive.new_tree.executions candidate.new_execution)
               = labels new_execution)
          exhaustive.pairs
      in
      Alcotest.(check string)
        (Printf.sprintf "world %d" index) (R.verdict_name same.verdict)
        (R.verdict_name pair.verdict))
    case.pairs;
  let again = R.compare_sampled ~policy R.no_scope (List.init 12 world) in
  Alcotest.(check (list string))
    "the same seed gives the same worlds" (verdicts case) (verdicts again);
  (* a world whose tree was capped gives no pair; the pairs of the other worlds stand, numbered
     through the concatenated trees, and a difference among them is still a difference *)
  let regressed = version regress_body in
  let limits = { T.default_limits with max_events = 1 } in
  let world index =
    let chooser = R.sample_chooser ~seed:7 ~world:index in
    ( tree ~limits ~chooser old_version ~world:"eager-keyed" ~case:"case-k1",
      tree ~limits ~chooser regressed ~world:"eager-keyed" ~case:"case-k1" )
  in
  let worlds = List.init 24 world in
  let case = R.compare_sampled ~policy R.no_scope worlds in
  let finished =
    List.filter
      (fun ((a : T.tree), (b : T.tree)) ->
        List.length a.executions = 1 && List.length b.executions = 1)
      worlds
  in
  Alcotest.(check bool) "some worlds were capped" true (List.length finished < 24);
  Alcotest.(check int) "one pair per finished world" (List.length finished) (List.length case.pairs);
  Alcotest.(check string) "status" "incomplete" (R.status_name case.status);
  Alcotest.(check bool)
    "a difference in a finished world stands" true
    (List.exists
       (fun (pair : R.pair) -> R.verdict_name pair.verdict = "differ kind=decision")
       case.pairs);
  Alcotest.(check int) "exit" 1 (R.exit_status [ case ]);
  List.iter
    (fun (pair : R.pair) ->
      let labels tree at = List.map T.label (List.nth tree.T.executions at).T.choices in
      Alcotest.(check (list string))
        "a pair names two executions of one world"
        (labels case.old_tree pair.old_execution)
        (labels case.new_tree pair.new_execution))
    case.pairs

let test_shares () =
  let share counts = R.Share.to_string (R.Share.of_counts counts) in
  Alcotest.(check string) "a product" "1/24" (share [ 2; 3; 4 ]);
  Alcotest.(check string) "no choices" "1" (share []);
  let sum = List.fold_left R.Share.add_unit R.Share.zero [ [ 3 ]; [ 3 ]; [ 3; 2 ]; [ 3; 2 ] ] in
  Alcotest.(check bool) "1/3 + 1/3 + 1/6 + 1/6 = 1" true (R.Share.is_one sum);
  Alcotest.(check string)
    "lowest terms" "7/8"
    (R.Share.to_string
       (List.fold_left R.Share.add_unit R.Share.zero
          ([ [ 4 ]; [ 4 ] ] @ List.init 6 (fun _ -> [ 4; 4 ]))));
  Alcotest.(check string)
    "the rest" "1/8"
    (R.Share.to_string
       (R.Share.remainder
          (List.fold_left R.Share.add_unit R.Share.zero
             ([ [ 4 ]; [ 4 ] ] @ List.init 6 (fun _ -> [ 4; 4 ])))));
  (* far beyond a native integer: 3^80 *)
  let deep = List.init 80 (fun _ -> 3) in
  Alcotest.(check string)
    "a deep path" "1/147808829414345923316083210206383297601"
    (R.Share.to_string (R.Share.of_counts deep));
  let all =
    List.fold_left (fun sum _ -> R.Share.add_unit sum deep) R.Share.zero (List.init 9 Fun.id)
  in
  Alcotest.(check string)
    "nine of them reduce" "1/16423203268260658146231467800709255289" (R.Share.to_string all)

(* ---------- the shared commit model (demos/worlds/commit) ---------- *)

let read path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let commit_model = lazy (read "../demos/worlds/commit/model.jac")

let commit body =
  load
    (Lazy.force commit_model ^ body
   ^ {|
dedup(body) = commit-world(Deduplicated, body)
permitted(body) = commit-world(Permitted, body)
case-k() = place("k", "p")
|}
    )

(* reports a timeout as unknown *)
let place_old =
  {|place(key, payload) = match submit(key, payload) { | Accepted -> "placed" | Rejected -> "refused" | TimedOut -> "unknown" }
|}

(* the fix: ask for the status after a timeout *)
let place_new =
  {|place(key, payload) = match submit(key, payload) {
  | Accepted -> "placed"
  | Rejected -> "refused"
  | TimedOut -> match status(key) { | Applied -> "placed" | NotApplied -> "not placed" }
}
|}

(* the same decision, another payload *)
let place_payload =
  {|place(key, payload) = match submit(key, text.concat(payload, "!")) { | Accepted -> "placed" | Rejected -> "refused" | TimedOut -> "unknown" }
|}

(* retries a timeout once: under a service that does not de-duplicate it can apply twice *)
let place_retry =
  {|place(key, payload) = match submit(key, payload) {
  | Accepted -> "placed"
  | Rejected -> "refused"
  | TimedOut -> match submit(key, payload) { | Accepted -> "placed" | Rejected -> "refused" | TimedOut -> "unknown" }
}
|}

let commit_request ?sampling ?(fuel = 5_000_000) ?(scope = R.no_scope) ?(policy = policy)
    old_version new_version ~model =
  {
    R.old_entry = Hash.of_string "old";
    new_entry = Hash.of_string "new";
    old_model = Hash.of_string model;
    new_model = Hash.of_string model;
    input = "k";
    policy;
    scope;
    limits = T.default_limits;
    max_pairs = R.default_max_pairs;
    fuel;
    sampling;
  }
  |> fun request ->
  ( request,
    R.run request
      ~old_subject:
        {
          R.ctx = old_version.ctx;
          world = old_version.term model;
          body = old_version.term "case-k";
        }
      ~new_subject:
        {
          R.ctx = new_version.ctx;
          world = new_version.term model;
          body = new_version.term "case-k";
        } )

let ran = function
  | _, Ok case -> case
  | _, Error R.Model_differs -> Alcotest.fail "refused: the models differ"
  | _, Error (R.Not_explorable (side, error)) ->
      Alcotest.failf "refused on the %s side: %s" (R.side_name side) (Runtime_err.to_string error)

let test_commit_status_fix () =
  let old_version = commit place_old and new_version = commit place_new in
  let case = ran (commit_request old_version new_version ~model:"dedup") in
  (* submit:k offers Done, Refused, LostBefore, LostAfter; the fix changes both timeouts *)
  Alcotest.(check string)
    "a status query after a timeout"
    "old=4 new=4 pairs=4 agree=2 decision=2 status=complete covered=1" (summary case);
  check_pairs_against_brute_force case;
  let scope =
    {
      R.no_scope with
      allow =
        [
          R.Insert { side = R.New; operation = new_version.operation "status"; condition = None };
          R.Value { old_value = text "unknown"; new_value = text "placed"; condition = None };
          R.Value { old_value = text "unknown"; new_value = text "not placed"; condition = None };
        ];
    }
  in
  let allowed = ran (commit_request ~scope old_version new_version ~model:"dedup") in
  Alcotest.(check string)
    "declared" "old=4 new=4 pairs=4 agree=2 allowed=2 status=complete covered=1" (summary allowed)

let test_commit_changed_argument () =
  let old_version = commit place_old and new_version = commit place_payload in
  let case = ran (commit_request old_version new_version ~model:"dedup") in
  (* the two versions ask the same choice with different arguments: nothing says the model would
     answer alike, though every value is the same *)
  Alcotest.(check string)
    "a changed argument with the same result"
    "old=4 new=4 pairs=4 ambiguous=4 status=complete covered=1" (summary case);
  let skip = { R.no_scope with skip = [ (new_version.operation "submit", 1) ] } in
  let skipped = ran (commit_request ~scope:skip old_version new_version ~model:"dedup") in
  Alcotest.(check string)
    "with the payload declared out of the question, the trace still differs"
    "old=4 new=4 pairs=4 effect=4 status=complete covered=1" (summary skipped)

let test_commit_extra_branch () =
  let old_version = commit place_old and new_version = commit place_retry in
  let dedup = ran (commit_request old_version new_version ~model:"dedup") in
  (* after a lost reply the retry meets submit:k (4 outcomes) or submit-applied:k (2) *)
  Alcotest.(check string)
    "a retry under a de-duplicating service"
    "old=4 new=8 pairs=8 agree=2 decision=3 effect=3 status=complete covered=1" (summary dedup);
  check_pairs_against_brute_force dedup;
  let permitted = ran (commit_request old_version new_version ~model:"permitted") in
  Alcotest.(check string)
    "and under one that permits duplicates"
    "old=4 new=10 pairs=10 agree=2 decision=4 effect=4 status=complete covered=1"
    (summary permitted);
  check_pairs_against_brute_force permitted

let test_one_sided_budget () =
  let old_version = commit place_old and new_version = commit place_retry in
  (* find a budget the old version finishes within and the retrying version does not *)
  let rec search fuel =
    if fuel > 5_000_000 then Alcotest.fail "no budget separates the two versions"
    else
      match commit_request ~fuel old_version new_version ~model:"permitted" with
      | _, Ok case when case.old_tree.status = T.Complete && case.new_tree.status <> T.Complete ->
          (fuel, case)
      | _ -> search (fuel + (fuel / 8) + 1)
  in
  let _fuel, case = search 200 in
  Alcotest.(check string) "status" "incomplete" (R.status_name case.status);
  Alcotest.(check bool)
    "the new side reports what it left out" true
    (List.mem_assoc "new" case.unexplored && not (List.mem_assoc "old" case.unexplored));
  Alcotest.(check bool)
    "no claim of full cover" true
    (match case.covered with Some share -> not (R.Share.is_one share) | None -> false);
  Alcotest.(check bool) "never exit 0" true (R.exit_status [ case ] <> 0)

let test_commit_sampled () =
  let old_version = commit place_old and new_version = commit place_retry in
  let request, result =
    commit_request ~sampling:{ R.seed = 3; worlds = 20 } old_version new_version ~model:"permitted"
  in
  let case = ran (request, result) in
  Alcotest.(check int) "pairs" 20 (List.length case.pairs);
  Alcotest.(check string) "status" "sampled" (R.status_name case.status);
  ignore (summary case)

let test_model_differs () =
  let old_version = commit place_old and new_version = commit place_new in
  let request, _ = commit_request old_version new_version ~model:"dedup" in
  match
    R.run
      { request with new_model = Hash.of_string "another" }
      ~old_subject:
        {
          R.ctx = old_version.ctx;
          world = old_version.term "dedup";
          body = old_version.term "case-k";
        }
      ~new_subject:
        {
          R.ctx = new_version.ctx;
          world = new_version.term "dedup";
          body = new_version.term "case-k";
        }
  with
  | Error R.Model_differs -> ()
  | _ -> Alcotest.fail "two different models were compared"

let test_request_identity () =
  let old_version = commit place_old and new_version = commit place_new in
  let request, _ = commit_request old_version new_version ~model:"dedup" in
  let identity request = Hash.to_hex (R.request_identity request) in
  Alcotest.(check string) "deterministic" (identity request) (identity request);
  let differs what other =
    Alcotest.(check bool) what true (not (String.equal (identity request) (identity other)))
  in
  differs "the input" { request with input = "j" };
  differs "the fuel" { request with fuel = request.fuel + 1 };
  differs "the pair limit" { request with max_pairs = 5 };
  differs "an execution limit" { request with limits = { request.limits with max_executions = 5 } };
  differs "sampling" { request with sampling = Some { R.seed = 1; worlds = 2 } };
  differs "a skipped argument"
    { request with scope = { R.no_scope with skip = [ (new_version.operation "submit", 1) ] } };
  differs "an exception"
    {
      request with
      scope =
        {
          R.no_scope with
          allow = [ R.Value { old_value = "a"; new_value = "b"; condition = None } ];
        };
    };
  (* free text is framed: moving a byte between two fields changes the identity *)
  let value old_value new_value =
    {
      request with
      scope = { R.no_scope with allow = [ R.Value { old_value; new_value; condition = None } ] };
    }
  in
  Alcotest.(check bool)
    "framing" true
    (not (String.equal (identity (value "a new=1:b" "c")) (identity (value "a" "b new=1:c"))))

(* ---------- executions with no single reading ---------- *)

let test_unidentified_and_unsupported () =
  let source =
    library
    ^ {|charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
twice(body) = handle body() {
  | return v -> [v]
  | pay(key) resume k -> list.append(k(Accepted), k(Rejected))
  | lookup(key) resume k -> k(Applied)
}
maker(key) = match pay(key) { | Accepted -> fn () -> "paid" | Rejected -> fn () -> "declined" | Timeout -> fn () -> "unknown" }
case-k1() = charge("k1")
case-fn() = maker("k1")
coder(key) = match pay(key) { | Accepted -> quote { 1 } | Rejected -> quote { 2 } | Timeout -> quote { 3 } }
case-code() = coder("k1")
|}
  in
  let version = load source in
  let twice = tree version ~world:"twice" ~case:"case-k1" in
  let case = R.compare ~policy R.no_scope ~old_tree:twice ~new_tree:twice in
  Alcotest.(check string)
    "a model that answers one call twice: nothing is judged"
    "old=1 new=1 pairs=0 status=inconclusive reason=unidentified-branch covered=-" (summary case);
  Alcotest.(check int) "exit" 2 (R.exit_status [ case ]);
  (* sampling judges it no more than the exhaustive comparison does *)
  let case = R.compare_sampled ~policy R.no_scope [ (twice, twice) ] in
  Alcotest.(check string)
    "sampled: an execution with no single trace is not judged"
    "old=1 new=1 pairs=0 status=inconclusive reason=unidentified-branch covered=-" (summary case);
  Alcotest.(check int) "sampled exit" 2 (R.exit_status [ case ]);
  let closures = tree version ~world:"eager-keyed" ~case:"case-fn" in
  let case = R.compare ~policy R.no_scope ~old_tree:closures ~new_tree:closures in
  Alcotest.(check string)
    "values that are not data cannot be called equal"
    "old=4 new=4 pairs=4 unsupported=4 status=complete covered=1" (summary case);
  Alcotest.(check int) "exit" 2 (R.exit_status [ case ]);
  (* an exception never creates a difference: both sides call pay alike, so allowing the new side
     to insert pay must not turn the equal traces into a difference *)
  let insert_pay =
    R.Insert { side = R.New; operation = version.operation "pay"; condition = None }
  in
  let case =
    R.compare ~policy
      { R.no_scope with allow = [ insert_pay ] }
      ~old_tree:closures ~new_tree:closures
  in
  Alcotest.(check string)
    "an insert of a call both sides make changes nothing"
    "old=4 new=4 pairs=4 unsupported=4 status=complete covered=1" (summary case);
  Alcotest.(check int) "exit" 2 (R.exit_status [ case ]);
  (* nor where the traces are undecided: under a policy that truncates the argument, a version
     compared with itself stays inconclusive *)
  let short =
    match
      Observation_policy.parse
        "jacquard-observation-policy format=1\n\
         result=ignore field-bytes=1 interface=none\n\
         unlisted=record arguments=all result=compare output=compare\n\
         operations=0\n"
    with
    | Ok policy -> policy
    | Error _ -> Alcotest.fail "policy"
  in
  let plain = tree version ~world:"eager-keyed" ~case:"case-k1" in
  let case =
    R.compare ~policy:short
      { R.no_scope with allow = [ insert_pay ] }
      ~old_tree:plain ~new_tree:plain
  in
  Alcotest.(check string)
    "an insert does not decide an undecided trace"
    "old=4 new=4 pairs=4 unsupported=4 status=complete covered=1" (summary case);
  let old_version = load (library ^ old_body ^ cases)
  and new_version = load (library ^ regress_body ^ cases) in
  let scope =
    {
      R.no_scope with
      allow =
        [
          R.Value { old_value = text "declined"; new_value = text "paid"; condition = None };
          R.Insert { side = R.New; operation = new_version.operation "pay"; condition = None };
        ];
    }
  in
  let case = review ~scope ~world:"eager-keyed" old_version new_version in
  Alcotest.(check string)
    "a value exception stands beside an insert that has nothing to account for"
    "old=4 new=4 pairs=4 agree=1 allowed=1 decision=2 status=complete covered=1" (summary case);
  Alcotest.(check (list int)) "only the value exception is used" [ 1; 0 ] case.uses;
  (* a trace records quoted code as a marker, so two different forms must not be called equal *)
  let code = tree version ~world:"eager-keyed" ~case:"case-code" in
  let case = R.compare ~policy R.no_scope ~old_tree:code ~new_tree:code in
  Alcotest.(check string)
    "quoted code is not data either" "old=4 new=4 pairs=4 unsupported=4 status=complete covered=1"
    (summary case);
  Alcotest.(check int) "exit" 2 (R.exit_status [ case ])

let suite =
  [
    Alcotest.test_case "exact shares" `Quick test_shares;
    Alcotest.test_case "A: identical versions" `Quick test_a_identical;
    Alcotest.test_case "A': a check after a timeout, and its exceptions" `Quick test_a_prime_fix;
    Alcotest.test_case "A': an exception limited by a condition" `Quick test_a_prime_condition;
    Alcotest.test_case "B: a split under the lazy model" `Quick test_b_split;
    Alcotest.test_case "C: an unrelated edit" `Quick test_c_unrelated_edit;
    Alcotest.test_case "D: ambiguous matching and correlation" `Quick test_d_ambiguous;
    Alcotest.test_case "D: a key the policy hides" `Quick test_d_hidden_key;
    Alcotest.test_case "E: retries and a cap" `Quick test_e_retry_and_cap;
    Alcotest.test_case "F: an early exit" `Quick test_f_early_exit;
    Alcotest.test_case "the pair limit" `Quick test_pair_limit;
    Alcotest.test_case "a conflicted choice" `Quick test_conflict;
    Alcotest.test_case "leaves: stopped, excluded, failed" `Quick test_leaves;
    Alcotest.test_case "sampled conditions" `Quick test_sampled;
    Alcotest.test_case "commit model: a status query after a timeout" `Quick test_commit_status_fix;
    Alcotest.test_case "commit model: a changed argument" `Quick test_commit_changed_argument;
    Alcotest.test_case "commit model: a retry adds branches" `Quick test_commit_extra_branch;
    Alcotest.test_case "commit model: one side runs out of fuel" `Quick test_one_sided_budget;
    Alcotest.test_case "commit model: sampled conditions" `Quick test_commit_sampled;
    Alcotest.test_case "different models are refused" `Quick test_model_differs;
    Alcotest.test_case "the request identity" `Quick test_request_identity;
    Alcotest.test_case "unidentified branches and unsupported values" `Quick
      test_unidentified_and_unsupported;
  ]
