(** DX.10: `jacquard lookup`. One command answers "what is this name and how do I call it" from the
    loaded prelude, and prints a runnable example by topic. Everything is read from the store and
    from example files embedded at build time; nothing is fetched. *)

type example = {
  topic : string;
  summary : string;
  names : string list;  (** prelude names the example shows in use *)
  run : string;  (** the command that runs the saved example *)
  file : string;
  source : string;
}

(* An example file starts with `-- key: value` lines (topic, summary, names, run). *)
let parse_example (file, source) =
  let rec header acc = function
    | line :: rest when String.length line > 3 && String.sub line 0 3 = "-- " -> (
        let body = String.sub line 3 (String.length line - 3) in
        match String.index_opt body ':' with
        | Some at ->
            let key = String.sub body 0 at in
            let value = String.trim (String.sub body (at + 1) (String.length body - at - 1)) in
            header ((key, value) :: acc) rest
        | None -> acc)
    | _ -> acc
  in
  let fields = header [] (String.split_on_char '\n' source) in
  let field key = Option.value ~default:"" (List.assoc_opt key fields) in
  {
    topic = (match field "topic" with "" -> Filename.remove_extension file | topic -> topic);
    summary = field "summary";
    names = List.filter (fun name -> name <> "") (String.split_on_char ' ' (field "names"));
    run = field "run";
    file;
    source;
  }

let examples = List.map parse_example Lookup_examples.files

type outcome = { out : string list; err : string list; found : bool }

let list_examples () =
  let width = List.fold_left (fun w e -> max w (String.length e.topic)) 0 examples in
  {
    out = List.map (fun e -> Printf.sprintf "%-*s  %s" width e.topic e.summary) examples;
    (* the hint is not a topic line: a script reads the topics from standard output *)
    err =
      [ "Save and run one: jacquard lookup --example TOPIC > TOPIC.jac && jacquard test TOPIC.jac" ];
    found = true;
  }

let example topic =
  match List.find_opt (fun e -> String.equal e.topic topic) examples with
  | Some e ->
      (* the file as tested, ending in exactly one newline *)
      let source =
        if String.ends_with ~suffix:"\n" e.source then
          String.sub e.source 0 (String.length e.source - 1)
        else e.source
      in
      { out = [ source ]; err = []; found = true }
  | None ->
      {
        out = [];
        err =
          [
            Printf.sprintf "no example for `%s`; the topics are: %s" topic
              (String.concat ", " (List.map (fun e -> e.topic) examples));
          ];
        found = false;
      }

let kind_word = function
  | Resolve.KTerm -> "term"
  | Resolve.KCon -> "constructor"
  | Resolve.KOp -> "operation"
  | Resolve.KType -> "type"
  | Resolve.KEffect -> "effect"

let surface_kind = function
  | Resolve.KTerm -> Surface_name.Term
  | Resolve.KCon -> Surface_name.Con
  | Resolve.KOp -> Surface_name.Op
  | Resolve.KType -> Surface_name.Type
  | Resolve.KEffect -> Surface_name.Effect

(** The most names a listing prints before it counts the rest. *)
let listing_limit = 40

let take n list = List.filteri (fun index _ -> index < n) list

(** [describe store ctx (name, entry)] is the lines for one binding: a signature for a term,
    constructor or operation, the declaration for a type or effect. [None] when the store cannot
    produce it. *)
let describe store ctx side lookup (name, (entry : Resolve.entry)) =
  let shown = Surface_name.render (surface_kind entry.kind) name in
  let scheme = function Ok scheme -> Some (Check.show_scheme ctx scheme) | Error _ -> None in
  ignore store;
  match entry.kind with
  | Resolve.KTerm ->
      Option.map
        (fun signature -> [ Printf.sprintf "%s : %s" shown signature ])
        (scheme (Check.force_term ctx entry.hash))
  | Resolve.KCon ->
      Option.map
        (fun signature -> [ Printf.sprintf "%s : %s  (constructor)" shown signature ])
        (scheme (Check.force_constructor ctx entry.hash))
  | Resolve.KOp -> (
      match Check.force_operation ctx entry.hash with
      | Ok { Check.effect_identity; mode; scheme } ->
          Some
            [
              Printf.sprintf "%s : %s  (%s operation of effect %s)" shown
                (Check.show_scheme ctx scheme)
                (match mode with Kernel.Once -> "once" | Kernel.Multi -> "multi")
                (Surface_name.render Surface_name.Effect (Check.name_of ctx effect_identity));
            ]
      | Error _ -> None)
  | Resolve.KType | Resolve.KEffect ->
      Option.map
        (fun form -> String.split_on_char '\n' (Diff.readable_form lookup form))
        (Diff.decl_form side entry.hash)

