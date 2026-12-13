(* TEST.5: `jacquard test --scaffold FILE` writes an exploration-test skeleton for the `multi`
   effects FILE declares: a forwarding handler per effect that answers every operation through
   `explore.branch`, an `<effect>-runs` helper over `explore.all`, and one Case per entry point
   whose property is a TODO. The output is checked together with FILE before it is printed. *)

(* surface AST names are kernel names: kebab-case, PascalCase only when rendered *)
let pascal kernel = Surface_name.render Surface_name.Con kernel
let term kernel = Surface_name.render Surface_name.Term kernel

(* a generated name derived from [kernel]: a trailing `?` or `!` may only end a name, so it is
   dropped before the suffix; rendered, so a name that needs an escape gets one *)
(* every name a scaffold defines, as kernel names, collected while it is generated *)
let generated = ref []

let derived kernel suffix =
  let n = String.length kernel in
  let base =
    if n > 1 && (kernel.[n - 1] = '?' || kernel.[n - 1] = '!') then String.sub kernel 0 (n - 1)
    else kernel
  in
  let name = base ^ "-" ^ suffix in
  if not (List.mem name !generated) then generated := name :: !generated;
  term name

(* prelude names a scaffold relies on: a FILE that redefines one would change what the scaffold
   means (a FILE `Test` type, for example, hides its cases from discovery) *)
let relied_on_types = [ "test" ]
let relied_on_cons = [ "case"; "true"; "false" ]

let relied_on_terms =
  [
    "check.true";
    "list.all?";
    "explore.all";
    "explore.branch";
    "scaffold.todo-outcomes";
    "scaffold.todo-property";
    "scaffold.todo-argument";
  ]

(* names FILE binds, as kernel names, by kind: type names, constructors, and the names a call
   resolves to a term (terms, operations, generated field accessors) *)
type bound = { types : string list; cons : string list; terms : string list }

let no_names = { types = []; cons = []; terms = [] }

let file_names (tops : Surface_ast.top list) =
  List.fold_left
    (fun acc (top : Surface_ast.top) ->
      match top.it with
      | Surface_ast.Signature (name, _) | Surface_ast.Definition { name; _ } ->
          { acc with terms = name :: acc.terms }
      | Surface_ast.TypeDecl { name; constructors; _ } ->
          {
            acc with
            types = name :: acc.types;
            cons = List.map (fun (c : Surface_ast.constructor) -> c.name) constructors @ acc.cons;
          }
      | Surface_ast.EffectDecl { operations; _ } ->
          {
            acc with
            terms = List.map (fun (op : Surface_ast.operation) -> op.name) operations @ acc.terms;
          }
      | Surface_ast.TopExpr _ | Surface_ast.RawTop _ | Surface_ast.TopHole _ -> acc)
    no_names tops

