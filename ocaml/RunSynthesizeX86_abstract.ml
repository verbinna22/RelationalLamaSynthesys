let read_file (path : string) : string =
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let run (path : string) : (unit, string) result =
  match PairedDump_abstract.parse (read_file path) with
  | Error message -> Error message
  | Ok (instruction, _, _) when
      not (List.mem instruction ["BINOP (\"+\")"; "BINOP (\"-\")"; "BINOP (\"*\")"]) ->
      Error ("Unsupported SM instruction: " ^ instruction)
  | Ok (sm_instruction, before, after) ->
      (match SynthesizeX86_abstract.recover before after with
       | Error message -> Error message
       | Ok instructions ->
           print_endline "---";
           print_endline sm_instruction;
           List.iter (fun instruction ->
             print_endline (GT.show(X86_ocanren_abstract.Instr.t) instruction)) instructions;
           print_endline "===";
           Ok ())

let () =
  match Array.to_list Sys.argv with
  | [_; path] ->
      (try match run path with
       | Ok () -> ()
       | Error message -> prerr_endline message; exit 1
       with Sys_error message -> prerr_endline message; exit 1)
  | _ -> prerr_endline "Usage: RunSynthesizeX86_abstract FILE"; exit 1
