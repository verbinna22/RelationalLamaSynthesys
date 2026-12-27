open OCanren

module Generation = AbstractGeneration
module SM = SM_ocanren_abstract
module X86 = X86_ocanren_abstract
module Polynomial = Word32_abstract

let symbol index = [([index], 1)]
let boxed_symbol index = [([index], 2); ([], 1)]

let sm_state ?(next_id = 0) stack = SM.Config.Config ([], stack, [],
  SM.Loc.Loc ([], [], None), [], [], SM.Store.Store [], next_id)

let x86_witness ?(other_registers = []) ?(other_cells = [])
    ?(globals = []) ?(inputs = []) ?(outputs = []) ?(memory = []) value10 value11 =
  let frame = [([], 0xffff_fff0)] in
  X86.State.State (
    [(X86.Register.RBP, frame); (X86.Register.R10, value10);
     (X86.Register.R11, value11)] @ other_registers,
    X86.Stack.Stack ((frame, []) :: other_cells), globals, inputs, outputs,
    memory, [],
    X86.Flags.Flags (false, false, false, false))

let matches ?(global_addresses = []) sm x86 =
  (Stream.take ~n:1 @@ run q
    (fun result ->
      Generation.sm_to_x86_state global_addresses sm
        (PairedExecution_abstract.x86_state x86) &&&
      (result === inj true))
    (fun answer -> answer#reify Std.Bool.prj_exn)) = [true]

let contains text fragment =
  let rec search offset =
    offset + String.length fragment <= String.length text &&
    (String.sub text offset (String.length fragment) = fragment ||
     search (offset + 1)) in
  search 0

let sm_text ?(next_id = 0) ?(globals = "") stack = Printf.sprintf
  "(sm-state-v1 (frames ()) (stack (%s)) (globals (%s))\n\
   (environment (loc (arguments ()) (locals ()) (closure none)))\n\
   (inputs ()) (outputs ()) (store ()) (next-id %d))" stack globals next_id

let snapshot phase instruction stack x86 = Printf.sprintf
  "=== %s SM instruction 0: %s ===\nSM:\n%s\nX86:\n%s\n"
  phase instruction (sm_text stack) x86

let with_dump text action =
  let path = Filename.temp_file "abstract-generation-" ".txt" in
  Fun.protect ~finally:(fun () -> Sys.remove path) (fun () ->
    Out_channel.with_open_text path (fun channel -> output_string channel text);
    action path)

let generated instruction =
  let before = snapshot "before" instruction "(int 3) (int 7)" "ignored" in
  let after = snapshot "after" instruction "(int 999)" "stale x86" in
  with_dump (before ^ after) (fun path ->
    match Generation.generate path with
    | Ok value -> value
    | Error message -> failwith message)

let test_standard_dump () =
  let path = Filename.concat (Filename.dirname Sys.argv.(0))
    "../instruction-states/BINOP_add.txt" in
  match Generation.prepare_sm path with
  | Ok (instruction,
      SM.Config.Config (_, before, _, _, _, _, _, _),
      SM.Config.Config (_, after, _, _, _, _, _, _), global_addresses) ->
      assert (instruction = SM.Insn.BINOP "+" &&
        before = [SM.Value.Int (symbol 0); SM.Value.Int (symbol 1)]);
      assert (after = [SM.Value.Int [([0], 1); ([1], 1)]] &&
        global_addresses = [("global_0", -6); ("global_1", -8);
          ("global_2", -10)])
  | Error message -> failwith message

let test_abstract_x86_dump_reader_ignores_global_addresses () =
  let path = Filename.concat (Filename.dirname Sys.argv.(0))
    "../instruction-states/BINOP_add.txt" in
  let text = In_channel.with_open_text path In_channel.input_all in
  assert (Result.is_ok (PairedDump_abstract.parse text))

let inject_operand = function
  | X86.Opnd.R register -> X86.Opnd.r (inj register)
  | X86.Opnd.S number -> X86.Opnd.s (Polynomial.inj number)
  | X86.Opnd.L number -> X86.Opnd.l (Polynomial.inj number)
  | X86.Opnd.IR15 number -> X86.Opnd.ir15 (Polynomial.inj number)
  | X86.Opnd.IRIP number -> X86.Opnd.irip (Polynomial.inj number)

let inject_instruction = function
  | X86.Instr.Mov (source, destination) ->
      X86.Instr.mov (inject_operand source) (inject_operand destination)
  | X86.Instr.Lea (source, destination) ->
      X86.Instr.lea (inject_operand source) (inject_operand destination)
  | X86.Instr.Binop (operator, source, destination) ->
      X86.Instr.binop (ProtoStd.ByteString.inj operator)
        (inject_operand source) (inject_operand destination)

let permits instruction =
  (Stream.take ~n:1 @@ run q
    (fun proof ->
      Generation.supported_instruction (inject_instruction instruction) &&&
      (proof === inj true))
    (fun answer -> answer#reify Std.Bool.prj_exn)) = [true]

let permits_program instructions =
  let instructions = Std.list (fun instruction ->
    X86.ExtInst.extInst (inject_instruction instruction) (Std.Option.none ()))
    instructions in
  (Stream.take ~n:1 @@ run q
    (fun proof ->
      Generation.instructions_up_to_length 10 instructions &&&
      (proof === inj true))
    (fun answer -> answer#reify Std.Bool.prj_exn)) = [true]

let ten_instructions () =
  let r register = X86.Opnd.R register in
  let l value = X86.Opnd.L (Polynomial.of_int value) in
  [X86.Instr.Mov (r X86.Register.RAX, r X86.Register.RDI);
   X86.Instr.Lea (l 8, r X86.Register.R12);
   X86.Instr.Binop ("+", r X86.Register.R12, r X86.Register.R11);
   X86.Instr.Binop ("-", l 1, r X86.Register.RAX);
   X86.Instr.Binop ("*", r X86.Register.RSI, r X86.Register.RCX);
   X86.Instr.Mov (r X86.Register.R9, r X86.Register.R8);
   X86.Instr.Lea (X86.Opnd.IR15 (Polynomial.of_int 16), r X86.Register.R13);
   X86.Instr.Binop ("+", r X86.Register.R14, r X86.Register.R10);
   X86.Instr.Mov (r X86.Register.RSP, r X86.Register.RBP);
   X86.Instr.Lea (X86.Opnd.IRIP (Polynomial.of_int 8), r X86.Register.R15)]

let test_instruction_length_bounds () =
  let ten = ten_instructions () in
  assert (permits_program [] && permits_program ten);
  assert (not (permits_program
    (ten @ [X86.Instr.Mov (X86.Opnd.R X86.Register.RAX,
      X86.Opnd.R X86.Register.R10)])))

let test_program_rejects_division () =
  let with_division = X86.Instr.Binop ("/",
    X86.Opnd.R X86.Register.R12, X86.Opnd.R X86.Register.R11) in
  assert (not (permits_program
    (List.mapi (fun index instruction ->
      if index = 5 then with_division else instruction)
      (ten_instructions ()))))

let test_supported_instruction_forms () =
  let r register = X86.Opnd.R register in
  let l value = X86.Opnd.L (Polynomial.of_int value) in
  assert (List.for_all permits
    [X86.Instr.Mov (r X86.Register.RAX, r X86.Register.R13);
     X86.Instr.Lea (l 8, r X86.Register.R12);
     X86.Instr.Binop ("+", r X86.Register.R12, r X86.Register.R11);
     X86.Instr.Binop ("-", l 1, r X86.Register.RAX);
     X86.Instr.Binop ("*", r X86.Register.RSI, r X86.Register.RCX)]);
  assert (not (permits
    (X86.Instr.Binop ("/", r X86.Register.R12, r X86.Register.R13))))

let test_sm_to_x86_state () =
  let before = sm_state [SM.Value.Int (symbol 0); SM.Value.Int (symbol 1)] in
  let after = sm_state [SM.Value.Int [([0], 1); ([1], 1)]] in
  assert (matches before (x86_witness (boxed_symbol 1) (boxed_symbol 0)));
  assert (matches after (x86_witness
    [([0], 2); ([1], 2); ([], 1)] (boxed_symbol 0)))

let test_add () =
  let result = generated "BINOP (\"+\")" in
  let sum = [([0], 1); ([1], 1)] in
  assert (result.instruction = SM.Insn.BINOP "+" &&
    result.sm_before = sm_state [SM.Value.Int (symbol 0); SM.Value.Int (symbol 1)] &&
    result.sm_after = sm_state [SM.Value.Int sum])

let test_subtract () =
  let result = generated "BINOP (\"-\")" in
  let difference = [([0], 0xffff_ffff); ([1], 1)] in
  assert (result.instruction = SM.Insn.BINOP "-" &&
    result.sm_after = sm_state [SM.Value.Int difference])

let test_multiply () =
  let result = generated "BINOP (\"*\")" in
  assert (result.instruction = SM.Insn.BINOP "*" &&
    result.sm_after = sm_state [SM.Value.Int [([0; 1], 1)]])

let test_unsupported_instruction () =
  let text = snapshot "before" "BINOP (\"/\")" "(int 3) (int 7)" "ignored" in
  with_dump text (fun path ->
    assert (Generation.generate path =
      Error "Unsupported SM instruction: BINOP (\"/\")"))

let test_wrong_snapshot_phase () =
  let text = snapshot "after" "BINOP (\"+\")" "(int 3) (int 7)" "ignored" in
  with_dump text (fun path ->
    assert (Generation.generate path = Error "Expected a before snapshot"))

let test_underflow () =
  let text = snapshot "before" "BINOP (\"+\")" "(int 3)" "ignored" in
  with_dump text (fun path ->
    assert (Generation.generate path = Error "BINOP: stack underflow"))

let test_extra_stack_value () =
  let state = sm_state [SM.Value.Int (symbol 0);
    SM.Value.Int (symbol 1); SM.Value.Int (symbol 2)] in
  let expected = x86_witness
    ~other_registers:[(X86.Register.R12, boxed_symbol 0)]
    (boxed_symbol 2) (boxed_symbol 1) in
  assert (matches state expected);
  assert (not (matches state (x86_witness
    ~other_registers:[(X86.Register.R12, boxed_symbol 1)]
    (boxed_symbol 2) (boxed_symbol 1))))

let test_stack_spill () =
  let state = sm_state (List.init 6 (fun index -> SM.Value.Int (symbol index))) in
  let expected = x86_witness
    ~other_registers:[(X86.Register.R12, boxed_symbol 3);
      (X86.Register.R13, boxed_symbol 2); (X86.Register.R14, boxed_symbol 1)]
    ~other_cells:[([([], 0xffff_ffe8)], boxed_symbol 0)]
    (boxed_symbol 5) (boxed_symbol 4) in
  assert (matches state expected)

let test_io_values () =
  let state = SM.Config.Config ([], [], [], SM.Loc.Loc ([], [], None),
    [symbol 0], [symbol 1], SM.Store.Store [], 0) in
  let expected = x86_witness ~inputs:[symbol 0] ~outputs:[symbol 1] [] [] in
  assert (matches state expected);
  assert (not (matches state
    (x86_witness ~inputs:[symbol 0] ~outputs:[symbol 0] [] [])))

let test_global_value () =
  let state = SM.Config.Config ([], [], [("g", SM.Value.Int (symbol 0))],
    SM.Loc.Loc ([], [], None), [], [], SM.Store.Store [], 0) in
  let address = [([], 24)] in
  assert (matches ~global_addresses:[("g", 24)] state (x86_witness
    ~globals:[(address, boxed_symbol 0)] [] []));
  let program = SM.Prog.make (Std.List.nil ()) (Word32.word 0)
    (Std.List.nil ()) in
  let name_to_address = Std.list (fun (name, value) ->
    Std.pair (inj name) (Polynomial.inj value)) [("g", address)] in
  let wrong = x86_witness ~globals:[(address, boxed_symbol 1)] [] [] in
  let answers = Stream.take ~n:1 @@ run q
    (fun result ->
      StateEquivalence_abstract.equalsStates program (Std.List.nil ())
        name_to_address (inj true) (inj false)
        (PairedExecution_abstract.sm_state state)
        (PairedExecution_abstract.x86_state wrong) result)
    (fun answer -> answer#reify Std.Bool.prj_exn) in
  assert (answers = [false])

let test_local_stack_cell () =
  let state = SM.Config.Config ([], [SM.Value.Int (symbol 0)], [],
    SM.Loc.Loc ([], [(0, SM.Value.Int (symbol 1))], None),
    [], [], SM.Store.Store [], 0) in
  let expected = x86_witness
    ~other_cells:[([([], 0xffff_ffe8)], boxed_symbol 1)]
    (boxed_symbol 0) [] in
  assert (matches state expected)

let test_heap_alias () =
  let address = [([], 8)] in
  let object_ = X86.MemObject.MemArray [boxed_symbol 0] in
  let state = SM.Config.Config ([], [SM.Value.Array 0; SM.Value.Array 0], [],
    SM.Loc.Loc ([], [], None), [], [],
    SM.Store.Store [(0, [SM.Value.Int (symbol 0)])], 1) in
  assert (matches state (x86_witness ~memory:[(address, object_)]
    address address));
  assert (not (matches state (x86_witness
    ~memory:[(address, object_); ([([], 16)], object_)]
    address [([], 16)])))

let test_free_x86_reifies_array_memory () =
  let state = SM.Config.Config ([], [SM.Value.Array 0], [],
    SM.Loc.Loc ([], [], None), [], [],
    SM.Store.Store [(0, [SM.Value.Int (symbol 0)])], 1) in
  let answers = Stream.take ~n:1 @@ run q
    (Generation.sm_to_x86_state [] state)
    (fun answer -> answer#reify X86.State.reify) in
  assert (match answers with
    | [x86] -> contains (GT.show(X86.State.logic) x86) "MemArray"
    | [] -> false
    | _ -> false)

let test_preserved_next_id () =
  let text = Printf.sprintf
    "=== before SM instruction 0: BINOP (\"+\") ===\nSM:\n%s\nX86:\nignored\n"
    (sm_text ~next_id:1 "(int 3) (int 7)") in
  with_dump text (fun path ->
    match Generation.generate path with
    | Ok result -> assert (result.sm_after =
        sm_state ~next_id:1 [SM.Value.Int [([0], 1); ([1], 1)]])
    | Error message -> failwith message)

let test_malformed_sm () =
  let text =
    "=== before SM instruction 0: BINOP (\"+\") ===\nSM:\n(sm-state-v1\nX86:\nignored\n" in
  with_dump text (fun path ->
    assert (Result.is_error (Generation.generate path)))

let test_missing_x86_marker () =
  let text = "=== before SM instruction 0: BINOP (\"+\") ===\nSM:\n" ^
    sm_text "(int 3) (int 7)" ^ "\n" in
  with_dump text (fun path ->
    assert (Generation.generate path = Error "Missing X86 state"))

let test_missing_global_addresses () =
  let text = Printf.sprintf
    "=== before SM instruction 0: BINOP (\"+\") ===\nSM:\n%s\nX86:\nignored\n"
    (sm_text ~globals:"(g (int 3))" "(int 3) (int 7)") in
  with_dump text (fun path ->
    assert (Generation.prepare_sm path = Error "Missing global addresses"))

let test_missing_file () =
  let path = Filename.temp_file "missing-abstract-generation-" ".txt" in
  Sys.remove path;
  assert (Result.is_error (Generation.generate path))

let test_ignored_after_and_x86 () =
  let text = snapshot "before" "BINOP (\"+\")" "(int 3) (int 7)" "bad x86" ^
    "=== after SM instruction 0: BINOP (\"+\") ===\nSM:\ninvalid after\nX86:\ninvalid after x86\n" in
  with_dump text (fun path ->
    match Generation.generate path with
    | Ok result -> assert (result.sm_after =
        sm_state [SM.Value.Int [([0], 1); ([1], 1)]])
    | Error message -> failwith message)

let () =
  test_standard_dump ();
  test_abstract_x86_dump_reader_ignores_global_addresses ();
  test_sm_to_x86_state ();
  test_supported_instruction_forms ();
  test_instruction_length_bounds ();
  test_program_rejects_division ();
  test_add ();
  test_subtract ();
  test_multiply ();
  test_unsupported_instruction ();
  test_wrong_snapshot_phase ();
  test_underflow ();
  test_extra_stack_value ();
  test_stack_spill ();
  test_io_values ();
  test_global_value ();
  test_local_stack_cell ();
  test_heap_alias ();
  test_free_x86_reifies_array_memory ();
  test_preserved_next_id ();
  test_malformed_sm ();
  test_missing_x86_marker ();
  test_missing_global_addresses ();
  test_missing_file ();
  test_ignored_after_and_x86 ();
  print_endline "AbstractGeneration_tests: OK"
