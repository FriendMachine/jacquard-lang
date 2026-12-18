module T = Branch_trace
module OT = Observation_transcript

(* ---------- exact shares ---------- *)

(* natural numbers, little-endian in base 10^9: shares multiply small outcome counts along a path,
   so denominators outgrow a native integer on deep trees *)
module Nat = struct
  type t = int list

  let base = 1_000_000_000
  let zero : t = []
  let one : t = [ 1 ]

  let rec strip = function
    | [] -> []
    | digit :: rest -> ( match strip rest with [] when digit = 0 -> [] | rest -> digit :: rest)

  let add a b =
    let rec go a b carry =
      match (a, b) with
      | [], [] -> if carry = 0 then [] else [ carry ]
      | x :: a, [] | [], x :: a ->
          let sum = x + carry in
          (sum mod base) :: go a [] (sum / base)
      | x :: a, y :: b ->
          let sum = x + y + carry in
          (sum mod base) :: go a b (sum / base)
    in
    go a b 0

  (* [a - b] for [a >= b] *)
  let sub a b =
    let rec go a b borrow =
      match (a, b) with
      | [], _ -> []
      | x :: a, [] ->
          let d = x - borrow in
          if d < 0 then (d + base) :: go a [] 1 else d :: go a [] 0
      | x :: a, y :: b ->
          let d = x - y - borrow in
          if d < 0 then (d + base) :: go a b 1 else d :: go a b 0
    in
    strip (go a b 0)

  (* [m] is an outcome count: far below 2^31, so a digit times [m] fits *)
  let mul_small a m =
    let rec go a carry =
      match a with
      | [] -> if carry = 0 then [] else (carry mod base) :: go [] (carry / base)
      | x :: a ->
          let product = (x * m) + carry in
          (product mod base) :: go a (product / base)
    in
    if m = 0 then [] else go a 0

  let divmod_small a m =
    let quotient, remainder =
      List.fold_left
        (fun (quotient, remainder) digit ->
          let current = (remainder * base) + digit in
          ((current / m) :: quotient, current mod m))
        ([], 0) (List.rev a)
    in
    (strip quotient, remainder)

  let compare a b =
    let la = List.length a and lb = List.length b in
    if la <> lb then Int.compare la lb else List.compare Int.compare (List.rev a) (List.rev b)

  let equal a b = compare a b = 0

  let to_string = function
    | [] -> "0"
    | digits -> (
        match List.rev digits with
        | [] -> "0"
        | high :: rest ->
            String.concat "" (string_of_int high :: List.map (Printf.sprintf "%09d") rest))
end

module Share = struct
  (* [num/den] in lowest terms; [primes] holds every prime that divides [den] *)
  type t = { num : Nat.t; den : Nat.t; primes : int list }

  let zero = { num = Nat.zero; den = Nat.one; primes = [] }
  let one = { num = Nat.one; den = Nat.one; primes = [] }

  let prime_factors n =
    let rec go n p acc =
      if n < 2 then acc
      else if p * p > n then n :: acc
      else if n mod p = 0 then
        let rec strip n = if n mod p = 0 then strip (n / p) else n in
        go (strip n) (p + 1) (p :: acc)
      else go n (p + 1) acc
    in
    go n 2 []

  let reduce share =
    let rec by prime (num, den) =
      match (Nat.divmod_small num prime, Nat.divmod_small den prime) with
      | (num', 0), (den', 0) when num <> [] -> by prime (num', den')
      | _ -> (num, den)
    in
    let num, den =
      List.fold_left (fun pair prime -> by prime pair) (share.num, share.den) share.primes
    in
    if num = [] then zero else { share with num; den }

  (* [share + 1/(n1 * n2 * ...)] *)
  let add_unit share counts =
    let scale nat = List.fold_left Nat.mul_small nat counts in
    reduce
      {
        num = Nat.add (scale share.num) share.den;
        den = scale share.den;
        primes = List.sort_uniq Int.compare (List.concat_map prime_factors counts @ share.primes);
      }

  let of_counts counts = add_unit zero counts
  let is_one share = Nat.equal share.num share.den
  let above_one share = Nat.compare share.num share.den > 0

  (* [1 - share], for a share of at most one *)
  let remainder share =
    if above_one share then zero else reduce { share with num = Nat.sub share.den share.num }

  let equal a b = Nat.equal a.num b.num && Nat.equal a.den b.den

  let to_string share =
    if share.num = [] then "0"
    else if Nat.equal share.den Nat.one then Nat.to_string share.num
    else Nat.to_string share.num ^ "/" ^ Nat.to_string share.den
