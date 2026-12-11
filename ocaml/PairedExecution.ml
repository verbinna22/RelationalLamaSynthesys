open GT
open OCanren

module SM = SM_ocanren
module X86 = X86_ocanren

type parsed_programs = {
  sm_program : SM.Prog.t;
  x86_program : X86.ExtInst.t list;
  x86_comments : string list;
  x86_label_names : (int * string) list;
  x86_string_constants : (int * string) list;
  x86_global_initial_values : (int * int) list;
  input_values : int list;
}

let word = Word32.word
let words values = Std.list word values
let pairs first second values =
  Std.list (fun (left, right) -> Std.pair (first left) (second right)) values

let sm_designation = function
  | SM.Designation.Global name -> SM.Designation.global (inj name)
  | SM.Designation.Local index -> SM.Designation.local (word index)
  | SM.Designation.Arg index -> SM.Designation.arg (word index)
  | SM.Designation.Access index -> SM.Designation.access (word index)

let sm_pattern = function
  | SM.Patt.StrCmp -> SM.Patt.strCmp ()
  | SM.Patt.String -> SM.Patt.string ()
  | SM.Patt.Array -> SM.Patt.array ()
  | SM.Patt.Sexp -> SM.Patt.sexp ()
  | SM.Patt.Boxed -> SM.Patt.boxed ()
  | SM.Patt.UnBoxed -> SM.Patt.unBoxed ()
  | SM.Patt.Closure -> SM.Patt.closure ()

let sm_instruction = function
  | SM.Insn.BINOP name -> SM.Insn.bINOP (inj name)
  | SM.Insn.CONST value -> SM.Insn.cONST (word value)
  | SM.Insn.STRING value -> SM.Insn.sTRING (SM.ByteString.inj value)
  | SM.Insn.SEXP (name, count) -> SM.Insn.sEXP (SM.ByteString.inj name) (word count)
  | SM.Insn.LD target -> SM.Insn.lD (sm_designation target)
  | SM.Insn.ST target -> SM.Insn.sT (sm_designation target)
  | SM.Insn.STA -> SM.Insn.sTA ()
  | SM.Insn.ELEM -> SM.Insn.eLEM ()
  | SM.Insn.JMP target -> SM.Insn.jMP (word target)
  | SM.Insn.CJMP (condition, target) -> SM.Insn.cJMP (inj condition) (word target)
  | SM.Insn.BEGIN (arguments, locals) -> SM.Insn.bEGIN (word arguments) (word locals)
  | SM.Insn.END -> SM.Insn.eND ()
  | SM.Insn.CLOSURE (target, captures) ->
      SM.Insn.cLOSURE (word target) (Std.list sm_designation captures)
  | SM.Insn.CALLC count -> SM.Insn.cALLC (word count)
  | SM.Insn.CALL (target, count) -> SM.Insn.cALL (word target) (word count)
  | SM.Insn.BUILTIN (name, count) -> SM.Insn.bUILTIN (SM.ByteString.inj name) (word count)
  | SM.Insn.CALL_TAIL (target, count) -> SM.Insn.cALL_TAIL (word target) (word count)
  | SM.Insn.CALLC_TAIL count -> SM.Insn.cALLC_TAIL (word count)
  | SM.Insn.BUILTIN_TAIL (name, count) ->
      SM.Insn.bUILTIN_TAIL (SM.ByteString.inj name) (word count)
  | SM.Insn.RET -> SM.Insn.rET ()
  | SM.Insn.DROP -> SM.Insn.dROP ()
  | SM.Insn.DUP -> SM.Insn.dUP ()
  | SM.Insn.SWAP -> SM.Insn.sWAP ()
  | SM.Insn.TAG (name, count) -> SM.Insn.tAG (SM.ByteString.inj name) (word count)
  | SM.Insn.ARRAY count -> SM.Insn.aRRAY (word count)
  | SM.Insn.PATT pattern -> SM.Insn.pATT (sm_pattern pattern)
  | SM.Insn.FAIL (line, column) -> SM.Insn.fAIL (word line) (word column)
  | SM.Insn.LINE line -> SM.Insn.lINE (word line)

