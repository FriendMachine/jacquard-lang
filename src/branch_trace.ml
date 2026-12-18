(* TRACE.2: bounded exploration that records what each execution did at the model boundary
   (docs/designs/observable-branches.md §3, §4, §6, §7). *)

type choice = {
  site : string;
  occurrence : int;
  index : int;
  outcome : Observation.value;
  outcomes : Observation.value list;
  asked_by : int option;
}

type response = Answered of Observation.value | Abandoned

type event = {
  call : int;
  operation : Hash.t;
  name : string;
  effect_ : string;
  arguments : Observation.value list;
  response : response;
}

type leaf = Returned of Observation.value | Stopped | Failed of Runtime_err.t | Excluded

type execution = {
  choices : choice list;
  events : event list;
  leaf : leaf;
  value : Value.t option;
  result : Value.t option;
  unidentified : bool;
}

type cap = Executions | Events | Bytes | Fuel of Runtime_err.t
type status = Complete | Capped of cap
type tree = { executions : execution list; status : status }
type limits = { max_executions : int; max_events : int; max_bytes : int }

let default_limits = { max_executions = 10_000; max_events = 1_000; max_bytes = 128 * 1024 * 1024 }

type decision = Every | Take of int | Refuse of string
type chooser = site:string -> occurrence:int -> outcomes:Observation.value list -> decision

let enumerate : chooser = fun ~site:_ ~occurrence:_ ~outcomes:_ -> Every
let format = "exploration-trace-v1"
let label choice = Printf.sprintf "%s=%d" choice.site choice.index

let branch_operation ctx =
  Option.map
    (fun { Resolve.hash; _ } -> hash)
    (Prelude_identity.lookup_kind (Eval.store ctx) "explore.branch" Resolve.KOp)

let failure_code error = Diag.code_or_uncoded (Runtime_err.to_diag error)

let list_values value =
  let rec go found = function
    | Value.VCon { name = "nil"; args = []; _ } -> Some (List.rev found)
    | Value.VCon { name = "cons"; args = [ head; tail ]; _ } -> go (head :: found) tail
    | _ -> None
  in
  go [] value

(* What the byte limit bounds is a weight ({!Observation.weight}): 64 for every node of a recorded
   value plus the bytes of its text and constructor names. The boundary adds each argument and response as it records
   it; this module adds each choice (its site and every outcome it offered) and the returned
   value. Everything is weighed before it is copied. *)
let choice_overhead = Observation.node_bytes

module Sites = Map.Make (String)

exception Stop of cap
exception Refused of string

let finish (state : Eval.boundary_state) choices_rev ~result leaf =
  let responses = Hashtbl.create 16 in
  List.iter
    (fun (call, value) -> if not (Hashtbl.mem responses call) then Hashtbl.add responses call value)
    state.bresponses;
  let events =
    List.rev_map
      (fun (call : Eval.boundary_call) ->
        {
          call = call.bcall;
          operation = call.boperation;
          name = call.bname;
          effect_ = call.beffect;
          arguments = call.barguments;
          response =
            (match Hashtbl.find_opt responses call.bcall with
            | Some value -> Answered value
            | None -> Abandoned);
        })
      state.bcalls_rev
  in
  {
    choices = List.rev choices_rev;
    events;
    leaf;
    value =
      (match leaf with Returned _ -> state.bterminal | Stopped | Failed _ | Excluded -> None);
    result;
    unidentified = state.bdoubled;
  }