end

(* ---------- the request ---------- *)

type side = Old | New

let side_name = function Old -> "old" | New -> "new"

type condition = { site : string; occurrence : int; outcome : string }

type allowance =
  | Insert of { side : side; operation : Hash.t; condition : condition option }
  | Value of { old_value : string; new_value : string; condition : condition option }

type scope = { skip : (Hash.t * int) list; correlate : (Hash.t * int) list; allow : allowance list }

let no_scope = { skip = []; correlate = []; allow = [] }

(* ---------- verdicts ---------- *)

type kind = Decision | Effect | Failure

type verdict =
  | Agree
  | Allowed
  | Differ of kind
  | Failed
  | Excluded
  | Unmatched of [ `Ambiguous | `Excluded_one_side ]
  | Inconclusive of [ `Conflict | `Unsupported ]

let kind_name = function Decision -> "decision" | Effect -> "effect" | Failure -> "failure"

let verdict_name = function
  | Agree -> "agree"
  | Allowed -> "allowed"
  | Differ kind -> "differ kind=" ^ kind_name kind
  | Failed -> "failed"
  | Excluded -> "excluded"
  | Unmatched `Ambiguous -> "unmatched reason=ambiguous"
  | Unmatched `Excluded_one_side -> "unmatched reason=excluded-one-side"
  | Inconclusive `Conflict -> "inconclusive reason=conflict"
  | Inconclusive `Unsupported -> "inconclusive reason=unsupported"

type pair = {
  old_execution : int;
  new_execution : int;
  share : Share.t;
  verdict : verdict;
  used : int list;  (** positions in [scope.allow] of the exceptions an [Allowed] pair needed *)
}