let sm_program (SM.Prog.MkProg (instructions, entry, names)) =
  SM.Prog.make (Std.list sm_instruction instructions) (word entry)
    (pairs word SM.ByteString.inj names)

let sm_value = function
  | SM.Value.Int value -> SM.Value.int (word value)
  | SM.Value.String address -> SM.Value.string (word address)
  | SM.Value.Array address -> SM.Value.array (word address)
  | SM.Value.Sexp (name, address) -> SM.Value.sexp (SM.ByteString.inj name) (word address)
  | SM.Value.Closure (entry, address) -> SM.Value.closure (word entry) (word address)
  | SM.Value.Builtin name -> SM.Value.builtin (SM.ByteString.inj name)
  | SM.Value.Empty -> SM.Value.empty ()

let sm_environment (SM.Loc.Loc (arguments, locals, closure)) =
  let closure = match closure with
    | None -> Std.Option.none ()
    | Some address -> Std.Option.some (word address) in
  SM.Loc.loc (pairs word sm_value arguments) (pairs word sm_value locals) closure

let sm_frame (SM.Frame.Frame (return_address, environment, stack)) =
  SM.Frame.frame (word return_address) (sm_environment environment)
    (Std.list sm_value stack)

let sm_store (SM.Store.Store objects) =
  SM.Store.store (pairs word (Std.list sm_value) objects)

let sm_state (SM.Config.Config (frames, stack, globals, environment,
    inputs, outputs, store, next_id)) =
  SM.Config.config (Std.list sm_frame frames) (Std.list sm_value stack)
    (pairs inj sm_value globals) (sm_environment environment)
    (words inputs) (words outputs) (sm_store store) (word next_id)

let x86_operand = function
  | X86.Opnd.R register -> X86.Opnd.r (inj register)
  | X86.Opnd.S index -> X86.Opnd.s (word index)
  | X86.Opnd.L value -> X86.Opnd.l (word value)
  | X86.Opnd.IR15 offset -> X86.Opnd.ir15 (word offset)
  | X86.Opnd.IRIP address -> X86.Opnd.irip (word address)

let x86_instruction = function
  | X86.Instr.Mov (source, destination) -> X86.Instr.mov (x86_operand source) (x86_operand destination)
  | X86.Instr.Lea (source, destination) -> X86.Instr.lea (x86_operand source) (x86_operand destination)
  | X86.Instr.Binop (name, source, destination) ->
      X86.Instr.binop (ProtoStd.ByteString.inj name) (x86_operand source) (x86_operand destination)
  | X86.Instr.IDiv value -> X86.Instr.iDiv (x86_operand value)
  | X86.Instr.Cltd -> X86.Instr.cltd ()
  | X86.Instr.Set (suffix, register) -> X86.Instr.set (inj suffix) (inj register)
  | X86.Instr.Push value -> X86.Instr.push (x86_operand value)
  | X86.Instr.Pop value -> X86.Instr.pop (x86_operand value)
  | X86.Instr.Call address -> X86.Instr.call (word address)
  | X86.Instr.Builtin name -> X86.Instr.builtin (ProtoStd.ByteString.inj name)
  | X86.Instr.CallI value -> X86.Instr.callI (x86_operand value)
  | X86.Instr.Ret -> X86.Instr.ret ()
  | X86.Instr.CJmp (suffix, address) -> X86.Instr.cJmp (inj suffix) (word address)
  | X86.Instr.Jmp address -> X86.Instr.jmp (word address)
  | X86.Instr.JmpI value -> X86.Instr.jmpI (x86_operand value)
  | X86.Instr.Dec value -> X86.Instr.dec (x86_operand value)
  | X86.Instr.Or1 value -> X86.Instr.or1 (x86_operand value)
  | X86.Instr.Sal1 value -> X86.Instr.sal1 (x86_operand value)
  | X86.Instr.Sar1 value -> X86.Instr.sar1 (x86_operand value)
  | X86.Instr.Repmovsl -> X86.Instr.repmovsl ()

