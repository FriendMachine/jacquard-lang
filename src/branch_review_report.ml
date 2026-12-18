module R = Branch_review
module B = Behavior_review
module T = Branch_trace
module OT = Observation_transcript

let ( let* ) = Result.bind

(* the codes are `review run`'s; the next steps are this command's *)
let next_step = function
  | "E1010" ->
      Some
        "Make each version check together with the cases file, which declares the model, the \
         domains and the values the exceptions name."
  | "E1012" ->
      Some
        "Give one --domain per entry parameter, each a non-empty List of data, and a --model that \
         is one term in both versions and handles every effect the entry performs."
  | "E1015" ->
      Some
        "Give positive budgets, --sample together with --seed, and a scope that names operations \
         both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert \
         SIDE:OP, --allow-value OLD:NEW)."
  | _ -> None

let diagnostic ~code cause = Behavior_review.diagnostic ?next_step:(next_step code) ~code cause
let refuse ~code fmt = Printf.ksprintf (fun cause -> Error [ diagnostic ~code cause ]) fmt

type condition = { when_site : string; when_occurrence : int; when_outcome : string }

type options = {
  prelude_dir : string;
  old_file : string;
  old_source : string;
  new_file : string;
  new_source : string;
  cases_file : string;
  cases_source : string;
  entry : string;
  adapter : string option;
  model : string;
  domains : string list;
  skip : (string * int) list;
  correlate : (string * int) list;
  allow_insert : (R.side * string * condition option) list;
  allow_value : (string * string * condition option) list;
  policy : Observation_policy.t;
  fuel : int;
  max_executions : int;
  max_events : int;
  max_pairs : int;
  max_cases : int;
  sample : (int * int) option;
}

(* ---------- one version, checked with the cases file ---------- *)

