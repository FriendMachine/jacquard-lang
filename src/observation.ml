(** Typed observation of facts at the evaluator root (RF.3). See [observation.mli]. *)

type value =
  | Int of int
  | Real of float
  | Text of string
  | Hash of Hash.t
  | Tuple of value list
  | Constructor of { identity : Hash.t; name : string; arguments : value list }
  | Code of Form.t
  | Opaque of string

type event =
  | Operation of {
      call : int;
      operation : Hash.t;
      name : string;
      arguments : value list Lazy.t;
      site : Span.t option;
      choice : string option;
    }
  | Output of { call : int; operation : Hash.t; bytes : string }
  | Result of { call : int; operation : Hash.t; result : (value, Runtime_err.t) result Lazy.t }

let rec of_value ?(code = true) (v : Value.t) =
  let of_value = of_value ~code in
  (* the projection walks the whole value: it draws on computation fuel like any other walk *)
  Fuel_meter.tick 1;
  match v with
  | Value.VInt i -> Int i
  | Value.VReal r -> Real r
  | Value.VText s ->
      Fuel_meter.tick (String.length s);
      Text s
  | Value.VHash h -> Hash h
  | Value.VTuple items -> Tuple (List.map of_value items)
  | Value.VCon { con; _ } when Option.is_some (Opaque_registry.type_of con) ->
      (* TYPE.1: an opaque type's representation is never observed; its arguments are not walked *)
      Opaque "opaque"
  | Value.VCon { con; name; args } ->
      Constructor { identity = con; name; arguments = List.map of_value args }
  | Value.VCode form -> if code then Code form else Opaque "code"
  | Value.VSecret _ -> Opaque "secret"
  | Value.VClosure _ -> Opaque "closure"
  | Value.VResume _ | Value.VOnceResume _ -> Opaque "resumption"
  | Value.VBuiltin _ | Value.VTrustedBuiltin _ -> Opaque "builtin"
  | Value.VOp _ -> Opaque "operation"
  | Value.VConstructor _ -> Opaque "constructor"
  | Value.VTask _ -> Opaque "task"
  | Value.VChannel _ -> Opaque "channel"
  | Value.VInstance _ -> Opaque "capability"

let render v =
  (* one buffer for the whole value: joining at every level would copy a long list once per
     element *)
  let buffer = Buffer.create 64 in
  let add = Buffer.add_string buffer in
  let rec go v =
    (* rendering walks the value too, so it draws on fuel like the projection *)
    Fuel_meter.tick 1;
    match v with
    | Int i -> add (string_of_int i)
    | Real r -> add (Printer.real_repr r)
    | Text s ->
        Fuel_meter.tick (String.length s);
        add "\"";
        add (Printer.escape_text s);
        add "\""
    | Hash h ->
        add "#";
        add (Hash.to_hex h)
    | Tuple items ->
        add "(";
        separated items;
        add ")"
    | Constructor { name; arguments = []; _ } ->
        Fuel_meter.tick (String.length name);
        add name
    | Constructor { name; arguments; _ } ->
        Fuel_meter.tick (String.length name);
        add name;
        add "(";
        separated arguments;
        add ")"
    | Code form ->
        add "(quote ";
        add (Printer.inline_form form);
        add ")"
    | Opaque kind ->
        add "<";
        add kind;
        add ">"
  and separated = function
    | [] -> ()
    | [ last ] -> go last
    | item :: rest ->
        go item;
        add ", ";
        separated rest
  in
  go v;
  Buffer.contents buffer

exception Too_large

let node_bytes = 64

let size_within ~limit (v : Value.t) =
  (* what [of_value ~code:false] would build and its rendering would spell, counted without
     building it: the nodes, the bytes of the texts and the bytes of the constructor names. A
     shared value counts once per path to it, as the projection would copy it. *)
  let nodes = ref 0 and bytes = ref 0 and names = ref 0 in
  let over () = (node_bytes * !nodes) + !bytes + !names > limit in
  let rec go (v : Value.t) =
    incr nodes;
    if over () then raise Too_large;
    match v with
    | Value.VText s ->
        bytes := !bytes + String.length s;
        if over () then raise Too_large
    | Value.VTuple items -> List.iter go items
    | Value.VCon { con; _ } when Option.is_some (Opaque_registry.type_of con) -> ()
    | Value.VCon { name; args; _ } ->
        names := !names + String.length name;
        List.iter go args
    | _ -> ()
  in
  match go v with () -> Some (!nodes, !bytes, !names) | exception Too_large -> None

let weight (nodes, bytes, names) = (node_bytes * nodes) + bytes + names

let operation = function
  | Operation { operation; _ } | Output { operation; _ } | Result { operation; _ } -> operation

let call = function Operation { call; _ } | Output { call; _ } | Result { call; _ } -> call