let x86_ext_inst (instruction, comment) =
  let comment = match comment with
    | None -> Std.Option.none ()
    | Some (line, text) -> Std.Option.some (Std.pair (word line) (inj text)) in
  X86.ExtInst.extInst (x86_instruction instruction) comment

let x86_program instructions = Std.list x86_ext_inst instructions

let x86_object = function
  | X86.MemObject.MemArray elements -> X86.MemObject.memArray (words elements)
  | X86.MemObject.MemString text -> X86.MemObject.memString (ProtoStd.ByteString.inj text)
  | X86.MemObject.MemSexp (tag, fields) -> X86.MemObject.memSexp (word tag) (words fields)
  | X86.MemObject.MemClosure (entry, captures) ->
      X86.MemObject.memClosure (word entry) (words captures)

let x86_state (X86.State.State (registers, X86.Stack.Stack stack,
    globals, inputs, outputs, memory, heap_top,
    X86.Flags.Flags (zero, sign, overflow, carry))) =
  X86.State.state (pairs inj word registers)
    (X86.Stack.stack (pairs word word stack)) (pairs word word globals)
    (words inputs) (words outputs) (pairs word x86_object memory)
    (word heap_top) (X86.Flags.flags (inj zero) (inj sign)
      (inj overflow) (inj carry))

let rec tails = function
  | [] -> [[]]
  | _ :: rest as whole -> whole :: tails rest

let x86_config instructions labels strings main =
  let offsets = List.mapi (fun address rest -> address, rest) (tails instructions) in
  X86.ProgConfig.progConfig (pairs word inj labels) (word main)
    (pairs word ProtoStd.ByteString.inj strings) (x86_program instructions)
    (pairs word x86_program offsets)

let is_space = function
  | ' ' | '\t' | '\n' | '\r' | '\011' | '\012' | '\160' -> true
  | _ -> false

let words_of_text text =
  let normalized = String.map
    (fun character -> if is_space character then ' ' else character) text in
  String.split_on_char ' ' normalized |> List.filter (fun token -> token <> "")

let parse_input_number index token =
  let number_text = if String.length token > 0 && token.[0] = '-' then
    String.sub token 1 (String.length token - 1)
    else token in
  let unsupported_syntax =
    String.contains token '_' ||
    (String.length token > 0 && token.[0] = '+') ||
    (String.length number_text >= 2 && number_text.[0] = '0' &&
      (number_text.[1] = 'b' || number_text.[1] = 'B')) in
  match if unsupported_syntax then None else Int64.of_string_opt token with
  | Some number when number >= -0x8000_0000L && number <= 0xffff_ffffL ->
      Ok (Int64.to_int (Int64.logand number 0xffff_ffffL))
  | _ -> Error (Printf.sprintf "Input: invalid Word32 at token %d: %S" index token)

let parsePrograms bytecode_bytes assembly_text input_text =
  let ( let* ) = Result.bind in
  let* sm_program = Result.map_error
    (fun message -> "Bytecode parse error: " ^ message)
    (Bytecode_parser.parse bytecode_bytes) in
  let* x86_program, x86_label_names, x86_string_constants,
      x86_global_initial_values = Result.map_error
    (fun message -> "Assembly parse error: " ^ message)
    (Assembly_parser.parse assembly_text) in
  let input_tokens = words_of_text input_text in
  let* input_values = List.fold_right (fun item rest ->
      let* value = item in
      let* values = rest in
      Ok (value :: values))
    (List.mapi (fun index token ->
      parse_input_number (index + 1) token) input_tokens) (Ok []) in
  let x86_comments = String.split_on_char '\n' assembly_text
    |> List.filter_map (fun line ->
      if String.length line > 0 && line.[0] = '#' then
        Some (String.sub line 1 (String.length line - 1))
      else None) in
  Ok {sm_program; x86_program; x86_comments; x86_label_names;
    x86_string_constants; x86_global_initial_values; input_values}

