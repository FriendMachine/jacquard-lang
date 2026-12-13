(** Comparing two versions under one model, condition by condition (REV.4,
    docs/designs/observable-branches.md §5 to §8).

    Each version is explored into a {!Branch_trace.tree} under the same model. A condition is a
    compatible pair of executions, one from each tree: every choice identity [(site, occurrence)]
    both made has the same outcome in both. {!compare} lists those pairs in order, judges each with
    the design's verdict table, and says how much of the model's situations the pairs cover.

    The two trees need not have the same size or shape. Nothing here runs code except {!explore}. *)

(** {2 Exact shares} *)

module Share : sig
  type t
  (** A non-negative exact fraction in lowest terms. *)

  val zero : t
  val one : t

  val of_counts : int list -> t
  (** [of_counts [n1; n2; ...]] is [1 / (n1 * n2 * ...)]: the share of the situations in which each
      of those choices, with that many outcomes, took one given outcome. Counts are positive. *)

  val add_unit : t -> int list -> t
  (** [add_unit share counts] is [share + of_counts counts]. *)

  val remainder : t -> t
  (** [1 - share]; zero when the share is above one. *)

  val is_one : t -> bool
  val equal : t -> t -> bool

  val to_string : t -> string
  (** ["0"], ["1"], or ["n/d"] in lowest terms, in decimal. *)
end

(** {2 The request} *)

type side = Old | New

val side_name : side -> string

type condition = {
  site : string;
  occurrence : int;
  outcome : string;  (** the data-v1 rendering of the outcome taken *)
}
(** [when site= occurrence= outcome=]: limits an exception to pairs in which at least one execution
    made that choice and every execution that made it took that outcome. *)

type allowance =
  | Insert of { side : side; operation : Hash.t; condition : condition option }
      (** [allow insert]: where the two traces certainly differ, that side's events of the operation
          are removed and the traces compared again; traces that agree, or that a field that cannot
          be compared leaves undecided, are left as they are *)
  | Value of { old_value : string; new_value : string; condition : condition option }
      (** [allow value]: exactly that change of terminal value, both in data-v1 rendering *)

type scope = {
  skip : (Hash.t * int) list;
      (** [question operation= skip=]: argument positions the same-question rule does not read *)
  correlate : (Hash.t * int) list;
      (** [correlate operation= argument=]: events of the operation are grouped by that argument;
          order is compared inside a group and ignored between groups *)
  allow : allowance list;
}

val no_scope : scope

(** {2 Verdicts} *)

type kind = Decision | Effect | Failure

type verdict =
  | Agree
  | Allowed
  | Differ of kind
  | Failed
  | Excluded
  | Unmatched of [ `Ambiguous | `Excluded_one_side ]
  | Inconclusive of [ `Conflict | `Unsupported ]

val kind_name : kind -> string

val verdict_name : verdict -> string
(** The design's spelling: ["agree"], ["differ kind=decision"], ["unmatched reason=ambiguous"], ...
*)

type pair = {
  old_execution : int;  (** position in the old tree, from 0, in traversal order *)
  new_execution : int;
  share : Share.t;
      (** the product of [1/n] over the choices either execution made; an empty list of outcomes is
          not a choice an execution made *)
  verdict : verdict;
  used : int list;
      (** for an [Allowed] pair, the positions in [scope.allow] of the exceptions that accounted for
          a difference; empty otherwise *)
}