(* a placeholder argument for a checked parameter type, chosen by the type's identity: a type
   FILE declares under a prelude type's name is another type and gets none *)
let placeholder (ty : Types.ty) =
  let prelude name = Prelude_identity.pinned_identity name Resolve.KType in
  let is name h = match prelude name with Some p -> Hash.equal p h | None -> false in
  match Types.repr ty with
  | Types.TCon (h, []) when is "int" h -> Some "0"
  | Types.TCon (h, []) when is "text" h -> Some "\"\""
  | Types.TCon (h, []) when is "bool" h -> Some "False"
  | Types.TCon (h, []) when is "real" h -> Some "0.0"
  | Types.TCon (h, [ _ ]) when is "list" h -> Some "[]"
  | Types.TTuple [] -> Some "()"
  (* a type variable: any value instantiates it *)
  | Types.TVar _ | Types.TSkolem _ -> Some "0"
  | _ -> None

(* the effects a checked type's arrows perform, outermost first *)
let rec arrow_effects (ty : Types.ty) =
  match Types.repr ty with
  | Types.TArrow (params, row, result) ->
      (Types.repr_row row).Types.effects
      @ List.concat_map arrow_effects params
      @ arrow_effects result
  | Types.TCon (_, args) | Types.TTuple args -> List.concat_map arrow_effects args
  | _ -> []

(** The names FILE installs, from its checked declarations (each with its introduced names and
    schemes): written in surface syntax or as a raw [jqd { }] block, including generated field
    accessors. *)
let installed_names (tops : (Kernel.top * (string * string) list) list) =
  List.fold_left
    (fun acc (top, signatures) ->
      match top with
      | Kernel.Expr _ -> acc
      | Kernel.Decl d -> (
          match d.Kernel.it with
          | Kernel.DefTerm bindings ->
              {
                acc with
                terms =
                  List.map (fun (b : Kernel.binding) -> b.bname) bindings
                  @ List.map fst signatures @ acc.terms;
              }
          | Kernel.DefType { tname; cons; _ } ->
              let con_names = List.map (fun (c : Kernel.conspec) -> c.con_name) cons in
              (* the type's other introduced names are its generated field accessors *)
              {
                types = tname :: acc.types;
                cons = con_names @ acc.cons;
                terms =
                  List.filter
                    (fun n -> n <> tname && not (List.mem n con_names))
                    (List.map fst signatures)
                  @ acc.terms;
              }
          | Kernel.DefEffect { ops; _ } ->
              { acc with terms = List.map (fun (o : Kernel.opspec) -> o.op_name) ops @ acc.terms }))
    no_names tops

(* The types and effects FILE installs. A later declaration of a name replaces an earlier one,
   as it does when names resolve; a type a declaration refers to by hash is found by its
   identity. *)
type installed_type = { tname : string; opaque : bool; con_fields : (string * int) list }
type installed_op = { oname : string; omode : Kernel.op_mode; arity : int; oresult : Kernel.ty }

type installed_effect = {
  ename : string;
  evars : string list;
  ops : installed_op list;
  ehashes : Hash.t list;  (** the identities this declaration introduced *)
  current : bool;  (** whether the effect's name is still bound to this declaration *)
  taken_ops : string list;
      (** operations whose names a later declaration took: a handler clause, written by name, would
          answer the other operation *)
}

(* A top-level term FILE installs, as checked: [current] when its name is still bound to it. *)
type entry = { name : string; scheme : Types.scheme; signature : string; current : bool }

type model = {
  cons_by_name : (string * installed_type) list;
      (** each constructor name with the type that declared it last *)
  types_by_name : (string * installed_type) list;
  types_by_hash : (Hash.t * installed_type) list;
  effects : installed_effect list;
}

let replace key value list =
  if List.mem_assoc key list then
    List.map (fun (k, v) -> if k = key then (k, value) else (k, v)) list
  else list @ [ (key, value) ]

let model_of ?(bound = fun _ _ -> None) (tops : (Kernel.top * Canon.decl_hashes option) list) =
  let hashes_of = function
    | None -> []
    | Some (ids : Canon.decl_hashes) -> ids.decl_hash :: List.map snd ids.named
  in
  let is_current kind name identity =
    match bound name kind with
    | Some h -> List.exists (Hash.equal h) (hashes_of identity)
    | None -> false
  in
  List.fold_left
    (fun model (top, identity) ->
      match top with
      | Kernel.Expr _ -> model
      | Kernel.Decl d -> (
          match d.Kernel.it with
          | Kernel.DefTerm _ -> model
          | Kernel.DefType { tname; opaque; cons; _ } ->
              let t =
                {
                  tname;
                  opaque;
                  con_fields =
                    List.map (fun (c : Kernel.conspec) -> (c.con_name, List.length c.fields)) cons;
                }
              in
              let hashes =
                match identity with
                | None -> []
                | Some (ids : Canon.decl_hashes) ->
                    ids.decl_hash
                    :: List.filter_map (fun (n, h) -> if n = tname then Some h else None) ids.named
              in
              {
                model with
                cons_by_name =
                  List.fold_left (fun acc (c, _) -> replace c t acc) model.cons_by_name t.con_fields;
                types_by_name = replace tname t model.types_by_name;
                types_by_hash = List.map (fun h -> (h, t)) hashes @ model.types_by_hash;
              }
          | Kernel.DefEffect { ename; evars; ops } ->
              let e =
                {
                  ename;
                  evars;
                  ehashes = hashes_of identity;
                  current = is_current Resolve.KEffect ename identity;
                  taken_ops =
                    List.filter_map
                      (fun (o : Kernel.opspec) ->
                        match (identity, bound o.op_name Resolve.KOp) with
                        | Some (ids : Canon.decl_hashes), Some now ->
                            if
                              (* an effect and its operation may share a spelling: any identity
                               this declaration introduced under the name will do *)
                              List.exists
                                (fun (n, mine) -> n = o.op_name && Hash.equal mine now)
                                ids.named
                            then None
                            else Some o.op_name
                        | _ -> None)
                      ops;
                  ops =
                    List.map
                      (fun (o : Kernel.opspec) ->
                        {
                          oname = o.op_name;
                          omode = o.op_mode;
                          arity = List.length o.op_params;
                          oresult = o.op_result;
                        })
                      ops;
                }
              in
              (* every declaration is kept: a function checked against an earlier declaration of
                 the name performs that one, not the one the name is bound to now *)
              (* a declaration repeated unchanged is the same declaration: one record *)
              let effects =
                List.filter_map
                  (fun x ->
                    if x.ename <> ename then Some x
                    else if x.ehashes <> [] && x.ehashes = e.ehashes then None
                    else Some { x with current = false })
                  model.effects
                @ [ { e with current = e.current || bound ename Resolve.KEffect = None } ]
              in
              { model with effects }))
    { cons_by_name = []; types_by_name = []; types_by_hash = []; effects = [] }
    tops

(* The finite outcomes of an operation's result type, when they can be listed: Bool, (), or a
   non-opaque type FILE installs whose constructors all take no fields. *)
let outcomes model (ty : Kernel.ty) =
  let listed (t : installed_type) =
    (* a type FILE declared again later keeps its identity in the operation, but its constructor
       names may now build the later type: its outcomes cannot be written down *)
    let still_named =
      List.for_all
        (fun (c, _) ->
          match List.assoc_opt c model.cons_by_name with Some owner -> owner == t | None -> false)
        t.con_fields
    in
    if
      still_named && (not t.opaque) && t.con_fields <> []
      && List.for_all (fun (_, n) -> n = 0) t.con_fields
    then Some (List.map (fun (c, _) -> pascal c) t.con_fields)
    else None
  in
  let prelude_bool = Prelude_identity.pinned_identity "bool" Resolve.KType in
  match ty.Kernel.it with
  | Kernel.TTuple [] -> Some [ "()" ]
  | Kernel.TRef (Kernel.Hashed h) -> (
      match List.assoc_opt h model.types_by_hash with
      | Some t -> listed t
      | None -> if Some h = prelude_bool then Some [ "False"; "True" ] else None)
  | Kernel.TRef (Kernel.Named n) -> (
      match List.assoc_opt n model.types_by_name with
      | Some t -> listed t
      | None -> if n = "bool" then Some [ "False"; "True" ] else None)
  | _ -> None

(** [generate ?installed ~file ~tops ~signatures ()] is [Ok (Some text)], the scaffold; [Ok None]
    when FILE declares no [multi] effect to explore; or [Error cause] when FILE binds a name the
    scaffold defines or relies on, so the scaffold would not test what it says. [signatures] maps
    each top-level term to its checked signature. *)
let generate ?(installed = no_names) ~model ~file ~(tops : Surface_ast.top list)
    ~(entries : entry list) () =
  generated := [];
  let surface = file_names tops in
  let own_types = installed.types @ surface.types
  and own_cons = installed.cons @ surface.cons
  and own_terms = installed.terms @ surface.terms in
  (* a name the scaffold binds locally; beside a constructor of FILE spelled the same it would
     be flagged (W1201), so it takes a suffix until it is free *)
  let rec local name = if List.mem name own_cons then local (name ^ "x") else name in
  let explorable (e : installed_effect) =
    e.current && e.taken_ops = [] && e.evars = [] && e.ops <> []
    && List.for_all (fun o -> o.omode = Kernel.Multi) e.ops
  in
  let effect_of hash =
    List.find_opt
      (fun (e : installed_effect) -> List.exists (Hash.equal hash) e.ehashes)
      model.effects
  in
  let effects =
    List.filter_map
      (fun (e : installed_effect) -> if explorable e then Some (e.ename, e.ops) else None)
      model.effects
  in
  let why_skipped (e : installed_effect) =
    if not e.current then "a later declaration of the name replaces it"
    else if e.taken_ops <> [] then
      Printf.sprintf "a later declaration took the name of its operation %s"
        (String.concat ", " (List.map term e.taken_ops))
    else if e.evars <> [] then "it takes parameters"
    else if e.ops = [] then "it has no operations"
    else "it is not `multi`"
  in
  let skipped_effects =
    List.filter_map
      (fun (e : installed_effect) ->
        (* one line per name: an earlier declaration is mentioned only when the current one of
           that name is explored *)
        let current_skipped =
          List.exists
            (fun (x : installed_effect) -> x.ename = e.ename && x.current && not (explorable x))
            model.effects
        in
        if explorable e || ((not e.current) && current_skipped) then None
        else Some (Surface_name.render Surface_name.Effect e.ename, why_skipped e))
      model.effects
    |> List.sort_uniq compare
  in
  if effects = [] then
    match skipped_effects with
    | [] -> Ok None
    | skipped ->
        Error
          (Printf.sprintf "%s declares no effect the scaffold can explore: %s" file
             (String.concat "; "
                (List.map (fun (name, why) -> name ^ " is skipped because " ^ why) skipped)))
  else
    let b = Buffer.create 2048 in
    let line fmt =
      Printf.ksprintf
        (fun s ->
          Buffer.add_string b s;
          Buffer.add_char b '\n')
        fmt
    in
    line "-- Exploration tests for %s, generated by `jacquard test --scaffold`." file;
    line "-- Save next to it and run: jacquard test %s <this file>" file;
    List.iter (fun (name, why) -> line "-- %s is not explored: %s." name why) skipped_effects;
    line "";
    (* operations whose outcomes cannot be listed come first: the formatter places a definition
       before its first use, which would otherwise move it above this header *)
    let todo_outcomes =
      List.concat_map
        (fun (_, operations) ->
          List.filter_map
            (fun op ->
              match outcomes model op.oresult with None -> Some op.oname | Some _ -> None)
            operations)
        effects
    in
    List.iter
      (fun op ->
        line
          "-- TODO: list the outcomes of %s; an empty list prunes every execution that reaches it"
          op;
        line "%s() = scaffold.todo-outcomes()" (derived op "outcomes");
        line "")
      todo_outcomes;
    List.iter
      (fun (name, operations) ->
        line "%s(%s) = handle %s() {" (derived name "world") (local "body") (local "body");
        line "  | return %s -> %s" (local "v") (local "v");
        List.iter
          (fun op ->
            (* the arguments are not used: `_` binds nothing, so no constructor can shadow it *)
            let params = List.init op.arity (fun _ -> "_") in
            let answer =
              match outcomes model op.oresult with
              | Some [ "()" ] -> "()"
              | Some listed ->
                  Printf.sprintf "explore.branch(\"%s\", [%s])" op.oname (String.concat ", " listed)
              | None ->
                  Printf.sprintf "explore.branch(\"%s\", %s())" op.oname
                    (derived op.oname "outcomes")
            in
            line "  | %s(%s) resume %s -> %s(%s)"
              (Surface_name.render Surface_name.Op op.oname)
              (String.concat ", " params) (local "k") (local "k") answer)
          operations;
        line "}";
        line "";
        line "%s(%s) = explore.all(fn () -> %s(%s))" (derived name "runs") (local "thunk")
          (derived name "world") (local "thunk");
        line "")
      effects;
    let shown hash =
      match effect_of hash with
      | Some e -> Surface_name.render Surface_name.Effect e.ename
      | None -> "another effect"
    in
    let cases = ref 0 in
    (* one decision per name: the definition the name is bound to, which is the one a Case calls *)
    List.iter
      (fun (entry : entry) ->
        let name = entry.name and signature = entry.signature in
        let file_effect hash = effect_of hash <> None in
        let explored hash = match effect_of hash with Some e -> explorable e | None -> false in
        match Types.repr entry.scheme.Types.ty with
        | Types.TArrow (params, row, result) -> (
            let performed = (Types.repr_row row).Types.effects in
            let inner = arrow_effects result in
            match List.filter (fun h -> file_effect h && not (explored h)) performed with
            | skipped :: _ ->
                line "-- TODO: %s performs %s, which is not explored (%s); write its case." name
                  (shown skipped)
                  (match effect_of skipped with Some e -> why_skipped e | None -> "")
            | [] -> (
                if List.exists explored inner then
                  line
                    "-- TODO: %s returns a function that performs an effect (%s); write its case."
                    name signature
                else
                  match performed with
                  | [ eff ] when explored eff ->
                      let args = List.map placeholder params in
                      if List.exists Option.is_none args then
                        line
                          "-- TODO: %s takes arguments the scaffold cannot fill in (%s); write its \
                           case."
                          name signature
                      else begin
                        (* each default is wrapped in a marker (TEST.9): the runner can tell a
                           placeholder from an argument its user chose *)
                        let args =
                          List.map
                            (Printf.sprintf "scaffold.todo-argument(%s)")
                            (List.filter_map Fun.id args)
                        in
                        let effect_kernel =
                          match effect_of eff with Some e -> e.ename | None -> assert false
                        in
                        incr cases;
                        line "%s : Test" (derived name "explored");
                        line
                          "%s = Case(\"%s on every outcome (TODO: state the property)\", fn () -> {"
                          (derived name "explored") name;
                        line "  let %s = %s(fn () -> %s(%s))" (local "runs")
                          (derived effect_kernel "runs") (term name) (String.concat ", " args);
                        line
                          "  check.true(list.all?(%s, fn (%s) -> scaffold.todo-property(%s)), \
                           \"TODO: replace scaffold.todo-property with the property\")"
                          (local "runs") (local "run") (local "run");
                        line "})";
                        line ""
                      end
                  | _ when List.exists explored performed ->
                      line
                        "-- TODO: %s performs several effects (%s); a scaffold Case explores one. \
                         Write its case."
                        name signature
                  | _ -> ()))
        | ty ->
            if List.exists (fun h -> effect_of h <> None) (arrow_effects ty) then
              line
                "-- TODO: %s is a value that holds a function performing an effect (%s); write its \
                 case."
                name signature)
      (List.filter
         (fun (e : entry) ->
           (* a generated field accessor (`<type>.<field>`) is not an entry point *)
           let accessor =
             List.exists
               (fun (tname, _) ->
                 let prefix = tname ^ "." in
                 String.length e.name > String.length prefix
                 && String.sub e.name 0 (String.length prefix) = prefix
                 && not (List.mem e.name surface.terms))
               model.types_by_name
           in
           e.current && not accessor)
         (* a definition repeated unchanged is listed once per occurrence: one decision a name *)
         (List.fold_left
            (fun kept (e : entry) ->
              if List.exists (fun (k : entry) -> k.name = e.name && k.current = e.current) kept then
                kept
              else kept @ [ e ])
            [] entries));
    if !cases = 0 then
      line
        "-- No Case was generated: no function of %s performs exactly one explored effect and \
         takes only arguments the scaffold can fill in."
        file;
    (* a generated name is a term; a constructor spelled the same is refused too, to be safe *)
    let taken =
      List.filter (fun n -> List.mem n own_terms || List.mem n own_cons) (List.rev !generated)
    in
    let redefined =
      List.filter (fun n -> List.mem n own_types) relied_on_types
      @ List.filter (fun n -> List.mem n own_cons) relied_on_cons
      @ List.filter (fun n -> List.mem n own_terms) relied_on_terms
    in
    let render =
      List.map (fun name ->
          match name with
          | "test" -> "`Test`"
          | "case" | "true" | "false" -> "`" ^ pascal name ^ "`"
          | _ -> "`" ^ term name ^ "`")
    in
    match (taken, redefined) with
    | [], [] -> Ok (Some (Buffer.contents b))
    | [], _ ->
        Error
          (Printf.sprintf
             "%s redefines %s, which the scaffold relies on from the prelude; a scaffold would not \
              test what it says"
             file
             (String.concat ", " (render redefined)))
    | _ ->
        Error
          (Printf.sprintf "%s already defines %s, which the scaffold would define too; rename %s"
             file
             (String.concat ", " (render taken))
             (if List.length taken = 1 then "it" else "them"))
