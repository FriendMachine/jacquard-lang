(** Guarded CPS evaluator API. Context storage, validation caches, and unchecked machine drivers are
    intentionally abstract. *)

type ctx
(** Evaluator configuration and mutable runtime caches. The representation is sealed so clients
    cannot forge memo trust or mutate recovery-validation state. *)

val make_ctx : Store.t -> ctx
(** [make_ctx store] creates an evaluator over [store] with empty native registrations and caches.
*)

val store : ctx -> Store.t
(** [store ctx] returns the backing store used for declaration and name lookup. *)

val code_resolver : ctx -> (Kernel.expr -> (Kernel.expr, Diag.t list) result) option
val term_guard : ctx -> (Hash.t -> bool) option

val set_term_guard : ctx -> (Hash.t -> bool) -> unit
(** [set_term_guard ctx admits] restricts the term identities a builtin may run from a hash carried
    in a runtime value (a posterior model reference) to those [admits] accepts (TYPE.1). Project and
    bundle runs admit prelude terms and terms some context in the graph exports. *)

val set_code_resolver : ctx -> (Kernel.expr -> (Kernel.expr, Diag.t list) result) -> unit
(** [set_code_resolver ctx resolve] makes [eval-code] resolve every payload with [resolve] instead
    of the store's public names, so a caller that restricts what client code may name (a project's
    visibility) applies the same restriction to dynamic code. *)

val fresh_audit_run_id : ctx -> Hash.t
(** [fresh_audit_run_id ctx] mints a deterministic identity in [ctx]'s private Audit owner
    namespace. It is exposed only to trusted prelude wiring. *)