type status =
  | Complete  (** both trees complete and the pairs cover every situation *)
  | Incomplete  (** a tree was capped, or the pair limit was reached *)
  | Undetermined of [ `Conflict | `Unidentified_branch | `Not_deterministic ]
      (** the design's [inconclusive] case status: a choice identity with two outcome lists, an
          execution with no single trace, or complete trees whose shares do not sum to one *)
  | Sampled

val status_name : status -> string

type case = {
  old_tree : Branch_trace.tree;
  new_tree : Branch_trace.tree;
  pairs : pair list;  (** ordered by old execution, then new *)
  status : status;
  covered : Share.t option;
      (** the sum of the pairs' shares; [None] when a choice is conflicted, a tree has an
          unidentified branch, or conditions were sampled *)
  unexplored : (string * Share.t) list;
      (** what a limit left out, by [side]: ["old"] or ["new"] for a capped tree (one minus the
          shares of the executions it finished), ["pairs"] at the pair limit *)
  conflicted : (string * int) list;  (** choice identities whose outcome lists differ *)
  uses : int list;  (** for each entry of [scope.allow], the number of pairs that used it *)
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

val counts : case -> counts
(** The fields sum to the number of pairs. *)

val default_max_pairs : int
(** 100,000. *)

val compare :
  ?max_pairs:int ->
  policy:Observation_policy.t ->
  scope ->
  old_tree:Branch_trace.tree ->
  new_tree:Branch_trace.tree ->
  case
(** [compare ~policy scope ~old_tree ~new_tree] pairs and judges the two trees.

    The trees must have been explored with nothing hidden: the same-question rule compares every
    argument of the call a shared choice answers, in full and in memory, whatever [policy] keeps.
    Values and traces are compared as [policy] records them. A capped tree's finished executions are
    paired as they are: a difference among them stands, and the status is [Incomplete]. At
    [max_pairs] the first pairs in order are kept. When a tree has an unidentified branch no pair is
    judged. *)

val sample_chooser : seed:int -> world:int -> Branch_trace.chooser
(** The chooser of one sampled world: it answers choice [(site, occurrence)] from [seed], [world]
    and that identity alone, so both versions meet the same world whatever order they ask in. *)

val compare_sampled :
  policy:Observation_policy.t -> scope -> (Branch_trace.tree * Branch_trace.tree) list -> case
(** [compare_sampled ~policy scope worlds] judges at most one pair per sampled world, each given as
    the old and new tree explored under that world's {!sample_chooser}. The case's trees hold the
    worlds' executions in order, and a pair names its two executions by their positions there. A
    world is judged when each side gave exactly one execution with a single trace; any other world
    gives no pair, and the pairs of the other worlds stand. Status [Incomplete] when a world's tree
    was capped or does not hold exactly one execution, otherwise inconclusive when an execution has
    no single trace or the sites conflict, otherwise [Sampled]. *)

val witnesses : case -> (verdict * pair) list
(** The first pair of each verdict other than [Agree], [Allowed] and [Excluded], in the order those
    verdicts first occur. *)

val exit_status : case list -> int
(** 1 when any pair differs; otherwise 0 when every case is complete or sampled and every pair is
    [Agree], [Allowed] or [Excluded]; otherwise 2. *)

(** {2 Running a side} *)

type subject = {
  ctx : Eval.ctx;
  world : Value.t;  (** the model: a function of the entry thunk *)
  body : Value.t;  (** the case: a thunk that calls the version's entry *)
}

val explore :
  ?limits:Branch_trace.limits ->
  ?chooser:Branch_trace.chooser ->
  ?fuel:int ->
  subject ->
  (Branch_trace.tree, Runtime_err.t) result
(** One invocation on [subject.ctx] under [fuel], exploring with nothing hidden. *)

(** {2 A request} *)

type sampling = { seed : int; worlds : int }

type request = {
  old_entry : Hash.t;  (** the identity of the old version's entry *)
  new_entry : Hash.t;
  old_model : Hash.t;  (** the identity of the model as the old version's program holds it *)
  new_model : Hash.t;
  input : string;  (** the input case, as the caller names it (its arguments in data-v1) *)
  policy : Observation_policy.t;
  scope : scope;
  limits : Branch_trace.limits;  (** per tree *)
  max_pairs : int;
  fuel : int;  (** per version *)
  sampling : sampling option;  (** [None]: every condition *)
}
(** Everything a result depends on. Two requests with the same {!request_identity} over the same
    sources give the same case. *)

val request_format : string
(** ["branch-review-request-v1"] *)

val request_bytes : request -> string
(** The canonical encoding: one line per setting, in a fixed order, with free text length-prefixed.
*)

val request_identity : request -> Hash.t

type refusal =
  | Model_differs
      (** the two programs hold different models: the versions would not meet the same conditions *)
  | Not_explorable of side * Runtime_err.t
      (** that side's exploration could not start, or its chooser refused *)

val run_metered :
  request ->
  old_fuel:int ->
  new_fuel:int ->
  old_subject:subject ->
  new_subject:subject ->
  (case * int * int, refusal) result
(** {!run} for one case of several that share each version's fuel: [old_fuel] and [new_fuel] are
    what is left of [request.fuel], and the result carries what each side used. With [sampling] the
    worlds of one side share that side's fuel. *)

val run : request -> old_subject:subject -> new_subject:subject -> (case, refusal) result
(** [run request ~old_subject ~new_subject] explores each side under the request's limits and fuel
    and compares the trees; with [sampling], it explores each sampled world on both sides and judges
    at most one pair per world, as {!compare_sampled} describes. A side that runs out of fuel or
    reaches a limit is capped, not refused: the case is [Incomplete]. Nothing runs when the models
    differ. *)
