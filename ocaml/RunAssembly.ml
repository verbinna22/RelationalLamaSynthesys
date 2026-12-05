open GT
open OCanren

module X86 = X86_ocanren

let word = Word32.word

let operand = function
  | X86.Opnd.R register -> X86.Opnd.r (inj register)
  | X86.Opnd.S index -> X86.Opnd.s (word index)
  | X86.Opnd.L value -> X86.Opnd.l (word value)
  | X86.Opnd.IR15 offset -> X86.Opnd.ir15 (word offset)
  | X86.Opnd.IRIP address -> X86.Opnd.irip (word address)

let instruction = function
  | X86.Instr.Mov (source, destination) -> X86.Instr.mov (operand source) (operand destination)
  | X86.Instr.Lea (source, destination) -> X86.Instr.lea (operand source) (operand destination)
  | X86.Instr.Binop (name, source, destination) ->
      X86.Instr.binop (ProtoStd.ByteString.inj name) (operand source) (operand destination)
  | X86.Instr.IDiv value -> X86.Instr.iDiv (operand value)
  | X86.Instr.Cltd -> X86.Instr.cltd ()
  | X86.Instr.Set (suffix, register) -> X86.Instr.set (inj suffix) (inj register)
  | X86.Instr.Push value -> X86.Instr.push (operand value)
  | X86.Instr.Pop value -> X86.Instr.pop (operand value)
  | X86.Instr.Call address -> X86.Instr.call (word address)
  | X86.Instr.Builtin name -> X86.Instr.builtin (ProtoStd.ByteString.inj name)
  | X86.Instr.CallI value -> X86.Instr.callI (operand value)
  | X86.Instr.Ret -> X86.Instr.ret ()
  | X86.Instr.CJmp (suffix, address) -> X86.Instr.cJmp (inj suffix) (word address)
  | X86.Instr.Jmp address -> X86.Instr.jmp (word address)
  | X86.Instr.JmpI value -> X86.Instr.jmpI (operand value)
  | X86.Instr.Dec value -> X86.Instr.dec (operand value)
  | X86.Instr.Or1 value -> X86.Instr.or1 (operand value)
  | X86.Instr.Sal1 value -> X86.Instr.sal1 (operand value)
  | X86.Instr.Sar1 value -> X86.Instr.sar1 (operand value)
  | X86.Instr.Repmovsl -> X86.Instr.repmovsl ()

let ext_inst (inst, comment) =
  let comment = match comment with
    | None -> Std.Option.none ()
    | Some (line, text) -> Std.Option.some (Std.pair (word line) (inj text)) in
  X86.ExtInst.extInst (instruction inst) comment

let logical_program instructions = Std.list ext_inst instructions

let logical_labels labels =
  Std.list (fun (address, name) -> Std.pair (word address) (inj name)) labels

let logical_strings strings =
  Std.list (fun (address, value) ->
    Std.pair (word address) (ProtoStd.ByteString.inj value)) strings

let logical_globals globals =
  Std.list (fun (address, value) -> Std.pair (word address) (word value)) globals

let rec tails = function
  | [] -> [[]]
  | _ :: rest as whole -> whole :: tails rest

let read_file path =
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let numbers path =
  let contents = read_file path in
  let tokens = String.split_on_char ' '
    (String.map (function '\n' | '\r' | '\t' -> ' ' | character -> character) contents)
    |> List.filter (fun token -> token <> "") in
  List.mapi (fun index token ->
    match Int64.of_string_opt token with
    | Some value when value >= -0x8000_0000L && value <= 0xffff_ffffL ->
        Int64.to_int (Int64.logand value 0xffff_ffffL)
    | _ -> failwith (Printf.sprintf "%s: invalid Word32 at token %d: %s"
        path (index + 1) token)) tokens

let main_address program labels =
  let matches = List.filter_map
    (fun (address, name) -> if name = "main" then Some address else None) labels in
  match matches with
  | [address] when address >= 0 && address < List.length program -> address
  | _ -> failwith "Assembly has no valid main entry"

let execute assembly_path input_path expected_path =
  let assembly = read_file assembly_path in
  let instructions, labels, strings, globals =
    match Assembly_parser.parse assembly with
    | Ok parsed -> parsed
    | Error message -> failwith ("Assembly parse error: " ^ message) in
  let main = main_address instructions labels in
  let program = logical_program instructions in
  let offsets = Std.list
    (fun (address, rest) -> Std.pair (word address) (logical_program rest))
    (List.mapi (fun address rest -> address, rest) (tails instructions)) in
  let config = X86.ProgConfig.progConfig (logical_labels labels) (word main)
    (logical_strings strings) program offsets in
  let initial_globals = logical_globals globals in
  let remaining = logical_program (List.filteri (fun index _ -> index >= main) instructions) in
  let inputs = match input_path with None -> [] | Some path -> numbers path in
  let answers = Stream.take ~n:1 @@ run q
    (fun result -> ocanren {
      fresh initial, registers, stack, ignored_globals, input, output, memory,
            heap_top, flags, with_globals, entry in
        X86.initialState !(config) !(Std.list word inputs) initial &
        initial == X86.State.State (registers, stack, ignored_globals, input,
                                    output, memory, heap_top, flags) &
        with_globals == X86.State.State (registers, stack, !(initial_globals),
                                         input, output, memory, heap_top, flags) &
        X86.stackPush !(word (List.length instructions)) with_globals entry &
        X86.runInterp !(config) (X86.Machine.Machine (!(remaining), entry)) result
    })
    (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn)) in
  match answers with
  | [X86.InterpResult.Right (X86.State.State (_, _, _, _, actual, _, _, _))] ->
      (match expected_path with
       | None -> List.iter (fun value -> print_endline (string_of_int value)) actual
       | Some path ->
           let expected = numbers path in
           if actual <> expected then
             failwith (Printf.sprintf "Output mismatch: expected [%s], actual [%s]"
               (String.concat "; " (List.map string_of_int expected))
               (String.concat "; " (List.map string_of_int actual)))
           else Printf.printf "PASS %s\n" assembly_path)
  | [X86.InterpResult.Left error] ->
      failwith ("Interpreter error: " ^ show(X86.InterpError.t) error)
  | _ -> failwith "Interpreter returned an unexpected number of results"

let () =
  try match Array.to_list Sys.argv with
    | [_; assembly_path] -> execute assembly_path None None
    | [_; assembly_path; input_path] -> execute assembly_path (Some input_path) None
    | [_; assembly_path; input_path; output_path] ->
        execute assembly_path (Some input_path) (Some output_path)
    | _ -> failwith "Usage: RunAssembly FILE.s [FILE.input [FILE.output]]"
  with Sys_error message | Failure message ->
    prerr_endline ("FAIL " ^ message); exit 1