val with_scheduler_task_run :
  Task_capability.t -> ctx -> run:Concurrency_owner.t -> scope_path:int list -> (unit -> 'a) -> 'a
(** Runtime-private bridge binding Task validation to one fresh scheduler run and exact scope. The
    unforgeable first argument keeps run selection out of the public OCaml construction surface. *)

val validate_task_value :
  ctx -> scope_path:int list -> Value.t -> (Concurrency_contract.task_id, Diag.t list) result
(** [validate_task_value ctx ~scope_path value] accepts a Task only in its creating evaluator run
    and exact structured scope. Malformed, non-Task, stale, or foreign values return E0907. *)

val validate_channel_value :
  ctx -> scope_path:int list -> Value.t -> (Channel_contract.channel_id, Diag.t list) result
(** [validate_channel_value] accepts only an opaque ChannelHandle from the current evaluator run and
    exact structured scope. This is a structural carrier check and does not claim registry liveness;
    every routed Channel operation additionally performs the scheduler-owned live-registry lookup.
    Other values and foreign, parent, child, or sibling handles return E0907 without exposing
    channel state. *)

val reject_task_escape : ctx -> scope_path:int list -> Value.t -> (unit, Diag.t list) result
(** [reject_task_escape ctx ~scope_path value] scans the complete reachable runtime-value graph and
    rejects with E0907 when a Task or ChannelHandle created in [scope_path] or one of its
    descendants is reachable. Tuples, constructors, closure cells, resumptions, and cyclic
    environments are handled. Scoped handles owned by an enclosing scope remain valid. *)

val register_builtin : ctx -> Hash.t -> Value.t -> unit
(** [register_builtin ctx hash value] installs a native implementation for a term. Recovery-marked
    values are rejected with the evaluator's runtime exception; custom callbacks are guarded before
    and after every invocation. A registered native must tick {!Fuel_meter} for the work it does and
    charge its own allocation through {!Alloc_meter} (alloc-v1, docs/designs/allocation-limits.md
    §7): the evaluator charges only what it builds itself. *)

val charge_driver_alloc : ctx -> int -> unit
(** [charge_driver_alloc ctx cells] charges [cells] of alloc-v1 allocation that a driver makes
    between runs (say, retaining a finished run's result). Running out exhausts the invocation; the
    next run, or the driver's own exhaustion check, reports E0921. *)

val charge_native_alloc : ctx -> int -> unit
(** [charge_native_alloc ctx cells] charges [cells] from inside a native, before it builds them;
    running out raises E0921 in the run that called the native. *)

val alloc_remaining : unit -> int option
(** [alloc_remaining ()] is the number of cells the innermost bounded invocation can still allocate,
    or [None] without a budget. *)

val text_read_limit : unit -> int option
(** [text_read_limit ()] is the length in bytes of the largest text the remaining allocation
    allowance admits (alloc-v1: one cell plus one per started 8 bytes), or [None] without a budget.
    A root handler reading external text of unknown length reads at most one byte more. *)

val admit_text : ctx -> bytes:int -> (unit, Runtime_err.t) result
(** [admit_text ctx ~bytes] checks, before a root handler reads (or keeps) external text of [bytes]
    bytes, that the remaining allowance admits it. If not, it exhausts the invocation and returns
    E0921, which the handler returns. It charges nothing: the text is charged with the result. *)

val reserve_alloc : ctx -> int -> (unit, Runtime_err.t) result
(** [reserve_alloc ctx cells] charges [cells] a root handler is about to build; running out exhausts
    the invocation and returns E0921, which the handler returns. *)

val retain : ?count:int -> ctx -> Retain_meter.registry -> (unit, Runtime_err.t) result
(** [retain ?count ctx registry] retains [count] registry entries (default 1: a task, a channel, or
    an enumeration's pending entries) for a driver. Past the ceiling none is retained, the request
    is refused with E0921 and the ceiling stays reached; a driver releases what it retained with
    {!release_retained} when the entries' scope is torn down. *)

val release_retained : Retain_meter.registry -> int -> unit
(** [release_retained registry n] releases [n] entries retained with {!retain}. *)

val with_rendered : ctx -> exceeded:(Runtime_err.t -> 'a) -> (unit -> 'a) -> 'a
(** [with_rendered ctx ~exceeded body] counts every value and code rendering [body] makes against
    the allocation budget as its text grows. A rendering that cannot fit stops, exhausts the
    invocation and returns [exceeded] applied to E0921; otherwise the text's cells are charged when
    [body] ends. *)

val trusted_builtin_names : ctx -> string list
(** [trusted_builtin_names ctx] lists the names of the trusted natives installed on [ctx], sorted.
*)

val register_root_handler :
  ?alloc:Native_alloc.root ->
  ctx ->
  Hash.t ->
  (Value.t list -> (Value.t, Runtime_err.t) result) ->
  unit
(** [register_root_handler ?alloc ctx op handler] installs an explicitly granted root operation
    handler. Its arguments, continuation mutation, and result are guarded at dispatch; callback
    failures are returned as runtime errors. Under an allocation budget its result is charged by
    [alloc] when it returns: by default ([New_nodes]) every node not already in its arguments;
    [Evaluated] for a handler that runs code, whose result the evaluator has charged, or that
    charges what it builds itself ({!reserve_alloc}). *)

val with_named_choices : ctx -> Hash.t option -> (unit -> 'a) -> 'a
(** [with_named_choices ctx named f] runs [f] with [named] as the [dist.named] member identity
    (EXP.2): while an observer is installed, the [sample] that a [dist.named(label, d)] body
    performs is tagged with [label] ([Observation.Operation.choice]) and sited at that application
    when the evaluator knows its span, else at the [sample] in the prelude body (an application by a
    host or native caller). No other operation is tagged, even after a failed or exhausted
    application. Values, fuel and control flow are unchanged; [None] (the default) disables tagging.
*)

val with_observer : ctx -> (Observation.event -> unit) -> (unit -> 'a) -> 'a
(** [with_observer ctx on_event f] delivers the typed root events of [ctx] (RF.3,
    docs/observation-boundary.md) to [on_event] for the dynamic extent of [f], in evaluation order:
    an [Operation] when an operation reaches the root (before a root handler runs or a driver
    captures it), an [Output] when a trusted adapter accepts bytes, and a [Result] when a granted
    root handler returns. The innermost observer receives events; the previous one is restored on
    every exit, and {!with_invocation} restores it at teardown. While [on_event] runs, [ctx] refuses
    to evaluate ([Eval_error]): a callback cannot run code, dispatch an operation, or resume a
    continuation; {!register_root_handler}, {!register_builtin}, {!set_code_resolver},
    {!fresh_validated_state} and {!fresh_audit_run_id} raise [Invalid_argument], so observing never
    adds authority or changes dispatch. Arguments and results arrive as immutable data projections
    ({!Observation.value}) with secrets and executable values opaque. An exception from [on_event]
    propagates, except that fuel exhaustion and an internal evaluator refusal become failures of the
    observed run (it fails closed). *)

val with_root_observer :
  ctx -> on_operation:(Hash.t -> unit) -> on_output:(Hash.t -> string -> unit) -> (unit -> 'a) -> 'a
(** [with_root_observer ctx ~on_operation ~on_output f] is {!with_observer} projected to the
    [run-transcript-v1] view: operation identities and trusted output bytes; [Result] events are not
    delivered. It installs an observation hook only for the dynamic extent of [f]. [on_operation]
    runs exactly when an operation has crossed every language handler and reached the root;
    [on_output] is reserved for trusted root adapters and receives their explicit operation hash.
    The prior observer is restored even if [f] raises. Observers do not participate in handler
    selection or scheduling; exceptions from [f] or either callback propagate unchanged. *)

val note_root_output : ctx -> operation:Hash.t -> string -> unit
(** [note_root_output ctx ~operation bytes] attaches bytes accepted by a trusted root adapter to its
    explicit operation identity, if an observer is active. It must not be used by untrusted or
    language-level handlers. Output is attributed to the root call whose handler is running (outside
    any, it is a call of its own). Nothing is observed without an observer; an observer callback
    exception propagates unchanged. *)

(** {1 Invocations (RF.2)}

    A [ctx] is reusable program configuration: the store, wired builtins, the memo and validation
    caches, and the owner of affine Once resumptions, all of which stay valid across evaluations of
    the same program (memoized values may hold resumptions, so their owner is evaluator-lifetime; a
    resumption from another evaluator is refused with E0907, and a caller that needs fresh ownership
    uses a fresh [ctx], as [relate] and the host worker do). Everything one evaluation owns belongs
    to an {e invocation}: the granted root handlers (and the sinks, RNG, and caches their closures
    hold), the root observer, the coverage flag, and teardown work. Scheduler runs, structured
    scopes, and schedule traces are already created and closed per scheduled run by the drivers
    (stale Task and Channel handles are refused per run); future resource budgets belong to the
    invocation.

    Inventory of the remaining mutable driver state and its lifetime:
    - [Scheduler_core] task entries (lifecycle, suspension, result, waiters, cancellation request,
      retained resumption): created per scheduled run, discarded when that run closes.
    - [Schedule_control] recording and replay cursors (remaining events, fork flag, current
      operation, recorded creations and events): one per scheduled run's trace.
    - [Infer_dist]: each driver call keeps its leaves, runs, weights, and per-run RNG in locals; the
      module-level [branch_counter] is instrumentation reset at the start of every enumeration and
      describes only the most recent call.
    - [Host_worker]: the protocol session, request ordinals, and the one retained continuation live
      for one worker process, which serves exactly one invocation. *)

type invocation
(** One evaluation extent over a [ctx]. Abstract: it grants nothing and exposes no continuation. *)

val with_invocation :
  ?coverage:bool ->
  ?fuel:int ->
  ?alloc:int ->
  ?max_tasks:int ->
  ?max_channels:int ->
  ?max_frontier:int ->
  ctx ->
  (invocation -> 'a) ->
  'a
(** [with_invocation ctx body] runs [body] as one invocation: grants installed during [body] scoped
    to it, the coverage flag set to [coverage] when given, and the coverage flag and root handlers
    restored on every exit (the root observer is restored too, defensively: the public API only sets
    it through the self-restoring {!with_root_observer}). Teardown callbacks run exactly once, most
    recent first, after [body] returns or raises. [body]'s exception wins and is re-raised with its
    backtrace; otherwise the first teardown exception is re-raised after every callback has run.
    Invocations do not nest: [Invalid_argument] if one is active.

    With [fuel], every evaluation on [ctx] during [body] shares one {!fuel_model} budget of that
    many units (RT.1, docs/computation-fuel.md): nested runs, native re-entry, multi-shot
    resumptions, inference branches, and scheduled tasks all debit the same allowance. The debit
    that would pass the budget is refused with [Runtime_err.Fuel_exhausted] (E0919), and from then
    on every transition or terminal in the invocation fails the same way, so no later evaluation can
    turn exhaustion into a value. Without [fuel] the invocation is unbounded and behaves as before.
    A negative [fuel] is [Invalid_argument].

    [max_tasks] and [max_channels] are registry ceilings (RT.2 §4,
    docs/designs/allocation-limits.md): at most that many tasks retained (spawned, or a nested
    scope's body, until its scope is torn down) and channels open at once, across every scheduler
    and scope of the invocation, within any ceiling of an enclosing invocation. [max_frontier]
    bounds an exact enumeration's pending entries: the support entries not yet explored at every
    level of its depth-first search. The entry that would pass one is refused with
    [Runtime_err.Ceiling_reached] (E0921), sticky like an exhausted allocation budget. Every entry
    is released when the invocation ends, however it ends. A negative ceiling is [Invalid_argument].
*)

val fuel_model : string
(** ["fuel-v1"]: the identity of the cost model below. Any change to what a unit pays for is a new
    model name, so recorded budgets and cache keys never compare across models.

    fuel-v1 charges, before the work it pays for: one unit per evaluator machine state visited (the
    terminal state included); for an operation, one unit per continuation frame walked to reach its
    handler or the root; for a resumption, one unit per captured frame reinstalled; for a native
    builtin or granted root handler, [text bytes / 64] units over its direct arguments and again
    over its result; and for rendering, printing, or comparing a value or code form anywhere in the
    invocation (a native, a driver, the evaluator), [nodes and text bytes walked / 64] units,
    charged as the walk proceeds by {!Fuel_meter}. A memoized top-level term charges its isolated
    sub-run's cost the first time an invocation reaches it, whether or not the memo was already
    warm. *)

val with_fuel_scope : ctx -> fuel:int -> (unit -> 'a) -> 'a * bool * int
(** [with_fuel_scope ctx ~fuel body] runs [body] inside the active invocation under a per-branch cap
    of [fuel] units (docs/computation-fuel.md §1, §4): the cap still draws on the invocation's
    aggregate, so it only lowers what [body] may spend. It returns [body]'s result, whether the cap
    (or the aggregate) ran out while [body] ran, and the units [body] used. Running out of the cap
    is [body]'s outcome: the enclosing invocation keeps its remaining allowance unless the cap
    reached it. [body] runs in its own memo epoch, so memoized terms are charged as if it ran alone
    and its cost does not depend on earlier scopes. A [Fuel_meter.Exceeded] escaping [body]
    propagates after the cap is restored. [Invalid_argument] without an active invocation or for a
    negative [fuel]. It is {!with_scope} with only a fuel cap; the flag reports fuel exhaustion
    only. *)

type scope_report = {
  exhaustion : Runtime_err.t option;
      (** the budget that ran out while the body ran: fuel (E0919), then allocation, then a registry
          ceiling (both E0921) *)
  fuel_used : int;  (** {!fuel_model} units the body charged *)
  alloc_used : int;  (** {!alloc_model} cells the body charged *)
}

val with_scope :
  ctx ->
  ?fuel:int ->
  ?alloc:int ->
  ?max_tasks:int ->
  ?max_channels:int ->
  ?max_frontier:int ->
  (unit -> 'a) ->
  'a * scope_report
(** [with_scope ctx ?fuel ?alloc ?max_tasks ?max_channels ?max_frontier body] runs [body] inside the
    active invocation under per-branch caps of [fuel] units, [alloc] cells and the registry ceilings
    (docs/computation-fuel.md §4, docs/designs/allocation-limits.md §4, §6). Each cap draws on the
    invocation's aggregate, so it only lowers what [body] may spend; running out of a cap is
    [body]'s outcome, reported in the [scope_report], and the enclosing invocation keeps its
    remaining allowance unless the cap reached it. A budget without a cap is still checked against
    the invocation's own. [body] runs in its own memo epoch, as for {!with_fuel_scope}. A
    [Fuel_meter.Exceeded] escaping [body] propagates after the caps are restored. [Invalid_argument]
    without an active invocation or for a negative cap. *)

val fuel_used : invocation -> int
(** [fuel_used invocation] is the number of {!fuel_model} units charged so far in [invocation]. *)

val fuel_exhausted : ctx -> bool
(** [fuel_exhausted ctx] holds once the active bounded invocation has run out of fuel. Drivers use
    it to recognise exhaustion however a native or nested driver wrapped the error. *)

val fuel_error : ctx -> Runtime_err.t
(** [fuel_error ctx] is the E0919 error for the active invocation's budget, for a driver that
    catches {!Fuel_meter.Exceeded} from a value walk outside any run. *)

val exhaustion : ctx -> Runtime_err.t option
(** [exhaustion ctx] is the error for whichever budget of the active bounded invocation has run out,
    fuel (E0919) before allocation (E0921), or [None]. Drivers use it to recognise exhaustion
    however a native or nested driver wrapped the error: either makes the run incomplete. *)

val exhausted : ctx -> bool
(** [exhausted ctx] holds when {!exhaustion} is [Some _]. *)

val fuel_budget : invocation -> int option
(** [fuel_budget invocation] is the budget [invocation] was started with, if bounded. *)

val alloc_model : string
(** ["alloc-v1"] (RT.2, docs/designs/allocation-limits.md): logical allocation in cells. Slice 1
    charges, before the transition that allocates: a closure 1; a tuple or constructor value 1 plus
    one per field (a nullary one 1); a quote 1, or one per node of the code value a spliced quote
    builds; each environment binding a pattern makes 1; capturing a continuation 1 per captured
    frame; resuming one 1 per reinstalled frame, including resumptions a driver makes. Every charge
    is enforced when made, and exhaustion is checked at every machine state and on every native's
    return. A memoized term's cells are charged once per invocation: a warm hit replays its recorded
    cells per segment after that segment's fuel. When one budget runs out, a warm and a cold run end
    with the same outcome and the same count on that budget; the other budget's count may differ by
    one segment's charges. When both run out inside one memoized term's first evaluation, they may
    report different codes and counts; both are incomplete. [with_invocation ~alloc] bounds an
    invocation like [~fuel] does: a nested invocation stays within the outer allowance, exhaustion
    is sticky, and running out is the incomplete outcome E0921, never a value. A top-level
    invocation counts from zero, so an earlier unbounded run never shrinks its allowance; an
    allowance nested so deep in a near-full count that it would reach the largest integer fails
    closed. *)

val alloc_used : invocation -> int
(** [alloc_used invocation] is the number of {!alloc_model} cells charged so far in [invocation]. *)

val alloc_budget : invocation -> int option
(** [alloc_budget invocation] is the allocation budget [invocation] was started with, if bounded. *)

val on_teardown : invocation -> (unit -> unit) -> unit
(** [on_teardown invocation callback] registers exactly-once cleanup. [Invalid_argument] after the
    invocation has ended. *)

val invocation_active : ctx -> bool
(** [invocation_active ctx] holds while a {!with_invocation} body runs on [ctx]. *)

val set_coverage_tracking : ctx -> bool -> unit
(** [set_coverage_tracking ctx enabled] enables or disables term-reference coverage bookkeeping. *)

(** {2 Exploration evidence (WARP.1, TEST.4)} *)

type exploration_status = Exploring | Explored_complete | Explored_capped | Explored_abandoned

type exploration = {
  xid : int;
  xlimit : int option;
  mutable xcompleted : int;
  mutable xpruned : int option;  (** [None]: the driver does not count pruned paths *)
  mutable xstatus : exploration_status;
  mutable xat : Value.t option;
      (** the choice path of the execution running now, newest choice first (a list of text) *)
  mutable xfailing : Value.t option;
      (** the path at the first failed check made while this exploration was open *)
  mutable xresumed_outside : bool;
      (** An enclosing driver or a reused handler continuation resumed this exploration. *)
}
(** One exploration's evidence, as the prelude's [explore.*] combinators report it. *)

val begin_exploration : ?driver:bool -> ctx -> limit:int option -> int
(** [begin_exploration ctx ~limit] opens one exploration and returns its id. [driver:true] registers
    the prelude's immediately following handler as its boundary. *)

val resumed_explorations : ctx -> int
(** Count finished explorations resumed externally, including reads of dependent values. *)

val exploration_at : ctx -> int -> Value.t -> unit
(** [exploration_at ctx id path] records the choice path of the execution about to resume. *)

val exploration_completed : ctx -> int -> unit
(** [exploration_completed ctx id] counts one completed execution of [id]. *)

val exploration_pruned : ctx -> int -> unit
(** [exploration_pruned ctx id] counts one path of [id] ended by an empty outcome list. *)

val finish_exploration : ctx -> int -> executions:int -> complete:bool -> unit
(** [finish_exploration ctx id ~executions ~complete] ends [id]: complete, or stopped at its limit.
*)

val exploration_resumes : ctx -> int -> unit
(** [exploration_resumes ctx id] says that [id]'s driver takes over a continuation now: each
    exploration begun after [id] and still exploring is marked resumed from outside. *)

val finish_counted_exploration : ctx -> int -> executions:int -> complete:bool -> unit
(** [finish_counted_exploration ctx id ~executions ~complete] ends [id], begun by a native driver
    that counts its own executions and no pruned paths. *)

val exploration_check_failed : ctx -> unit
(** [exploration_check_failed ctx] records the current path in every open exploration that has no
    failing path yet; a check just failed. *)

val capped_explorations : ctx -> int
(** [capped_explorations ctx] counts the explorations that stopped at their limit during the run of
    [ctx], including ones whose failure a program caught. *)

val empty_explorations : ctx -> int
(** [empty_explorations ctx] counts the explorations that completed no execution in this run. *)

val abandoned_explorations : ctx -> int
(** [abandoned_explorations ctx] counts the explorations begun and never finished in this run (an
    effect escaped them), plus one per read of a top-level value whose computation saw one. *)

val with_fresh_exploration : ctx -> (unit -> 'a) -> 'a * exploration list
(** [with_fresh_exploration ctx f] runs [f] in a fresh exploration scope and returns the
    explorations begun in it, oldest first; each still open when [f] returns is judged abandoned.
    The enclosing scope is restored, unchanged, even when [f] raises. *)

(** {2 The model boundary (TRACE.2, docs/designs/observable-branches.md §4)} *)

type boundary_call = {
  bcall : int;  (** position in the execution, from 0 *)
  boperation : Hash.t;
  bname : string;
  beffect : string;  (** the name of the operation's effect *)
  barguments : Observation.value list;
  bwithheld_response : bool;  (** the response is not to be recorded *)
}
(** One operation of the entry call that reached a handler of the model around it. *)

type boundary_state = {
  bcalls_rev : boundary_call list;  (** most recent first *)
  bresponses : (int * Observation.value) list;
      (** the value each answered call's continuation was invoked with *)
  bpending : (Value.frame list * int) list;  (** unanswered calls, most recent first *)
  banswered : (Value.frame list * int) list;
  bdoubled : bool;  (** a call was answered twice in this execution *)
  bterminal : Value.t option;  (** what the entry call returned, if it has *)
  bcount : int;
  boverflow : bool;  (** a call beyond the event limit was not recorded *)
  bsize : int;
      (** the weight ({!Observation.weight}) of what this execution has recorded so far; a driver
          adds what it records itself *)
  boversize : bool;
      (** a field that would pass the size limit was not built: the marker [too-large] stands in *)
}
(** What one execution has done at the boundary so far. The record is immutable: a driver that
    resumes one captured continuation once per outcome saves it at the capture and restores it
    before each resumption, so sibling executions share only their common prefix. *)

val sized_projection : ctx -> limit:int -> Value.t -> (Observation.value * int) option
(** [sized_projection ctx ~limit value] is [value] projected to data with its weight, or [None],
    with nothing built, when the weight passes [limit]. What is built is charged to the allocation
    budget of the running invocation. *)

val with_boundary :
  ?hidden:(effect_:string -> name:string -> int option -> bool) ->
  ?max_size:int ->
  ctx ->
  max_events:int ->
  body:Value.t ->
  (Value.t -> 'a) ->
  'a
(** [with_boundary ctx ~max_events ~body f] runs [f entry] while the boundary around [entry] is
    recorded, restoring the enclosing boundary afterwards. [entry] is a thunk that calls the thunk
    [body] and records what it returns. While it runs, an operation performed inside the entry call
    that reaches a language handler installed around it is recorded once, with its arguments
    projected to data, and its response is recorded when its continuation is invoked. An operation
    the entry call handles itself, one a model's clause performs, and one that reaches the evaluator
    root are not recorded. At most [max_events] calls are recorded per execution. A field is counted
    before it is projected ({!Observation.size_within}): one that would take the execution's
    recorded weight past [max_size] is not built, and every field built is charged to the allocation
    budget. With no boundary installed the evaluator does none of this. *)

val returning_machine_built : ctx -> Value.t -> Value.t
(** [returning_machine_built ctx value] is [value], marked as the result the reviewed internal
    builtin now running is about to return, so that it is not scanned again on return. The scan's
    tables key containers by a shallow fingerprint, and a result of thousands of similar records
    (one per explored execution) makes them quadratic. The caller asserts the result is a fresh tree
    of constructors and tuples whose leaves are integers, text, or values this evaluator itself
    produced in a run it has already guarded. Only a reviewed internal builtin's return honours the
    mark, and only for this exact value: an unreviewed host callback cannot use it. *)

val boundary_state : ctx -> boundary_state
(** The current execution's record; empty when no boundary is installed. *)

val set_boundary_state : ctx -> boundary_state -> unit
(** Restore a record saved earlier in this boundary. *)

val enclosing_boundary_states : ctx -> boundary_state list
(** The states of the boundaries around the innermost one, nearest first: what the explorations this
    one runs inside have recorded so far. Compare with [==]. *)

val refuse_enclosing_changed_since : ctx -> boundary_state list -> unit
(** Marks every enclosing boundary whose state is no longer the given one as having no single
    reading ([bdoubled]): its exploration then refuses the execution. The list is an earlier result
    of {!enclosing_boundary_states} under the same boundaries. *)

val with_fresh_coverage : ctx -> (unit -> 'a) -> 'a * Hash.t list
(** [with_fresh_coverage ctx f] runs [f] with isolated coverage, merges it into the enclosing set,
    restores the enclosing set even if [f] raises, and returns [f]'s result plus covered hashes. *)

val match_pat : Value.t -> Kernel.pat -> Value.env -> Value.env option
(** [match_pat value pattern env] returns [env] extended with fresh binding cells when the resolved
    pattern matches, or [None] on an ordinary mismatch. An unresolved constructor pattern raises the
    evaluator's internal runtime exception. *)

type state =
  | SEval of Value.scope * Kernel.expr * Value.kont
  | SApply of Value.t * Value.kont
      (** Explicit evaluator machine state. Constructors remain public for inference and handler
          drivers; all public runners validate reachable recovery markers before execution. *)

val run_expr : ctx -> Kernel.expr -> (Value.t, Runtime_err.t) result
(** [run_expr ctx expression] validates and evaluates a resolved expression. Language/runtime
    failures are returned; malformed store invariants may raise an internal [Bug_*] exception. *)

type captured_kont
(** A mode-aware root continuation. Multi captures are reusable by {!resume_captured_state}; Once
    captures retain one shared affine budget. Captures are bound to their originating evaluator
    context. The representation is sealed so a Once capture cannot be converted back into raw
    frames. *)

val note_property_sample : ctx -> captured_kont -> unit
(** Marks explorations crossed by a property driver's sample continuation. *)

type capture =
  | CValue of Value.t
  | COp of { op : Hash.t; name : string; args : Value.t list; kont : captured_kont }
      (** A terminal value or an unhandled root operation with its mode-aware continuation. *)

val run_state_capturing : ?driver_ops:Hash.t list -> ctx -> state -> (capture, Runtime_err.t) result
(** [run_state_capturing ?driver_ops ctx state] validates [state], then runs to a value or the first
    unhandled root operation. An operation in [driver_ops] (an inference driver's own operations;
    default none) is captured before any root handler registered for it, so a root grant never
    answers it during this run; other granted operations still run their root handlers. Every
    capture assigns the set for its own duration and restores the outer one, so nested drivers
    compose and a capture without [driver_ops] owns none. Runtime failures are returned. *)

val resume_captured_state : ctx -> captured_kont -> Value.t -> (state, Runtime_err.t) result
(** [resume_captured_state ctx kont value] validates [value] and constructs a resumed state. A Multi
    capture may be resumed repeatedly; a second use of a Once capture returns E0906. Resuming under
    a context other than the capturing context returns E0907 before consuming a Once budget. *)

type once_capture =
  | OCValue of Value.t
  | OCOp of { call : int; op : Hash.t; name : string; args : Value.t list; resume : Value.t }
      (** A terminal value or root operation whose actual continuation is already sealed as one
          opaque, originating-context-bound once-resumption instance. [call] is the correlation id
          of the operation's observation event; pass it to {!dispatch_root_operation}. *)

val run_state_capturing_once : ctx -> state -> (once_capture, Runtime_err.t) result
(** [run_state_capturing_once ctx state] validates and runs [state]. A captured root continuation is
    sealed before it crosses the API, preventing clients from extracting frames and minting another
    budget for the same captured instance. Calling its resume value under another context returns
    E0907 before consuming the Once budget. *)

val run_state_capturing_once_routed : ctx -> state -> (once_capture, Runtime_err.t) result
(** [run_state_capturing_once_routed] also captures operations with installed root handlers, so a
    deterministic scheduler can check cancellation before routing world work. *)

val dispatch_root_operation :
  call:int ->
  ctx ->
  resume:Value.t ->
  op:Hash.t ->
  name:string ->
  effect_:string ->
  Value.t list ->
  (Value.t, Runtime_err.t) result
(** [dispatch_root_operation] invokes an installed root handler after the scheduler boundary. The
    suspended affine resume is included in the same mutable-graph snapshot as the operation and
    arguments, so hostile callbacks cannot mutate its continuation graph unnoticed. Missing handlers
    return [Unhandled], and callback argument/result guards remain active. [call] is the captured
    operation's correlation id ({!once_capture}), so its observed [Result] and output pair with its
    [Operation]. *)

type validated_state
(** An unforgeable state accepted by the reusable inference driver and bound to the exact evaluator
    context that validated it. *)

type validated_captured_kont
(** An unforgeable, mode-aware continuation captured from a validated execution. *)

type validated_capture =
  | VCValue of Value.t
  | VCOp of { op : Hash.t; name : string; args : Value.t list; kont : validated_captured_kont }
      (** A terminal value or root operation produced from a validated state. *)

val enclosing_entry_running : ctx -> validated_captured_kont -> bool
(** Whether a continuation captured at the root holds the entry call of a boundary around the
    innermost one: resuming it more than once would run the rest of that call more than once. *)

val validate_state_once : ctx -> state -> (validated_state, Runtime_err.t) result
(** [validate_state_once ctx state] scans a complete initial state and snapshots its mutable runtime
    graph. Recovery markers and malformed runtime values are returned as errors. *)

val validate_state_unsnapshotted : ctx -> state -> (validated_state, Runtime_err.t) result
(** Validates like {!validate_state_once} and keeps no snapshot of the mutable graph: for a driver
    that runs the state once and branches only by resuming captured continuations.
    {!fresh_validated_state} restores nothing for such a state. *)

val fresh_validated_state : ctx -> validated_state -> validated_state
(** [fresh_validated_state ctx initial] restores the mutable graph captured by [validate_state_once]
    and evaluator-owned memo snapshots for one independent execution. Affine resumption consumption
    is deliberately monotonic and is never restored: reusing the same captured instance still fails.
    A resumed state has no initial cell snapshot and is returned unchanged. A foreign-context state
    is returned without restoring either graph and remains foreign for the guarded runner. *)

val run_validated_state_capturing :
  ?driver_ops:Hash.t list -> ctx -> validated_state -> (validated_capture, Runtime_err.t) result
(** [run_validated_state_capturing ?driver_ops ctx state] runs a sealed state without rescanning
    immutable syntax when [ctx] is its validating context; [driver_ops] is as for
    {!run_state_capturing}. Cross-context use returns E0907; memo/native results remain guarded and
    runtime failures are returned. *)

val resume_validated_state :
  ctx -> validated_captured_kont -> Value.t -> (validated_state, Runtime_err.t) result
(** [resume_validated_state ctx kont value] validates [value] and seals delivery to [kont]. Recovery
    markers, malformed values, and a context other than the capturing context are returned as
    runtime errors. *)

val resume_state : Value.frame list -> Value.t -> state
(** [resume_state kont value] constructs a guarded state that delivers [value] to [kont]. *)

val apply_state : ctx -> Value.t -> Value.t list -> state
(** [apply_state ctx fn args] constructs the initial state for a direct uncurried call. Invalid
    callable shape or arity raises the evaluator's internal runtime exception; runners return it. *)

val expr_state : Kernel.expr -> state
(** [expr_state expression] constructs an empty-scope initial state for [expression]. *)

val call : ctx -> Value.t -> Value.t list -> (Value.t, Runtime_err.t) result
(** [call ctx fn args] validates and invokes an already evaluated value. Arity, type, effect, and
    callback failures are returned as runtime errors. *)