(* every generated name starts with this prefix, and a version or cases file that declares a
   name with it is refused: a user's name can then neither hide nor be hidden by a generated one *)
let driver_prefix = "branch-review-driver-"
let driver_name = driver_prefix ^ "case"
let probe_name = driver_prefix ^ "probe"
let typing_name = driver_prefix ^ "typing"
let b_side = function R.Old -> B.Old | R.New -> B.New

(* the term compared on a side: the entry, or the adapter standing in for the new one *)
let target options side =
  match (side, options.adapter) with R.New, Some adapter -> adapter | _ -> options.entry

(* a user's term as generated source spells it: a name that is a reserved word, or that the
   surface cannot write bare, gets its escaped form *)
let written name = Surface_name.render Surface_name.Term name

let driver options side =
  let parameters =
    String.concat ", "
      (List.mapi (fun i _ -> Printf.sprintf "%sx%d" driver_prefix (i + 1)) options.domains)
  in
  (* the typing term is only checked, never run: it gives each parameter the element type of its
     domain, so a domain of the wrong type is refused and not run *)
  let typing =
    String.concat ""
      (List.mapi
         (fun i domain ->
           (* a list of the domain and a list of the parameter: the two must have one type. The
              line refers to the domain and the parameter and to no other name, so a `true` of
              the user's own, say, cannot change what it means *)
           Printf.sprintf "  let _ = [%s, [%sx%d]]\n" (written domain) driver_prefix (i + 1))
         options.domains)
  in
  (* the probe writes the entry call as a function in place, as a user would: passed as a stored
     definition its effect row is closed, and a model that handles more effects than the entry
     performs would not accept it *)
  let entry = written (target options side) in
  Printf.sprintf
    "%s(%s) = fn () -> %s(%s)\n%s(%s) = %s(fn () -> %s(%s))\n%s(%s) = {\n%s  %s(%s)\n}\n"
    driver_name parameters entry parameters probe_name parameters (written options.model) entry
    parameters typing_name parameters typing probe_name parameters

type version = {
  side : R.side;
  checked : B.checked_version;
  ctx : Eval.ctx;
  left : int ref;  (** what is left of the version's fuel for its cases *)
}

(* the version with the cases file; then, once the entry contracts are known to match, with the
   generated case as well *)
let prepare options side =
  let file, source =
    match side with
    | R.Old -> (options.old_file, options.old_source)
    | R.New -> (options.new_file, options.new_source)
  in
  let assembled = source ^ "\n" ^ options.cases_source in
  let assembled_file = file ^ "+" ^ Filename.basename options.cases_file in
  let because code cause = function
    | Ok checked -> Ok checked
    | Error diagnostics -> Error (diagnostic ~code cause :: diagnostics)
  in
  let* with_cases =
    because "E1010"
      (Printf.sprintf "the %s version does not check together with the cases file"
         (R.side_name side))
      (B.check_source ~prelude_dir:options.prelude_dir ~file:assembled_file assembled)
  in
  let* () =
    match
      List.find_opt
        (fun (export : Interface.export) -> String.starts_with ~prefix:driver_prefix export.name)
        (Frontend.Checked.interface with_cases.B.artifact).Interface.exports
    with
    | Some export ->
        refuse ~code:"E1010"
          "the %s version with the cases file declares `%s`: names that start with `%s` are \
           reserved for the review"
          (R.side_name side) export.name driver_prefix
    | None -> Ok ()
  in
  let* contract = B.entry_contract (b_side side) with_cases (target options side) in
  let finish () =
    let* checked =
      because "E1012"
        (Printf.sprintf
           "in the %s version, `%s` applied to %d argument(s) does not check under the model `%s`: \
            the model takes the entry call as a function of no arguments, and each --domain \
            supplies one argument of that parameter's type"
           (R.side_name side) (target options side) (List.length options.domains) options.model)
        (B.check_source ~prelude_dir:options.prelude_dir ~file:assembled_file
           (assembled ^ "\n" ^ driver options side))
    in
    let* _store, ctx =
      try Frontend.open_session ~prelude_dir:options.prelude_dir ~root:checked.B.root
      with (Sys_error _ | Unix.Unix_error _) as error -> B.store_failure error
    in
    Ok { side; checked; ctx; left = ref options.fuel }
  in
  Ok (contract, finish)

let term version name =
  match
    Interface.find (Frontend.Checked.interface version.checked.B.artifact) name Resolve.KTerm
  with
  | Some export -> Ok export.Interface.hash
  | None ->
      refuse ~code:"E1010" "the %s version with the cases file has no term named `%s`"
        (R.side_name version.side) name

let operation version name = B.lookup_operation version.checked name
let runtime_cause error = Diag.to_string (Runtime_err.to_diag error)

let value version hash =
  match B.run_term version.ctx hash with
  | Ok value -> Ok value
  | Error error ->
      refuse ~code:"E1012" "a term of the %s version failed when it was evaluated: %s"
        (R.side_name version.side) (runtime_cause error)

let rec unsupported = function
  | Observation.Int _ | Observation.Real _ | Observation.Text _ -> None
  | Observation.Tuple items -> List.find_map unsupported items
  | Observation.Constructor { arguments; _ } -> List.find_map unsupported arguments
  | Observation.Hash _ -> Some "hash"
  | Observation.Code _ -> Some "code"
  | Observation.Opaque kind -> Some kind

(* a declared value: data, in its data-v1 rendering *)
let data version name what =
  let* hash = term version name in
  let* value = value version hash in
  let observed = Observation.of_value value in
  match unsupported observed with
  | Some kind -> refuse ~code:"E1012" "%s `%s` is an unsupported %s value, not data" what name kind
  | None -> Ok (OT.render_data observed)

let domain version name =
  let* hash = term version name in
  let* value = value version hash in
  match B.list_values value with
  | Error _ -> refuse ~code:"E1012" "the domain `%s` is not a List" name
  | Ok [] -> refuse ~code:"E1012" "the domain `%s` is empty: the review would run no case" name
  | Ok elements ->
      List.fold_right
        (fun element rest ->
          let* rest = rest in
          let observed = Observation.of_value element in
          match unsupported observed with
          | Some kind ->
              refuse ~code:"E1012" "the domain `%s` holds an unsupported %s value" name kind
          | None -> Ok ((element, OT.render_data observed, Observation.render observed) :: rest))
        elements (Ok [])

(* rule 3 of the design: after the model, a case may need no effect other than [explore] *)
let check_closed options version =
  let* probe = term version probe_name in
  let explore =
    match Prelude_identity.lookup_kind version.checked.B.store "explore" Resolve.KEffect with
    | Some { Resolve.hash; _ } -> Some hash
    | None -> None
  in
  match Types.repr (Check.term_scheme version.checked.B.checker probe).Types.ty with
  | Types.TArrow (_, row, _) -> (
      let row = Types.repr_row row in
      match
        List.filter
          (fun effect_ -> not (match explore with Some e -> Hash.equal e effect_ | None -> false))
          row.Types.effects
      with
      | [] -> Ok ()
      | left ->
          refuse ~code:"E1012"
            "in the %s version, the model `%s` leaves %d effect(s) other than explore unhandled \
             around the entry: a review explores only what the model answers"
            (R.side_name version.side) options.model (List.length left))
  | _ -> Ok ()

(* ---------- the review ---------- *)

type outcome = Ran of R.case | Unrun

type reviewed = {
  number : int;
  shown : string;  (** the arguments as a reader writes them *)
  request : R.request;
  outcome : outcome;
}

type review = {
  options : options;
  scope : R.scope;
  scope_lines : string list;
  old_entry : Hash.t;
  new_entry : Hash.t;
  model : Hash.t;
  total : int;
  cases : reviewed list;
  old_used : int;
  new_used : int;
}

let condition_text = function
  | None -> ""
  | Some c ->
      Printf.sprintf " when site=%S occurrence=%d outcome=%s" c.R.site c.occurrence c.outcome

(* the number of cases, or [None] once it passes [limit] *)
let product ~limit sizes =
  List.fold_left
    (fun total size ->
      match total with
      | Some total when size = 0 || total <= limit / size -> Some (total * size)
      | _ -> None)
    (Some 1) sizes

let run_cases ?intercept options =
  let* () =
    if options.fuel < 1 then refuse ~code:"E1015" "--fuel must be positive, got %d" options.fuel
    else if options.max_executions < 1 || options.max_events < 1 || options.max_pairs < 1 then
      refuse ~code:"E1015" "--max-executions, --max-events and --max-pairs must be positive"
    else if options.max_cases < 1 then
      refuse ~code:"E1015" "--max-cases must be positive, got %d" options.max_cases
    else
      match options.sample with
      | Some (worlds, _) when worlds < 1 ->
          refuse ~code:"E1015" "--sample must be positive, got %d" worlds
      | Some (worlds, _) when worlds > options.max_pairs ->
          (* each sampled condition is one pair *)
          refuse ~code:"E1015" "--sample %d asks for more pairs than --max-pairs %d allows" worlds
            options.max_pairs
      | _ -> Ok ()
  in
  let* old_contract, old_finish = prepare options R.Old in
  let* new_contract, new_finish = prepare options R.New in
  let* () =
    let old_signature, old_labels, _ = old_contract
    and new_signature, new_labels, _ = new_contract in
    if String.equal old_signature new_signature && String.equal old_labels new_labels then Ok ()
    else
      refuse ~code:"E1011" "the old entry has signature %s labels %s; the new %s has %s labels %s"
        old_signature old_labels
        (match options.adapter with Some a -> "adapter `" ^ a ^ "`" | None -> "entry")
        new_signature new_labels
  in
  let* old_version = old_finish () in
  let* new_version = new_finish () in
  let* old_entry = term old_version (target options R.Old) in
  let* new_entry = term new_version (target options R.New) in
  let* old_model = term old_version options.model in
  let* new_model = term new_version options.model in
  let* () =
    if Hash.equal old_model new_model then Ok ()
    else
      refuse ~code:"E1012"
        "the model `%s` is not the same in both versions (%s against %s): it uses something the \
         versions define differently, so they would not meet the same conditions"
        options.model (Hash.to_hex old_model) (Hash.to_hex new_model)
  in
  let* () = check_closed options old_version in
  let* () = check_closed options new_version in
  let both_operation flag name =
    match (operation old_version name, operation new_version name) with
    | Some a, Some b when Hash.equal a b -> Ok a
    | Some _, Some _ ->
        refuse ~code:"E1015" "%s names `%s`, which is a different operation in each version" flag
          name
    | _ ->
        refuse ~code:"E1015" "%s names `%s`, which is not an operation of both versions" flag name
  in
  let positions flag entries =
    List.fold_right
      (fun (name, position) rest ->
        let* rest = rest in
        let* hash = both_operation flag name in
        if position < 0 then
          refuse ~code:"E1015" "%s %s:%d has a negative position" flag name position
        else Ok ((hash, position, name) :: rest))
      entries (Ok [])
  in
  let* skip = positions "--skip" options.skip in
  let* correlate = positions "--correlate" options.correlate in
  (* what the request names is evaluated before any case, under a budget of its own *)
  let setup version f =
    Eval.with_invocation ~coverage:false ~fuel:options.fuel version.ctx (fun _ -> f ())
  in
  let condition = function
    | None -> Ok None
    | Some c ->
        let* outcome =
          setup old_version (fun () -> data old_version c.when_outcome "the outcome")
        in
        if c.when_occurrence < 1 then
          refuse ~code:"E1015" "an occurrence counts from 1, got %d" c.when_occurrence
        else Ok (Some { R.site = c.when_site; occurrence = c.when_occurrence; outcome })
  in
  let* inserts =
    List.fold_right
      (fun (side, name, c) rest ->
        let* rest = rest in
        let* operation = both_operation "--allow-insert" name in
        let* condition = condition c in
        Ok
          (( R.Insert { side; operation; condition },
             Printf.sprintf "allow insert side=%s operation=%s%s" (R.side_name side) name
               (condition_text condition) )
          :: rest))
      options.allow_insert (Ok [])
  in
  let* values =
    List.fold_right
      (fun (old_name, new_name, c) rest ->
        let* rest = rest in
        let* old_value =
          setup old_version (fun () -> data old_version old_name "the allowed old value")
        in
        let* new_value =
          setup new_version (fun () -> data new_version new_name "the allowed new value")
        in
        let* condition = condition c in
        Ok
          (( R.Value { old_value; new_value; condition },
             Printf.sprintf "allow value old=%s new=%s%s" old_value new_value
               (condition_text condition) )
          :: rest))
      options.allow_value (Ok [])
  in
  let allowances = inserts @ values in
  let scope =
    {
      R.skip = List.map (fun (hash, position, _) -> (hash, position)) skip;
      correlate = List.map (fun (hash, position, _) -> (hash, position)) correlate;
      allow = List.map fst allowances;
    }
  in
  let scope_lines =
    List.map
      (fun (_, position, name) -> Printf.sprintf "question operation=%s skip=%d" name position)
      skip
    @ List.map
        (fun (_, position, name) ->
          Printf.sprintf "correlate operation=%s argument=%d" name position)
        correlate
    @ List.map snd allowances
  in
  let prepared version =
    setup version (fun () ->
        let* domains =
          List.fold_right
            (fun name rest ->
              let* rest = rest in
              let* elements = domain version name in
              Ok (elements :: rest))
            options.domains (Ok [])
        in
        let* driver = Result.bind (term version driver_name) (value version) in
        let* world = Result.bind (term version options.model) (value version) in
        Ok (domains, driver, world))
  in
  let* old_domains, old_driver, old_world = prepared old_version in
  let* new_domains, new_driver, new_world = prepared new_version in
  let rendered = List.map (List.map (fun (_, data, _) -> data)) in
  let* () =
    if rendered old_domains = rendered new_domains then Ok ()
    else refuse ~code:"E1013" "a domain holds different values in the two versions"
  in
  let sizes = List.map List.length old_domains in
  let* total =
    match product ~limit:options.max_cases sizes with
    | Some total -> Ok total
    | None ->
        refuse ~code:"E1015" "the domains declare more than --max-cases %d input cases"
          options.max_cases
  in
  (* a case's entry call; [None] when the version's fuel ran out before it was built *)
  let subject version driver world domains indices =
    Eval.with_invocation ~coverage:false ~fuel:!(version.left) version.ctx (fun invocation ->
        let arguments =
          List.map2
            (fun elements index ->
              let v, _, _ = List.nth elements index in
              v)
            domains indices
        in
        let built = Eval.call version.ctx driver arguments in
        let exhausted = Eval.fuel_exhausted version.ctx in
        version.left := !(version.left) - Eval.fuel_used invocation;
        match built with
        | Ok body -> Ok (Some { R.ctx = version.ctx; world; body })
        | Error _ when exhausted -> Ok None
        | Error error ->
            refuse ~code:"E1012" "the %s version's case could not be built: %s"
              (R.side_name version.side) (runtime_cause error))
  in
  let limits =
    {
      T.default_limits with
      max_executions = options.max_executions;
      max_events = options.max_events;
    }
  in
  let rec each number found =
    if number >= total then Ok (List.rev found)
    else
      let indices = Behavior_review.decode sizes number in
      let pick f =
        List.map2 (fun elements index -> f (List.nth elements index)) old_domains indices
      in
      let input = String.concat ", " (pick (fun (_, data, _) -> data)) in
      let shown = String.concat ", " (pick (fun (_, _, shown) -> shown)) in
      let request =
        {
          R.old_entry;
          new_entry;
          old_model;
          new_model;
          input;
          policy = options.policy;
          scope;
          limits;
          max_pairs = options.max_pairs;
          fuel = options.fuel;
          sampling = Option.map (fun (worlds, seed) -> { R.seed; worlds }) options.sample;
        }
      in
      let record outcome = each (number + 1) ({ number; shown; request; outcome } :: found) in
      let both_subjects () =
        let* old_subject = subject old_version old_driver old_world old_domains indices in
        let* new_subject =
          match old_subject with
          | None -> Ok None
          | Some _ -> subject new_version new_driver new_world new_domains indices
        in
        match (old_subject, new_subject) with
        | Some old_subject, Some new_subject -> Ok (Some (old_subject, new_subject))
        | _ -> Ok None
      in
      match intercept with
      | Some intercept ->
          (* a replay: the caller takes the one case it wants and nothing is compared here *)
          let* () =
            intercept ~number ~request ~shown
              ~arguments:(pick (fun (value, _, _) -> value))
              ~subjects:both_subjects
          in
          record Unrun
      | None -> (
          if
            (* once a version's fuel is spent, the cases after it are not run *)
            !(old_version.left) <= 0 || !(new_version.left) <= 0
          then record Unrun
          else
            let* old_subject = subject old_version old_driver old_world old_domains indices in
            let* new_subject =
              match old_subject with
              | None -> Ok None
              | Some _ -> subject new_version new_driver new_world new_domains indices
            in
            match (old_subject, new_subject) with
            | Some old_subject, Some new_subject -> (
                match
                  R.run_metered request ~old_fuel:!(old_version.left) ~new_fuel:!(new_version.left)
                    ~old_subject ~new_subject
                with
                | Ok (case, old_used, new_used) ->
                    old_version.left := !(old_version.left) - old_used;
                    new_version.left := !(new_version.left) - new_used;
                    record (Ran case)
                | Error R.Model_differs ->
                    refuse ~code:"E1012" "the model differs between the versions"
                | Error (R.Not_explorable (side, error)) ->
                    refuse ~code:"E1012" "the %s version's case %d could not be explored: %s"
                      (R.side_name side) number (runtime_cause error))
            | _ -> record Unrun)
  in
  let* cases = each 0 [] in
  Ok
    {
      options;
      scope;
      scope_lines;
      old_entry;
      new_entry;
      model = old_model;
      total;
      cases;
      old_used = options.fuel - max 0 !(old_version.left);
      new_used = options.fuel - max 0 !(new_version.left);
    }

let run options = run_cases options

let ran review =
  List.filter_map
    (fun reviewed -> match reviewed.outcome with Ran case -> Some case | Unrun -> None)
    review.cases

let unrun review = List.length (List.filter (fun reviewed -> reviewed.outcome = Unrun) review.cases)

let exit_status review =
  match R.exit_status (ran review) with 0 when unrun review > 0 -> 2 | status -> status

(* the review's status, with `review run`'s names *)
let status review =
  let failed (tree : T.tree) =
    List.exists
      (fun (execution : T.execution) -> match execution.leaf with T.Failed _ -> true | _ -> false)
      tree.executions
  in
  let cases = ran review in
  if List.exists (fun (case : R.case) -> failed case.old_tree || failed case.new_tree) cases then
    "failed"
  else if Option.is_some review.options.sample then "sampled"
  else if unrun review = 0 && List.for_all (fun (case : R.case) -> case.status = R.Complete) cases
  then "exhaustive-complete"
  else "exhaustive-incomplete"

(* ---------- counts ---------- *)

let leaves (tree : T.tree) =
  let kind (execution : T.execution) =
    match execution.leaf with
    | T.Returned _ -> "returned"
    | T.Stopped -> "stopped"
    | T.Failed _ -> "failed"
    | T.Excluded -> "excluded"
  in
  let count name =
    List.length (List.filter (fun execution -> String.equal (kind execution) name) tree.executions)
  in
  Printf.sprintf "executions=%d returned=%d stopped=%d failed=%d excluded=%d %s"
    (List.length tree.executions) (count "returned") (count "stopped") (count "failed")
    (count "excluded")
    (match tree.status with T.Complete -> "complete" | T.Capped cap -> "capped=" ^ T.cap_name cap)

let counts_line (c : R.counts) =
  Printf.sprintf
    "agree=%d allowed=%d differ-decision=%d differ-effect=%d differ-failure=%d failed=%d \
     excluded=%d unmatched-ambiguous=%d unmatched-excluded-one-side=%d inconclusive-conflict=%d \
     inconclusive-unsupported=%d"
    c.agree c.allowed c.differ_decision c.differ_effect c.differ_failure c.failed c.excluded
    c.unmatched_ambiguous c.unmatched_excluded c.inconclusive_conflict c.inconclusive_unsupported

let covered_text (case : R.case) =
  match case.covered with Some share -> R.Share.to_string share | None -> "none"

let unexplored_text (case : R.case) =
  String.concat ""
    (List.map
       (fun (side, share) ->
         Printf.sprintf " unexplored side=%s share=%s" side (R.Share.to_string share))
       case.unexplored)

(* ---------- the report ---------- *)

let format = "branch-review-v1"

let serialize review =
  let buffer = Buffer.create 4096 in
  let line fmt = Printf.ksprintf (fun text -> Buffer.add_string buffer (text ^ "\n")) fmt in
  let framed keyword text = line "%s %d\n%s" keyword (String.length text) text in
  let source text = Hash.to_hex (Hash.of_string text) in
  let options = review.options in
  line "%s" format;
  line "sources old=%s new=%s cases=%s" (source options.old_source) (source options.new_source)
    (source options.cases_source);
  framed "entry" options.entry;
  Option.iter (framed "adapter") options.adapter;
  framed "model" options.model;
  line "identities entry-old=%s entry-new=%s model=%s" (Hash.to_hex review.old_entry)
    (Hash.to_hex review.new_entry) (Hash.to_hex review.model);
  List.iter (framed "domain") options.domains;
  List.iter (framed "scope") review.scope_lines;
  line "cases %d" review.total;
  List.iter
    (fun reviewed ->
      line "case %d" reviewed.number;
      framed "request" (R.request_bytes reviewed.request);
      line "request-identity %s" (Hash.to_hex (R.request_identity reviewed.request));
      match reviewed.outcome with
      | Unrun -> line "status unrun"
      | Ran case ->
          line "status %s" (R.status_name case.status);
          line "covered %s%s" (covered_text case) (unexplored_text case);
          List.iter
            (fun (site, occurrence) -> framed (Printf.sprintf "conflicted %d" occurrence) site)
            case.conflicted;
          line "old %s" (leaves case.old_tree);
          framed "old-tree" (T.serialize options.policy case.old_tree);
          line "new %s" (leaves case.new_tree);
          framed "new-tree" (T.serialize options.policy case.new_tree);
          line "pairs %d %s" (List.length case.pairs) (counts_line (R.counts case));
          List.iter
            (fun (pair : R.pair) ->
              line "pair old=%d new=%d share=%s verdict=%s%s" pair.old_execution pair.new_execution
                (R.Share.to_string pair.share) (R.verdict_name pair.verdict)
                (match pair.used with
                | [] -> ""
                | used -> " used=" ^ String.concat "," (List.map string_of_int used)))
            case.pairs;
          List.iteri (fun position uses -> line "exception %d pairs=%d" position uses) case.uses;
          List.iter
            (fun (verdict, (pair : R.pair)) ->
              line "witness old=%d new=%d %s" pair.old_execution pair.new_execution
                (R.verdict_name verdict);
              (* what a replay needs: each side's choices in the order it made them, and the
                 one execution as it was recorded *)
              let side keyword (tree : T.tree) number =
                let execution = List.nth tree.executions number in
                line "%s-choices %d" keyword (List.length execution.choices);
                List.iter
                  (fun (choice : T.choice) ->
                    framed "site" choice.site;
                    line "occurrence %d index %d" choice.occurrence choice.index)
                  execution.choices;
                framed (keyword ^ "-run")
                  (T.serialize options.policy { T.executions = [ execution ]; status = T.Complete })
              in
              side "old" case.old_tree pair.old_execution;
              side "new" case.new_tree pair.new_execution)
            (R.witnesses case))
    review.cases;
  line "fuel old-used=%d new-used=%d" review.old_used review.new_used;
  line "status %s" (status review);
  line "exit %d" (exit_status review);
  Buffer.contents buffer

(* ---------- for a reader ---------- *)

let field_text : OT.field -> string = function
  | OT.Data bytes -> B.display bytes
  | OT.Truncated { total; prefix } -> Printf.sprintf "%s... (%d bytes)" (B.display prefix) total
  | OT.Unsupported kind -> "<" ^ kind ^ ">"
  | OT.Failure code -> "failure " ^ code
  | OT.Missing -> "(missing)"
  | OT.Unfinished -> "(unfinished)"

let execution_text policy (execution : T.execution) =
  let names = List.map (fun (event : T.event) -> (event.call, event.name)) execution.events in
  let choices =
    match execution.choices with
    | [] -> "(no choices)"
    | choices ->
        String.concat ", "
          (List.map
             (fun (choice : T.choice) ->
               (* a site is the model's own text: escaped, so it cannot forge a line *)
               Printf.sprintf "%s#%d=%s" (Printer.escape_text choice.site) choice.occurrence
                 (Observation.render choice.outcome))
             choices)
  in
  let leaf =
    match execution.leaf with
    | T.Returned value -> (
        match Observation_policy.result policy with
        | Observation_policy.Compare -> "returned " ^ field_text (OT.field_of_value policy value)
        | Observation_policy.Ignore -> "returned")
    | T.Failed error -> "failed code=" ^ T.failure_code error
    | leaf -> T.leaf_name leaf
  in
  let trace =
    match T.recorded policy execution with
    | [] -> "(no recorded calls)"
    | events ->
        String.concat " ; "
          (List.map
             (fun (event : T.recorded_event) ->
               Printf.sprintf "%s(%s)%s"
                 (Option.value (List.assoc_opt event.recorded_call names) ~default:"?")
                 (String.concat ", "
                    (List.map (fun (_, field) -> field_text field) event.recorded_arguments))
                 (match event.recorded_response with
                 | None -> ""
                 | Some (T.Response field) -> " = " ^ field_text field
                 | Some T.No_response -> " (not answered)"))
             events)
  in
  Printf.sprintf "%s | %s | %s" choices leaf trace

let render review =
  let buffer = Buffer.create 2048 in
  let line fmt = Printf.ksprintf (fun text -> Buffer.add_string buffer (text ^ "\n")) fmt in
  let options = review.options in
  let policy = options.policy in
  line "branch review: %s against %s, entry %s%s under model %s" options.old_file options.new_file
    options.entry
    (match options.adapter with Some a -> Printf.sprintf " (new: adapter %s)" a | None -> "")
    options.model;
  line
    "scope: %d input case(s), %s, at most %d executions per tree, %d calls per execution, %d pairs \
     per case, fuel %d per version"
    review.total
    (match options.sample with
    | None -> "every condition the model offers"
    | Some (worlds, seed) -> Printf.sprintf "%d sampled condition(s) per case (seed %d)" worlds seed)
    options.max_executions options.max_events options.max_pairs options.fuel;
  List.iter (fun text -> line "  %s" (B.display text)) review.scope_lines;
  List.iter
    (fun reviewed ->
      line "";
      match reviewed.outcome with
      | Unrun ->
          line "case %d (%s): not run, a version's fuel was spent" reviewed.number reviewed.shown
      | Ran case ->
          line "case %d (%s): %s" reviewed.number reviewed.shown (R.status_name case.status);
          line "  old: %s" (leaves case.old_tree);
          line "  new: %s" (leaves case.new_tree);
          line "  conditions compared: %d, covered %s%s" (List.length case.pairs)
            (covered_text case) (unexplored_text case);
          line "  %s" (counts_line (R.counts case));
          List.iter
            (fun (site, occurrence) ->
              line "  conflicted choice %s#%d: its outcomes differ between executions"
                (Printer.escape_text site) occurrence)
            case.conflicted;
          List.iteri
            (fun position uses ->
              line "  exception %d used by %d pair(s): %s" position uses
                (B.display
                   (List.nth review.scope_lines
                      (List.length review.scope.skip + List.length review.scope.correlate + position))))
            case.uses;
          List.iter
            (fun (verdict, (pair : R.pair)) ->
              line "  witness %s: old execution %d, new execution %d, share %s"
                (R.verdict_name verdict) pair.old_execution pair.new_execution
                (R.Share.to_string pair.share);
              line "    old: %s"
                (execution_text policy (List.nth case.old_tree.executions pair.old_execution));
              line "    new: %s"
                (execution_text policy (List.nth case.new_tree.executions pair.new_execution)))
            (R.witnesses case))
    review.cases;
  line "";
  let all = List.concat_map (fun (case : R.case) -> case.pairs) (ran review) in
  let count predicate = List.length (List.filter predicate all) in
  let verdict predicate = count (fun (pair : R.pair) -> predicate pair.verdict) in
  let agree = verdict (function R.Agree -> true | _ -> false) in
  let allowed = verdict (function R.Allowed -> true | _ -> false) in
  let excluded = verdict (function R.Excluded -> true | _ -> false) in
  let differing = verdict (function R.Differ _ -> true | _ -> false) in
  let open_ =
    verdict (function R.Failed | R.Unmatched _ | R.Inconclusive _ -> true | _ -> false)
  in
  let unfinished =
    List.length
      (List.filter
         (fun (case : R.case) ->
           match case.status with R.Complete | R.Sampled -> false | _ -> true)
         (ran review))
  in
  let not_run = unrun review in
  line "status: %s" (status review);
  (match exit_status review with
  | 0 ->
      line
        "result: within this scope nothing differs: of %d condition(s) in %d case(s), %d agree, %d \
         are declared exceptions and %d are excluded by the model%s%s"
        (List.length all) review.total agree allowed excluded
        (if agree + allowed = 0 then "; no condition was compared" else "")
        (match options.sample with
        | None -> ""
        | Some _ -> "; the conditions were sampled, so others were not looked at")
  | 1 ->
      line "result: %d condition(s) differ%s" differing
        (if open_ + unfinished + not_run > 0 then
           Printf.sprintf
             "; also %d failed, unmatched or inconclusive, %d case(s) not complete, %d not run"
             open_ unfinished not_run
         else "")
  | _ ->
      line
        "result: no difference found, but the review is not conclusive: %d condition(s) failed, \
         unmatched or inconclusive, %d case(s) not complete, %d not run"
        open_ unfinished not_run);
  Buffer.contents buffer

(* ---------- saved reports: replay and export (REV.6) ---------- *)

exception Malformed of string

type recorded_side = { path : (string * int * int) list; run : string }

type recorded_witness = {
  witness_old : int;
  witness_new : int;
  witness_verdict : string;
  recorded_old : recorded_side;
  recorded_new : recorded_side;
}

type recorded_case = {
  recorded_request : string;
  recorded_identity : string;
  unrun : bool;
  witnesses : recorded_witness list;
}

(* Reads exactly what {!serialize} writes, in order; anything else is [Malformed]. The trees are
   skipped by their declared lengths: a replay reruns the witness, it does not trust them. *)
let read_report bytes =
  let position = ref 0 in
  let length = String.length bytes in
  let fail what = raise (Malformed what) in
  let peek () =
    if !position >= length then None
    else
      match String.index_from_opt bytes !position '\n' with
      | Some stop -> Some (String.sub bytes !position (stop - !position))
      | None -> None
  in
  let line () =
    match peek () with
    | Some text ->
        position := !position + String.length text + 1;
        text
    | None -> fail "the report ends early"
  in
  let prefixed prefix text =
    String.length text >= String.length prefix
    && String.equal (String.sub text 0 (String.length prefix)) prefix
  in
  let expect prefix =
    let text = line () in
    if prefixed prefix text then
      String.sub text (String.length prefix) (String.length text - String.length prefix)
    else fail (Printf.sprintf "a line that should start with `%s` does not" (String.trim prefix))
  in
  let number text =
    match int_of_string_opt text with
    | Some n when n >= 0 && String.equal (string_of_int n) text -> n
    | _ -> fail "a number is not canonical"
  in
  let block size keyword =
    if size < 0 || !position + size >= length || bytes.[!position + size] <> '\n' then
      fail (Printf.sprintf "the %s block does not have its declared length" keyword)
    else
      let text = String.sub bytes !position size in
      position := !position + size + 1;
      text
  in
  let framed keyword = block (number (expect (keyword ^ " "))) keyword in
  let next_is prefix = match peek () with Some text -> prefixed prefix text | None -> false in
  let rec many prefix read =
    if next_is prefix then
      let first = read () in
      first :: many prefix read
    else []
  in
  let scan text pattern read =
    match Scanf.sscanf_opt text pattern read with
    | Some found -> found
    | None ->
        fail
          (Printf.sprintf "the line `%s` is malformed"
             (String.trim (List.hd (String.split_on_char ' ' text))))
  in
  if not (String.equal (line ()) format) then fail "it is not a branch-review-v1 report";
  ignore (expect "sources old=");
  ignore (framed "entry");
  if next_is "adapter " then ignore (framed "adapter");
  ignore (framed "model");
  ignore (expect "identities entry-old=");
  ignore (many "domain " (fun () -> framed "domain"));
  ignore (many "scope " (fun () -> framed "scope"));
  let total = number (expect "cases ") in
  let side keyword =
    let count = number (expect (keyword ^ "-choices ")) in
    let path =
      List.init count (fun _ ->
          let site = framed "site" in
          scan (line ()) "occurrence %d index %d%!" (fun occurrence index ->
              (site, occurrence, index)))
    in
    { path; run = framed (keyword ^ "-run") }
  in
  let case expected =
    if number (expect "case ") <> expected then fail "the cases are not numbered in order";
    let recorded_request = framed "request" in
    let recorded_identity = expect "request-identity " in
    if next_is "status unrun" then (
      ignore (line ());
      { recorded_request; recorded_identity; unrun = true; witnesses = [] })
    else (
      ignore (expect "status ");
      ignore (expect "covered ");
      ignore
        (many "conflicted " (fun () ->
             let size = scan (line ()) "conflicted %d %d%!" (fun _ size -> size) in
             block size "conflicted"));
      ignore (expect "old ");
      ignore (framed "old-tree");
      ignore (expect "new ");
      ignore (framed "new-tree");
      ignore (expect "pairs ");
      ignore (many "pair " line);
      ignore (many "exception " line);
      let witnesses =
        many "witness " (fun () ->
            let witness_old, witness_new, witness_verdict =
              scan (line ()) "witness old=%d new=%d %[^\n]%!" (fun o n verdict -> (o, n, verdict))
            in
            let recorded_old = side "old" in
            let recorded_new = side "new" in
            { witness_old; witness_new; witness_verdict; recorded_old; recorded_new })
      in
      { recorded_request; recorded_identity; unrun = false; witnesses })
  in
  let rec cases number =
    if number = total then []
    else
      let first = case number in
      first :: cases (number + 1)
  in
  let cases = cases 0 in
  ignore (expect "fuel old-used=");
  ignore (expect "status ");
  ignore (expect "exit ");
  if !position <> length then fail "there is text after the exit line";
  cases

type replayed_side = {
  execution : T.execution option;  (** the one execution the recorded choices lead to *)
  drift : string option;  (** the first step at which the run left the record *)
}

type replay = {
  replay_options : options;
  replay_report : Hash.t;
  replay_case : int;
  replay_shown : string;
  replay_arguments : Value.t list;
  recorded : recorded_witness;
  old_side : replayed_side;
  new_side : replayed_side;
  verdict : string option;  (** the verdict of the two replayed executions as one pair *)
}

let cannot_replay fmt =
  Printf.ksprintf (fun cause -> Error [ Behavior_review.diagnostic ~code:"E1018" cause ]) fmt

let prefixed_line prefix lines =
  List.find_opt
    (fun text ->
      String.length text >= String.length prefix
      && String.equal (String.sub text 0 (String.length prefix)) prefix)
    lines

(* the budgets and the mode a report was made under are part of its request, not of the flags *)
let recorded_budgets options request =
  let lines = String.split_on_char '\n' request in
  let* max_executions, max_events, max_pairs =
    match
      Option.bind (prefixed_line "limits " lines) (fun text ->
          Scanf.sscanf_opt text "limits executions=%d events=%d bytes=%d pairs=%d%!"
            (fun executions events _ pairs -> (executions, events, pairs)))
    with
    | Some limits -> Ok limits
    | None -> cannot_replay "the report's request has no limits line this version can read"
  in
  let* fuel =
    match
      Option.bind (prefixed_line "budget " lines) (fun text ->
          Scanf.sscanf_opt text "budget fuel-model=%s fuel=%d%!" (fun _ fuel -> fuel))
    with
    | Some fuel -> Ok fuel
    | None -> cannot_replay "the report's request has no budget line this version can read"
  in
  let* sample =
    match prefixed_line "conditions " lines with
    | Some "conditions exhaustive" -> Ok None
    | Some text -> (
        match
          Scanf.sscanf_opt text "conditions sampled worlds=%d seed=%d%!" (fun worlds seed ->
              (worlds, seed))
        with
        | Some sample -> Ok (Some sample)
        | None ->
            cannot_replay "the report's request has a conditions line this version cannot read")
    | None -> cannot_replay "the report's request has no conditions line"
  in
  Ok { options with fuel; max_executions; max_events; max_pairs; sample }

(* the first line in which [ours] differs from [recorded] *)
let first_difference ~ours ~recorded =
  let rec go number a b =
    match (a, b) with
    | x :: a, y :: b when String.equal x y -> go (number + 1) a b
    | x :: _, _ -> Some (number, x)
    | [], _ :: _ -> Some (number, "(nothing: it ends here)")
    | [], [] -> None
  in
  go 1 (String.split_on_char '\n' ours) (String.split_on_char '\n' recorded)

let clip text = if String.length text > 120 then String.sub text 0 120 ^ "..." else text

(* Only the recorded choices are taken, in the order they were recorded: the k-th choice the run
   meets must be the k-th recorded one. Nothing is searched. The first step that departs is kept
   in [drift]. *)
let scripted path drift : T.chooser =
  let rest = ref path and step = ref 0 in
  fun ~site ~occurrence ~outcomes ->
    (* sites are the model's own text: escaped where a message shows them *)
    let shown = Printer.escape_text in
    let leave fmt =
      Printf.ksprintf
        (fun cause ->
          let cause =
            Printf.sprintf "at choice %d of %d, %s" (!step + 1) (List.length path) cause
          in
          drift := Some cause;
          T.Refuse cause)
        fmt
    in
    match !rest with
    | [] ->
        leave "the run met choice %s#%d, and the record has no further choice" (shown site)
          occurrence
    | (wanted, wanted_occurrence, _) :: _
      when not (String.equal wanted site && wanted_occurrence = occurrence) ->
        leave "the record chose at %s#%d, and the run met %s#%d" (shown wanted) wanted_occurrence
          (shown site) occurrence
    | (_, _, index) :: _ when index >= List.length outcomes ->
        leave "the record took outcome %d of %s#%d, which now offers %d" index (shown site)
          occurrence (List.length outcomes)
    | (_, _, index) :: more ->
        rest := more;
        incr step;
        T.Take index

let replay_side options request (recorded : recorded_side) subject =
  let drift = ref None in
  let outcome =
    R.explore ~limits:request.R.limits ~chooser:(scripted recorded.path drift) ~fuel:request.R.fuel
      subject
  in
  match (!drift, outcome) with
  | Some cause, _ -> { execution = None; drift = Some cause }
  | None, Error error -> { execution = None; drift = Some (runtime_cause error) }
  | None, Ok ({ T.executions = [ execution ]; status = T.Complete } as tree) -> (
      let taken = List.length execution.choices and wanted = List.length recorded.path in
      if taken <> wanted then
        {
          execution = Some execution;
          drift =
            Some (Printf.sprintf "the run ended after %d of the %d recorded choices" taken wanted);
        }
      else
        match first_difference ~ours:(T.serialize options.policy tree) ~recorded:recorded.run with
        | None -> { execution = Some execution; drift = None }
        | Some (line, text) ->
            {
              execution = Some execution;
              drift =
                Some
                  (Printf.sprintf
                     "the run made the recorded choices and its trace differs from the record at \
                      line %d: `%s`"
                     line (clip text));
            })
  | None, Ok tree ->
      {
        execution = None;
        drift =
          Some
            (match tree.status with
            | T.Complete ->
                Printf.sprintf "the run gave %d executions, not one" (List.length tree.executions)
            | T.Capped cap -> "the run stopped at the " ^ T.cap_name cap ^ " limit");
      }

let replay options ~report ~case ~witness:(witness_old, witness_new) =
  let* cases =
    match read_report report with
    | cases -> Ok cases
    | exception Malformed what -> cannot_replay "the report cannot be read: %s" what
  in
  let* recorded_case =
    match if case < 0 then None else List.nth_opt cases case with
    | Some recorded -> Ok recorded
    | None -> cannot_replay "the report has no case %d (it declares %d)" case (List.length cases)
  in
  let* () =
    if recorded_case.unrun then cannot_replay "case %d was not run: there is nothing to replay" case
    else Ok ()
  in
  let* recorded =
    match
      List.find_opt
        (fun w -> w.witness_old = witness_old && w.witness_new = witness_new)
        recorded_case.witnesses
    with
    | Some recorded -> Ok recorded
    | None ->
        cannot_replay "case %d has no witness %d:%d; its witnesses (old:new) are: %s" case
          witness_old witness_new
          (match recorded_case.witnesses with
          | [] -> "none"
          | witnesses ->
              String.concat ", "
                (List.map (fun w -> Printf.sprintf "%d:%d" w.witness_old w.witness_new) witnesses))
  in
  let* options = recorded_budgets options recorded_case.recorded_request in
  let result = ref None in
  let intercept ~number ~request ~shown ~arguments ~subjects =
    if number <> case then Ok ()
    else
      match
        first_difference ~ours:(R.request_bytes request) ~recorded:recorded_case.recorded_request
      with
      | Some (line, text) ->
          cannot_replay
            "the files and names given do not make the request the report records: line %d of the \
             request they make is `%s`"
            line (clip text)
      | None -> (
          let* () =
            if
              String.equal recorded_case.recorded_identity
                (Hash.to_hex (R.request_identity request))
            then Ok ()
            else cannot_replay "the report's request identity is not the identity of its request"
          in
          let* subjects = subjects () in
          match subjects with
          | None -> cannot_replay "the report's fuel allowance does not build case %d" case
          | Some (old_subject, new_subject) ->
              let old_side = replay_side options request recorded.recorded_old old_subject in
              let new_side = replay_side options request recorded.recorded_new new_subject in
              let verdict =
                match (old_side.execution, new_side.execution) with
                | Some old_execution, Some new_execution -> (
                    let single execution = { T.executions = [ execution ]; status = T.Complete } in
                    let judged =
                      R.compare ~policy:options.policy request.R.scope
                        ~old_tree:(single old_execution) ~new_tree:(single new_execution)
                    in
                    match judged.R.pairs with
                    | [ pair ] -> Some (R.verdict_name pair.R.verdict)
                    | _ -> None)
                | _ -> None
              in
              result :=
                Some
                  {
                    replay_options = options;
                    replay_report = Hash.of_string report;
                    replay_case = case;
                    replay_shown = shown;
                    replay_arguments = arguments;
                    recorded;
                    old_side;
                    new_side;
                    verdict;
                  };
              Ok ())
  in
  let* _review = run_cases ~intercept options in
  match !result with
  | Some replay -> Ok replay
  | None -> cannot_replay "the files given declare no case %d" case

let reproduced replay =
  let side name (replayed : replayed_side) =
    match replayed.drift with
    | Some why -> Error (Printf.sprintf "the %s version: %s" name why)
    | None -> Ok ()
  in
  let* () = side "old" replay.old_side in
  let* () = side "new" replay.new_side in
  match replay.verdict with
  | Some verdict when String.equal verdict replay.recorded.witness_verdict -> Ok ()
  | Some verdict ->
      Error
        (Printf.sprintf "the two executions are judged `%s`, and the report records `%s`" verdict
           replay.recorded.witness_verdict)
  | None -> Error "the two executions could not be judged as one pair"

let replay_exit replay = match reproduced replay with Ok () -> 0 | Error _ -> 1

let render_replay replay =
  let buffer = Buffer.create 512 in
  let line fmt = Printf.ksprintf (fun text -> Buffer.add_string buffer (text ^ "\n")) fmt in
  let policy = replay.replay_options.policy in
  line "replay of case %d (%s), witness %d:%d" replay.replay_case replay.replay_shown
    replay.recorded.witness_old replay.recorded.witness_new;
  let side name (replayed : replayed_side) =
    match replayed.execution with
    | Some execution -> line "  %s: %s" name (execution_text policy execution)
    | None -> line "  %s: no execution" name
  in
  side "old" replay.old_side;
  side "new" replay.new_side;
  line "verdict: %s (recorded: %s)"
    (Option.value replay.verdict ~default:"none")
    replay.recorded.witness_verdict;
  (match reproduced replay with
  | Ok () -> line "reproduced: both versions made the recorded choices and gave the recorded traces"
  | Error why -> line "not reproduced: %s" why);
  Buffer.contents buffer

(* ---------- export ---------- *)

let cannot_export fmt =
  Printf.ksprintf (fun cause -> Error [ Behavior_review.diagnostic ~code:"E1019" cause ]) fmt

let text_literal text = "\"" ^ Printer.escape_text text ^ "\""

(* the handler an exported Case carries with it: it answers each choice of the model with the
   recorded outcome, in order, and reports the first step at which the run leaves the record *)
let along_source name =
  String.concat "\n"
    [
      Printf.sprintf "%s-pick(items, n) = match items {" name;
      "  | Nil -> None";
      Printf.sprintf "  | Cons(x, rest) -> if eq(n, 0) then Some(x) else %s-pick(rest, sub(n, 1))"
        name;
      "}";
      Printf.sprintf "%s-along(path, world) = fn (entry) -> (handle world(entry) {" name;
      "  | return value -> fn (step, rest) -> match rest {";
      "      | Nil -> (Some(value), \"\")";
      "      | Cons((site, _, _), _) -> (None, $\"the run ended after {text.from-int(step)} \
       recorded choice(s); the next recorded choice was at {site}\")";
      "    }";
      "  | explore.branch(site, outcomes) resume k -> fn (step, rest) -> match rest {";
      "      | Nil -> (None, $\"after {text.from-int(step)} recorded choice(s) the run met choice \
       {site}, and the record has no further choice\")";
      "      | Cons((wanted, index, shown), more) ->";
      "          if text.eq?(wanted, site) then";
      Printf.sprintf "            match %s-pick(outcomes, index) {" name;
      "              | Some(outcome) ->";
      "                  if text.eq?(debug.inspect(outcome), shown) then k(outcome)(add(step, 1), \
       more)";
      "                  else (None, $\"after {text.from-int(step)} recorded choice(s), outcome \
       {text.from-int(index)} of choice {site} is now {debug.inspect(outcome)}, and the record \
       took {shown}\")";
      "              | None -> (None, $\"after {text.from-int(step)} recorded choice(s), choice \
       {site} no longer offers outcome {text.from-int(index)}\")";
      "            }";
      "          else (None, $\"after {text.from-int(step)} recorded choice(s) the record chose at \
       {wanted}, and the run met {site}\")";
      "    }";
      "})(0, path)";
    ]

(* the name carries the report, the witness and the pinned side: two exported files in one test
   run are two Cases, never one replacing the other *)
let exported_case_name replay ~expect =
  Printf.sprintf "branch-review-r%s-case%d-old%d-new%d-as-%s"
    (String.sub (Hash.to_hex replay.replay_report) 0 12)
    replay.replay_case replay.recorded.witness_old replay.recorded.witness_new (R.side_name expect)

(* TraceEvent carries operation names and rendered arguments. Only write
   them when the policy records every call and argument as full data.
   No response or model state enters the test. *)
let export_calls policy (side : replayed_side) =
  let rec calls acc = function
    | [] -> Some (List.rev acc)
    | (event : T.event) :: rest -> (
        match Observation_policy.rule_for policy event.operation with
        | Some { arguments = Observation_policy.All_arguments; _ }
          when List.for_all
                 (fun arg ->
                   match OT.field_of_value policy arg with OT.Data _ -> true | _ -> false)
                 event.arguments ->
            calls ((event.name, List.map Observation.render event.arguments) :: acc) rest
        | _ -> None)
  in
  Option.bind side.execution (fun e -> calls [] e.events)

let calls_source calls =
  let event (name, args) =
    Printf.sprintf "(%s, [%s])" (text_literal name)
      (String.concat ", " (List.map text_literal args))
  in
  "[" ^ String.concat ", " (List.map event calls) ^ "]"

let export replay ~expect =
  let options = replay.replay_options in
  let case = replay.replay_case in
  let* () =
    match reproduced replay with
    | Ok () -> Ok ()
    | Error why -> cannot_export "the witness does not replay as the report records: %s" why
  in
  let expected_side, other_side, expected_record =
    match expect with
    | R.Old -> (replay.old_side, replay.new_side, replay.recorded.recorded_old)
    | R.New -> (replay.new_side, replay.old_side, replay.recorded.recorded_new)
  in
  let* () =
    match Observation_policy.result options.policy with
    | Observation_policy.Compare -> Ok ()
    | Observation_policy.Ignore ->
        cannot_export "the policy does not record results, so there is nothing to pin"
  in
  let datum what value =
    match Observation_transcript.field_of_value options.policy value with
    | Observation_transcript.Data data -> (
        match B.parse_datum data with
        | Some datum -> Ok datum
        | None ->
            cannot_export
              "%s holds a value that cannot be written as source (a Real, a Hash, quoted code or \
               an unexposed value)"
              what)
    | Observation_transcript.Truncated _ ->
        cannot_export "the policy does not record %s in full, so it cannot be written" what
    | _ ->
        cannot_export
          "%s holds a value that is not data (a function, or an opaque or unexposed value)" what
  in
  let returned (side : replayed_side) =
    match side.execution with Some { T.leaf = T.Returned value; _ } -> Some value | _ -> None
  in
  let* expected =
    match returned expected_side with
    | Some value -> datum (Printf.sprintf "the %s version's result" (R.side_name expect)) value
    | None ->
        cannot_export
          "the %s version did not return a value in this condition: only a result that was \
           observed is pinned"
          (R.side_name expect)
  in
  let pattern = B.datum_source expected in
  let calls = export_calls options.policy expected_side in
  let* () =
    match returned other_side with
    | Some value -> (
        match OT.field_of_value options.policy value with
        | OT.Data data when Option.map B.datum_source (B.parse_datum data) = Some pattern -> (
            match (calls, export_calls options.policy other_side) with
            | Some a, Some b when a <> b -> Ok ()
            | _ ->
                cannot_export
                  "the answers coincide and the visible calls cannot distinguish these executions")
        | _ -> Ok ())
    | None -> Ok ()
  in
  let on_match =
    match calls with
    | None -> "\"\""
    | Some calls ->
        Printf.sprintf
          "if list-eq-with(eq.for-pair(text.eq, eq.for-list(text.eq)), list.map(events, fn (event) \
           -> match event { | TraceEvent(op, args, _) -> (op, args) }), %s) then \"\" else \"the \
           modeled calls or their arguments changed\""
          (calls_source calls)
  in
  let* arguments =
    List.fold_right
      (fun (position, value) rest ->
        let* rest = rest in
        let* datum =
          datum
            (Printf.sprintf "argument %d of case %d" position case)
            (Observation.of_value ~code:false value)
        in
        Ok (datum :: rest))
      (List.mapi (fun position value -> (position, value)) replay.replay_arguments)
      (Ok [])
  in
  let name = exported_case_name replay ~expect in
  let entry =
    Surface_name.render Surface_name.Term (Option.value options.adapter ~default:options.entry)
  in
  let model = Surface_name.render Surface_name.Term options.model in
  (* each step pins the site, the position and the outcome itself, so a model that reorders or
     changes its outcomes is drift and not a different condition under the same name. An
     outcome is held to the rule of results and arguments: data the policy records in full.
     Anything else (a function, an opaque value, a clipped text) has no spelling the Case could
     compare, and the export is refused. *)
  let* path =
    match expected_side.execution with
    | Some execution when List.length execution.T.choices = List.length expected_record.path ->
        let* steps =
          List.fold_right2
            (fun (site, _, index) (choice : T.choice) rest ->
              let* rest = rest in
              let* _ =
                datum
                  (Printf.sprintf "the outcome taken at choice %s" (Printer.escape_text site))
                  choice.outcome
              in
              Ok
                (Printf.sprintf "(%s, %d, %s)" (text_literal site) index
                   (text_literal (Observation.render choice.outcome))
                :: rest))
            expected_record.path execution.T.choices (Ok [])
        in
        Ok (String.concat ", " steps)
    | _ ->
        cannot_export "the %s version's replay did not make the recorded choices"
          (R.side_name expect)
  in
  let label =
    Printf.sprintf "%s: branch review case %d, witness %d:%d" options.entry case
      replay.recorded.witness_old replay.recorded.witness_new
  in
  (* what the Case computes: "" when the replayed run returns the pinned result, else why not *)
  let problem =
    [
      Printf.sprintf "match explore.traced(%s-along([%s], %s), fn () -> %s(%s)) {" name path model
        entry
        (String.concat ", " (List.map B.datum_source arguments));
      Printf.sprintf
        "    | Cons(ExploredRun(RunReturned(%s), Some((Some(_), _)), _, %s), Nil) -> %s" pattern
        (if Option.is_some calls then "events" else "_")
        on_match;
      "    | Cons(ExploredRun(_, Some((None, why)), _, _), Nil) -> why";
      Printf.sprintf "    | Cons(ExploredRun(RunReturned(_), _, _, _), Nil) -> %s"
        (text_literal (options.entry ^ " returned something else in the recorded condition"));
      Printf.sprintf "    | Cons(ExploredRun(RunFailed(code), _, _, _), Nil) -> text.join(%s, code)"
        (text_literal (options.entry ^ " failed in the recorded condition with "));
      "    | _ -> \"the recorded condition did not give one finished run\"";
      "  }";
    ]
  in
  let text =
    String.concat "\n"
      [
        "-- Regression case exported by `jacquard review branches --replay`.";
        Printf.sprintf "-- From case %d, witness %d:%d (%s) of branch review %s." case
          replay.recorded.witness_old replay.recorded.witness_new replay.recorded.witness_verdict
          (Hash.to_hex replay.replay_report);
        Printf.sprintf
          "-- It pins the %s version's result in the one condition that execution met; --expect %s \
           chose that side."
          (R.side_name expect) (R.side_name expect);
        (if Option.is_some calls then
           "-- It checks the ordered operation names and arguments. Responses and model state are \
            not pinned."
         else
           "-- Only the result and choices are pinned. The policy does not expose a complete call \
            trace.");
        "-- It makes the recorded choices in order and explores nothing else. If the code or the";
        "-- model no longer meets those choices, or offers another outcome there, it fails and";
        "-- names the first step that differs.";
        (* a file name is written as one quoted line: nothing in it can end the comment *)
        Printf.sprintf "-- Run: jacquard test <the version> %S <this file>" options.cases_file;
        along_source name;
        name ^ " : Test";
        Printf.sprintf "%s = Case(%s, fn () -> {" name (text_literal label);
        "  let problem = " ^ String.concat "\n" problem;
        "  check.true(text.eq?(problem, \"\"), problem)";
        "})";
        "";
      ]
  in
  (* the text must check where it will run, and name the constructors the report recorded *)
  let assembled = String.concat "\n" [ options.new_source; options.cases_source; text ] in
  let* () =
    match
      B.check_source ~prelude_dir:options.prelude_dir
        ~file:(Filename.remove_extension options.new_file ^ "+export.jac")
        assembled
    with
    | Error diagnostics ->
        Error
          (Behavior_review.diagnostic ~code:"E1019"
             "the exported Case does not check with the new version and the cases file; \
              diagnostics follow"
          :: diagnostics)
    | Ok checked -> (
        match B.stale_constructor checked (expected :: arguments) with
        | Some stale ->
            cannot_export
              "the constructor `%s` in case %d does not name the recorded constructor in the new \
               version"
              stale case
        | None -> Ok ())
  in
  (* and it must give the pinned result where it was pinned. The Case's own computation is run
     once here, on the version of the pinned side: under explore.traced and its fixed limits,
     with the Case's handler around the model, so a refusal can say why. The test runner has
     rules of its own on top; the command runs `jacquard test` on the text before writing it *)
  let pinned_source, pinned_file =
    match expect with
    | R.Old -> (options.old_source, options.old_file)
    | R.New -> (options.new_source, options.new_file)
  in
  let verify_name = driver_prefix ^ "verify" in
  let verified =
    String.concat "\n"
      [
        pinned_source;
        options.cases_source;
        text;
        Printf.sprintf "%s = %s\n" verify_name (String.concat "\n" problem);
      ]
  in
  let* checked =
    match
      B.check_source ~prelude_dir:options.prelude_dir
        ~file:(Filename.remove_extension pinned_file ^ "+verify.jac")
        verified
    with
    | Ok checked -> Ok checked
    | Error diagnostics ->
        Error
          (Behavior_review.diagnostic ~code:"E1019"
             (Printf.sprintf
                "the exported Case does not check with the %s version, whose result it pins; \
                 diagnostics follow"
                (R.side_name expect))
          :: diagnostics)
  in
  let* _store, ctx =
    try Frontend.open_session ~prelude_dir:options.prelude_dir ~root:checked.B.root
    with (Sys_error _ | Unix.Unix_error _) as error -> B.store_failure error
  in
  let* hash =
    match
      Interface.find (Frontend.Checked.interface checked.B.artifact) verify_name Resolve.KTerm
    with
    | Some export -> Ok export.Interface.hash
    | None -> cannot_export "the exported Case could not be run before it was written"
  in
  match
    Eval.with_invocation ~coverage:false ~fuel:options.fuel ctx (fun _ -> B.run_term ctx hash)
  with
  | Ok (Value.VText "") -> Ok text
  | Ok (Value.VText why) ->
      cannot_export "run on the %s version, whose result it pins, the Case would fail: %s"
        (R.side_name expect) why
  | Ok _ -> cannot_export "the exported Case could not be run before it was written"
  | Error error ->
      cannot_export
        "run on the %s version, whose result it pins, the Case would fail (one execution of a Case \
         may ask its model 1000 things and record 128 MiB, and this run had the report's fuel): %s"
        (R.side_name expect) (runtime_cause error)
