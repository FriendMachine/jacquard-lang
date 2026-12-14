(* DX.10: embeds the tested example files of examples/lookup in the binary, so `jacquard lookup
   --example` works from a release that ships no examples directory. *)
let read file =
  let channel = open_in_bin file in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let () =
  let files = List.sort String.compare (List.tl (Array.to_list Sys.argv)) in
  print_endline "let files =";
  print_endline "  [";
  List.iter (fun file -> Printf.printf "    (%S, %S);\n" (Filename.basename file) (read file)) files;
  print_endline "  ]"