type status =
  | Complete
  | Incomplete
  | Undetermined of [ `Conflict | `Unidentified_branch | `Not_deterministic ]
  | Sampled

let status_name = function
  | Complete -> "complete"
  | Incomplete -> "incomplete"
  | Undetermined `Conflict -> "inconclusive reason=conflict"
  | Undetermined `Unidentified_branch -> "inconclusive reason=unidentified-branch"
  | Undetermined `Not_deterministic -> "inconclusive reason=not-deterministic"
  | Sampled -> "sampled"

type case = {
  old_tree : T.tree;
  new_tree : T.tree;
  pairs : pair list;
  status : status;
  covered : Share.t option;
  unexplored : (string * Share.t) list;
  conflicted : (string * int) list;
  uses : int list;
}

type counts = {
  agree : int;
  allowed : int;
  differ_decision : int;
  differ_effect : int;
  differ_failure : int;
  failed : int;
  excluded : int;
  unmatched_ambiguous : int;
  unmatched_excluded : int;
  inconclusive_conflict : int;
  inconclusive_unsupported : int;
}

let counts case =
  let count verdict = List.length (List.filter (fun pair -> pair.verdict = verdict) case.pairs) in
  {
    agree = count Agree;
    allowed = count Allowed;
    differ_decision = count (Differ Decision);
    differ_effect = count (Differ Effect);
    differ_failure = count (Differ Failure);
    failed = count Failed;
    excluded = count Excluded;
    unmatched_ambiguous = count (Unmatched `Ambiguous);
    unmatched_excluded = count (Unmatched `Excluded_one_side);
    inconclusive_conflict = count (Inconclusive `Conflict);
    inconclusive_unsupported = count (Inconclusive `Unsupported);
  }

(* ---------- comparing ---------- *)

type certainty = Same | Certain | Undecided

let both a b =
  match (a, b) with
  | Certain, _ | _, Certain -> Certain
  | Undecided, _ | _, Undecided -> Undecided
  | Same, Same -> Same

let all certainties = List.fold_left both Same certainties

let rec first_opaque = function
  | Observation.Opaque kind -> Some kind
  | Observation.Tuple items -> List.find_map first_opaque items
  | Observation.Constructor { arguments; _ } -> List.find_map first_opaque arguments
  | Observation.Int _ | Observation.Real _ | Observation.Text _ | Observation.Hash _
  | Observation.Code _ ->
      None

(* rule 2 reads every argument in full, whatever the policy keeps *)
let compare_full a b =
  match (first_opaque a, first_opaque b) with
  | None, None -> if String.equal (OT.render_data a) (OT.render_data b) then Same else Certain
  | Some kind, Some kind' -> if String.equal kind kind' then Undecided else Certain
  | Some _, None | None, Some _ -> Certain

(* OBS.1 §4 on recorded fields *)
let compare_field (a : OT.field) (b : OT.field) =
  match (a, b) with
  | OT.Data x, OT.Data y -> if String.equal x y then Same else Certain
  | OT.Truncated x, OT.Truncated y ->
      if x.total = y.total && String.equal x.prefix y.prefix then Undecided else Certain
  | OT.Unsupported x, OT.Unsupported y -> if String.equal x y then Undecided else Certain
  | OT.Failure x, OT.Failure y -> if String.equal x y then Same else Certain
  | OT.Missing, OT.Missing | OT.Unfinished, OT.Unfinished -> Same
  | _ -> Certain

let compare_recorded (a : T.recorded_event) (b : T.recorded_event) =
  if not (Hash.equal a.recorded_operation b.recorded_operation) then Certain
  else
    let arguments =
      if List.length a.recorded_arguments <> List.length b.recorded_arguments then Certain
      else
        all
          (List.map2
             (fun (p, x) (q, y) -> if p = q then compare_field x y else Certain)
             a.recorded_arguments b.recorded_arguments)
    in
    let response =
      match (a.recorded_response, b.recorded_response) with
      | None, None -> Same
      | Some (T.Response x), Some (T.Response y) -> compare_field x y
      | Some T.No_response, Some T.No_response -> Same
      | _ -> Certain
    in
    both arguments response

let rec compare_sequences a b =
  match (a, b) with
  | [], [] -> Same
  | [], _ :: _ | _ :: _, [] -> Certain
  | x :: a, y :: b -> both (compare_recorded x y) (compare_sequences a b)

(* an execution as the comparison reads it *)
type view = {
  execution : T.execution;
  choices : (string * int, T.choice) Hashtbl.t;
  recorded : (T.recorded_event * string option) list;
      (** each recorded event with its correlation group, when its operation has one *)
}

let identity (choice : T.choice) = (choice.site, choice.occurrence)

let view policy scope (execution : T.execution) =
  let choices = Hashtbl.create 8 in
  List.iter (fun choice -> Hashtbl.replace choices (identity choice) choice) execution.choices;
  let group (recorded : T.recorded_event) =
    match
      List.find_opt
        (fun (operation, _) -> Hash.equal operation recorded.recorded_operation)
        scope.correlate
    with
    | None -> None
    | Some (_, position) -> (
        match
          List.find_opt
            (fun (event : T.event) -> event.call = recorded.recorded_call)
            execution.events
        with
        | None -> None
        | Some event -> (
            match List.nth_opt event.arguments position with
            | Some argument -> Some ("=" ^ OT.render_data argument)
            | None -> Some "missing"))
  in
  {
    execution;
    choices;
    recorded = List.map (fun recorded -> (recorded, group recorded)) (T.recorded policy execution);
  }

(* the call a choice answers: its operation and the arguments rule 2 reads *)
let question scope (execution : T.execution) (choice : T.choice) =
  match choice.asked_by with
  | None -> None
  | Some call -> (
      match List.find_opt (fun (event : T.event) -> event.call = call) execution.events with
      | None -> None
      | Some event ->
          let skipped position =
            List.exists
              (fun (operation, skip) -> Hash.equal operation event.operation && skip = position)
              scope.skip
          in
          Some
            ( event.operation,
              List.filteri (fun position _ -> not (skipped position)) event.arguments ))

let compare_questions a b =
  match (a, b) with
  | None, None -> Same
  | None, Some _ | Some _, None -> Certain
  | Some (operation, arguments), Some (operation', arguments') ->
      if not (Hash.equal operation operation') then Certain
      else if List.length arguments <> List.length arguments' then Certain
      else all (List.map2 compare_full arguments arguments')

let shared old_view new_view =
  List.filter_map
    (fun (choice : T.choice) ->
      Option.map
        (fun other -> (choice, other))
        (Hashtbl.find_opt new_view.choices (identity choice)))
    old_view.execution.choices

let compatible old_view new_view =
  List.for_all
    (fun ((a : T.choice), (b : T.choice)) -> a.index = b.index)
    (shared old_view new_view)

let holds condition old_view new_view =
  match condition with
  | None -> true
  | Some condition -> (
      let key = (condition.site, condition.occurrence) in
      let took (choice : T.choice) =
        String.equal (OT.render_data choice.outcome) condition.outcome
      in
      match (Hashtbl.find_opt old_view.choices key, Hashtbl.find_opt new_view.choices key) with
      | None, None -> false
      | Some a, None | None, Some a -> took a
      | Some a, Some b -> took a && took b)

let compare_traces old_events new_events =
  let groups events =
    List.fold_left
      (fun groups (_, group) -> if List.mem group groups then groups else groups @ [ group ])
      [] events
  in
  let keys =
    List.fold_left
      (fun keys group -> if List.mem group keys then keys else keys @ [ group ])
      (groups old_events) (groups new_events)
  in
  let of_group group events =
    List.filter_map (fun (event, g) -> if g = group then Some event else None) events
  in
  all
    (List.map
       (fun group -> compare_sequences (of_group group old_events) (of_group group new_events))
       keys)

let compare_values policy (old_leaf : T.leaf) (new_leaf : T.leaf) =
  match (old_leaf, new_leaf) with
  | T.Returned a, T.Returned b -> (
      match Observation_policy.result policy with
      | Observation_policy.Ignore -> (Same, None)
      | Observation_policy.Compare ->
          let a = OT.field_of_value policy a and b = OT.field_of_value policy b in
          (compare_field a b, Some (a, b)))
  | T.Stopped, T.Stopped -> (Same, None)
  | _ -> (Certain, None)

(* A different question does not justify comparing the answers. But when
   both executions reached the same unambiguous call, its visible arguments
   already witness an effect difference, before the model answers. Never
   infer a match for a repeated site (e.g. two payments in reverse order),
   or from an argument the policy suppressed or clipped. *)
let argument_witness old_view new_view (a : T.choice) (b : T.choice) =
  let single view choice = not (Hashtbl.mem view.choices (choice.T.site, 2)) in
  let event view call =
    List.find_map
      (fun ((event : T.recorded_event), _) ->
        if event.recorded_call = call then Some event else None)
      view.recorded
  in
  match (a.asked_by, b.asked_by) with
  | Some i, Some j when i = j && single old_view a && single new_view b -> (
      match (event old_view i, event new_view j) with
      | Some left, Some right when Hash.equal left.recorded_operation right.recorded_operation ->
          List.exists
            (function
              | pos, OT.Data x -> (
                  match List.assoc_opt pos right.recorded_arguments with
                  | Some (OT.Data y) -> not (String.equal x y)
                  | _ -> false)
              | _ -> false)
            left.recorded_arguments
      | _ -> false)
  | _ -> false

let verdict policy scope ~conflicted old_view new_view =
  let pairs = shared old_view new_view in
  let conflict view =
    List.exists
      (fun (choice : T.choice) -> List.mem (identity choice) conflicted)
      view.execution.choices
  in
  if conflict old_view || conflict new_view then (Inconclusive `Conflict, [])
  else
    let questions =
      List.map
        (fun (a, b) ->
          ( compare_questions
              (question scope old_view.execution a)
              (question scope new_view.execution b),
            a,
            b ))
        pairs
    in
    match all (List.map (fun (answer, _, _) -> answer) questions) with
    | Certain
      when List.for_all
             (function
               | Same, _, _ -> true
               | Certain, a, b -> argument_witness old_view new_view a b
               | Undecided, _, _ -> false)
             questions ->
        (Differ Effect, [])
    | Certain -> (Unmatched `Ambiguous, [])
    | Undecided -> (Inconclusive `Unsupported, [])
    | Same -> (
        match (old_view.execution.leaf, new_view.execution.leaf) with
        | T.Excluded, T.Excluded -> (Excluded, [])
        | T.Excluded, _ | _, T.Excluded -> (Unmatched `Excluded_one_side, [])
        | T.Failed _, T.Failed _ -> (Failed, [])
        | T.Failed _, _ | _, T.Failed _ -> (Differ Failure, [])
        | old_leaf, new_leaf -> (
            let value, fields = compare_values policy old_leaf new_leaf in
            let trace = compare_traces old_view.recorded new_view.recorded in
            if value = Same && trace = Same then (Agree, [])
            else
              let applicable =
                List.filteri
                  (fun _ (_, allowance) ->
                    match allowance with
                    | Insert { condition; _ } | Value { condition; _ } ->
                        holds condition old_view new_view)
                  (List.mapi (fun position allowance -> (position, allowance)) scope.allow)
              in
              let value, value_used =
                match (value, fields) with
                | Certain, Some (OT.Data a, OT.Data b) -> (
                    match
                      List.find_opt
                        (fun (_, allowance) ->
                          match allowance with
                          | Value { old_value; new_value; _ } ->
                              String.equal old_value a && String.equal new_value b
                          | Insert _ -> false)
                        applicable
                    with
                    | Some (position, _) -> (Same, [ position ])
                    | None -> (Certain, []))
                | value, _ -> (value, [])
              in
              let removed side operation events =
                List.partition
                  (fun ((event : T.recorded_event), _) ->
                    not (Hash.equal event.recorded_operation operation))
                  events
                |> fun (kept, dropped) ->
                ignore side;
                (kept, dropped <> [])
              in
              (* an exception accounts for a difference and never creates one: an insert applies
                 only where the traces certainly differ, not where they agree or where a field
                 that cannot be compared leaves them undecided *)
              let old_events, new_events, trace_used =
                if trace <> Certain then (old_view.recorded, new_view.recorded, [])
                else
                  List.fold_left
                    (fun (old_events, new_events, used) (position, allowance) ->
                      match allowance with
                      | Insert { side = Old; operation; _ } ->
                          let kept, dropped = removed Old operation old_events in
                          (kept, new_events, if dropped then position :: used else used)
                      | Insert { side = New; operation; _ } ->
                          let kept, dropped = removed New operation new_events in
                          (old_events, kept, if dropped then position :: used else used)
                      | Value _ -> (old_events, new_events, used))
                    (old_view.recorded, new_view.recorded, [])
                    applicable
              in
              let trace = if trace_used = [] then trace else compare_traces old_events new_events in
              match (value, trace) with
              | Same, Same -> (Allowed, List.sort_uniq Int.compare (value_used @ trace_used))
              | Certain, _ -> (Differ Decision, [])
              | _, Certain -> (Differ Effect, [])
              | _ -> (Inconclusive `Unsupported, [])))

(* ---------- a case ---------- *)

let default_max_pairs = 100_000

let outcomes_text (choice : T.choice) =
  String.concat "\000" (List.map OT.render_data choice.outcomes)

let conflicts trees =
  let seen = Hashtbl.create 64 in
  let conflicted = ref [] in
  List.iter
    (fun (tree : T.tree) ->
      List.iter
        (fun (execution : T.execution) ->
          List.iter
            (fun choice ->
              let key = identity choice and text = outcomes_text choice in
              match Hashtbl.find_opt seen key with
              | None -> Hashtbl.replace seen key text
              | Some other ->
                  if (not (String.equal other text)) && not (List.mem key !conflicted) then
                    conflicted := key :: !conflicted)
            execution.choices)
        tree.executions)
    trees;
  List.sort compare !conflicted

let path (execution : T.execution) =
  List.map
    (fun (choice : T.choice) -> (choice.site, choice.occurrence, choice.index))
    execution.choices

let unidentified (tree : T.tree) =
  List.exists (fun (execution : T.execution) -> execution.unidentified) tree.executions
  ||
  let paths = List.map path tree.executions in
  List.length (List.sort_uniq compare paths) <> List.length paths

let execution_counts (execution : T.execution) =
  List.map (fun (choice : T.choice) -> List.length choice.outcomes) execution.choices

let pair_counts old_view new_view =
  execution_counts old_view.execution
  @ List.filter_map
      (fun (choice : T.choice) ->
        if Hashtbl.mem old_view.choices (identity choice) then None
        else Some (List.length choice.outcomes))
      new_view.execution.choices

let capped (tree : T.tree) = match tree.status with T.Complete -> false | T.Capped _ -> true

let tree_share (tree : T.tree) =
  List.fold_left
    (fun share execution -> Share.add_unit share (execution_counts execution))
    Share.zero tree.executions

let uses scope pairs =
  List.mapi
    (fun position _ -> List.length (List.filter (fun pair -> List.mem position pair.used) pairs))
    scope.allow

let compare ?(max_pairs = default_max_pairs) ~policy scope ~(old_tree : T.tree) ~(new_tree : T.tree)
    =
  if unidentified old_tree || unidentified new_tree then
    {
      old_tree;
      new_tree;
      pairs = [];
      status =
        (if capped old_tree || capped new_tree then Incomplete
         else Undetermined `Unidentified_branch);
      covered = None;
      unexplored = [];
      conflicted = [];
      uses = uses scope [];
    }
  else
    let conflicted = conflicts [ old_tree; new_tree ] in
    let old_views = List.map (view policy scope) old_tree.executions in
    let new_views = List.map (view policy scope) new_tree.executions in
    let found = ref [] and count = ref 0 and limited = ref false in
    (try
       List.iteri
         (fun old_execution old_view ->
           List.iteri
             (fun new_execution new_view ->
               if compatible old_view new_view then (
                 if !count >= max_pairs then (
                   limited := true;
                   raise Exit)
                 else
                   let verdict, used = verdict policy scope ~conflicted old_view new_view in
                   incr count;
                   found :=
                     {
                       old_execution;
                       new_execution;
                       share = Share.of_counts (pair_counts old_view new_view);
                       verdict;
                       used;
                     }
                     :: !found))
             new_views)
         old_views
     with Exit -> ());
    let pairs = List.rev !found in
    let sum =
      List.fold_left
        (fun sum (old_view, new_view) -> Share.add_unit sum (pair_counts old_view new_view))
        Share.zero
        (List.map
           (fun pair ->
             (List.nth old_views pair.old_execution, List.nth new_views pair.new_execution))
           pairs)
    in
    let covered = if conflicted = [] then Some sum else None in
    let incomplete = capped old_tree || capped new_tree || !limited in
    let status =
      if incomplete then Incomplete
      else if conflicted <> [] then Undetermined `Conflict
      else if not (Share.is_one sum) then Undetermined `Not_deterministic
      else Complete
    in
    let unexplored =
      if conflicted <> [] then []
      else
        (if capped old_tree then [ ("old", Share.remainder (tree_share old_tree)) ] else [])
        @ (if capped new_tree then [ ("new", Share.remainder (tree_share new_tree)) ] else [])
        @ if !limited then [ ("pairs", Share.remainder sum) ] else []
    in
    { old_tree; new_tree; pairs; status; covered; unexplored; conflicted; uses = uses scope pairs }

(* ---------- sampled conditions ---------- *)

let sample_chooser ~seed ~world : T.chooser =
 fun ~site ~occurrence ~outcomes ->
  match List.length outcomes with
  | 0 -> T.Every
  | size ->
      let digest =
        Hash.to_hex
          (Hash.of_string
             (Printf.sprintf "jacquard-branch-review-sample-v1\000%d\000%d\000%d\000%s" seed world
                occurrence site))
      in
      (* 60 bits of the digest: the bias of [mod] is below 2^-28 for any outcome list *)
      T.Take (int_of_string ("0x" ^ String.sub digest 0 15) mod size)

let compare_sampled ~policy scope worlds =
  let executions side = List.concat_map (fun world -> (side world : T.tree).executions) worlds in
  let old_tree = { T.executions = executions fst; status = T.Complete } in
  let new_tree = { T.executions = executions snd; status = T.Complete } in
  let any_capped = List.exists (fun (a, b) -> capped a || capped b) worlds in
  let single =
    List.for_all
      (fun ((a : T.tree), (b : T.tree)) ->
        List.length a.executions = 1 && List.length b.executions = 1)
      worlds
  in
  let conflicted = conflicts [ old_tree; new_tree ] in
  (* sampled worlds may repeat a path, so only the executions' own marks count here *)
  let marked (tree : T.tree) =
    List.exists (fun (execution : T.execution) -> execution.unidentified) tree.executions
  in
  let unknown = marked old_tree || marked new_tree in
  (* a world is judged when each side gave exactly one execution with a single trace. Under a
     chooser that takes one outcome a capped tree holds no execution, so a capped world gives no
     pair; neither does an execution with no single trace; the other worlds stand. Executions
     are numbered through the concatenated trees. *)
  let pairs, _, _ =
    List.fold_left
      (fun (pairs, old_at, new_at) ((a : T.tree), (b : T.tree)) ->
        let next = (old_at + List.length a.executions, new_at + List.length b.executions) in
        match (a.executions, b.executions) with
        | [ old_execution ], [ new_execution ]
          when not (old_execution.unidentified || new_execution.unidentified) ->
            let old_view = view policy scope old_execution in
            let new_view = view policy scope new_execution in
            let verdict, used =
              if compatible old_view new_view then
                verdict policy scope ~conflicted old_view new_view
              else (Inconclusive `Conflict, [])
            in
            ( {
                old_execution = old_at;
                new_execution = new_at;
                share = Share.of_counts (pair_counts old_view new_view);
                verdict;
                used;
              }
              :: pairs,
              fst next,
              snd next )
        | _ -> (pairs, fst next, snd next))
      ([], 0, 0) worlds
  in
  let pairs = List.rev pairs in
  {
    old_tree;
    new_tree;
    pairs;
    status =
      (if any_capped || not single then Incomplete
       else if unknown then Undetermined `Unidentified_branch
       else if conflicted <> [] then Undetermined `Conflict
       else Sampled);
    covered = None;
    unexplored = [];
    conflicted;
    uses = uses scope pairs;
  }

(* ---------- witnesses, exit ---------- *)

let witnesses case =
  List.fold_left
    (fun found pair ->
      match pair.verdict with
      | Agree | Allowed | Excluded -> found
      | verdict -> if List.mem_assoc verdict found then found else found @ [ (verdict, pair) ])
    [] case.pairs

let exit_status cases =
  let pairs = List.concat_map (fun case -> case.pairs) cases in
  if List.exists (fun pair -> match pair.verdict with Differ _ -> true | _ -> false) pairs then 1
  else if
    List.for_all
      (fun case -> match case.status with Complete | Sampled -> true | _ -> false)
      cases
    && List.for_all
         (fun pair -> match pair.verdict with Agree | Allowed | Excluded -> true | _ -> false)
         pairs
  then 0
  else 2

(* ---------- running a side ---------- *)

type subject = { ctx : Eval.ctx; world : Value.t; body : Value.t }

let explore ?limits ?chooser ?fuel subject =
  Eval.with_invocation ~coverage:false ?fuel subject.ctx @@ fun _ ->
  T.explore ?limits ?chooser subject.ctx ~world:subject.world ~body:subject.body

(* ---------- a request ---------- *)

type sampling = { seed : int; worlds : int }

type request = {
  old_entry : Hash.t;
  new_entry : Hash.t;
  old_model : Hash.t;
  new_model : Hash.t;
  input : string;
  policy : Observation_policy.t;
  scope : scope;
  limits : T.limits;
  max_pairs : int;
  fuel : int;
  sampling : sampling option;
}

let request_format = "branch-review-request-v1"

let request_bytes request =
  let buffer = Buffer.create 512 in
  let line fmt = Printf.ksprintf (fun text -> Buffer.add_string buffer (text ^ "\n")) fmt in
  let framed keyword text = line "%s %d\n%s" keyword (String.length text) text in
  let condition = function
    | None -> ""
    | Some c ->
        Printf.sprintf " when occurrence=%d site=%d:%s outcome=%d:%s" c.occurrence
          (String.length c.site) c.site (String.length c.outcome) c.outcome
  in
  line "%s" request_format;
  line "entry old=%s new=%s" (Hash.to_hex request.old_entry) (Hash.to_hex request.new_entry);
  line "model old=%s new=%s" (Hash.to_hex request.old_model) (Hash.to_hex request.new_model);
  framed "input" request.input;
  line "policy %s" (Hash.to_hex (Observation_policy.identity request.policy));
  List.iter
    (fun (operation, position) ->
      line "question operation=%s skip=%d" (Hash.to_hex operation) position)
    request.scope.skip;
  List.iter
    (fun (operation, position) ->
      line "correlate operation=%s argument=%d" (Hash.to_hex operation) position)
    request.scope.correlate;
  List.iter
    (function
      | Insert { side; operation; condition = c } ->
          line "allow insert side=%s operation=%s%s" (side_name side) (Hash.to_hex operation)
            (condition c)
      | Value { old_value; new_value; condition = c } ->
          line "allow value old=%d:%s new=%d:%s%s" (String.length old_value) old_value
            (String.length new_value) new_value (condition c))
    request.scope.allow;
  line "limits executions=%d events=%d bytes=%d pairs=%d" request.limits.max_executions
    request.limits.max_events request.limits.max_bytes request.max_pairs;
  line "budget fuel-model=%s fuel=%d" Eval.fuel_model request.fuel;
  (match request.sampling with
  | None -> line "conditions exhaustive"
  | Some { seed; worlds } -> line "conditions sampled worlds=%d seed=%d" worlds seed);
  Buffer.contents buffer

let request_identity request =
  Hash.of_string ("jacquard-branch-review-request-v1\000" ^ request_bytes request)

type refusal = Model_differs | Not_explorable of side * Runtime_err.t

let explore_metered ?limits ?chooser ~fuel subject =
  Eval.with_invocation ~coverage:false ~fuel subject.ctx @@ fun invocation ->
  let tree = T.explore ?limits ?chooser subject.ctx ~world:subject.world ~body:subject.body in
  (tree, Eval.fuel_used invocation)

let run_metered request ~old_fuel ~new_fuel ~old_subject ~new_subject =
  if not (Hash.equal request.old_model request.new_model) then Error Model_differs
  else
    let old_left = ref old_fuel and new_left = ref new_fuel in
    let side_tree side ?chooser subject =
      let left = match side with Old -> old_left | New -> new_left in
      let tree, used =
        explore_metered ~limits:request.limits ?chooser ~fuel:(max 0 !left) subject
      in
      left := !left - used;
      match tree with Ok tree -> Ok tree | Error error -> Error (Not_explorable (side, error))
    in
    let used case = (case, old_fuel - !old_left, new_fuel - !new_left) in
    match request.sampling with
    | None -> (
        match side_tree Old old_subject with
        | Error refusal -> Error refusal
        | Ok old_tree -> (
            match side_tree New new_subject with
            | Error refusal -> Error refusal
            | Ok new_tree ->
                Ok
                  (used
                     (compare ~max_pairs:request.max_pairs ~policy:request.policy request.scope
                        ~old_tree ~new_tree))))
    | Some { seed; worlds } ->
        let rec sample world found =
          if world >= worlds then Ok (List.rev found)
          else
            let chooser = sample_chooser ~seed ~world in
            match side_tree Old ~chooser old_subject with
            | Error refusal -> Error refusal
            | Ok old_tree -> (
                match side_tree New ~chooser new_subject with
                | Error refusal -> Error refusal
                | Ok new_tree -> sample (world + 1) ((old_tree, new_tree) :: found))
        in
        Result.map
          (fun worlds -> used (compare_sampled ~policy:request.policy request.scope worlds))
          (sample 0 [])

let run request ~old_subject ~new_subject =
  Result.map
    (fun (case, _, _) -> case)
    (run_metered request ~old_fuel:request.fuel ~new_fuel:request.fuel ~old_subject ~new_subject)
