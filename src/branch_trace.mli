(** Bounded exploration that records what each execution did at the model boundary (TRACE.2,
    docs/designs/observable-branches.md §3, §4, §6, §7).

    [explore] runs [world(entry)] and drives every [explore.branch] choice from the evaluator root,
    resuming the captured continuation once per outcome, depth first in list order. Each execution
    keeps its own record: its choices, the operations of the entry call that the model answered,
    with their responses, and how it ended. Sibling executions share only their common prefix.

    Values are held as {!Observation.value} data: a secret, closure or other executable value is an
    opaque marker and its bytes are never held. What a caller may show or store is decided by an
    observation policy ({!recorded}, {!serialize}). *)

type choice = {
  site : string;
  occurrence : int;  (** from 1, among this execution's choices with the same site *)
  index : int;  (** the outcome taken *)
  outcome : Observation.value;
  outcomes : Observation.value list;
  asked_by : int option;
      (** the most recent call still unanswered when the choice was made, if any *)
}

type response =
  | Answered of Observation.value  (** the value the call's continuation was invoked with *)
  | Abandoned  (** the execution ended with the call unanswered *)

type event = {
  call : int;  (** position in the execution, from 0 *)
  operation : Hash.t;
  name : string;  (** display only *)
  effect_ : string;  (** the name of the operation's effect; display only *)
  arguments : Observation.value list;
  response : response;
}

type leaf =
  | Returned of Observation.value  (** the entry call returned this value *)
  | Stopped  (** the execution ended normally and the entry call never returned *)
  | Failed of Runtime_err.t
  | Excluded  (** a choice had no outcomes *)

type execution = {
  choices : choice list;
  events : event list;  (** in the order the execution performed them *)
  leaf : leaf;
  value : Value.t option;
      (** the runtime value a [Returned] leaf's data was projected from, for a caller that hands it
          back to the program *)
  result : Value.t option;
      (** what the world itself returned, for a [Returned] or [Stopped] leaf: the entry call's value
          as the model's own [return] clause left it, or whatever the model returned without
          resuming. It is the model's state, not an observation: it is not serialized *)
  unidentified : bool;
      (** the execution has no single trace: a call's continuation was invoked twice in it, or an
          exploration the model ran itself continued the entry call down more than one path *)
}

type cap =
  | Executions
  | Events  (** an execution performed more calls than the event limit *)
  | Bytes
  | Fuel of Runtime_err.t

type status = Complete | Capped of cap

type tree = { executions : execution list; status : status }
(** A capped tree keeps the executions it finished before the limit, in traversal order. A tree
    whose search ends exactly at the execution limit is complete. *)

type limits = { max_executions : int; max_events : int; max_bytes : int }
(** [max_bytes] bounds a weight ({!Observation.weight}): 64 for every node of a recorded value plus
    the bytes of its text and constructor names. A quoted code value is recorded as the opaque
    marker [code], never as its form. An execution weighs its arguments and responses, each of its
    choices (64, the site, and every outcome offered) and its returned value. The limit applies to
    one execution, checked before each value is copied, and to the sum over all executions. *)

val default_limits : limits
(** 10,000 executions, 1,000 calls per execution, 128 MiB of recorded data. *)

type decision =
  | Every  (** explore each outcome *)
  | Take of int  (** only this outcome *)
  | Refuse of string  (** stop the whole exploration with this cause *)

type chooser = site:string -> occurrence:int -> outcomes:Observation.value list -> decision

val enumerate : chooser

val explore :
  ?limits:limits ->
  ?chooser:chooser ->
  ?emit:(execution -> unit) ->
  ?hidden:(effect_:string -> name:string -> int option -> bool) ->
  ?on_branch:(unit -> unit) ->
  Eval.ctx ->
  world:Value.t ->
  body:Value.t ->
  (tree, Runtime_err.t) result
(** [explore ctx ~world ~body] explores [world(entry)], where [entry] calls the thunk [body];
    [on_branch] runs each time it takes over a continuation at an [explore.branch]. A runtime
    failure ends its own execution ([Failed]); the others still run. Running out of fuel caps the
    tree. [Error] when the prelude has no [explore.branch], when the chooser refused, or when the
    call of [world] is not a valid initial state.

    With [emit], each finished execution is handed to it, in traversal order, instead of being kept:
    the returned tree's list is empty and the caller holds only what it keeps. [max_bytes] still
    bounds the weight of what was recorded. [hidden ~effect_ ~name field] names fields that are not
    recorded: an argument position, or [None] for the response. A hidden field is never projected
    from the program's value; the record holds the opaque marker [withheld] (rendered [<withheld>])
    in its place. Rule 2 of the design compares arguments in full, so a comparison explores with
    nothing hidden and applies its policy when it writes. *)

val label : choice -> string
(** [site=index], the path label [explore.all] gives the same choice. *)

val failure_code : Runtime_err.t -> string
val leaf_name : leaf -> string
val cap_name : cap -> string

(** {2 Under a policy} *)

type field = Observation_transcript.field

type recorded_event = {
  recorded_call : int;
  recorded_operation : Hash.t;
  recorded_arguments : (int * field) list;  (** the positions the policy compares *)
  recorded_response : recorded_response option;  (** [None]: the policy ignores the response *)
}

and recorded_response = Response of field | No_response

val recorded : Observation_policy.t -> execution -> recorded_event list
(** [recorded policy execution] is the execution's trace as [policy] records it: an operation the
    policy does not observe is left out, and a field it does not compare is never built. *)

val format : string
(** ["exploration-trace-v1"] *)

val serialize : Observation_policy.t -> tree -> string
(** [serialize policy tree] is the tree's [exploration-trace-v1] bytes under [policy]: the same tree
    and policy give the same bytes. Arguments, responses, values and choice outcomes use the data-v1
    rendering within the policy's byte limit. Choice sites are the model's own text and are written
    in full; no policy rule hides a site or an outcome. *)
