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

type options = {
  instruction : string option;
  phase : PairedSnapshot.phase option;
  output : string option;
  files : string list;
}

let parse_arguments (arguments : string list) : (options, string) result =
  let rec collect (options : options) (remaining : string list)
      : (options, string) result =
    match remaining with
    | [] -> Ok {options with files = List.rev options.files}
    | "--instruction" :: value :: rest when value <> "" ->
        if options.instruction <> None then Error "Duplicate --instruction"
        else collect {options with instruction = Some value} rest
    | "--out" :: value :: rest when value <> "" ->
        if options.output <> None then Error "Duplicate --out"
        else collect {options with output = Some value} rest
    | "--before" :: rest ->
        if options.phase <> None then Error "Choose exactly one of --before and --after"
        else collect {options with phase = Some PairedSnapshot.Before} rest
    | "--after" :: rest ->
        if options.phase <> None then Error "Choose exactly one of --before and --after"
        else collect {options with phase = Some PairedSnapshot.After} rest
    | option :: _ when String.length option >= 2 && String.sub option 0 2 = "--" ->
        Error ("Unknown or incomplete option: " ^ option)
    | file :: rest -> collect {options with files = file :: options.files} rest
  in
  collect {instruction = None; phase = None; output = None; files = []} arguments

let append_snapshot (path : string) (snapshot : PairedSnapshot.snapshot)
    (global_addresses : (string * int) list) : unit =
  let phase = match snapshot.phase with
    | PairedSnapshot.Before -> "before"
    | PairedSnapshot.After -> "after" in
  let addresses = Sexplib.Sexp.List (List.map (fun (name, address) ->
    Sexplib.Sexp.List [Sexplib.Sexp.Atom name;
      Sexplib.Sexp.Atom (string_of_int address)]) global_addresses)
    |> Sexplib.Sexp.to_string in
  let contents = Printf.sprintf
    "=== %s SM instruction %d: %s ===\nSM:\n%sGlobal addresses: %s\nX86:\n%s\n"
    phase snapshot.address (GT.show(SM_ocanren.Insn.t) snapshot.instruction)
    (State_text.serialize_sm snapshot.sm_state)
    addresses
    (State_text.serialize_x86 snapshot.x86_state) in
  let channel = open_out_gen [Open_wronly; Open_creat; Open_append; Open_binary]
    0o666 path in
  Fun.protect ~finally:(fun () -> close_out channel)
    (fun () -> output_string channel contents)

let run_snapshot (bytecode_path : string) (assembly_path : string)
    (input_path : string) (instruction : string) (phase : PairedSnapshot.phase)
    (output_path : string) : (unit, string) result =
  let bytecode = read_file bytecode_path in
  let assembly = read_file assembly_path in
  let input = read_file input_path in
  match PairedExecution.parsePrograms bytecode assembly input with
  | Error message -> Error message
  | Ok programs ->
      (match PairedExecution.comparisonMaps
        programs.x86_label_names programs.x86_comments with
       | Error message -> Error message
       | Ok (_, global_addresses) ->
           (match PairedSnapshot.run programs instruction phase with
            | Error message -> Error message
            | Ok snapshot ->
                append_snapshot output_path snapshot global_addresses; Ok ()))

let usage : string =
  "Usage: RunPaired FILE.bc FILE.s FILE.input [--instruction INSTR (--before|--after) --out FILE]"

let () =
  let arguments = match Array.to_list Sys.argv with
    | _ :: arguments -> arguments
    | [] -> [] in
  let result = match arguments with
    | [bytecode_path; assembly_path; input_path] ->
        (try run bytecode_path assembly_path input_path
         with Sys_error message | Failure message -> Error message)
    | _ ->
        (match parse_arguments arguments with
         | Error message -> Error message
         | Ok {files = [bytecode_path; assembly_path; input_path];
               instruction = Some instruction; phase = Some phase; output = Some output} ->
             (try run_snapshot bytecode_path assembly_path input_path instruction
                phase output
              with Sys_error message | Failure message -> Error message)
         | Ok _ -> Error usage) in
  match result with
  | Ok () -> ()
  | Error message -> prerr_endline message; exit 1
