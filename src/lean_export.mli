(** Tier 1 Lean 4 exporter for Jacquard's contract fragment.

    Exports checked, resolved Jacquard declarations (pure total functions, algebraic data types,
    reader/query effects, and finite discrete [dist] models) into a standalone, idiomatic Lean 4
    module with exact mathematical arithmetic ([Int] and exact rational [JReal]) and canonical
    [HASH_V0] traceability comments.

    Unsupported constructs (dynamic [quote]/[unquote], host/concurrency effects, arbitrary
    non-tail-resumptive handlers, and unsupported builtins) are refused with structured [Export]
    diagnostics [E1401]–[E1405]. *)

type options = {
  module_name : string;  (** Lean namespace wrapping emitted declarations. *)
  source_label : string option;  (** Optional source file path recorded in the header comment. *)
}

val default_options : options
(** Default options using namespace ["JacquardExport"] and no source label. *)

val export_decls : Check.ctx -> options:options -> roots:Hash.t list -> (string, Diag.t list) result
(** [export_decls cctx ~options ~roots] computes the reachable dependency closure of [roots] in
    [Check.store cctx], validates Tier 1 eligibility, and emits a standalone Lean 4 source file.

    Each hash in [roots] may be any declaration hash or member/type/effect hash installed in the
    store. Returns [Error diags] if any reachable construct falls outside Tier 1 or if a root hash
    cannot be located. *)