let strip_prefix prefix text =
  let length = String.length prefix in
  if String.length text >= length && String.sub text 0 length = prefix then
    Some (String.sub text length (String.length text - length))
  else None

let parse_global_comment comment =
  let rec first_non_space index =
    if index < String.length comment && is_space comment.[index] then
      first_non_space (index + 1)
    else index in
  let start = first_non_space 0 in
  let text = String.sub comment start (String.length comment - start) in
  let prefixes = ["LD (Global ("; "ST (Global ("; "LDA (Global ("] in
  match List.find_map (fun prefix -> strip_prefix prefix text) prefixes with
  | None -> Ok None
  | Some remaining ->
      try
        let name, consumed = Scanf.sscanf remaining "%S%n" (fun name count -> name, count) in
        let suffix = String.sub remaining consumed (String.length remaining - consumed) in
        let suffix = String.to_seq suffix |> Seq.filter (fun character ->
          not (is_space character)) |> String.of_seq in
        if suffix = "))" then Ok (Some name)
        else Error ("Invalid global designation in assembly comment: " ^ comment)
      with Scanf.Scan_failure _ | End_of_file | Failure _ ->
        Error ("Invalid global designation in assembly comment: " ^ comment)

let comparisonMaps label_names comments =
  let labels = List.sort (fun (left, _) (right, _) -> Int.compare left right) label_names in
  let globals = List.filter_map (fun (address, label) ->
    Option.map (fun name -> name, address) (strip_prefix "global_" label)) labels in
  let rec collect names = function
    | [] ->
        let entry_names = List.filter (fun (address, _) -> address >= 0) labels in
        let addresses = List.mapi (fun index (_, address) ->
          "global_" ^ string_of_int index, address) names in
        Ok (entry_names, addresses)
    | comment :: rest ->
        match parse_global_comment comment with
        | Error message -> Error message
        | Ok None -> collect names rest
        | Ok (Some name) when List.mem_assoc name names -> collect names rest
        | Ok (Some name) ->
            match List.assoc_opt name (List.rev globals) with
            | None -> Error ("Missing X86 global label: " ^ name)
            | Some address -> collect (names @ [name, address]) rest
  in
  collect [] comments

let commentInstructionName comment =
  let rec ending index =
    if index = String.length comment then index
    else if is_space comment.[index] || comment.[index] = '(' then index
    else ending (index + 1) in
  String.sub comment 0 (ending 0)

let isSMInstructionComment comment =
  List.mem (commentInstructionName comment)
    ["BINOP"; "CONST"; "STRING"; "SEXP"; "LD"; "ST"; "STA"; "ELEM";
     "JMP"; "CJMP"; "BEGIN"; "END"; "CLOSURE"; "CALLC"; "CALL";
     "RET"; "DUP"; "SWAP"; "TAG"; "ARRAY"; "PATT"; "FAIL"]

let comment_is_call = function
  | None -> false
  | Some (_, comment) ->
      List.mem (commentInstructionName comment) ["CALL"; "CALLC"]

let endsX86Batch current_comment next_comment =
  Option.map fst current_comment <> Option.map fst next_comment &&
  (match next_comment with
   | None -> false
   | Some (_, comment) -> isSMInstructionComment comment) &&
  not ((match current_comment with
    | Some (_, comment) -> commentInstructionName comment = "END"
    | None -> false) && comment_is_call next_comment)

let isFunctionCall instruction (SM.Config.Config (_, stack, _, _, _, _, _, _)) =
  let calls_closure count =
    match List.nth_opt stack count with
    | Some (SM.Value.Builtin _) -> false
    | _ -> true in
  match instruction with
  | SM.Insn.CALL _ | SM.Insn.CALL_TAIL _ -> true
  | SM.Insn.CALLC count | SM.Insn.CALLC_TAIL count -> calls_closure count
  | _ -> false

