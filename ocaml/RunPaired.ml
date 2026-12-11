let read_file path =
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let run bytecode_path assembly_path input_path =
  let bytecode = read_file bytecode_path in
  let assembly = read_file assembly_path in
  let input = read_file input_path in
  match PairedExecution.parsePrograms bytecode assembly input with
  | Error message -> Error message
  | Ok programs -> PairedExecution.runPaired programs

let () =
  match Array.to_list Sys.argv with
  | [_; bytecode_path; assembly_path; input_path] ->
      (try
        match run bytecode_path assembly_path input_path with
        | Ok () -> ()
        | Error message -> prerr_endline message; exit 1
      with Sys_error message | Failure message ->
        prerr_endline message; exit 1)
  | _ ->
      prerr_endline "Usage: RunPaired FILE.bc FILE.s FILE.input";
      exit 1
