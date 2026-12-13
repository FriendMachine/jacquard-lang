(** RW.8 behavior review: two checked versions of an entry compared over declared finite or sampled
    cases under an observation policy (docs/behavior-review.md). *)

val diagnostic : ?next_step:string -> code:string -> string -> Diag.t
(** [diagnostic ~code cause] is a review refusal: [code] is one of E1010–E1015
    ([Bug_invalid_diagnostic] otherwise). *)

type options = {
  prelude_dir : string;
  old_file : string;
  old_source : string;
  new_file : string;
  new_source : string;
  cases_file : string;
  cases_source : string;
  entry : string;
  domains : string list;  (** one domain term per entry parameter, in order *)
  fields : string list;  (** pure derived-field terms over the entry's arguments *)
  adapter : string option;  (** a new-version term with the old entry's contract *)
  handles : (string * string) list;  (** (operation name, pure model term) *)
  wrap : string option;  (** a handler term wrapped around each case *)
  policy : Observation_policy.t;
  fuel : int;  (** each version's aggregate run fuel, and each preparation allowance *)
  max_cases : int;  (** cases run; later cases are unrun *)
  sample : (int * int) option;  (** (count, seed) *)
  only_case : int option;  (** run only this case *)
}

(** {1 Cases and grouping} *)

val decode : int list -> int -> int list
(** [decode sizes n] is case [n]'s element index per parameter for domains of [sizes], the first
    parameter outermost. *)

type element = {
  value : Value.t;
  observed : Observation.value;
  data : string;  (** full data-v1 rendering *)
  weight : float option;  (** a distribution element's weight *)
}

val merge_support : element list -> element list
(** [merge_support elements] merges equal data at the first position (weights summed) and drops
    zero-weight elements, keeping declaration order. Each value's weights are summed in entry order,
    or in ascending order for every value when the entry-order sum of all the weights is not finite
    or exceeds half the largest float, so merged weights near the top of the float range do not
    depend on the order of the entries. Every element must carry a weight. *)

val sample_indices : element list list -> count:int -> seed:int -> int list list
(** [sample_indices domains ~count ~seed] draws [count] cases: with
    [root = Infer_dist.Rng.make seed], parameter k's stream is the (k+1)-th
    [Infer_dist.Rng.split root], and case i's index for parameter k is the (i+1)-th
    [Infer_dist.draw] from that stream over domain k's weights. *)

type kind = Decision | Effect | Failure_kind
type verdict = Agree | Differ of kind | Inconclusive | Both_failed | Unrun
type atom = { path : string; head : string }

val value_atoms : string -> Observation.value -> atom list
(** [value_atoms root value] is the preorder [path=head] atoms of [value]: constructors by identity,
    children [.0], [.1], ... by position, tuples as [tuple/<arity>], literals by data-v1. *)

type group = {
  group_kind : kind;
  members : int list;  (** case numbers, ascending *)
  condition : [ `Atoms of atom list | `All | `Ungrouped ];
}

val groups : atoms_of:(int -> atom list) -> verdicts:(int * verdict) list -> group list
(** [groups ~atoms_of ~verdicts] partitions the differing cases by kind (decision, effect, failure)
    and gives each part an exact conjunction: the atoms all members share, greedily reduced in
    canonical order while no agreeing case satisfies the remainder; [`All] when nothing remains,
    [`Ungrouped] when the shared atoms already match an agreeing case. Deterministic. *)

exception Bug_review_comparison of string
(** Raised when the two one-run transcripts of a case cannot be compared at all. Both are recorded
    under the request's one policy, so this is an internal invariant failure, never a verdict. *)

val comparison_verdict : (Observation_transcript.verdict, Diag.t list) result -> verdict
(** [comparison_verdict result] is the pair verdict of two complete runs: [Equal] agrees, a
    divergence at the run's status or value is a [Decision] difference and one at an event an
    [Effect] difference, [Inconclusive] is inconclusive; an [Error] raises {!Bug_review_comparison}
    rather than counting as inconclusive. *)

val display : string -> string
(** [display data] is the readable-report spelling of a data-v1 rendering: every constructor's
    identity qualifier ([#] and 64 hex digits directly after its name) is dropped; Hash values, text
    literals and quoted code keep every byte. *)

(** {1 Reviews} *)

(** {2 Shared with [review branches]} *)

type side = Old | New

val side_name : side -> string

type checked_version = {
  root : string;  (** the private store the version was checked into *)
  artifact : Frontend.Checked.t;
  store : Store.t;
  checker : Check.ctx;
}

val check_source :
  prelude_dir:string -> file:string -> string -> (checked_version, Diag.t list) result
(** Checks one assembled source into a private store that is removed at exit. *)

val store_failure : exn -> ('a, Diag.t list) result
(** E1010 for a private store that could not be prepared. *)

val entry_contract :
  side -> checked_version -> string -> (string * string * Hash.t, Diag.t list) result
(** The signature, the call labels and their identity; E1010 when the term is missing. *)

val lookup_operation : checked_version -> string -> Hash.t option
(** An operation by name as the version's source resolves it: its own declaration, then the prelude.
*)

val run_term : Eval.ctx -> Hash.t -> (Value.t, Runtime_err.t) result
(** Evaluates one checked term by identity: the review's one term executor. *)

val list_values : Value.t -> (Value.t list, string) result

type review

val run : options -> (review, Diag.t list) result
(** [run options] checks both versions with the cases file and a generated driver in private scratch
    stores, refuses an invalid request (E1010–E1015, E1005) before any case runs, then runs every
    case in each version under the policy with the modeled root operations and compares the paired
    one-run transcripts. *)

val serialize : review -> string
(** The canonical [behavior-review-report] format 1 data, including the request bytes. *)

val render : review -> string
(** The readable report: counts, scope, grouped differences with witnesses, and the claim. *)

val exit_status : review -> int
(** 0 when every declared case ran and agreed, 1 when a case differs, 2 otherwise. *)

(** {1 Saved reports: replay and export (REV.2)} *)

type report
(** A parsed [behavior-review-report] format 1. *)

val read_report : string -> (report, Diag.t list) result
(** [read_report bytes] accepts exactly the bytes {!serialize} writes: every line in order,
    canonical numbers, case lines that add up to the counts, and nothing after the claims line.
    Anything else is refused with E1018; no report bytes are copied into the diagnostic. *)

val report_request_identity : report -> Hash.t
(** The identity of the request the report embeds. *)

type recorded = {
  recorded_verdict : string;
  recorded_old : string;
  recorded_new : string;
  recorded_witness : (string list * string * string) option;
}
(** What a report records of one case: its verdict as a [case] line spells it (or ["agree"]), each
    version's run state, and, for a group's witness, its argument data and the two one-run
    transcript bytes. *)

val recorded_case : report -> int -> recorded option
(** [recorded_case report n] is [None] when the report declares no case [n]. *)

val request_for_case : string -> int -> string
(** [request_for_case request k] is [request] with its [select] line naming case [k]: the request a
    replay of that case must reproduce byte for byte. *)

type replay

val replay : options -> report:string -> case:int -> (replay, Diag.t list) result
(** [replay options ~report ~case] reruns one case of a saved report under both versions. The
    budget, sampling mode and case selection are taken from the report, not from [options]. It
    refuses (E1018) a malformed report, a case the report does not declare or did not run, and files
    or names whose request differs from the report's in any line, naming that line from the rebuilt
    request. Each version is checked and its domains are evaluated (under the report's fuel
    allowance) to build that request; no field and no case runs before it matches. *)

val render_replay : replay -> string
(** The two executions, the verdict beside the recorded one, and whether the case was reproduced. *)

val replay_exit : replay -> int
(** 0 when both versions ran as the report records (verdict, run states and, for a witness, both
    observed runs byte for byte); 1 otherwise. *)

val export : replay -> (string, Diag.t list) result
(** [export replay] is the source of a hermetic Warp [Case] pinning the replayed case to the new
    version's result, with the old result in a comment as the policy recorded it. It refuses (E1019)
    a case that was not reproduced, is unrun, failed or inconclusive, differs only in observed
    operations, comes from a review with [--handle] models, or whose arguments or result cannot be
    written as source. The text is checked with the new version and the cases file, and each
    constructor in it must resolve to the identity the report recorded. *)

(** {2 Values as source} *)

type datum
(** A recorded value an exported Case can spell both as an expression and as a pattern. *)

val parse_datum : string -> datum option
(** [parse_datum data] reads a data-v1 rendering. [None] for a Real, a Hash, quoted code, an
    unexposed value or malformed text. *)

val datum_source : datum -> string
(** The value as surface source. *)

val stale_constructor : checked_version -> datum list -> string option
(** The surface name of the first constructor in the values that does not name its recorded identity
    in the checked version, if any. *)