let one_answer relation projection =
  Stream.take ~n:1 @@ run q relation (fun answer -> answer#reify projection)

let initial_sm_state program inputs =
  match one_answer (SM.SM.initialState (sm_program program) (words inputs))
    (SM.SM.prj_exn SM.Config.prj_exn) with
  | [SM.SM.Right state] -> Ok state
  | [SM.SM.Left message] -> Error message
  | _ -> Error "SM initial state returned no result"

let step_sm program state instruction_address =
  let projection = SM.SM.prj_exn
    (Std.Pair.prj_exn SM.Config.prj_exn
      (fun env address -> Word32.to_int (Word32.prj_exn env address))) in
  match one_answer (SM.SM.step (sm_program program) (sm_state state)
    (word instruction_address)) projection with
  | [SM.SM.Right next] -> Ok next
  | [SM.SM.Left message] -> Error message
  | _ -> Error "SM step returned no result"

let initial_x86_state config globals inputs return_address =
  let initial = one_answer (X86.initialState config (words inputs))
    X86.State.prj_exn in
  match initial with
  | [X86.State.State (registers, stack, _, input, output, memory, heap_top, flags)] ->
      let with_globals = X86.State.State (registers, stack, globals,
        input, output, memory, heap_top, flags) in
      (match one_answer (X86.stackPush (word return_address)
        (x86_state with_globals)) X86.State.prj_exn with
       | [state] -> Ok state
       | _ -> Error "X86 initial stack push returned no result")
  | _ -> Error "X86 initial state returned no result"

let step_x86 config state instructions =
  let projection = X86.InterpResult.prj_exn
    (Std.Pair.prj_exn X86.State.prj_exn
      (Std.List.prj_exn X86.ExtInst.prj_exn)) in
  match one_answer
    (X86.step config (x86_state state) (x86_program instructions))
    projection with
  | [X86.InterpResult.Right next] -> Ok next
  | [X86.InterpResult.Left error] ->
      Error (show(X86.InterpError.t) error)
  | _ -> Error "X86 step returned no result"

let builtin_at_address config address =
  match one_answer (X86.builtinAtAddress config (word address))
    (Std.Option.prj_exn ProtoStd.ByteString.prj_exn) with
  | [Some _] -> true
  | _ -> false

let indirect_target state operand =
  let number env value = Word32.to_int (Word32.prj_exn env value) in
  match one_answer (X86.indirectTargetAddress (x86_state state)
    (x86_operand operand)) (X86.InterpResult.prj_exn number) with
  | [X86.InterpResult.Right address] -> Some address
  | _ -> None

let returnsFromTailBuiltin config (instruction, _) state next_comment =
  if not (comment_is_call next_comment) then false
  else match instruction with
    | X86.Instr.Jmp address -> builtin_at_address config address
    | X86.Instr.JmpI operand ->
        (match indirect_target state operand with
         | None -> false
         | Some address -> builtin_at_address config address)
    | _ -> false

let runX86Batch config (X86.Machine.Machine (instructions, state)) =
  let rec run previous current_instructions current_state =
    match current_instructions, previous with
    | [], None -> Error "Cannot start an X86 batch at end of program"
    | [], Some last ->
        Ok (X86.Machine.Machine (current_instructions, current_state), last)
    | (_, current_comment) :: _, Some ((_, previous_comment) as last)
      when endsX86Batch previous_comment current_comment &&
        not (returnsFromTailBuiltin config last current_state current_comment) ->
        Ok (X86.Machine.Machine (current_instructions, current_state), last)
    | current :: _, _ ->
        (match step_x86 config current_state current_instructions with
         | Error message -> Error message
         | Ok (next_state, next_instructions) ->
             run (Some current) next_instructions next_state)
  in
  run None instructions state

let checkStates program entry_names global_addresses sm_instruction
    last_x86_instruction has_frames last_instruction_was_call sm_state_value
    x86_state_value =
  let maps = pairs word inj entry_names in
  let globals = pairs inj word global_addresses in
  let matches = one_answer
    (StateEquivalence.equalsStates (sm_program program) maps globals
      (inj has_frames) (inj last_instruction_was_call)
      (sm_state sm_state_value) (x86_state x86_state_value)) OCanren.prj_exn in
  if matches = [true] then Ok ()
  else
    let instruction, comment = last_x86_instruction in
    let comment_text = match comment with
      | None -> "<none>"
      | Some (line, text) -> Printf.sprintf "line %d: %s" line text in
    Error (String.concat "\n"
      ["State mismatch";
       "SM instruction: " ^ show(SM.Insn.t) sm_instruction;
       "Last X86 batch instruction: " ^ show(X86.Instr.t) instruction;
       "X86 comment: " ^ comment_text;
       "SM state: " ^ show(SM.Config.t) sm_state_value;
       "X86 state: " ^ show(X86.State.t) x86_state_value; ""])

let current_instruction (SM.Prog.MkProg (instructions, _, _)) address =
  if address < 0 then Error "Invalid instruction address"
  else match List.nth_opt instructions address with
    | None -> Error "Invalid instruction address"
    | Some instruction -> Ok instruction

let finished (SM.Prog.MkProg (instructions, _, _)) address =
  address = List.length instructions

let rec runSMLineAndDrop program state address =
  if finished program address then Ok (state, address)
  else
    let ( let* ) = Result.bind in
    let* instruction = current_instruction program address in
    match instruction with
    | SM.Insn.LINE _ | SM.Insn.DROP ->
        let* next_state, next_address = step_sm program state address
          |> Result.map_error (fun message ->
            "SM error at " ^ show(SM.Insn.t) instruction ^ ": " ^ message) in
        runSMLineAndDrop program next_state next_address
    | _ -> Ok (state, address)

let runPaired parsed =
  let ( let* ) = Result.bind in
  let instructions = parsed.x86_program in
  let main_addresses = List.filter_map (fun (address, name) ->
    if name = "main" then Some address else None) parsed.x86_label_names in
  let* main_address = match main_addresses with
    | [address] when address >= 0 && address < List.length instructions -> Ok address
    | _ -> Error "Assembly has no valid main entry" in
  let config = x86_config instructions parsed.x86_label_names
    parsed.x86_string_constants main_address in
  let* initial_x86 = initial_x86_state config
    parsed.x86_global_initial_values parsed.input_values
    (List.length instructions) in
  let initial_x86_machine = X86.Machine.Machine
    (List.filteri (fun index _ -> index >= main_address) instructions, initial_x86) in
  let* initial_sm = initial_sm_state parsed.sm_program parsed.input_values in
  let* entry_names, global_addresses = comparisonMaps
    parsed.x86_label_names parsed.x86_comments in
  let rec run_steps sm_state_value instruction_address x86_machine =
    match x86_machine with
    | X86.Machine.Machine (remaining, _) when finished parsed.sm_program instruction_address ->
        if remaining = [] then Ok () else Error "SM finished before X86"
    | X86.Machine.Machine (remaining, _) ->
        let* sm_instruction = current_instruction parsed.sm_program instruction_address in
        let* next_sm_state, next_address =
          step_sm parsed.sm_program sm_state_value instruction_address
          |> Result.map_error (fun message ->
            "SM error at " ^ show(SM.Insn.t) sm_instruction ^ ": " ^ message) in
        match sm_instruction with
        | SM.Insn.LINE _ | SM.Insn.DROP ->
            run_steps next_sm_state next_address x86_machine
        | _ when remaining = [] -> Error "X86 finished before SM"
        | _ ->
            let* next_machine, last_instruction = runX86Batch config x86_machine
              |> Result.map_error (fun message -> "X86 batch error: " ^ message) in
            let* comparison_sm, comparison_address =
              runSMLineAndDrop parsed.sm_program next_sm_state next_address in
            let X86.Machine.Machine (_, comparison_x86) = next_machine in
            let* () = checkStates parsed.sm_program entry_names global_addresses
              sm_instruction last_instruction
              (not (finished parsed.sm_program comparison_address))
              (isFunctionCall sm_instruction sm_state_value)
              comparison_sm comparison_x86 in
            run_steps comparison_sm comparison_address next_machine
  in
  let SM.Prog.MkProg (_, entry, _) = parsed.sm_program in
  run_steps initial_sm entry initial_x86_machine
