(** [jacquard review branches]: two source versions compared under one model, case by case (REV.5,
    docs/designs/observable-branches.md).

    Each version is checked together with the cases file, which declares the model (a function of
    the entry thunk), the input domains, and any values the exceptions name. For every input case
    the entry is explored under the model in both versions and {!Branch_review} judges the pairs. *)

type condition = {
  when_site : string;
  when_occurrence : int;
  when_outcome : string;  (** a term of the cases file whose value is the outcome *)
}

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
      (** a term of the new version with the old entry's contract, compared in its place *)
  model : string;
  domains : string list;  (** List terms, one per entry parameter, in order *)
  skip : (string * int) list;  (** operation name and argument position *)
  correlate : (string * int) list;
  allow_insert : (Branch_review.side * string * condition option) list;
  allow_value : (string * string * condition option) list;
      (** terms of the cases file: the old value and the new value *)
  policy : Observation_policy.t;
  fuel : int;
  max_executions : int;
  max_events : int;
  max_pairs : int;
  max_cases : int;
  sample : (int * int) option;  (** sampled conditions per case, and the seed *)
}

val diagnostic : code:string -> string -> Diag.t
(** A refusal with `review run`'s code and this command's next step. *)

type review

val run : options -> (review, Diag.t list) result
(** Refused when a version does not check with the cases file (E1010), the entry contracts differ
    (E1011), the entry does not check under the model with one argument per domain, the model is not
    the same term in both versions, the model leaves an effect other than [explore] unhandled around
    the entry, a domain is not a non-empty list of data (E1012) or differs between the versions
    (E1013), an operation the scope names is not one operation of both versions (E1015), or a budget
    is not positive or the domains declare more than [max_cases] cases (E1015). All of that is
    decided before any case runs. A case whose model call is not a valid start is refused when it is
    reached (E1012), and nothing is reported then.

    [fuel] is each version's budget for all of its cases together. When a version runs out, the tree
    it was exploring is capped, that case is incomplete, and the cases after it are not run.

    Exceptions are numbered from 0: every [allow_insert] in order, then every [allow_value]. *)

val exit_status : review -> int
(** {!Branch_review.exit_status} over the cases that ran, and 2 in place of 0 when a case did not
    run. *)

val status : review -> string
(** [failed] when an execution failed, otherwise [sampled], [exhaustive-complete] or
    [exhaustive-incomplete]. *)

val format : string
(** ["branch-review-v1"] *)

val serialize : review -> string
(** The report: the same request over the same sources gives the same bytes. It holds the source and
    request identities, each tree as [exploration-trace-v1] under the policy, every pair with its
    share and verdict, the counts, the witnesses by execution number, the fuel used, the status and
    the exit. An argument, response or result the policy excludes is not written. The input values,
    the choice sites and outcomes, and the values an exception names are the reviewer's own and are
    written in full. *)

val render : review -> string
(** The summary for a reader: the scope first, then for each case its two trees, the conditions
    compared and covered, the counts, each exception with the pairs that used it, and one witness
    per kind of finding; then the status and a closing line that states the scope's counts. It says
    nothing differs only when the exit is 0. *)
