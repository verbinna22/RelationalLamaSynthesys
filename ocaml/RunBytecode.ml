open OCanren

module Machine = SM_ocanren

let word = Word32.word

let designation = function
  | Machine.Designation.Global name -> Machine.Designation.global (inj name)
  | Machine.Designation.Local index -> Machine.Designation.local (word index)
  | Machine.Designation.Arg index -> Machine.Designation.arg (word index)
  | Machine.Designation.Access index -> Machine.Designation.access (word index)

let pattern = function
  | Machine.Patt.StrCmp -> Machine.Patt.strCmp ()
  | Machine.Patt.String -> Machine.Patt.string ()
  | Machine.Patt.Array -> Machine.Patt.array ()
  | Machine.Patt.Sexp -> Machine.Patt.sexp ()
  | Machine.Patt.Boxed -> Machine.Patt.boxed ()
  | Machine.Patt.UnBoxed -> Machine.Patt.unBoxed ()
  | Machine.Patt.Closure -> Machine.Patt.closure ()

let instruction = function
  | Machine.Insn.BINOP operator -> Machine.Insn.bINOP (inj operator)
  | Machine.Insn.CONST value -> Machine.Insn.cONST (word value)
  | Machine.Insn.STRING value -> Machine.Insn.sTRING (Machine.ByteString.inj value)
  | Machine.Insn.SEXP (name, count) -> Machine.Insn.sEXP (Machine.ByteString.inj name) (word count)
  | Machine.Insn.LD target -> Machine.Insn.lD (designation target)
  | Machine.Insn.ST target -> Machine.Insn.sT (designation target)
  | Machine.Insn.STA -> Machine.Insn.sTA ()
  | Machine.Insn.ELEM -> Machine.Insn.eLEM ()
  | Machine.Insn.JMP target -> Machine.Insn.jMP (word target)
  | Machine.Insn.CJMP (condition, target) -> Machine.Insn.cJMP (inj condition) (word target)
  | Machine.Insn.BEGIN (arguments, locals) -> Machine.Insn.bEGIN (word arguments) (word locals)
  | Machine.Insn.END -> Machine.Insn.eND ()
  | Machine.Insn.CLOSURE (target, captures) -> Machine.Insn.cLOSURE (word target) (Std.list designation captures)
  | Machine.Insn.CALLC count -> Machine.Insn.cALLC (word count)
  | Machine.Insn.CALL (target, count) -> Machine.Insn.cALL (word target) (word count)
  | Machine.Insn.BUILTIN (name, count) -> Machine.Insn.bUILTIN (Machine.ByteString.inj name) (word count)
  | Machine.Insn.CALL_TAIL (target, count) -> Machine.Insn.cALL_TAIL (word target) (word count)
  | Machine.Insn.CALLC_TAIL count -> Machine.Insn.cALLC_TAIL (word count)
  | Machine.Insn.BUILTIN_TAIL (name, count) -> Machine.Insn.bUILTIN_TAIL (Machine.ByteString.inj name) (word count)
  | Machine.Insn.RET -> Machine.Insn.rET ()
  | Machine.Insn.DROP -> Machine.Insn.dROP ()
  | Machine.Insn.DUP -> Machine.Insn.dUP ()
  | Machine.Insn.SWAP -> Machine.Insn.sWAP ()
  | Machine.Insn.TAG (name, count) -> Machine.Insn.tAG (Machine.ByteString.inj name) (word count)
  | Machine.Insn.ARRAY count -> Machine.Insn.aRRAY (word count)
  | Machine.Insn.PATT kind -> Machine.Insn.pATT (pattern kind)
  | Machine.Insn.FAIL (line, column) -> Machine.Insn.fAIL (word line) (word column)
  | Machine.Insn.LINE line -> Machine.Insn.lINE (word line)

let program (Machine.Prog.MkProg (instructions, entry, names)) =
  Machine.Prog.make (Std.list instruction instructions) (word entry)
    (Std.list (fun (address, name) -> Std.pair (word address) (Machine.ByteString.inj name)) names)

let read_file path =
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let numbers path =
  let contents = read_file path in
  let tokens = String.split_on_char ' ' (String.map (function '\n' | '\r' | '\t' -> ' ' | c -> c) contents)
    |> List.filter (fun token -> token <> "") in
  List.mapi (fun index token ->
    match Int64.of_string_opt token with
    | Some value when value >= -0x8000_0000L && value <= 0xffff_ffffL ->
        Int64.to_int (Int64.logand value 0xffff_ffffL)
    | _ -> failwith (Printf.sprintf "%s: invalid Word32 at token %d: %s" path (index + 1) token)) tokens

let execute bytecode_path input_path expected_path =
  let bytes = read_file bytecode_path in
  let physical = match Bytecode_parser.parse bytes with
    | Ok parsed -> parsed
    | Error message -> failwith ("Bytecode parse error: " ^ message) in
  let inputs = match input_path with None -> [] | Some path -> numbers path in
  let answers = Stream.take ~n:1 @@ run q
    (Machine.SM.run (program physical) (Std.list word inputs))
    (fun answer -> answer#reify (Machine.SM.prj_exn (Std.List.prj_exn (Reifier.fmap Word32.to_int Word32.prj_exn)))) in
  match answers with
  | [Machine.SM.Right actual] ->
      (match expected_path with
      | None -> List.iter (fun value -> print_endline (string_of_int value)) actual
      | Some path ->
          let expected = numbers path in
          if actual <> expected then
            failwith (Printf.sprintf "Output mismatch: expected [%s], actual [%s]"
              (String.concat "; " (List.map string_of_int expected))
              (String.concat "; " (List.map string_of_int actual)))
          else Printf.printf "PASS %s\n" bytecode_path)
  | [Machine.SM.Left message] -> failwith ("Interpreter error: " ^ message)
  | _ -> failwith "Interpreter returned an unexpected number of results"

let () =
  try match Array.to_list Sys.argv with
    | [_; bytecode_path] -> execute bytecode_path None None
    | [_; bytecode_path; input_path] -> execute bytecode_path (Some input_path) None
    | [_; bytecode_path; input_path; output_path] -> execute bytecode_path (Some input_path) (Some output_path)
    | _ -> failwith "Usage: RunBytecode FILE.bc [FILE.input [FILE.output]]"
  with Sys_error message | Failure message ->
    prerr_endline ("FAIL " ^ message); exit 1