let explore ?(limits = default_limits) ?(chooser = enumerate) ?emit ?hidden
    ?(on_branch = fun () -> ()) ctx ~world ~body =
  match branch_operation ctx with
  | None ->
      Error
        (Runtime_err.Type_error "the prelude has no explore.branch operation; exploration needs it")
  | Some branch ->
      let found = ref [] in
      let count = ref 0 in
      let bytes = ref 0 in
      let leaf ?result (state : Eval.boundary_state) choices_rev leaf =
        if state.boverflow then raise (Stop Events);
        if state.boversize then raise (Stop Bytes);
        if !count >= limits.max_executions then raise (Stop Executions);
        let execution = finish state choices_rev ~result leaf in
        (* an execution weighs what it recorded, shared prefix included *)
        bytes := !bytes + state.bsize;
        if !bytes > limits.max_bytes then raise (Stop Bytes);
        incr count;
        match emit with Some emit -> emit execution | None -> found := execution :: !found
      in
      (* An exploration this one runs inside records the entry call of its own body. When that
         body continues inside this exploration and this one forks it, two of these executions
         would both add to the one enclosing trace. [touched] holds the enclosing states left by
         an execution that changed them after a fork; a later change means a second execution
         did the same, and the enclosing execution is refused. *)
      let touched = ref None in
      let same before now =
        List.length before = List.length now && List.for_all2 ( == ) before now
      in
      let check_enclosing () =
        match !touched with
        | Some before when not (same before (Eval.enclosing_boundary_states ctx)) ->
            Eval.refuse_enclosing_changed_since ctx before;
            touched := Some (Eval.enclosing_boundary_states ctx)
        | _ -> ()
      in
      (* a value is weighed before it is projected, like the fields the boundary records: one
         that cannot fit in what the execution has left stops the exploration at the byte limit.
         What is built is charged to the allocation budget and added to the execution's weight. *)
      let project (state : Eval.boundary_state) value =
        match Eval.sized_projection ctx ~limit:(limits.max_bytes - state.bsize) value with
        | Some (data, weight) -> (data, { state with Eval.bsize = state.bsize + weight })
        | None -> raise (Stop Bytes)
      in
      (* The traversal keeps its own list of what is left to do, in order, and not the OCaml
         stack: one execution may make a great many choices. [`Take] resumes one outcome of a
         choice; [`After] closes a choice whose outcomes have all been run. *)
      let pending = ref [] in
      let run choices_rev seen state =
        match Eval.run_validated_state_capturing ~driver_ops:[ branch ] ctx state with
        | Error error ->
            if Eval.exhausted ctx then raise (Stop (Fuel error))
            else leaf (Eval.boundary_state ctx) choices_rev (Failed error)
        | Ok (Eval.VCValue result) ->
            let state = Eval.boundary_state ctx in
            let state, returned =
              match state.bterminal with
              | Some value ->
                  let data, state = project state value in
                  (state, Returned data)
              | None -> (state, Stopped)
            in
            leaf ~result state choices_rev returned
        | Ok (Eval.VCOp { op; args = [ Value.VText site; outcomes ]; kont; _ })
          when Hash.equal op branch -> (
            on_branch ();
            match list_values outcomes with
            | None ->
                leaf (Eval.boundary_state ctx) choices_rev
                  (Failed (Runtime_err.Type_error "explore.branch takes a list of outcomes"))
            | Some [] -> leaf (Eval.boundary_state ctx) choices_rev Excluded
            | Some values -> (
                let before = Eval.boundary_state ctx in
                let occurrence = 1 + Option.value (Sites.find_opt site seen) ~default:0 in
                let seen = Sites.add site occurrence seen in
                (* every outcome the choice offers is recorded, so all of them are weighed
                   against what the execution has left before any is copied *)
                (let left =
                   ref (limits.max_bytes - before.bsize - choice_overhead - String.length site)
                 in
                 List.iter
                   (fun value ->
                     match Observation.size_within ~limit:!left value with
                     | Some size -> left := !left - Observation.weight size
                     | None -> raise (Stop Bytes))
                   values);
                let saved, data_rev =
                  List.fold_left
                    (fun (state, data_rev) value ->
                      let data, state = project state value in
                      (state, data :: data_rev))
                    ( {
                        before with
                        Eval.bsize = before.bsize + choice_overhead + String.length site;
                      },
                      [] )
                    values
                in
                if saved.bsize > limits.max_bytes then raise (Stop Bytes);
                let data = List.rev data_rev in
                let asked_by =
                  match saved.bpending with (_, call) :: _ -> Some call | [] -> None
                in
                let enclosing = Eval.enclosing_boundary_states ctx in
                (* only a choice made while an enclosing entry call is running forks that call;
                   a world that runs its body once per execution here adds each run in turn *)
                let forks_enclosing = Eval.enclosing_entry_running ctx kont in
                let watching = Option.is_some !touched in
                let take index value outcome () =
                  check_enclosing ();
                  (if forks_enclosing && Option.is_none !touched then
                     let now = Eval.enclosing_boundary_states ctx in
                     if not (same enclosing now) then touched := Some now);
                  Eval.set_boundary_state ctx saved;
                  let choice = { site; occurrence; index; outcome; outcomes = data; asked_by } in
                  match Eval.resume_validated_state ctx kont value with
                  | Ok state -> `Run (choice :: choices_rev, seen, state)
                  | Error error ->
                      leaf saved (choice :: choices_rev) (Failed error);
                      `Done
                in
                match chooser ~site ~occurrence ~outcomes:data with
                | Every ->
                    let after () =
                      check_enclosing ();
                      if not watching then touched := None;
                      `Done
                    in
                    (* one entry walks the outcomes in order: it runs the first and puts itself
                       back for the rest, so a wide choice costs no more here than its list *)
                    let rec each index values data () =
                      match (values, data) with
                      | value :: values, outcome :: data ->
                          (* after the last outcome only the closing step is kept, not the
                             choice's continuation and state *)
                          pending :=
                            (match values with [] -> after | _ -> each (index + 1) values data)
                            :: !pending;
                          take index value outcome ()
                      | _ -> after ()
                    in
                    pending := each 0 values data :: !pending
                | Take index when index >= 0 && index < List.length values ->
                    pending := take index (List.nth values index) (List.nth data index) :: !pending
                | Take index ->
                    raise
                      (Refused
                         (Printf.sprintf "choice %s#%d has no outcome %d" site occurrence index))
                | Refuse cause -> raise (Refused cause)))
        | Ok (Eval.VCOp { name; _ }) ->
            (* anything else that reaches the root has no handler and no grant *)
            leaf (Eval.boundary_state ctx) choices_rev
              (Failed (Runtime_err.Unhandled { effect_ = "(not modeled)"; op = name }))
      in
      Eval.with_boundary ?hidden ~max_size:limits.max_bytes ctx ~max_events:limits.max_events ~body
        (fun entry ->
          match Eval.validate_state_unsnapshotted ctx (Eval.apply_state ctx world [ entry ]) with
          | Error error -> Error error
          | Ok initial -> (
              (* on every way out: a limit or a refusal reached in a later fork must not skip it *)
              match
                Fun.protect ~finally:check_enclosing (fun () ->
                    run [] Sites.empty initial;
                    let rec drain () =
                      match !pending with
                      | [] -> ()
                      | next :: rest ->
                          pending := rest;
                          (match next () with
                          | `Run (choices_rev, seen, state) -> run choices_rev seen state
                          | `Done -> ());
                          drain ()
                    in
                    drain ())
              with
              | () -> Ok { executions = List.rev !found; status = Complete }
              | exception Stop cap -> Ok { executions = List.rev !found; status = Capped cap }
              | exception Refused cause -> Error (Runtime_err.Type_error cause)))

(* --- the policy's view and its serialization --- *)

type field = Observation_transcript.field

type recorded_event = {
  recorded_call : int;
  recorded_operation : Hash.t;
  recorded_arguments : (int * field) list;
  recorded_response : recorded_response option;
}

and recorded_response = Response of field | No_response

(* a field the policy excludes is never built *)
let recorded policy execution =
  List.filter_map
    (fun event ->
      match Observation_policy.rule_for policy event.operation with
      | None -> None
      | Some rule ->
          let field = Observation_transcript.field_of_value policy in
          let positions =
            match rule.Observation_policy.arguments with
            | Observation_policy.All_arguments -> List.mapi (fun i _ -> i) event.arguments
            | Observation_policy.No_arguments -> []
            | Observation_policy.Selected_arguments positions -> positions
          in
          let argument position =
            ( position,
              match List.nth_opt event.arguments position with
              | Some value -> field value
              | None -> Observation_transcript.Missing )
          in
          Some
            {
              recorded_call = event.call;
              recorded_operation = event.operation;
              recorded_arguments = List.map argument positions;
              recorded_response =
                (match (rule.Observation_policy.result, event.response) with
                | Observation_policy.Ignore, _ -> None
                | Observation_policy.Compare, Answered value -> Some (Response (field value))
                | Observation_policy.Compare, Abandoned -> Some No_response);
            })
    execution.events

let add_field buffer keyword (field : field) =
  let add fmt = Printf.bprintf buffer fmt in
  match field with
  | Observation_transcript.Data bytes -> add "%s data %d\n%s\n" keyword (String.length bytes) bytes
  | Observation_transcript.Truncated { total; prefix } ->
      add "%s truncated %d %d\n%s\n" keyword total (String.length prefix) prefix
  | Observation_transcript.Unsupported kind -> add "%s unsupported %s\n" keyword kind
  | Observation_transcript.Failure code -> add "%s failure %s\n" keyword code
  | Observation_transcript.Missing -> add "%s missing\n" keyword
  | Observation_transcript.Unfinished -> add "%s unfinished\n" keyword

let cap_name = function
  | Executions -> "executions"
  | Events -> "events"
  | Bytes -> "bytes"
  | Fuel _ -> "fuel"

let leaf_name = function
  | Returned _ -> "returned"
  | Stopped -> "stopped"
  | Failed error -> "failed code=" ^ failure_code error
  | Excluded -> "excluded"

let serialize policy tree =
  let buffer = Buffer.create 1024 in
  let add fmt = Printf.bprintf buffer fmt in
  let field = Observation_transcript.field_of_value policy in
  add "%s\n" format;
  add "policy %s\n" (Hash.to_hex (Observation_policy.identity policy));
  (match tree.status with
  | Complete -> add "status complete\n"
  | Capped cap -> add "status capped %s\n" (cap_name cap));
  add "executions %d\n" (List.length tree.executions);
  List.iteri
    (fun number execution ->
      add "execution %d %s%s\n" number (leaf_name execution.leaf)
        (if execution.unidentified then " unidentified-branch" else "");
      List.iter
        (fun choice ->
          add "choice %d\n%s\noccurrence %d index %d of %d asked-by %s\n"
            (String.length choice.site) choice.site choice.occurrence choice.index
            (List.length choice.outcomes)
            (match choice.asked_by with Some call -> string_of_int call | None -> "none");
          add_field buffer "outcome" (field choice.outcome))
        execution.choices;
      List.iter
        (fun event ->
          add "call %d %s\n" event.recorded_call (Hash.to_hex event.recorded_operation);
          List.iter
            (fun (position, value) ->
              add_field buffer (Printf.sprintf "argument %d" position) value)
            event.recorded_arguments;
          match event.recorded_response with
          | Some (Response value) -> add_field buffer "response" value
          | Some No_response -> add "response abandoned\n"
          | None -> ())
        (recorded policy execution);
      match execution.leaf with
      | Returned value when Observation_policy.result policy = Observation_policy.Compare ->
          add_field buffer "value" (field value)
      | Returned _ | Stopped | Failed _ | Excluded -> ())
    tree.executions;
  Buffer.contents buffer