(** [lookup store ctx query] answers [query] from [store]'s public names:
    - a bound name (as written, or a PascalCase type, constructor or effect): each binding of it;
    - `prefix.`, or an unbound word that is a prefix: the terms and operations under it;
    - anything else: not found, with the nearest names and their signatures. *)
let lookup store ctx query =
  let side = Diff.store_side store in
  let printer = Diff.side_lookup side in
  let describe = describe store ctx side printer in
  let all = Store.names store in
  let kernel_spellings =
    List.sort_uniq String.compare
      (query :: (match Surface_name.of_pascal query with Some kernel -> [ kernel ] | None -> []))
  in
  let exact =
    List.filter (fun (name, _) -> List.mem name kernel_spellings) all
    |> List.filter_map (fun binding ->
        Option.map (fun lines -> (binding, lines)) (describe binding))
  in
  (* a prefix is a kernel spelling: `State` lists what is under `state.` *)
  let prefix =
    let base =
      if String.ends_with ~suffix:"." query then String.sub query 0 (String.length query - 1)
      else query
    in
    Option.value ~default:base (Surface_name.of_pascal base) ^ "."
  in
  let under =
    List.filter
      (fun (name, (entry : Resolve.entry)) ->
        String.starts_with ~prefix name
        && match entry.kind with Resolve.KTerm | Resolve.KOp -> true | _ -> false)
      all
  in
  let examples_for names =
    List.filter (fun e -> List.exists (fun name -> List.mem name e.names) names) examples
    |> List.map (fun e -> Printf.sprintf "example: jacquard lookup --example %s" e.topic)
  in
  let listing bindings =
    let lines = List.concat (List.filter_map describe (take listing_limit bindings)) in
    let total = List.length bindings in
    lines
    @
    if total > listing_limit then
      [
        Printf.sprintf "... and %d more under `%s`; give a longer prefix or a full name"
          (total - listing_limit) prefix;
      ]
    else []
  in
  match (exact, under) with
  | _ :: _, _ ->
      let names = List.sort_uniq String.compare (List.map (fun ((name, _), _) -> name) exact) in
      {
        out =
          (List.concat_map snd exact @ examples_for names
          @
          match under with
          | [] -> []
          | _ ->
              [
                Printf.sprintf "%d %s under `%s`: jacquard lookup %s" (List.length under)
                  (if List.length under = 1 then "name" else "names")
                  prefix prefix;
              ]);
        err = [];
        found = true;
      }
  | [], _ :: _ ->
      { out = listing under @ examples_for (List.map fst under); err = []; found = true }
  | [], _ ->
      (* the names the resolver would offer for this spelling, then the bare last segment *)
      let st = { Resolve.names = Store.names_view store; diags = [] } in
      let { Resolve.candidates; elsewhere; _ } = Resolve.suggestions st ~locals:[] query in
      let last =
        match String.rindex_opt query '.' with
        | Some at -> [ String.sub query (at + 1) (String.length query - at - 1) ]
        | None -> []
      in
      let nearby =
        List.fold_left
          (fun acc name -> if List.mem name acc then acc else acc @ [ name ])
          []
          (candidates @ last @ elsewhere)
      in
      let described =
        List.concat_map
          (fun name ->
            List.filter (fun (bound, _) -> String.equal bound name) all
            |> List.filter_map describe |> List.concat)
          nearby
      in
      {
        out = described;
        err =
          [
            (if described = [] then
               Printf.sprintf
                 "no prelude name `%s`, and nothing close to it; `jacquard lookup PREFIX.` lists \
                  the names under a prefix"
                 query
             else Printf.sprintf "no prelude name `%s`; the nearest names are:" query);
          ];
        found = false;
      }
