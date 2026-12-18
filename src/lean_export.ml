(** Tier 1 Lean 4 exporter for Jacquard's contract fragment. *)

type options = { module_name : string; source_label : string option }

let default_options = { module_name = "JacquardExport"; source_label = None }

(* ------------------------------------------------------------------ *)
(* Diagnostics (E1401-E1405)                                           *)
(* ------------------------------------------------------------------ *)

let err ~code ~summary ~cause ~next_step =
  Error [ Diag.error ~domain:Export ~code ~summary ~cause ~next_step ~contrast:None () ]

let err_expr cause =
  err ~code:"E1401" ~summary:"This expression is outside the Tier 1 Lean export fragment." ~cause
    ~next_step:"Rewrite the expression using pure total functions, reader effects, or dist."

let err_effect cause =
  err ~code:"E1402" ~summary:"This effect is outside the Tier 1 Lean export fragment." ~cause
    ~next_step:"Keep exported contracts limited to pure code, user reader effects, and dist."

let err_handle cause =
  err ~code:"E1403" ~summary:"This handler is outside the Tier 1 Lean export fragment." ~cause
    ~next_step:
      "Use a tail-resumptive reader handler (every clause ends in `resume(expr)`) or \
       `dist.enumerate`."

let err_builtin cause =
  err ~code:"E1404" ~summary:"This builtin is outside the Tier 1 Lean export fragment." ~cause
    ~next_step:"Avoid reflection, concurrency, or sampling builtins in Lean-exported contracts."

let err_target cause =
  err ~code:"E1405" ~summary:"Cannot locate or export the requested declaration for Lean." ~cause
    ~next_step:"Check that all root declarations are installed and non-opaque."

(* ------------------------------------------------------------------ *)
(* Identifier sanitization                                             *)
(* ------------------------------------------------------------------ *)

let lean_keywords =
  [
    "def";
    "theorem";
    "lemma";
    "inductive";
    "structure";
    "class";
    "instance";
    "where";
    "with";
    "match";
    "if";
    "then";
    "else";
    "let";
    "in";
    "fun";
    "do";
    "return";
    "mutual";
    "end";
    "namespace";
    "open";
    "import";
    "export";
    "section";
    "variable";
    "universe";
    "Type";
    "Prop";
    "Sort";
    "by";
    "have";
    "show";
    "from";
    "for";
    "while";
    "break";
    "continue";
    "try";
    "catch";
    "finally";
    "throw";
    "deriving";
    "partial";
    "unsafe";
    "noncomputable";
    "private";
    "protected";
    "abbrev";
    "opaque";
    "axiom";
    "example";
    "attribute";
    "macro";
    "syntax";
    "notation";
    "true";
    "false";
    "none";
    "some";
    "nil";
    "cons";
    "Int";
    "Nat";
    "Bool";
    "String";
    "Unit";
    "Option";
    "List";
    "Prod";
    "Ordering";
    "JReal";
    "JInt";
    "JText";
    "JDistribution";
    "JDist";
  ]

let is_lean_keyword s = List.mem s lean_keywords

let sanitize_ident ?(capitalize = false) raw =
  let buf = Buffer.create (String.length raw + 4) in
  String.iter
    (fun c ->
      match c with
      | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> Buffer.add_char buf c
      | '-' | '.' | '/' -> Buffer.add_char buf '_'
      | '?' -> Buffer.add_string buf "_p"
      | '!' -> Buffer.add_string buf "_b"
      | _ -> Buffer.add_string buf (Printf.sprintf "_x%02x" (Char.code c)))
    raw;
  let s = Buffer.contents buf in
  let s = if String.length s = 0 then "x" else s in
  let s = match s.[0] with '0' .. '9' -> "j_" ^ s | _ -> s in
  let s = if capitalize then String.capitalize_ascii s else s in
  if is_lean_keyword s then s ^ "_" else s

let escape_lean_string s =
  let buf = Buffer.create (String.length s + 4) in
  String.iter
    (fun c ->
      match c with
      | '\\' -> Buffer.add_string buf "\\\\"
      | '"' -> Buffer.add_string buf "\\\""
      | '\n' -> Buffer.add_string buf "\\n"
      | '\r' -> Buffer.add_string buf "\\r"
      | '\t' -> Buffer.add_string buf "\\t"
      | c -> Buffer.add_char buf c)
    s;
  Buffer.contents buf

(** Convert an IEEE-754 float literal to an exact rational [JReal.mkNorm num den] by parsing its
    shortest decimal representation. *)
let lean_real_of_float f =
  if not (Float.is_finite f) then "JReal.zero"
  else
    let s = Printf.sprintf "%.12g" f in
    let neg, body =
      if String.length s > 0 && s.[0] = '-' then (true, String.sub s 1 (String.length s - 1))
      else (false, s)
    in
    let mantissa, exp10 =
      match String.index_opt body 'e' with
      | Some idx ->
          let m = String.sub body 0 idx in
          let e = int_of_string (String.sub body (idx + 1) (String.length body - idx - 1)) in
          (m, e)
      | None -> (
          match String.index_opt body 'E' with
          | Some idx ->
              let m = String.sub body 0 idx in
              let e = int_of_string (String.sub body (idx + 1) (String.length body - idx - 1)) in
              (m, e)
          | None -> (body, 0))
    in
    let digits, frac_len =
      match String.index_opt mantissa '.' with
      | Some dot ->
          let whole = String.sub mantissa 0 dot in
          let frac = String.sub mantissa (dot + 1) (String.length mantissa - dot - 1) in
          (whole ^ frac, String.length frac)
      | None -> (mantissa, 0)
    in
    let rec strip_leading_zeros s =
      if String.length s > 1 && s.[0] = '0' then
        strip_leading_zeros (String.sub s 1 (String.length s - 1))
      else s
    in
    let digits = strip_leading_zeros digits in
    let net_exp = exp10 - frac_len in
    let num_str, den_str =
      if digits = "0" then ("0", "1")
      else if net_exp >= 0 then (digits ^ String.make net_exp '0', "1")
      else (digits, "1" ^ String.make (-net_exp) '0')
    in
    let signed_num = if neg && num_str <> "0" then "(-" ^ num_str ^ ")" else num_str in
    Printf.sprintf "(JReal.mkNorm %s %s)" signed_num den_str

(* ------------------------------------------------------------------ *)
(* Embedded Lean 4 prelude                                             *)
(* ------------------------------------------------------------------ *)

let lean_prelude =
  {|/-!
## Jacquard Tier 1 Lean 4 Prelude

Semantic boundary:
- Jacquard `int` (63-bit wrapping at runtime) lowers to mathematical `Int`.
- Jacquard `real` (IEEE-754 float at runtime) lowers to exact rational `JReal`.
- Jacquard `dist` lowers to exact rational finite distributions `JDist α := List (α × JReal)`.
-/

structure JReal where
  num : Int
  den : Nat
  deriving DecidableEq, Repr

namespace JReal

def mkNorm (n : Int) (d : Nat) : JReal :=
  if d == 0 then { num := 0, den := 1 }
  else
    let g := Nat.gcd n.natAbs d
    if g == 0 then { num := 0, den := 1 }
    else { num := n / Int.ofNat g, den := d / g }

def ofInt (n : Int) : JReal := { num := n, den := 1 }
def zero : JReal := { num := 0, den := 1 }
def one : JReal := { num := 1, den := 1 }

def add (a b : JReal) : JReal :=
  mkNorm (a.num * Int.ofNat b.den + b.num * Int.ofNat a.den) (a.den * b.den)

def sub (a b : JReal) : JReal :=
  mkNorm (a.num * Int.ofNat b.den - b.num * Int.ofNat a.den) (a.den * b.den)

def mul (a b : JReal) : JReal :=
  mkNorm (a.num * b.num) (a.den * b.den)

def div (a b : JReal) : JReal :=
  if b.num == 0 then zero
  else if b.num < 0 then mkNorm (-a.num * Int.ofNat b.den) (a.den * b.num.natAbs)
  else mkNorm (a.num * Int.ofNat b.den) (a.den * b.num.natAbs)

def lt (a b : JReal) : Bool :=
  decide (a.num * Int.ofNat b.den < b.num * Int.ofNat a.den)

def le (a b : JReal) : Bool :=
  decide (a.num * Int.ofNat b.den ≤ b.num * Int.ofNat a.den)

def gt (a b : JReal) : Bool := lt b a
def ge (a b : JReal) : Bool := le b a

def eq (a b : JReal) : Bool :=
  a.num * Int.ofNat b.den == b.num * Int.ofNat a.den

instance : ToString JReal where
  toString r := if r.den == 1 then s!"{r.num}" else s!"{r.num}/{r.den}"

end JReal

namespace JInt

def add (a b : Int) : Int := a + b
def sub (a b : Int) : Int := a - b
def mul (a b : Int) : Int := a * b
def div (a b : Int) : Int := if b == 0 then 0 else a / b
def mod (a b : Int) : Int := if b == 0 then 0 else a % b
def eq (a b : Int) : Bool := a == b
def lt (a b : Int) : Bool := decide (a < b)

def compare (a b : Int) : Ordering :=
  if a < b then .lt else if a > b then .gt else .eq

end JInt

namespace JText

def eq (a b : String) : Bool := a == b
def concat (a b : String) : String := a ++ b
def isEmpty (a : String) : Bool := a.isEmpty
def fromInt (n : Int) : String := toString n

def compare (a b : String) : Ordering :=
  if a < b then .lt else if a > b then .gt else .eq

end JText

structure JDistribution (α : Type) where
  entries : List (α × JReal)
  deriving DecidableEq, Repr

namespace JDistribution

def uniformRange (lo hi : Int) : List Int :=
  if hi < lo then []
  else
    let count := (hi - lo).toNat + 1
    (List.range count).map (fun i => lo + Int.ofNat i)

def bernoulli (p : JReal) : JDistribution Bool :=
  { entries := [(true, p), (false, JReal.sub JReal.one p)] }

def categorical {α : Type} (xs : List (α × JReal)) : JDistribution α :=
  { entries := xs }

def uniformInt (lo hi : Int) : JDistribution Int :=
  let xs := uniformRange lo hi
  let n := xs.length
  if n == 0 then { entries := [] }
  else
    let w := JReal.mkNorm 1 n
    { entries := xs.map (fun x => (x, w)) }

end JDistribution

abbrev JDist (α : Type) := List (α × JReal)

namespace JDist

def pure {α : Type} (x : α) : JDist α := [(x, JReal.one)]

def bind {α β : Type} (d : JDist α) (f : α → JDist β) : JDist β :=
  d.flatMap (fun (x, w) => (f x).map (fun (y, w') => (y, JReal.mul w w')))

def support {α : Type} (d : JDistribution α) : List (α × JReal) :=
  d.entries

def pmf {α : Type} [BEq α] (d : JDistribution α) (x : α) : JReal :=
  (support d).foldl (fun acc (y, p) => if y == x then JReal.add acc p else acc) JReal.zero

def sample {α : Type} (d : JDistribution α) : JDist α := support d

def observe {α : Type} [BEq α] (d : JDistribution α) (x : α) : JDist Unit :=
  [((), pmf d x)]

def run {α : Type} (m : Unit → JDist α) : JDist α := m ()

def totalWeight {α : Type} (d : JDist α) : JReal :=
  d.foldl (fun acc (_, w) => JReal.add acc w) JReal.zero

def probOf {α : Type} (pred : α → Bool) (d : JDist α) : JReal :=
  d.foldl (fun acc (x, w) => if pred x then JReal.add acc w else acc) JReal.zero

def expect (payoff : α → JReal) (d : JDist α) : JReal :=
  d.foldl (fun acc (x, w) => JReal.add acc (JReal.mul (payoff x) w)) JReal.zero

end JDist
|}

(* ------------------------------------------------------------------ *)
(* Builtin recognition & prelude identity table                        *)
(* ------------------------------------------------------------------ *)

type builtin_env = {
  int_ty : Hash.t;
  real_ty : Hash.t;
  text_ty : Hash.t;
  bool_ty : Hash.t option;
  option_ty : Hash.t option;
  list_ty : Hash.t option;
  ordering_ty : Hash.t option;
  pair_ty : Hash.t option;
  dist_ty : Hash.t option;
  dist_eff : Hash.t option;
  dist_sample_op : Hash.t option;
  dist_observe_op : Hash.t option;
  enum_run_term : Hash.t option;
  con_map : (Hash.t, string) Hashtbl.t;
  disallowed_effs : (Hash.t, string) Hashtbl.t;
}

let lookup_hash store kind name =
  match Store.lookup_kind store name kind with Some e -> Some e.Resolve.hash | None -> None

let build_builtin_env cctx =
  let store = Check.store cctx in
  let prims = Check.primitive_types cctx in
  let con_map = Hashtbl.create 16 in
  let add_con name lean_name =
    match lookup_hash store Resolve.KCon name with
    | Some h -> Hashtbl.replace con_map h lean_name
    | None -> ()
  in
  add_con "true" "Bool.true";
  add_con "false" "Bool.false";
  add_con "none" "Option.none";
  add_con "some" "Option.some";
  add_con "nil" "List.nil";
  add_con "cons" "List.cons";
  add_con "less" "Ordering.lt";
  add_con "equal" "Ordering.eq";
  add_con "greater" "Ordering.gt";
  add_con "mk-pair" "Prod.mk";
  add_con "bernoulli" "JDistribution.bernoulli";
  add_con "categorical" "JDistribution.categorical";
  add_con "uniform-int" "JDistribution.uniformInt";
  let disallowed_effs = Hashtbl.create 16 in
  List.iter
    (fun name ->
      match lookup_hash store Resolve.KEffect name with
      | Some h -> Hashtbl.replace disallowed_effs h name
      | None -> ())
    [
      "async";
      "channel";
      "net";
      "fs";
      "console";
      "console-input";
      "clock";
      "infer";
      "eval";
      "abort";
      "throw";
      "state";
      "emit";
    ];
  {
    int_ty = prims.int_type;
    real_ty = prims.real_type;
    text_ty = prims.text_type;
    bool_ty = lookup_hash store Resolve.KType "bool";
    option_ty = lookup_hash store Resolve.KType "option";
    list_ty = lookup_hash store Resolve.KType "list";
    ordering_ty = lookup_hash store Resolve.KType "ordering";
    pair_ty = lookup_hash store Resolve.KType "pair";
    dist_ty = lookup_hash store Resolve.KType "distribution";
    dist_eff = lookup_hash store Resolve.KEffect "dist";
    dist_sample_op = lookup_hash store Resolve.KOp "sample";
    dist_observe_op = lookup_hash store Resolve.KOp "observe";
    enum_run_term = lookup_hash store Resolve.KTerm "enum-run";
    con_map;
    disallowed_effs;
  }

let is_builtin_type_hash benv h =
  let eq_opt = function Some h' -> Hash.equal h h' | None -> false in
  Hash.equal h benv.int_ty || Hash.equal h benv.real_ty || Hash.equal h benv.text_ty
  || eq_opt benv.bool_ty || eq_opt benv.option_ty || eq_opt benv.list_ty || eq_opt benv.ordering_ty
  || eq_opt benv.pair_ty || eq_opt benv.dist_ty

let lean_builtin_type_name benv h =
  let eq_opt = function Some h' -> Hash.equal h h' | None -> false in
  if Hash.equal h benv.int_ty then Some "Int"
  else if Hash.equal h benv.real_ty then Some "JReal"
  else if Hash.equal h benv.text_ty then Some "String"
  else if eq_opt benv.bool_ty then Some "Bool"
  else if eq_opt benv.option_ty then Some "Option"
  else if eq_opt benv.list_ty then Some "List"
  else if eq_opt benv.ordering_ty then Some "Ordering"
  else if eq_opt benv.pair_ty then Some "Prod"
  else if eq_opt benv.dist_ty then Some "JDistribution"
  else None

let builtin_marker_of_expr (e : Kernel.expr) =
  match e.it with
  | Kernel.Quote { Form.head = "builtin-marker"; args = [ Form.Sym name ]; _ } -> Some name
  | _ -> None

let lean_builtin_term_of_marker = function
  | "add" -> Some "JInt.add"
  | "sub" -> Some "JInt.sub"
  | "mul" -> Some "JInt.mul"
  | "div" -> Some "JInt.div"
  | "mod" -> Some "JInt.mod"
  | "eq" -> Some "JInt.eq"
  | "lt" -> Some "JInt.lt"
  | "int-compare" -> Some "JInt.compare"
  | "add-real" -> Some "JReal.add"
  | "sub-real" -> Some "JReal.sub"
  | "mul-real" -> Some "JReal.mul"
  | "div-real" -> Some "JReal.div"
  | "lt-real" -> Some "JReal.lt"
  | "real.gt?" -> Some "JReal.gt"
  | "real.gte?" -> Some "JReal.ge"
  | "real.lte?" -> Some "JReal.le"
  | "pmf" -> Some "JDist.pmf"
  | "support" -> Some "JDist.support"
  | "text.eq?" -> Some "JText.eq"
  | "text.concat" -> Some "JText.concat"
  | "text.empty?" -> Some "JText.isEmpty"
  | "text-compare" -> Some "JText.compare"
  | "text.from-int" -> Some "JText.fromInt"
  | _ -> None

let is_dist_eff benv h = match benv.dist_eff with Some d -> Hash.equal d h | None -> false
let is_enum_run benv h = match benv.enum_run_term with Some e -> Hash.equal e h | None -> false

(* ------------------------------------------------------------------ *)
(* Dependency collection & topological sort                            *)
(* ------------------------------------------------------------------ *)

let collect_gref acc = function Kernel.Hashed h -> h :: acc | Kernel.Named _ -> acc

let rec collect_ty acc (t : Kernel.ty) =
  match t.it with
  | Kernel.TRef g -> collect_gref acc g
  | Kernel.TVar _ -> acc
  | Kernel.TApp (hd, args) -> List.fold_left collect_ty (collect_ty acc hd) args
  | Kernel.TArrow (ps, row, r) ->
      let acc = List.fold_left collect_ty acc ps in
      let acc = List.fold_left collect_gref acc row.effects in
      collect_ty acc r
  | Kernel.TTuple ts -> List.fold_left collect_ty acc ts
  | Kernel.TForall (_, _, body) -> collect_ty acc body

let rec collect_pat acc (p : Kernel.pat) =
  match p.it with
  | Kernel.PWild | Kernel.PVar _ | Kernel.PLit _ -> acc
  | Kernel.PCon (g, ps) -> List.fold_left collect_pat (collect_gref acc g) ps
  | Kernel.PTuple ps -> List.fold_left collect_pat acc ps
  | Kernel.PAs (_, p) -> collect_pat acc p

let rec collect_expr acc (e : Kernel.expr) =
  match e.it with
  | Kernel.Lit _ | Kernel.Var _ | Kernel.GroupRef _ -> acc
  | Kernel.Ref (h, _) -> h :: acc
  | Kernel.Lam (ps, b) -> collect_expr (List.fold_left collect_pat acc ps) b
  | Kernel.App (fn, args) -> List.fold_left collect_expr (collect_expr acc fn) args
  | Kernel.Let { binder; value; body; _ } ->
      let acc = collect_pat acc binder in
      let acc = collect_expr acc value in
      collect_expr acc body
  | Kernel.Match (scrut, clauses) ->
      let acc = collect_expr acc scrut in
      List.fold_left
        (fun acc (c : Kernel.clause) -> collect_expr (collect_pat acc c.cpat) c.cbody)
        acc clauses
  | Kernel.Tuple es -> List.fold_left collect_expr acc es
  | Kernel.Handle { body; ret; ops } ->
      let acc = collect_expr acc body in
      let acc = collect_expr (collect_pat acc ret.rbinder) ret.rbody in
      List.fold_left
        (fun acc (op : Kernel.opclause) ->
          let acc = collect_gref acc op.op in
          let acc = List.fold_left collect_pat acc op.params in
          collect_expr acc op.obody)
        acc ops
  | Kernel.Quote _ -> acc
  | Kernel.Unquote e -> collect_expr acc e
  | Kernel.Ann (e, ty) -> collect_ty (collect_expr acc e) ty

let collect_decl_refs (d : Kernel.decl) =
  match d.it with
  | Kernel.DefTerm bindings ->
      List.fold_left
        (fun acc (b : Kernel.binding) ->
          let acc = match b.annot with Some t -> collect_ty acc t | None -> acc in
          collect_expr acc b.value)
        [] bindings
  | Kernel.DefType { cons; _ } ->
      List.fold_left
        (fun acc (c : Kernel.conspec) ->
          List.fold_left (fun acc (f : Kernel.field) -> collect_ty acc f.fty) acc c.fields)
        [] cons
  | Kernel.DefEffect { ops; _ } ->
      List.fold_left
        (fun acc (op : Kernel.opspec) ->
          let acc = List.fold_left collect_ty acc op.op_params in
          collect_ty acc op.op_result)
        [] ops

type decl_item = { decl_hash : Hash.t; decl : Kernel.decl; named : (string * Hash.t) list }

let is_skipped_decl benv (item : decl_item) =
  is_builtin_type_hash benv item.decl_hash
  || is_dist_eff benv item.decl_hash
  ||
  match item.decl.it with
  | Kernel.DefTerm [ b ] -> (
      match builtin_marker_of_expr b.value with
      | Some marker -> Option.is_some (lean_builtin_term_of_marker marker)
      | None -> ( match item.named with [ (_, mh) ] -> is_enum_run benv mh | _ -> false))
  | _ -> false

let collect_closure cctx benv roots =
  let store = Check.store cctx in
  let visited = Hashtbl.create 64 in
  let items = Hashtbl.create 64 in
  let order = ref [] in
  let rec visit h =
    match Store.locate store h with
    | Error ds -> Error ds
    | Ok located ->
        let dh = located.decl_hash in
        if Hashtbl.mem visited dh then Ok ()
        else (
          Hashtbl.add visited dh `Visiting;
          match Canon.hash_decl located.decl with
          | Error ds -> Error ds
          | Ok dh_info -> (
              let item = { decl_hash = dh; decl = located.decl; named = dh_info.named } in
              if is_skipped_decl benv item then (
                Hashtbl.replace visited dh `Done;
                Ok ())
              else
                (* Validate disallowed effects & unsupported builtins immediately *)
                let check_decl =
                  match located.decl.it with
                  | Kernel.DefEffect { ename; _ } ->
                      if Hashtbl.mem benv.disallowed_effs dh then
                        err_effect
                          (Printf.sprintf
                             "Effect `%s` is a host/control effect not supported in Tier 1 Lean \
                              export."
                             ename)
                      else Ok ()
                  | Kernel.DefType { tname; opaque = true; _ } ->
                      err_target
                        (Printf.sprintf "Opaque type `%s` cannot be exported to Lean in Tier 1."
                           tname)
                  | Kernel.DefTerm [ b ] -> (
                      match builtin_marker_of_expr b.value with
                      | Some marker ->
                          err_builtin
                            (Printf.sprintf
                               "Builtin `%s` (`%s`) is not supported in Tier 1 Lean export." b.bname
                               marker)
                      | None -> Ok ())
                  | _ -> Ok ()
                in
                match check_decl with
                | Error _ as e -> e
                | Ok () -> (
                    let refs = collect_decl_refs located.decl in
                    let rec visit_refs = function
                      | [] -> Ok ()
                      | r :: rs -> (
                          match visit r with Error _ as e -> e | Ok () -> visit_refs rs)
                    in
                    match visit_refs refs with
                    | Error _ as e -> e
                    | Ok () ->
                        Hashtbl.replace visited dh `Done;
                        Hashtbl.replace items dh item;
                        order := dh :: !order;
                        Ok ())))
  in
  let rec visit_roots = function
    | [] -> Ok ()
    | r :: rs -> ( match visit r with Error _ as e -> e | Ok () -> visit_roots rs)
  in
  match visit_roots roots with
  | Error _ as e -> e
  | Ok () ->
      let ordered = List.rev_map (Hashtbl.find items) !order in
      Ok ordered

(* ------------------------------------------------------------------ *)
(* Name table & effect metadata                                        *)
(* ------------------------------------------------------------------ *)

type eff_info = { eff_hash : Hash.t; struct_name : string; param_name : string }

type term_sig_info = {
  ty_vars : int list;
  beq_ty_vars : int list;
  reader_effs : Hash.t list;
  has_dist : bool;
  param_tys : Types.ty list;
  ret_ty : Types.ty;
  is_arrow : bool;
}

type env = {
  cctx : Check.ctx;
  benv : builtin_env;
  type_names : (Hash.t, string) Hashtbl.t;
  con_names : (Hash.t, string) Hashtbl.t;
  term_names : (Hash.t, string) Hashtbl.t;
  eff_infos : (Hash.t, eff_info) Hashtbl.t;
  op_owner : (Hash.t, eff_info * string * int) Hashtbl.t;
  term_sigs : (Hash.t, term_sig_info) Hashtbl.t;
  used_names : (string, unit) Hashtbl.t;
  mutable tmp_counter : int;
}

let alloc_unique_name env base =
  if not (Hashtbl.mem env.used_names base) then (
    Hashtbl.add env.used_names base ();
    base)
  else
    let rec loop i =
      let cand = Printf.sprintf "%s_%d" base i in
      if not (Hashtbl.mem env.used_names cand) then (
        Hashtbl.add env.used_names cand ();
        cand)
      else loop (i + 1)
    in
    loop 2

let fresh_tmp env prefix =
  env.tmp_counter <- env.tmp_counter + 1;
  Printf.sprintf "__%s%d" prefix env.tmp_counter

(* ------------------------------------------------------------------ *)
(* Inspecting checked Types.scheme                                     *)
(* ------------------------------------------------------------------ *)

let collect_type_vars_in_ty (ty : Types.ty) =
  let seen = Hashtbl.create 8 in
  let acc = ref [] in
  let add id =
    if not (Hashtbl.mem seen id) then (
      Hashtbl.add seen id ();
      acc := id :: !acc)
  in
  let rec go t =
    match Types.repr t with
    | Types.TVar r -> ( match !r with Types.Unbound { id; _ } when id > 0 -> add id | _ -> ())
    | Types.TSkolem (id, _) -> add id
    | Types.TCon (_, args) -> List.iter go args
    | Types.TTuple ts -> List.iter go ts
    | Types.TArrow (ps, _, r) ->
        List.iter go ps;
        go r
    | Types.TResume (a, _, b) ->
        go a;
        go b
    | Types.TVariadicArrow (a, _, b) ->
        go a;
        go b
    | Types.TExactThunk t -> go t
    | Types.TLabel _ -> ()
  in
  go ty;
  List.rev !acc

let rec expr_uses_pmf_or_observe benv (e : Kernel.expr) =
  match e.it with
  | Kernel.Ref (h, Kernel.Op) -> (
      match benv.dist_observe_op with Some o -> Hash.equal h o | None -> false)
  | Kernel.Ref (h, Kernel.Term) -> (
      match benv.dist_eff with
      | _ ->
          (* Check pmf by name in caller if needed; handled below *)
          ignore h;
          false)
  | Kernel.Lam (_, b) | Kernel.Unquote b | Kernel.Ann (b, _) -> expr_uses_pmf_or_observe benv b
  | Kernel.App (fn, args) ->
      expr_uses_pmf_or_observe benv fn || List.exists (expr_uses_pmf_or_observe benv) args
  | Kernel.Let { value; body; _ } ->
      expr_uses_pmf_or_observe benv value || expr_uses_pmf_or_observe benv body
  | Kernel.Match (s, cs) ->
      expr_uses_pmf_or_observe benv s
      || List.exists (fun (c : Kernel.clause) -> expr_uses_pmf_or_observe benv c.cbody) cs
  | Kernel.Tuple es -> List.exists (expr_uses_pmf_or_observe benv) es
  | Kernel.Handle { body; ret; ops } ->
      expr_uses_pmf_or_observe benv body
      || expr_uses_pmf_or_observe benv ret.rbody
      || List.exists (fun (o : Kernel.opclause) -> expr_uses_pmf_or_observe benv o.obody) ops
  | Kernel.Lit _ | Kernel.Var _ | Kernel.Quote _ | Kernel.GroupRef _ | Kernel.Ref (_, Kernel.Con) ->
      false

let classify_row env (row : Types.row) =
  let r = Types.repr_row row in
  if r.instances <> [] then
    err_effect "Scoped effect instances are not supported in Tier 1 Lean export."
  else
    let rec split has_dist readers = function
      | [] -> Ok (has_dist, List.rev readers)
      | h :: rest ->
          if is_dist_eff env.benv h then split true readers rest
          else if Hashtbl.mem env.benv.disallowed_effs h then
            let name = Hashtbl.find env.benv.disallowed_effs h in
            err_effect (Printf.sprintf "Effect `%s` is not supported in Tier 1 Lean export." name)
          else if Hashtbl.mem env.eff_infos h then split has_dist (h :: readers) rest
          else
            err_effect
              (Printf.sprintf "Effect `%s` is not a supported reader effect in Tier 1 Lean export."
                 (Check.name_of env.cctx h))
    in
    split false [] r.effects

let compute_term_sig env (h : Hash.t) (expr : Kernel.expr) =
  match Check.force_term env.cctx h with
  | Error ds -> Error ds
  | Ok scheme -> (
      let ty = Types.repr scheme.Types.ty in
      let ty_vars = collect_type_vars_in_ty ty in
      let beq_ty_vars = if expr_uses_pmf_or_observe env.benv expr then ty_vars else [] in
      match ty with
      | Types.TArrow (ps, row, ret) -> (
          match classify_row env row with
          | Error _ as e -> e
          | Ok (has_dist, reader_effs) ->
              Ok
                {
                  ty_vars;
                  beq_ty_vars;
                  reader_effs;
                  has_dist;
                  param_tys = ps;
                  ret_ty = ret;
                  is_arrow = true;
                })
      | _ ->
          Ok
            {
              ty_vars;
              beq_ty_vars;
              reader_effs = [];
              has_dist = false;
              param_tys = [];
              ret_ty = ty;
              is_arrow = false;
            })

(* ------------------------------------------------------------------ *)
(* Rendering types                                                     *)
(* ------------------------------------------------------------------ *)

let tv_name_of_id tv_map id =
  match Hashtbl.find_opt tv_map id with Some n -> n | None -> Printf.sprintf "α%d" (abs id)

let rec render_types_ty env tv_map ?(parens = false) (t : Types.ty) =
  let wrap s = if parens then "(" ^ s ^ ")" else s in
  match Types.repr t with
  | Types.TVar r -> (
      match !r with
      | Types.Unbound { id; _ } -> tv_name_of_id tv_map id
      | Types.Link t -> render_types_ty env tv_map ~parens t)
  | Types.TSkolem (id, _) -> tv_name_of_id tv_map id
  | Types.TLabel (_, s) -> sanitize_ident s
  | Types.TExactThunk t -> render_types_ty env tv_map ~parens t
  | Types.TCon (h, args) -> (
      let head =
        match lean_builtin_type_name env.benv h with
        | Some n -> n
        | None -> (
            match Hashtbl.find_opt env.type_names h with
            | Some n -> n
            | None -> sanitize_ident ~capitalize:true (Check.name_of env.cctx h))
      in
      match args with
      | [] -> head
      | _ ->
          let rendered_args = List.map (render_types_ty env tv_map ~parens:true) args in
          wrap (head ^ " " ^ String.concat " " rendered_args))
  | Types.TTuple [] -> "Unit"
  | Types.TTuple [ a ] -> render_types_ty env tv_map ~parens a
  | Types.TTuple ts ->
      let parts = List.map (render_types_ty env tv_map ~parens:true) ts in
      wrap (String.concat " × " parts)
  | Types.TArrow (ps, row, ret) ->
      let r = Types.repr_row row in
      let has_dist = List.exists (is_dist_eff env.benv) r.effects in
      let reader_params =
        List.filter_map
          (fun h ->
            match Hashtbl.find_opt env.eff_infos h with
            | Some info -> Some info.struct_name
            | None -> None)
          r.effects
      in
      let val_params =
        match ps with
        | [] -> [ "Unit" ]
        | _ -> List.map (render_types_ty env tv_map ~parens:true) ps
      in
      let ret_s =
        let base = render_types_ty env tv_map ~parens:has_dist ret in
        if has_dist then "JDist " ^ base else base
      in
      wrap (String.concat " → " (reader_params @ val_params @ [ ret_s ]))
  | Types.TResume (a, _, b) | Types.TVariadicArrow (a, _, b) ->
      wrap
        (render_types_ty env tv_map ~parens:true a
        ^ " → "
        ^ render_types_ty env tv_map ~parens:false b)

let rec render_kernel_ty env ?(parens = false) (t : Kernel.ty) =
  let wrap s = if parens then "(" ^ s ^ ")" else s in
  match t.it with
  | Kernel.TRef (Kernel.Hashed h) -> (
      match lean_builtin_type_name env.benv h with
      | Some n -> n
      | None -> (
          match Hashtbl.find_opt env.type_names h with
          | Some n -> n
          | None -> sanitize_ident ~capitalize:true (Check.name_of env.cctx h)))
  | Kernel.TRef (Kernel.Named n) -> sanitize_ident ~capitalize:true n
  | Kernel.TVar v -> sanitize_ident v
  | Kernel.TApp (hd, args) ->
      let h_s = render_kernel_ty env ~parens:true hd in
      let a_s = List.map (render_kernel_ty env ~parens:true) args in
      wrap (h_s ^ " " ^ String.concat " " a_s)
  | Kernel.TTuple [] -> "Unit"
  | Kernel.TTuple [ a ] -> render_kernel_ty env ~parens a
  | Kernel.TTuple ts -> wrap (String.concat " × " (List.map (render_kernel_ty env ~parens:true) ts))
  | Kernel.TArrow (ps, row, r) ->
      let has_dist =
        List.exists
          (function Kernel.Hashed h -> is_dist_eff env.benv h | Kernel.Named _ -> false)
          row.effects
      in
      let reader_params =
        List.filter_map
          (function
            | Kernel.Hashed h ->
                Option.map (fun i -> i.struct_name) (Hashtbl.find_opt env.eff_infos h)
            | Kernel.Named _ -> None)
          row.effects
      in
      let val_params =
        match ps with [] -> [ "Unit" ] | _ -> List.map (render_kernel_ty env ~parens:true) ps
      in
      let r_s =
        let base = render_kernel_ty env ~parens:has_dist r in
        if has_dist then "JDist " ^ base else base
      in
      wrap (String.concat " → " (reader_params @ val_params @ [ r_s ]))
  | Kernel.TForall (_, _, body) -> render_kernel_ty env ~parens body

let rec kernel_ty_supports_deriving benv (t : Kernel.ty) =
  match t.it with
  | Kernel.TRef (Kernel.Hashed h) -> (
      match benv.dist_ty with Some d -> not (Hash.equal h d) | None -> true)
  | Kernel.TRef (Kernel.Named _) | Kernel.TVar _ -> true
  | Kernel.TApp (hd, args) ->
      kernel_ty_supports_deriving benv hd && List.for_all (kernel_ty_supports_deriving benv) args
  | Kernel.TTuple ts -> List.for_all (kernel_ty_supports_deriving benv) ts
  | Kernel.TArrow _ | Kernel.TForall _ -> false

(* ------------------------------------------------------------------ *)
(* Patterns                                                            *)
(* ------------------------------------------------------------------ *)

let resolve_con_name env h =
  match Hashtbl.find_opt env.benv.con_map h with
  | Some n -> n
  | None -> (
      match Hashtbl.find_opt env.con_names h with
      | Some n -> n
      | None -> sanitize_ident (Check.name_of env.cctx h))

let render_lit = function
  | Kernel.LInt n -> if n < 0 then Printf.sprintf "(%d)" n else string_of_int n
  | Kernel.LReal f -> lean_real_of_float f
  | Kernel.LText s -> Printf.sprintf "\"%s\"" (escape_lean_string s)

let rec render_pat env ?(parens = false) (p : Kernel.pat) =
  let wrap s = if parens then "(" ^ s ^ ")" else s in
  match p.it with
  | Kernel.PWild -> "_"
  | Kernel.PVar v -> sanitize_ident v
  | Kernel.PLit l -> render_lit l
  | Kernel.PCon (Kernel.Hashed h, ps) -> (
      let cname = resolve_con_name env h in
      match ps with
      | [] -> cname
      | _ ->
          let args = List.map (render_pat env ~parens:true) ps in
          wrap (cname ^ " " ^ String.concat " " args))
  | Kernel.PCon (Kernel.Named n, ps) -> (
      let cname = sanitize_ident n in
      match ps with
      | [] -> cname
      | _ -> wrap (cname ^ " " ^ String.concat " " (List.map (render_pat env ~parens:true) ps)))
  | Kernel.PTuple [] -> "()"
  | Kernel.PTuple [ p ] -> render_pat env ~parens p
  | Kernel.PTuple ps -> "(" ^ String.concat ", " (List.map (render_pat env ~parens:false) ps) ^ ")"
  | Kernel.PAs (v, inner) -> wrap (sanitize_ident v ^ "@" ^ render_pat env ~parens:true inner)

(* ------------------------------------------------------------------ *)
(* Free-variable check for tail-resumptive handler validation          *)
(* ------------------------------------------------------------------ *)

let rec pat_binds name (p : Kernel.pat) =
  match p.it with
  | Kernel.PWild | Kernel.PLit _ -> false
  | Kernel.PVar v -> String.equal v name
  | Kernel.PCon (_, ps) | Kernel.PTuple ps -> List.exists (pat_binds name) ps
  | Kernel.PAs (v, inner) -> String.equal v name || pat_binds name inner

let rec free_in_expr name (e : Kernel.expr) =
  match e.it with
  | Kernel.Lit _ | Kernel.Ref _ | Kernel.GroupRef _ | Kernel.Quote _ -> false
  | Kernel.Var v -> String.equal v name
  | Kernel.Lam (ps, b) -> (not (List.exists (pat_binds name) ps)) && free_in_expr name b
  | Kernel.App (fn, args) -> free_in_expr name fn || List.exists (free_in_expr name) args
  | Kernel.Let { isrec; binder; value; body } ->
      let in_val = (not (isrec && pat_binds name binder)) && free_in_expr name value in
      let in_body = (not (pat_binds name binder)) && free_in_expr name body in
      in_val || in_body
  | Kernel.Match (s, cs) ->
      free_in_expr name s
      || List.exists
           (fun (c : Kernel.clause) -> (not (pat_binds name c.cpat)) && free_in_expr name c.cbody)
           cs
  | Kernel.Tuple es -> List.exists (free_in_expr name) es
  | Kernel.Handle { body; ret; ops } ->
      free_in_expr name body
      || ((not (pat_binds name ret.rbinder)) && free_in_expr name ret.rbody)
      || List.exists
           (fun (o : Kernel.opclause) ->
             (not (String.equal o.resume name || List.exists (pat_binds name) o.params))
             && free_in_expr name o.obody)
           ops
  | Kernel.Unquote e | Kernel.Ann (e, _) -> free_in_expr name e

(* ------------------------------------------------------------------ *)
(* Expression lowering (pure & JDist monadic modes)                    *)
(* ------------------------------------------------------------------ *)

type emit_ctx = {
  env : env;
  group_members : (int, string * Hash.t) Hashtbl.t;
  active_readers : (Hash.t * string) list; (* eff_hash -> lean var holding the eff struct *)
}

let resolve_term_ref env h =
  if is_enum_run env.benv h then Ok ("JDist.run", false, [])
  else
    match Store.locate (Check.store env.cctx) h with
    | Error ds -> Error ds
    | Ok located -> (
        match located.decl.it with
        | Kernel.DefTerm [ b ] -> (
            match builtin_marker_of_expr b.value with
            | Some m -> (
                match lean_builtin_term_of_marker m with
                | Some lname -> Ok (lname, false, [])
                | None ->
                    err_builtin
                      (Printf.sprintf "Builtin `%s` is not supported in Tier 1 Lean export." m))
            | None -> (
                match Hashtbl.find_opt env.term_names h with
                | Some lname -> (
                    match Hashtbl.find_opt env.term_sigs h with
                    | Some sig_info -> Ok (lname, sig_info.has_dist, sig_info.reader_effs)
                    | None -> Ok (lname, false, []))
                | None -> Ok (sanitize_ident (Check.name_of env.cctx h), false, [])))
        | _ -> (
            match Hashtbl.find_opt env.term_names h with
            | Some lname -> (
                match Hashtbl.find_opt env.term_sigs h with
                | Some sig_info -> Ok (lname, sig_info.has_dist, sig_info.reader_effs)
                | None -> Ok (lname, false, []))
            | None -> Ok (sanitize_ident (Check.name_of env.cctx h), false, [])))

let lookup_reader_var ctx eff_h =
  match List.find_opt (fun (h, _) -> Hash.equal h eff_h) ctx.active_readers with
  | Some (_, v) -> Ok v
  | None ->
      err_effect
        (Printf.sprintf "Reader effect `%s` is required here but not in scope."
           (Check.name_of ctx.env.cctx eff_h))

let rec expr_has_dist_effect ctx (e : Kernel.expr) =
  match e.it with
  | Kernel.Lit _ | Kernel.Var _ | Kernel.Quote _ | Kernel.Ref _ | Kernel.GroupRef _ -> false
  | Kernel.Lam _ -> false
  | Kernel.App (fn, args) ->
      let call_is_dist =
        match fn.it with
        | Kernel.Ref (h, Kernel.Op) ->
            let is_s =
              match ctx.env.benv.dist_sample_op with Some s -> Hash.equal h s | None -> false
            in
            let is_o =
              match ctx.env.benv.dist_observe_op with Some o -> Hash.equal h o | None -> false
            in
            is_s || is_o
        | Kernel.Ref (h, Kernel.Term) -> (
            match Hashtbl.find_opt ctx.env.term_sigs h with Some s -> s.has_dist | None -> false)
        | Kernel.GroupRef i -> (
            match Hashtbl.find_opt ctx.group_members i with
            | Some (_, h) -> (
                match Hashtbl.find_opt ctx.env.term_sigs h with
                | Some s -> s.has_dist
                | None -> false)
            | None -> false)
        | _ -> false
      in
      call_is_dist || expr_has_dist_effect ctx fn || List.exists (expr_has_dist_effect ctx) args
  | Kernel.Let { value; body; _ } -> expr_has_dist_effect ctx value || expr_has_dist_effect ctx body
  | Kernel.Match (s, cs) ->
      expr_has_dist_effect ctx s
      || List.exists (fun (c : Kernel.clause) -> expr_has_dist_effect ctx c.cbody) cs
  | Kernel.Tuple es -> List.exists (expr_has_dist_effect ctx) es
  | Kernel.Handle { body; ret; ops } ->
      expr_has_dist_effect ctx body
      || expr_has_dist_effect ctx ret.rbody
      || List.exists (fun (o : Kernel.opclause) -> expr_has_dist_effect ctx o.obody) ops
  | Kernel.Unquote e | Kernel.Ann (e, _) -> expr_has_dist_effect ctx e

let is_identity_ret (r : Kernel.ret) =
  match (r.rbinder.it, r.rbody.it) with
  | Kernel.PVar v1, Kernel.Var v2 -> String.equal v1 v2
  | _ -> false

let extract_tail_resumptive_rhs (op : Kernel.opclause) =
  match op.obody.it with
  | Kernel.App ({ it = Kernel.Var fn; _ }, [ rhs ])
    when String.equal fn op.resume && not (free_in_expr op.resume rhs) ->
      Ok rhs
  | _ ->
      err_handle
        (Printf.sprintf "Operation clause with resume `%s` is not tail-resumptive (`resume(expr)`)."
           op.resume)

let rec emit_pure_expr ctx (e : Kernel.expr) : (string, Diag.t list) result =
  match e.it with
  | Kernel.Lit l -> Ok (render_lit l)
  | Kernel.Var v -> Ok (sanitize_ident v)
  | Kernel.GroupRef i -> (
      match Hashtbl.find_opt ctx.group_members i with
      | Some (name, _) -> Ok name
      | None -> err_expr (Printf.sprintf "Unresolved internal group reference %d." i))
  | Kernel.Ref (h, Kernel.Con) -> Ok (resolve_con_name ctx.env h)
  | Kernel.Ref (h, Kernel.Term) -> (
      match resolve_term_ref ctx.env h with
      | Error _ as e -> e
      | Ok (name, _, []) -> Ok name
      | Ok (name, _, readers) -> (
          let rec gather acc = function
            | [] -> Ok (List.rev acc)
            | eh :: rest -> (
                match lookup_reader_var ctx eh with
                | Error _ as e -> e
                | Ok v -> gather (v :: acc) rest)
          in
          match gather [] readers with
          | Error _ as e -> e
          | Ok rvars -> Ok ("(" ^ String.concat " " (name :: rvars) ^ ")")))
  | Kernel.Ref (h, Kernel.Op) -> (
      match Hashtbl.find_opt ctx.env.op_owner h with
      | Some (info, field, _) -> (
          match lookup_reader_var ctx info.eff_hash with
          | Error _ as e -> e
          | Ok v -> Ok (Printf.sprintf "%s.%s" v field))
      | None ->
          err_effect
            (Printf.sprintf "Operation `%s` cannot be used as a pure value in Tier 1."
               (Check.name_of ctx.env.cctx h)))
  | Kernel.Lam (ps, body) -> (
      let param_s =
        match ps with
        | [] -> "(_ : Unit)"
        | _ -> String.concat " " (List.map (render_pat ctx.env ~parens:true) ps)
      in
      let body_has_dist = expr_has_dist_effect ctx body in
      let body_res = if body_has_dist then emit_dist_expr ctx body else emit_pure_expr ctx body in
      match body_res with
      | Error _ as e -> e
      | Ok b_s -> Ok (Printf.sprintf "(fun %s => %s)" param_s b_s))
  | Kernel.App (fn, args) -> emit_pure_app ctx fn args
  | Kernel.Let { isrec = true; binder; _ } ->
      err_expr
        (Printf.sprintf
           "Local recursive `let rec` (`%s`) is not supported in Tier 1; lift it to a top-level \
            definition."
           (render_pat ctx.env binder))
  | Kernel.Let { isrec = false; binder; value; body } -> (
      match (emit_pure_expr ctx value, emit_pure_expr ctx body) with
      | Error ds, _ | _, Error ds -> Error ds
      | Ok v_s, Ok b_s ->
          Ok (Printf.sprintf "(let %s := %s\n  %s)" (render_pat ctx.env binder) v_s b_s))
  | Kernel.Match (scrut, clauses) -> (
      match emit_pure_expr ctx scrut with
      | Error _ as e -> e
      | Ok s_s -> (
          let rec emit_clauses acc = function
            | [] -> Ok (List.rev acc)
            | (c : Kernel.clause) :: rest -> (
                match emit_pure_expr ctx c.cbody with
                | Error _ as e -> e
                | Ok b_s ->
                    let line = Printf.sprintf "| %s => %s" (render_pat ctx.env c.cpat) b_s in
                    emit_clauses (line :: acc) rest)
          in
          match emit_clauses [] clauses with
          | Error _ as e -> e
          | Ok lines -> Ok (Printf.sprintf "(match %s with\n  %s)" s_s (String.concat "\n  " lines))
          ))
  | Kernel.Tuple [] -> Ok "()"
  | Kernel.Tuple [ x ] -> emit_pure_expr ctx x
  | Kernel.Tuple es ->
      let rec go acc = function
        | [] -> Ok ("(" ^ String.concat ", " (List.rev acc) ^ ")")
        | x :: xs -> (
            match emit_pure_expr ctx x with Error _ as e -> e | Ok s -> go (s :: acc) xs)
      in
      go [] es
  | Kernel.Handle { body; ret; ops } -> emit_handle ctx ~in_dist:false ~body ~ret ~ops
  | Kernel.Quote _ -> err_expr "`quote` expressions are outside Tier 1 Lean export."
  | Kernel.Unquote _ -> err_expr "`unquote` expressions are outside Tier 1 Lean export."
  | Kernel.Ann (e, ty) -> (
      match emit_pure_expr ctx e with
      | Error _ as err -> err
      | Ok e_s -> Ok (Printf.sprintf "(%s : %s)" e_s (render_kernel_ty ctx.env ty)))

and emit_pure_app ctx fn args =
  let rec emit_args acc = function
    | [] -> Ok (List.rev acc)
    | a :: rest -> (
        match emit_pure_expr ctx a with Error _ as e -> e | Ok s -> emit_args (s :: acc) rest)
  in
  match emit_args [] args with
  | Error _ as e -> e
  | Ok arg_ss -> (
      let apply_args head_s =
        match arg_ss with
        | [] -> Printf.sprintf "(%s ())" head_s
        | _ ->
            let parenthesized = List.map (fun s -> "(" ^ s ^ ")") arg_ss in
            Printf.sprintf "(%s %s)" head_s (String.concat " " parenthesized)
      in
      match fn.it with
      | Kernel.Ref (h, Kernel.Con) -> (
          let cname = resolve_con_name ctx.env h in
          match arg_ss with [] -> Ok cname | _ -> Ok (apply_args cname))
      | Kernel.Ref (h, Kernel.Term) -> (
          match resolve_term_ref ctx.env h with
          | Error _ as e -> e
          | Ok (name, has_dist, readers) -> (
              if has_dist then
                err_effect
                  (Printf.sprintf
                     "Calling dist-effectful `%s` inside a pure expression is not supported." name)
              else
                let rec gather acc = function
                  | [] -> Ok (List.rev acc)
                  | eh :: rest -> (
                      match lookup_reader_var ctx eh with
                      | Error _ as e -> e
                      | Ok v -> gather (v :: acc) rest)
                in
                match gather [] readers with
                | Error _ as e -> e
                | Ok rvars ->
                    let head = String.concat " " (name :: rvars) in
                    Ok (apply_args head)))
      | Kernel.GroupRef i -> (
          match Hashtbl.find_opt ctx.group_members i with
          | None -> err_expr (Printf.sprintf "Unresolved group ref %d." i)
          | Some (name, h) -> (
              let readers =
                match Hashtbl.find_opt ctx.env.term_sigs h with
                | Some s -> s.reader_effs
                | None -> []
              in
              let rec gather acc = function
                | [] -> Ok (List.rev acc)
                | eh :: rest -> (
                    match lookup_reader_var ctx eh with
                    | Error _ as e -> e
                    | Ok v -> gather (v :: acc) rest)
              in
              match gather [] readers with
              | Error _ as e -> e
              | Ok rvars ->
                  let head = String.concat " " (name :: rvars) in
                  Ok (apply_args head)))
      | Kernel.Ref (h, Kernel.Op) -> (
          match Hashtbl.find_opt ctx.env.op_owner h with
          | Some (info, field, _) -> (
              match lookup_reader_var ctx info.eff_hash with
              | Error _ as e -> e
              | Ok v -> Ok (apply_args (Printf.sprintf "%s.%s" v field)))
          | None ->
              err_effect
                (Printf.sprintf "Operation `%s` cannot be called in a pure expression."
                   (Check.name_of ctx.env.cctx h)))
      | _ -> (
          match emit_pure_expr ctx fn with Error _ as e -> e | Ok fn_s -> Ok (apply_args fn_s)))

and emit_handle ctx ~in_dist ~body ~(ret : Kernel.ret) ~ops =
  match ops with
  | [] ->
      if is_identity_ret ret then
        if in_dist then emit_dist_expr ctx body else emit_pure_expr ctx body
      else err_handle "Empty handler with non-identity return clause is not supported in Tier 1."
  | first_op :: _ -> (
      let resolve_op_hash = function
        | Kernel.Hashed h -> Ok h
        | Kernel.Named n -> err_handle (Printf.sprintf "Unresolved operation `%s` in handler." n)
      in
      match resolve_op_hash first_op.op with
      | Error _ as e -> e
      | Ok first_h -> (
          match Hashtbl.find_opt ctx.env.op_owner first_h with
          | None ->
              err_handle
                (Printf.sprintf
                   "Handler for `%s` is not a Tier 1 reader effect handler (use `dist.enumerate` \
                    for `dist`)."
                   (Check.name_of ctx.env.cctx first_h))
          | Some (info, _, _) -> (
              (* Verify every op clause belongs to [info] and is tail-resumptive *)
              let rec build_fields acc = function
                | [] -> Ok (List.rev acc)
                | (op : Kernel.opclause) :: rest -> (
                    match resolve_op_hash op.op with
                    | Error _ as e -> e
                    | Ok oh -> (
                        match Hashtbl.find_opt ctx.env.op_owner oh with
                        | Some (info', field, _) when Hash.equal info'.eff_hash info.eff_hash -> (
                            match extract_tail_resumptive_rhs op with
                            | Error _ as e -> e
                            | Ok rhs -> (
                                match emit_pure_expr ctx rhs with
                                | Error _ as e -> e
                                | Ok rhs_s ->
                                    let ps =
                                      match op.params with
                                      | [] -> "(_ : Unit)"
                                      | _ ->
                                          String.concat " "
                                            (List.map (render_pat ctx.env ~parens:true) op.params)
                                    in
                                    let entry =
                                      Printf.sprintf "%s := fun %s => %s" field ps rhs_s
                                    in
                                    build_fields (entry :: acc) rest))
                        | _ ->
                            err_handle
                              "Tier 1 reader handlers must handle operations of a single reader \
                               effect."))
              in
              match build_fields [] ops with
              | Error _ as e -> e
              | Ok fields -> (
                  let eff_var = fresh_tmp ctx.env ("eff_" ^ info.struct_name) in
                  let ctx' =
                    { ctx with active_readers = (info.eff_hash, eff_var) :: ctx.active_readers }
                  in
                  let body_res =
                    if in_dist then emit_dist_expr ctx' body else emit_pure_expr ctx' body
                  in
                  match body_res with
                  | Error _ as e -> e
                  | Ok body_s -> (
                      let struct_lit =
                        Printf.sprintf "({ %s } : %s)" (String.concat ", " fields) info.struct_name
                      in
                      if is_identity_ret ret then
                        Ok (Printf.sprintf "(let %s := %s\n  %s)" eff_var struct_lit body_s)
                      else if in_dist then
                        match emit_dist_expr ctx ret.rbody with
                        | Error _ as e -> e
                        | Ok r_s ->
                            Ok
                              (Printf.sprintf "(let %s := %s\n  JDist.bind (%s) (fun %s => %s))"
                                 eff_var struct_lit body_s
                                 (render_pat ctx.env ~parens:true ret.rbinder)
                                 r_s)
                      else
                        match emit_pure_expr ctx ret.rbody with
                        | Error _ as e -> e
                        | Ok r_s ->
                            Ok
                              (Printf.sprintf "(let %s := %s\n  let %s := %s\n  %s)" eff_var
                                 struct_lit (render_pat ctx.env ret.rbinder) body_s r_s))))))

(** Emit an expression in the [JDist] monad (returns a Lean expression of type [JDist α]). *)
and emit_dist_expr ctx (e : Kernel.expr) : (string, Diag.t list) result =
  if not (expr_has_dist_effect ctx e) then
    match emit_pure_expr ctx e with
    | Error _ as err -> err
    | Ok s -> Ok (Printf.sprintf "(JDist.pure %s)" s)
  else
    let hoist_arg a =
      if expr_has_dist_effect ctx a then
        match emit_dist_expr ctx a with
        | Error _ as err -> err
        | Ok d_s ->
            let v = fresh_tmp ctx.env "d" in
            Ok (v, Some (v, d_s))
      else match emit_pure_expr ctx a with Error _ as err -> err | Ok p_s -> Ok (p_s, None)
    in
    let wrap_binds binds inner =
      List.fold_right
        (fun (v, d_s) acc -> Printf.sprintf "(JDist.bind %s (fun %s => %s))" d_s v acc)
        binds inner
    in
    match e.it with
    | Kernel.Let { isrec = true; binder; _ } ->
        err_expr
          (Printf.sprintf "Local recursive `let rec` (`%s`) is not supported in Tier 1."
             (render_pat ctx.env binder))
    | Kernel.Let { isrec = false; binder; value; body } -> (
        if expr_has_dist_effect ctx value then
          match (emit_dist_expr ctx value, emit_dist_expr ctx body) with
          | Error ds, _ | _, Error ds -> Error ds
          | Ok v_s, Ok b_s ->
              Ok
                (Printf.sprintf "(JDist.bind %s (fun %s => %s))" v_s
                   (render_pat ctx.env ~parens:true binder)
                   b_s)
        else
          match (emit_pure_expr ctx value, emit_dist_expr ctx body) with
          | Error ds, _ | _, Error ds -> Error ds
          | Ok v_s, Ok b_s ->
              Ok (Printf.sprintf "(let %s := %s\n  %s)" (render_pat ctx.env binder) v_s b_s))
    | Kernel.Match (scrut, clauses) -> (
        match hoist_arg scrut with
        | Error _ as err -> err
        | Ok (s_s, bind_opt) -> (
            let rec emit_cs acc = function
              | [] -> Ok (List.rev acc)
              | (c : Kernel.clause) :: rest -> (
                  match emit_dist_expr ctx c.cbody with
                  | Error _ as err -> err
                  | Ok b_s ->
                      emit_cs
                        (Printf.sprintf "| %s => %s" (render_pat ctx.env c.cpat) b_s :: acc)
                        rest)
            in
            match emit_cs [] clauses with
            | Error _ as err -> err
            | Ok lines ->
                let m_s = Printf.sprintf "(match %s with\n  %s)" s_s (String.concat "\n  " lines) in
                Ok (wrap_binds (Option.to_list bind_opt) m_s)))
    | Kernel.Tuple es ->
        let rec go vals binds = function
          | [] ->
              let tup =
                match List.rev vals with
                | [] -> "()"
                | [ x ] -> x
                | xs -> "(" ^ String.concat ", " xs ^ ")"
              in
              Ok (wrap_binds (List.rev binds) (Printf.sprintf "(JDist.pure %s)" tup))
          | x :: xs -> (
              match hoist_arg x with
              | Error _ as err -> err
              | Ok (v, b) -> go (v :: vals) (Option.to_list b @ binds) xs)
        in
        go [] [] es
    | Kernel.Handle { body; ret; ops } -> emit_handle ctx ~in_dist:true ~body ~ret ~ops
    | Kernel.App (fn, args) -> (
        let rec hoist_all vals binds = function
          | [] -> Ok (List.rev vals, List.rev binds)
          | a :: rest -> (
              match hoist_arg a with
              | Error _ as err -> err
              | Ok (v, b) -> hoist_all (v :: vals) (Option.to_list b @ binds) rest)
        in
        match hoist_all [] [] args with
        | Error _ as err -> err
        | Ok (arg_ss, binds) -> (
            let apply_args head_s =
              match arg_ss with
              | [] -> Printf.sprintf "(%s ())" head_s
              | _ ->
                  Printf.sprintf "(%s %s)" head_s
                    (String.concat " " (List.map (fun s -> "(" ^ s ^ ")") arg_ss))
            in
            match fn.it with
            | Kernel.Ref (h, Kernel.Op)
              when Option.fold ~none:false ~some:(Hash.equal h) ctx.env.benv.dist_sample_op ->
                Ok (wrap_binds binds (apply_args "JDist.sample"))
            | Kernel.Ref (h, Kernel.Op)
              when Option.fold ~none:false ~some:(Hash.equal h) ctx.env.benv.dist_observe_op ->
                Ok (wrap_binds binds (apply_args "JDist.observe"))
            | Kernel.Ref (h, Kernel.Term) -> (
                match resolve_term_ref ctx.env h with
                | Error _ as err -> err
                | Ok (name, has_dist, readers) -> (
                    let rec gather acc = function
                      | [] -> Ok (List.rev acc)
                      | eh :: rest -> (
                          match lookup_reader_var ctx eh with
                          | Error _ as err -> err
                          | Ok v -> gather (v :: acc) rest)
                    in
                    match gather [] readers with
                    | Error _ as err -> err
                    | Ok rvars ->
                        let head = String.concat " " (name :: rvars) in
                        let call_s = apply_args head in
                        let inner =
                          if has_dist then call_s else Printf.sprintf "(JDist.pure %s)" call_s
                        in
                        Ok (wrap_binds binds inner)))
            | Kernel.GroupRef i -> (
                match Hashtbl.find_opt ctx.group_members i with
                | None -> err_expr (Printf.sprintf "Unresolved group ref %d." i)
                | Some (name, h) -> (
                    let has_dist, readers =
                      match Hashtbl.find_opt ctx.env.term_sigs h with
                      | Some s -> (s.has_dist, s.reader_effs)
                      | None -> (false, [])
                    in
                    let rec gather acc = function
                      | [] -> Ok (List.rev acc)
                      | eh :: rest -> (
                          match lookup_reader_var ctx eh with
                          | Error _ as err -> err
                          | Ok v -> gather (v :: acc) rest)
                    in
                    match gather [] readers with
                    | Error _ as err -> err
                    | Ok rvars ->
                        let head = String.concat " " (name :: rvars) in
                        let call_s = apply_args head in
                        let inner =
                          if has_dist then call_s else Printf.sprintf "(JDist.pure %s)" call_s
                        in
                        Ok (wrap_binds binds inner)))
            | Kernel.Ref (h, Kernel.Con) ->
                let cname = resolve_con_name ctx.env h in
                let call_s = match arg_ss with [] -> cname | _ -> apply_args cname in
                Ok (wrap_binds binds (Printf.sprintf "(JDist.pure %s)" call_s))
            | Kernel.Ref (h, Kernel.Op) -> (
                match Hashtbl.find_opt ctx.env.op_owner h with
                | Some (info, field, _) -> (
                    match lookup_reader_var ctx info.eff_hash with
                    | Error _ as err -> err
                    | Ok v ->
                        let call_s = apply_args (Printf.sprintf "%s.%s" v field) in
                        Ok (wrap_binds binds (Printf.sprintf "(JDist.pure %s)" call_s)))
                | None ->
                    err_effect
                      (Printf.sprintf "Operation `%s` is not supported in Tier 1 Lean export."
                         (Check.name_of ctx.env.cctx h)))
            | _ -> (
                match hoist_arg fn with
                | Error _ as err -> err
                | Ok (fn_s, fn_bind) ->
                    let all_binds = Option.to_list fn_bind @ binds in
                    Ok (wrap_binds all_binds (Printf.sprintf "(JDist.pure %s)" (apply_args fn_s)))))
        )
    | Kernel.Ann (e, _) -> emit_dist_expr ctx e
    | _ -> err_expr "Unsupported expression inside `dist` computation."

(* ------------------------------------------------------------------ *)
(* Declaration emitters                                                *)
(* ------------------------------------------------------------------ *)

let emit_def_type env (item : decl_item) =
  match item.decl.it with
  | Kernel.DefType { tname; tvars; cons; _ } ->
      let lean_tname = Hashtbl.find env.type_names item.decl_hash in
      let tv_binders =
        match tvars with
        | [] -> ""
        | _ ->
            " " ^ String.concat " " (List.map (fun v -> "(" ^ sanitize_ident v ^ " : Type)") tvars)
      in
      let result_ty =
        match tvars with
        | [] -> lean_tname
        | _ -> lean_tname ^ " " ^ String.concat " " (List.map sanitize_ident tvars)
      in
      let can_derive =
        List.for_all
          (fun (c : Kernel.conspec) ->
            List.for_all
              (fun (f : Kernel.field) -> kernel_ty_supports_deriving env.benv f.fty)
              c.fields)
          cons
      in
      let con_lines =
        List.map
          (fun (c : Kernel.conspec) ->
            let cname = sanitize_ident c.con_name in
            let field_tys =
              List.map (fun (f : Kernel.field) -> render_kernel_ty env ~parens:true f.fty) c.fields
            in
            let full_ty = String.concat " → " (field_tys @ [ result_ty ]) in
            Printf.sprintf "  | %s : %s" cname full_ty)
          cons
      in
      let deriving_line = if can_derive then "\n  deriving DecidableEq, Repr" else "" in
      Printf.sprintf "/-- Jacquard type `%s` (HASH_V0: #%s) -/\ninductive %s%s where\n%s%s\n" tname
        (Hash.to_hex item.decl_hash) lean_tname tv_binders (String.concat "\n" con_lines)
        deriving_line
  | _ -> ""

let emit_def_effect env (item : decl_item) =
  match item.decl.it with
  | Kernel.DefEffect { ename; evars; ops } ->
      let info = Hashtbl.find env.eff_infos item.decl_hash in
      let tv_binders =
        match evars with
        | [] -> ""
        | _ ->
            " " ^ String.concat " " (List.map (fun v -> "(" ^ sanitize_ident v ^ " : Type)") evars)
      in
      let field_lines =
        List.map
          (fun (op : Kernel.opspec) ->
            let fname = sanitize_ident op.op_name in
            let ps =
              match op.op_params with
              | [] -> [ "Unit" ]
              | _ -> List.map (render_kernel_ty env ~parens:true) op.op_params
            in
            let r = render_kernel_ty env ~parens:false op.op_result in
            Printf.sprintf "  %s : %s" fname (String.concat " → " (ps @ [ r ])))
          ops
      in
      Printf.sprintf "/-- Jacquard reader effect `%s` (HASH_V0: #%s) -/\nstructure %s%s where\n%s\n"
        ename (Hash.to_hex item.decl_hash) info.struct_name tv_binders
        (String.concat "\n" field_lines)
  | _ -> ""

let make_tv_map ty_vars =
  let tbl = Hashtbl.create (List.length ty_vars) in
  List.iteri
    (fun i id ->
      let name =
        if i < 26 then String.make 1 (Char.chr (Char.code 'a' + i)) else Printf.sprintf "t%d" (i + 1)
      in
      Hashtbl.replace tbl id name)
    ty_vars;
  tbl

let emit_single_binding env group_members (b : Kernel.binding) (member_hash : Hash.t) =
  let lname = Hashtbl.find env.term_names member_hash in
  let sig_info = Hashtbl.find env.term_sigs member_hash in
  let tv_map = make_tv_map sig_info.ty_vars in
  let tv_binders =
    List.map (fun id -> Printf.sprintf "{%s : Type}" (tv_name_of_id tv_map id)) sig_info.ty_vars
  in
  let beq_binders =
    List.map (fun id -> Printf.sprintf "[BEq %s]" (tv_name_of_id tv_map id)) sig_info.beq_ty_vars
  in
  let reader_binders, active_readers =
    List.fold_right
      (fun eh (bs, actives) ->
        let info = Hashtbl.find env.eff_infos eh in
        ( Printf.sprintf "(%s : %s)" info.param_name info.struct_name :: bs,
          (eh, info.param_name) :: actives ))
      sig_info.reader_effs ([], [])
  in
  let ctx = { env; group_members; active_readers } in
  match (sig_info.is_arrow, b.value.it) with
  | true, Kernel.Lam (pats, body) -> (
      let val_binders =
        match (pats, sig_info.param_tys) with
        | [], [] -> [ "(_ : Unit)" ]
        | _ ->
            List.map2
              (fun p ty ->
                Printf.sprintf "(%s : %s)" (render_pat env p) (render_types_ty env tv_map ty))
              pats sig_info.param_tys
      in
      let ret_ty_s =
        let base = render_types_ty env tv_map ~parens:sig_info.has_dist sig_info.ret_ty in
        if sig_info.has_dist then "JDist " ^ base else base
      in
      let body_res =
        if sig_info.has_dist then emit_dist_expr ctx body else emit_pure_expr ctx body
      in
      match body_res with
      | Error _ as e -> e
      | Ok body_s ->
          let all_binders = tv_binders @ beq_binders @ reader_binders @ val_binders in
          let binders_s =
            match all_binders with [] -> "" | _ -> " " ^ String.concat " " all_binders
          in
          Ok
            (Printf.sprintf "/-- Jacquard term `%s` (HASH_V0: #%s) -/\ndef %s%s : %s :=\n  %s\n"
               b.bname (Hash.to_hex member_hash) lname binders_s ret_ty_s body_s))
  | _ -> (
      let ret_ty_s = render_types_ty env tv_map sig_info.ret_ty in
      match emit_pure_expr ctx b.value with
      | Error _ as e -> e
      | Ok body_s ->
          let all_binders = tv_binders @ beq_binders @ reader_binders in
          let binders_s =
            match all_binders with [] -> "" | _ -> " " ^ String.concat " " all_binders
          in
          Ok
            (Printf.sprintf "/-- Jacquard term `%s` (HASH_V0: #%s) -/\ndef %s%s : %s :=\n  %s\n"
               b.bname (Hash.to_hex member_hash) lname binders_s ret_ty_s body_s))

let emit_def_term env (item : decl_item) =
  match item.decl.it with
  | Kernel.DefTerm bindings -> (
      let group_members = Hashtbl.create (List.length bindings) in
      let member_pairs =
        List.mapi
          (fun i (b : Kernel.binding) ->
            let _, mh = List.nth item.named i in
            let lname = Hashtbl.find env.term_names mh in
            Hashtbl.replace group_members i (lname, mh);
            (b, mh))
          bindings
      in
      let rec emit_all acc = function
        | [] -> Ok (List.rev acc)
        | (b, mh) :: rest -> (
            match emit_single_binding env group_members b mh with
            | Error _ as e -> e
            | Ok s -> emit_all (s :: acc) rest)
      in
      match emit_all [] member_pairs with
      | Error _ as e -> e
      | Ok [ single ] -> Ok single
      | Ok many -> Ok ("mutual\n" ^ String.concat "\n" many ^ "end\n"))
  | _ -> Ok ""

(* ------------------------------------------------------------------ *)
(* Top-level entry point                                               *)
(* ------------------------------------------------------------------ *)

let export_decls cctx ~options ~roots =
  let benv = build_builtin_env cctx in
  match collect_closure cctx benv roots with
  | Error _ as e -> e
  | Ok items -> (
      let env =
        {
          cctx;
          benv;
          type_names = Hashtbl.create 32;
          con_names = Hashtbl.create 64;
          term_names = Hashtbl.create 64;
          eff_infos = Hashtbl.create 16;
          op_owner = Hashtbl.create 32;
          term_sigs = Hashtbl.create 64;
          used_names = Hashtbl.create 128;
          tmp_counter = 0;
        }
      in
      (* Pass 1: register all type, constructor, effect, and term names *)
      List.iter
        (fun item ->
          match item.decl.it with
          | Kernel.DefType { tname; cons; _ } ->
              let ltname = alloc_unique_name env (sanitize_ident ~capitalize:true tname) in
              Hashtbl.replace env.type_names item.decl_hash ltname;
              List.iteri
                (fun i (c : Kernel.conspec) ->
                  (* item.named starts with (tname, decl_hash) followed by constructors *)
                  let cname = sanitize_ident c.con_name in
                  match List.nth_opt item.named (i + 1) with
                  | Some (_, ch) -> Hashtbl.replace env.con_names ch (ltname ^ "." ^ cname)
                  | None -> ())
                cons
          | Kernel.DefEffect { ename; ops; _ } ->
              let sname = alloc_unique_name env (sanitize_ident ~capitalize:true ename ^ "Eff") in
              let pname = "eff_" ^ sanitize_ident ename in
              let op_fields =
                List.mapi
                  (fun i (op : Kernel.opspec) ->
                    let fname = sanitize_ident op.op_name in
                    let _, oh = List.nth item.named (i + 1) in
                    (oh, fname, List.length op.op_params))
                  ops
              in
              let info = { eff_hash = item.decl_hash; struct_name = sname; param_name = pname } in
              Hashtbl.replace env.eff_infos item.decl_hash info;
              List.iter
                (fun (oh, fname, arity) -> Hashtbl.replace env.op_owner oh (info, fname, arity))
                op_fields
          | Kernel.DefTerm bindings ->
              List.iteri
                (fun i (b : Kernel.binding) ->
                  let _, mh = List.nth item.named i in
                  let lname = alloc_unique_name env (sanitize_ident b.bname) in
                  Hashtbl.replace env.term_names mh lname)
                bindings)
        items;
      (* Pass 2: compute checked term signatures and validate effect rows *)
      let rec check_sigs = function
        | [] -> Ok ()
        | item :: rest -> (
            match item.decl.it with
            | Kernel.DefTerm bindings ->
                let rec go i = function
                  | [] -> check_sigs rest
                  | (b : Kernel.binding) :: bs -> (
                      let _, mh = List.nth item.named i in
                      match compute_term_sig env mh b.value with
                      | Error _ as e -> e
                      | Ok s ->
                          Hashtbl.replace env.term_sigs mh s;
                          go (i + 1) bs)
                in
                go 0 bindings
            | _ -> check_sigs rest)
      in
      match check_sigs items with
      | Error _ as e -> e
      | Ok () -> (
          (* Pass 3: emit types, then effects, then terms in topological order *)
          let types_out =
            List.filter_map
              (fun item ->
                match item.decl.it with
                | Kernel.DefType _ -> Some (emit_def_type env item)
                | _ -> None)
              items
          in
          let effs_out =
            List.filter_map
              (fun item ->
                match item.decl.it with
                | Kernel.DefEffect _ -> Some (emit_def_effect env item)
                | _ -> None)
              items
          in
          let rec emit_terms acc = function
            | [] -> Ok (List.rev acc)
            | item :: rest -> (
                match item.decl.it with
                | Kernel.DefTerm _ -> (
                    match emit_def_term env item with
                    | Error _ as e -> e
                    | Ok s -> emit_terms (s :: acc) rest)
                | _ -> emit_terms acc rest)
          in
          match emit_terms [] items with
          | Error _ as e -> e
          | Ok terms_out ->
              let ns = sanitize_ident ~capitalize:true options.module_name in
              let src_line =
                match options.source_label with
                | Some f -> Printf.sprintf "-- Source: %s\n" f
                | None -> ""
              in
              let buf = Buffer.create 4096 in
              Buffer.add_string buf
                (Printf.sprintf "-- Generated by `jac export-lean` (Tier 1 contract fragment)\n%s\n"
                   src_line);
              Buffer.add_string buf lean_prelude;
              Buffer.add_string buf (Printf.sprintf "\nnamespace %s\n\n" ns);
              List.iter (fun s -> Buffer.add_string buf (s ^ "\n")) types_out;
              List.iter (fun s -> Buffer.add_string buf (s ^ "\n")) effs_out;
              List.iter (fun s -> Buffer.add_string buf (s ^ "\n")) terms_out;
              Buffer.add_string buf (Printf.sprintf "end %s\n" ns);
              Ok (Buffer.contents buf)))
