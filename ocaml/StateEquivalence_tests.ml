open OCanren

module X86 = X86_ocanren
module SM = SM_ocanren
module Equivalence = StateEquivalence

let word = Word32.word
let empty_list () = Std.list Fun.id []
let word_value env bits = Word32.to_int (Word32.prj_exn env bits)
let value_word_pair = Std.Pair.prj_exn SM.Value.prj_exn word_value
let word_pairs = Std.List.prj_exn (Std.Pair.prj_exn word_value word_value)
let address_mapping_value = Std.Pair.prj_exn word_pairs word_pairs

let word_answers relation =
  Stream.take @@ run q relation (fun answer -> answer#reify word_value)

let option_word_answers relation =
  Stream.take @@ run q relation
    (fun answer -> answer#reify (Std.Option.prj_exn word_value))

let succeeds goal =
  Stream.take ~n:1 @@ run q
    (fun proof -> goal &&& (proof === inj true))
    (fun answer -> answer#reify OCanren.prj_exn) <> []

let report name = Printf.printf "StateEquivalence %s: OK\n%!" name

let test_register_lists () =
  let actual relation = Stream.take @@ run q relation
    (fun answer -> answer#reify (Std.List.prj_exn X86.Register.prj_exn)) in
  let open X86.Register in
  assert (actual Equivalence.argumentRegisters = [[RDI; RSI; RDX; RCX; R8; R9]]);
  assert (actual Equivalence.operandRegisters = [[R10; R11; R12; R13; R14]]);
  report "argumentRegisters and operandRegisters"

let test_x86WordSize () =
  assert (word_answers Equivalence.x86WordSize = [8]);
  report "x86WordSize"

let test_advanceStackPointer () =
  assert (word_answers (Equivalence.advanceStackPointer (word 100) (word 3)) = [124]);
  assert (word_answers (fun pointer ->
    Equivalence.advanceStackPointer pointer (word 3) (word 124)) = [100]);
  report "advanceStackPointer"

let test_savedSP () =
  assert (word_answers (Equivalence.savedSP (word 100)) = [116]);
  assert (word_answers (Equivalence.savedSP (word 0xffff_fffc)) = [12]);
  report "savedSP"

let test_stackArgumentAddresses () =
  let firstThree frameBase = Stream.take ~n:1 @@ run q
    (fun addresses -> Equivalence.stackArgumentAddresses
      (word frameBase) addresses &&&
      Std.List.lengtho addresses (Std.nat 3))
    (fun answer -> List.map Word32.to_int
      (answer#reify (Std.List.prj_exn Word32.prj_exn))) in
  assert (firstThree 100 = [[116; 124; 132]]);
  assert (firstThree 0xffff_fffc = [[12; 20; 28]]);
  report "stackArgumentAddresses"

let test_stackArgumentAddresses_reverse () =
  assert (word_answers (fun frameBase ->
    Equivalence.stackArgumentAddresses frameBase
      (Std.list word [116; 124; 132])) = [100]);
  assert (not (succeeds (Equivalence.stackArgumentAddresses
    (word 100) (Std.list word [116; 132]))));
  report "stackArgumentAddresses reverse and invalid sequence"

let test_frameSlotAddress () =
  assert (word_answers (Equivalence.frameSlotAddress (word 100) (word 2)) = [76]);
  assert (word_answers (Equivalence.frameSlotAddress (word 0) (word 0)) =
    [0xffff_fff8]);
  report "frameSlotAddress"

let test_operandSpillAddresses () =
  let actual = Stream.take ~n:1 @@ run q
    (fun addresses -> Equivalence.operandSpillAddresses
      (word 100) (word 2) addresses &&&
      Std.List.lengtho addresses (Std.nat 3))
    (fun answer -> List.map Word32.to_int
      (answer#reify (Std.List.prj_exn Word32.prj_exn))) in
  assert (actual = [[76; 68; 60]]);
  assert (not (succeeds (Equivalence.operandSpillAddresses
    (word 100) (word 2) (Std.list word [76; 60]))));
  report "operandSpillAddresses"

let test_callPaddingWords () =
  List.iter (fun (saved, arguments, expected) ->
    assert (word_answers (Equivalence.callPaddingWords
      (word saved) (word arguments)) = [expected]))
    [(0, 0, 0); (1, 0, 1); (3, 3, 0); (0xffff_ffff, 1, 0)];
  report "callPaddingWords"

let return_state frames environment =
  ocanren {
    SM.Config.Config (frames, [SM.Value.Int !(word 91); SM.Value.Empty],
      [(!(inj "g"), SM.Value.Array !(word 8))], environment,
      [!(word 12)], [!(word 13)],
      SM.Store.Store [(!(word 8), [SM.Value.Int !(word 14)])], !(word 9))
  }

let test_returnSMToCaller () =
  let open SM in
  let current = ocanren { Loc.Loc ([], [(!(word 3), Value.Empty)], None) } in
  let project state = Stream.take @@ run q
    (Equivalence.returnSMToCaller state)
    (fun answer -> answer#reify (Std.Option.prj_exn Config.prj_exn)) in
  assert (project (return_state (ocanren { [] }) current) = [None]);
  let caller = ocanren { Loc.Loc ([( !(word 0), Value.Int !(word 21))], [],
    Some !(word 8)) } in
  let frames = ocanren {
    [Frame.Frame (!(word 42), caller, [Value.Int !(word 99)]);
     Frame.Frame (!(word 17), Loc.Loc ([], [], None), [])]
  } in
  let expected = Config.Config (
    [Frame.Frame (17, Loc.Loc ([], [], None), [])], [Value.Int 99],
    [("g", Value.Array 8)], Loc.Loc ([(0, Value.Int 21)], [], Some 8),
    [12], [13], Store.Store [(8, [Value.Int 14])], 9) in
  assert (project (return_state frames current) = [Some expected]);
  report "returnSMToCaller"

let state_with_arguments count =
  let arguments = Std.list
    (fun index -> Std.pair (word index) (SM.Value.empty ()))
    (List.init count Fun.id) in
  return_state (empty_list ())
    (SM.Loc.loc arguments (empty_list ()) (Std.Option.none ()))

let test_callStackArgumentCount () =
  List.iter (fun (arguments, expected) ->
    assert (word_answers (Equivalence.callStackArgumentCount
      (state_with_arguments arguments)) = [expected]))
    [(0, 0); (6, 0); (7, 1); (9, 3)];
  report "callStackArgumentCount"

let saved_register_frame returnAddress argumentCount closure savedStack =
  let arguments = Std.list
    (fun index -> Std.pair (word index) (SM.Value.empty ()))
    (List.init argumentCount Fun.id) in
  SM.Frame.frame (word returnAddress)
    (SM.Loc.loc arguments (empty_list ()) closure)
    (Std.list Fun.id savedStack)

let saved_caller_registers ?(store = []) instructions frames =
  let program = SM.Prog.make (Std.list Fun.id instructions)
    (word 0) (empty_list ()) in
  let bindings = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) store in
  let state = SM.Config.config (Std.list Fun.id frames) (empty_list ())
    (empty_list ()) (SM.Loc.loc (empty_list ()) (empty_list ())
      (Std.Option.none ())) (empty_list ()) (empty_list ())
    (SM.Store.store bindings) (word 8) in
  Stream.take @@ run q (Equivalence.savedCallerRegisters program state)
    (fun answer -> answer#reify (Std.List.prj_exn X86.Register.prj_exn))

let test_savedCallerRegisters_frame_layout () =
  let open X86.Register in
  let ordinaryCall = [SM.Insn.cONST (word 0);
    SM.Insn.cALL (word 0) (word 0)] in
  let noClosure = Std.Option.none () in
  let main = saved_register_frame 2 4 noClosure [] in
  assert (saved_caller_registers ordinaryCall [] = [[]]);
  assert (saved_caller_registers ordinaryCall [main] = [[RDI; RSI]]);
  report "savedCallerRegisters empty stack and main"

let test_savedCallerRegisters_nested_frame () =
  let open X86.Register in
  let ordinaryCall = [SM.Insn.cONST (word 0);
    SM.Insn.cALL (word 0) (word 0)] in
  let noClosure = Std.Option.none () in
  let older = saved_register_frame 1 0 noClosure [SM.Value.empty ()] in
  let nested = saved_register_frame 2 3 noClosure
    [SM.Value.empty (); SM.Value.empty (); SM.Value.empty ()] in
  assert (saved_caller_registers ordinaryCall [nested; older] =
    [[RDI; RSI; RDX; R10; R11]]);
  report "savedCallerRegisters nested frame"

let test_savedCallerRegisters_register_limits () =
  let open X86.Register in
  let ordinaryCall = [SM.Insn.cONST (word 0);
    SM.Insn.cALL (word 0) (word 0)] in
  let noClosure = Std.Option.none () in
  let older = saved_register_frame 1 0 noClosure [] in
  let manyArguments = saved_register_frame 2 8 noClosure [] in
  let manyOperands = saved_register_frame 2 0 noClosure
    (List.init 6 (fun _ -> SM.Value.empty ())) in
  assert (saved_caller_registers ordinaryCall [manyArguments; older] =
    [[RDI; RSI; RDX; RCX; R8; R9]]);
  assert (saved_caller_registers ordinaryCall [manyOperands; older] =
    [[R10; R11; R12; R13; R14]]);
  report "savedCallerRegisters limits to available registers"

let test_savedCallerRegisters_missing_instruction () =
  let caller = saved_register_frame 4 0 (Std.Option.none ()) [] in
  assert (saved_caller_registers [SM.Insn.cONST (word 0)] [caller] =
    [[X86.Register.RDI; X86.Register.RSI]]);
  report "savedCallerRegisters missing preceding instruction"

let test_savedCallerRegisters_callClosure_and_capture () =
  let open X86.Register in
  let callClosure = [SM.Insn.cONST (word 0); SM.Insn.cALLC (word 0)] in
  let closure = Std.Option.some (word 7) in
  let caller = saved_register_frame 2 0 closure [] in
  assert (saved_caller_registers ~store:[(7, [])] callClosure [caller] =
    [[RDI; RSI; R10]]);
  assert (saved_caller_registers
    ~store:[(7, [SM.Value.int (word 1)])] callClosure [caller] =
    [[R15; RDI; RSI; R10]]);
  report "savedCallerRegisters CALLC and captured closure"

let test_boxedCharacter () =
  List.iter (fun (character, boxed) ->
    assert (word_answers (Equivalence.boxedCharacter (word character)) = [boxed]))
    [(0, 1); (65, 131); (255, 511)];
  assert (word_answers (fun character ->
    Equivalence.boxedCharacter character (word 131)) = [65]);
  assert (not (succeeds (Equivalence.boxedCharacter (word 256) (word 513))));
  report "boxedCharacter"

let test_appendTagCharacter () =
  List.iter (fun (hash, character, expected) ->
    assert (option_word_answers (Equivalence.appendTagCharacter
      (word hash) (word (Char.code character))) = [Some expected]))
    [(0, '_', 0); (0, '\'', 63); (2, 'b', 130)];
  assert (option_word_answers (Equivalence.appendTagCharacter
    (word 2) (word (Char.code '!'))) = [None]);
  report "appendTagCharacter"

let test_boxedTag () =
  List.iter (fun (tag, expected) ->
    assert (option_word_answers (Equivalence.boxedTag
      (ProtoStd.ByteString.inj tag)) = [Some expected]))
    [("", 1); ("ab", 133); ("abcde", 34628107);
     ("abcde!", 34628107); ("'''''", 0x7fff_ffff)];
  assert (option_word_answers (Equivalence.boxedTag
    (ProtoStd.ByteString.inj "abcd!")) = [None]);
  report "boxedTag"

let x86_state ?(flags = X86.Flags.flags (inj false) (inj false) (inj false) (inj false))
    registers cells globals memory =
  let registers = Std.list
    (fun (register, value) -> Std.pair (inj register) (word value))
    registers in
  let cells = Std.list
    (fun (address, value) -> Std.pair (word address) (word value))
    cells in
  X86.State.state registers (X86.Stack.stack cells) globals
    (Std.list word [1]) (Std.list word [2]) memory (word 24) flags

let heap_field_pairs smValue smFields x86Objects =
  let smBindings = Std.list
    (fun (address, fields) -> Std.pair (word address) (Std.list Fun.id fields))
    smFields in
  let smState = SM.Config.config (empty_list ()) (empty_list ())
    (empty_list ()) (SM.Loc.loc (empty_list ()) (empty_list ())
      (Std.Option.none ())) (empty_list ()) (empty_list ())
    (SM.Store.store smBindings) (word 5) in
  let memory = Std.list
    (fun (address, object_) -> Std.pair (word address) object_) x86Objects in
  let state = x86_state [] [] (empty_list ()) memory in
  Stream.take @@ run q
    (Equivalence.heapFieldPairs smValue (word 4) (word 20) smState state)
    (fun answer -> answer#reify
      (Std.Option.prj_exn (Std.List.prj_exn value_word_pair)))

let test_heapFieldPairs_matches () =
  let open SM.Value in
  let cases = [
    (string (word 4), [int (word 65)],
      X86.MemObject.memString (ProtoStd.ByteString.inj "A"), [(Int 65, 131)]);
    (array (word 4), [int (word 7); empty ()],
      X86.MemObject.memArray (Std.list word [15; 1]),
      [(Int 7, 15); (Empty, 1)]);
    (sexp (ProtoStd.ByteString.inj "ab") (word 4), [int (word 8)],
      X86.MemObject.memSexp (word 133) (Std.list word [17]), [(Int 8, 17)]);
    (closure (word 31) (word 4), [int (word 9)],
      X86.MemObject.memClosure (word 40) (Std.list word [19]), [(Int 9, 19)])
  ] in
  List.iter (fun (value, fields, object_, expected) ->
    assert (heap_field_pairs value [(4, fields)] [(20, object_)] =
      [Some expected])) cases;
  report "heapFieldPairs four object kinds"

let test_heapFieldPairs_rejects () =
  let value = SM.Value.array (word 4) in
  let fields = [SM.Value.empty ()] in
  let array = X86.MemObject.memArray (Std.list word [1]) in
  let failures = [
    (value, [], [(20, array)]);
    (value, [(4, fields)], []);
    (value, [(4, fields)],
      [(20, X86.MemObject.memString (ProtoStd.ByteString.inj "x"))]);
    (value, [(4, fields)],
      [(20, X86.MemObject.memArray (Std.list word [1; 3]))]);
    (SM.Value.sexp (ProtoStd.ByteString.inj "ab") (word 4), [(4, fields)],
      [(20, X86.MemObject.memSexp (word 3) (Std.list word [1]))]);
    (SM.Value.sexp (ProtoStd.ByteString.inj "a!") (word 4), [(4, fields)],
      [(20, X86.MemObject.memSexp (word 3) (Std.list word [1]))])
  ] in
  List.iter (fun (value, smFields, objects) ->
    assert (heap_field_pairs value smFields objects = [None])) failures;
  report "heapFieldPairs missing and mismatched objects"

let global_value_pair addresses globals name =
  let addressMap = Std.list
    (fun (globalName, address) -> Std.pair (inj globalName) (word address))
    addresses in
  let globalValues = Std.list
    (fun (address, value) -> Std.pair (word address) (word value)) globals in
  let state = x86_state [] [] globalValues (empty_list ()) in
  Stream.take @@ run q
    (Equivalence.globalValuePair addressMap state
      (Std.pair (inj name) (SM.Value.empty ())))
    (fun answer -> answer#reify (Std.Option.prj_exn value_word_pair))

let test_globalValuePair () =
  assert (global_value_pair [("other", 4); ("wanted", 12)]
    [(4, 99); (12, 15)] "wanted" = [Some (SM.Value.Empty, 15)]);
  assert (global_value_pair [("wanted", 12)] [(4, 99)] "wanted" = [None]);
  report "globalValuePair"

let test_globalValuePair_missing_name () =
  assert (global_value_pair [("other", 4)] [(4, 99)] "wanted" = [None]);
  report "globalValuePair missing name"

let local_value_pair frameBase localIndex cells =
  let state = x86_state [] cells (empty_list ()) (empty_list ()) in
  Stream.take @@ run q
    (Equivalence.localValuePair (word frameBase) state
      (Std.pair (word localIndex) (SM.Value.empty ())))
    (fun answer -> answer#reify (Std.Option.prj_exn value_word_pair))

let test_localValuePair () =
  assert (local_value_pair 100 2 [(92, 1); (76, 15)] =
    [Some (SM.Value.Empty, 15)]);
  assert (local_value_pair 100 2 [(92, 1)] = [None]);
  report "localValuePair"

let test_localValuePair_recovers_base () =
  let state = x86_state [] [(76, 15)] (empty_list ()) (empty_list ()) in
  let actual = word_answers (fun base -> Equivalence.localValuePair base state
    (Std.pair (word 2) (SM.Value.empty ()))
    (Std.Option.some (Std.pair (SM.Value.empty ()) (word 15)))) in
  assert (actual = [100]);
  report "localValuePair reverse lookup"

let test_restoreSavedRegister () =
  let open X86.Register in
  let globals = Std.list (fun (address, value) ->
    Std.pair (word address) (word value)) [(8, 19)] in
  let memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_)
    [(20, X86.MemObject.memArray (Std.list word [3]))] in
  let flags = X86.Flags.flags (inj true) (inj false) (inj true) (inj false) in
  let state = x86_state ~flags [(RSP, 100); (R10, 5); (RAX, 9)]
    [(96, 33); (100, 77); (104, 44)] globals memory in
  let actual = Stream.take @@ run q
    (Equivalence.restoreSavedRegister state (inj R10))
    (fun answer -> answer#reify X86.State.prj_exn) in
  let expected = X86.State.State (
    [(RSP, 108); (R10, 77); (RAX, 9)],
    X86.Stack.Stack [(96, 33); (104, 44)], [(8, 19)], [1], [2],
    [(20, X86.MemObject.MemArray [3])],
    24, X86.Flags.Flags (true, false, true, false)) in
  assert (actual = [expected]);
  let missing = x86_state [(RSP, 100); (R10, 5)] []
    (empty_list ()) (empty_list ()) in
  let missingResults = Stream.take @@ run q
    (Equivalence.restoreSavedRegister missing (inj R10))
    (fun answer -> answer#reify X86.State.prj_exn) in
  assert (missingResults = []);
  report "restoreSavedRegister"

let return_program instructions =
  SM.Prog.make (Std.list Fun.id instructions) (word 0) (empty_list ())

let return_sm_state frames arguments =
  let currentArguments = Std.list
    (fun index -> Std.pair (word index) (SM.Value.empty ()))
    (List.init arguments Fun.id) in
  SM.Config.config (Std.list Fun.id frames) (empty_list ())
    (empty_list ()) (SM.Loc.loc currentArguments (empty_list ())
      (Std.Option.none ())) (empty_list ()) (empty_list ())
    (SM.Store.store (empty_list ())) (word 8)

let restore_x86_caller ?(arguments = 0) frames instructions state =
  Stream.take @@ run q
    (Equivalence.restoreX86CallerRegistersAndStack
      (return_program instructions) (return_sm_state frames arguments) state)
    (fun answer -> answer#reify X86.State.prj_exn)

let test_restoreX86CallerRegistersAndStack_skips_arguments () =
  let open X86.Register in
  let state = x86_state [(RSP, 100); (RAX, 9)]
    [(100, 11); (104, 22); (108, 33)] (empty_list ()) (empty_list ()) in
  let expected = X86.State.State ([(RSP, 116); (RAX, 9)],
    X86.Stack.Stack [(100, 11); (104, 22); (108, 33)], [], [1], [2], [], 24,
    X86.Flags.Flags (false, false, false, false)) in
  assert (restore_x86_caller ~arguments:7 [] [] state = [expected]);
  report "restoreX86CallerRegistersAndStack skips argument and padding cells"

let test_restoreX86CallerRegistersAndStack_reverse_order () =
  let open X86.Register in
  let frame = saved_register_frame 2 0 (Std.Option.none ())
    [] in
  let instructions = [SM.Insn.cONST (word 0); SM.Insn.cALLC (word 0)] in
  let globals = Std.list (fun (address, value) ->
    Std.pair (word address) (word value)) [(8, 19)] in
  let memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_)
    [(20, X86.MemObject.memArray (Std.list word [3]))] in
  let flags = X86.Flags.flags (inj true) (inj false) (inj true) (inj false) in
  let state = x86_state ~flags
    [(RSP, 100); (RAX, 9); (R10, 0); (RSI, 0); (RDI, 0)]
    [(100, 77); (108, 30); (116, 20); (124, 10); (132, 88)]
    globals memory in
  let expected = X86.State.State (
    [(RSP, 132); (RAX, 9); (R10, 30); (RSI, 20); (RDI, 10)],
    X86.Stack.Stack [(100, 77); (132, 88)], [(8, 19)], [1], [2],
    [(20, X86.MemObject.MemArray [3])], 24,
    X86.Flags.Flags (true, false, true, false)) in
  assert (restore_x86_caller [frame] instructions state = [expected]);
  let missingCell = x86_state [(RSP, 100)]
    [(100, 77); (108, 30); (124, 10)] (empty_list ()) (empty_list ()) in
  assert (restore_x86_caller [frame] instructions missingCell = []);
  report "restoreX86CallerRegistersAndStack reverse register order"

let test_restoreX86CallerRegistersAndStack_missing_rsp () =
  let state = x86_state [(X86.Register.RAX, 9)] []
    (empty_list ()) (empty_list ()) in
  assert (restore_x86_caller [] [] state = []);
  report "restoreX86CallerRegistersAndStack missing RSP"

let return_x86_before_prologue frames instructions state =
  Stream.take @@ run q
    (Equivalence.returnX86BeforePrologue
      (return_program instructions) (return_sm_state frames 0) state)
    (fun answer -> answer#reify (Std.Option.prj_exn X86.State.prj_exn))

let test_returnX86BeforePrologue_signed_stack_pointer () =
  let open X86.Register in
  let state = x86_state [(RSP, 0xffff_fff8); (RBP, 0)]
    [(0xffff_fff8, 77)] (empty_list ()) (empty_list ()) in
  let expected = X86.State.State (
    [(RSP, 0); (RBP, 0)], X86.Stack.Stack [], [], [1], [2], [], 24,
    X86.Flags.Flags (false, false, false, false)) in
  assert (return_x86_before_prologue [] [] state = [Some expected]);
  report "returnX86BeforePrologue compares signed stack pointers"

let test_returnX86BeforePrologue_unready_stack_pointer () =
  let open X86.Register in
  List.iter (fun (pointer, base) ->
    let state = x86_state [(RSP, pointer); (RBP, base)]
      [(pointer, 123)] (empty_list ()) (empty_list ()) in
    assert (return_x86_before_prologue [] [] state = [None]))
    [(104, 104); (108, 104)];
  report "returnX86BeforePrologue stack pointer not below frame base"

let test_returnX86BeforePrologue_missing_locations () =
  let open X86.Register in
  List.iter (fun (registers, cells) ->
    let state = x86_state registers cells (empty_list ()) (empty_list ()) in
    assert (return_x86_before_prologue [] [] state = [None]))
    [([(RBP, 104)], [(96, 123)]);
     ([(RSP, 96)], [(96, 123)]);
     ([(RSP, 96); (RBP, 104)], [])];
  report "returnX86BeforePrologue requires both pointers and return cell"

let test_returnX86BeforePrologue_restores_saved_registers () =
  let open X86.Register in
  let frame = saved_register_frame 2 0 (Std.Option.none ()) [] in
  let instructions = [SM.Insn.cONST (word 0); SM.Insn.cALLC (word 0)] in
  let state = x86_state [(RSP, 88); (RBP, 100); (RAX, 9)]
    [(88, 123); (96, 99); (104, 30); (112, 20); (120, 10)]
    (empty_list ()) (empty_list ()) in
  let expected = X86.State.State (
    [(RSP, 128); (RBP, 100); (RAX, 9); (R10, 30); (RSI, 20); (RDI, 10)],
    X86.Stack.Stack [(96, 99)], [], [1], [2], [], 24,
    X86.Flags.Flags (false, false, false, false)) in
  assert (return_x86_before_prologue [frame] instructions state =
    [Some expected]);
  report "returnX86BeforePrologue restores saved registers"

let return_x86_to_caller frames instructions state =
  Stream.take @@ run q
    (Equivalence.returnX86ToCaller
      (return_program instructions) (return_sm_state frames 0) state)
    (fun answer -> answer#reify (Std.Option.prj_exn X86.State.prj_exn))

let test_returnX86ToCaller_main () =
  let open X86.Register in
  let state = x86_state [(RBP, 100); (RSP, 88)] [(100, 0)]
    (empty_list ()) (empty_list ()) in
  assert (return_x86_to_caller [] [] state = [None]);
  report "returnX86ToCaller main sentinel"

let test_returnX86ToCaller_restores_base () =
  let open X86.Register in
  let state = x86_state [(RBP, 0xffff_fffc); (RAX, 9)]
    [(0xffff_fffc, 100); (20, 77)] (empty_list ()) (empty_list ()) in
  let expected = X86.State.State (
    [(RBP, 100); (RAX, 9); (RSP, 12)],
    X86.Stack.Stack [(0xffff_fffc, 100); (20, 77)],
    [], [1], [2], [], 24,
    X86.Flags.Flags (false, false, false, false)) in
  assert (return_x86_to_caller [] [] state = [Some expected]);
  report "returnX86ToCaller restores negative frame base and inserts RSP"

let test_returnX86ToCaller_restores_saved_registers () =
  let open X86.Register in
  let frame = saved_register_frame 2 0 (Std.Option.none ()) [] in
  let instructions = [SM.Insn.cONST (word 0); SM.Insn.cALLC (word 0)] in
  let state = x86_state [(RBP, 100); (RSP, 88); (RAX, 9)]
    [(100, 200); (116, 99); (124, 30); (132, 20); (140, 10)]
    (empty_list ()) (empty_list ()) in
  let expected = X86.State.State (
    [(RBP, 200); (RSP, 148); (RAX, 9); (R10, 30); (RSI, 20); (RDI, 10)],
    X86.Stack.Stack [(100, 200); (116, 99)], [], [1], [2], [], 24,
    X86.Flags.Flags (false, false, false, false)) in
  assert (return_x86_to_caller [frame] instructions state = [Some expected]);
  report "returnX86ToCaller restores saved registers after padding"

let test_returnX86ToCaller_missing_frame_base () =
  let open X86.Register in
  let missingRegister = x86_state [(RSP, 88)] [(100, 200)]
    (empty_list ()) (empty_list ()) in
  let missingCell = x86_state [(RBP, 100); (RSP, 88)] []
    (empty_list ()) (empty_list ()) in
  assert (return_x86_to_caller [] [] missingRegister = [None]);
  assert (return_x86_to_caller [] [] missingCell = [None]);
  report "returnX86ToCaller missing RBP or saved frame base"

let address_mapping smToX86 x86ToSM =
  let bindings pairs = Std.list
    (fun (fromAddress, toAddress) ->
      Std.pair (word fromAddress) (word toAddress)) pairs in
  Std.pair (bindings smToX86) (bindings x86ToSM)

let equal_values ?(mapping = address_mapping [] []) pairs smObjects x86Objects =
  let smBindings = Std.list
    (fun (address, fields) -> Std.pair (word address) (Std.list Fun.id fields))
    smObjects in
  let smState = SM.Config.config (empty_list ()) (empty_list ())
    (empty_list ()) (SM.Loc.loc (empty_list ()) (empty_list ())
      (Std.Option.none ())) (empty_list ()) (empty_list ())
    (SM.Store.store smBindings) (word 5) in
  let memory = Std.list
    (fun (address, object_) -> Std.pair (word address) object_) x86Objects in
  let state = x86_state [] [] (empty_list ()) memory in
  let valuePairs = Std.list
    (fun (value, encoded) -> Std.pair value (word encoded)) pairs in
  Stream.take @@ run q
    (Equivalence.equalValues (empty_list ()) (empty_list ())
      smState state valuePairs mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let test_equalValues_simple () =
  let open SM.Value in
  assert (equal_values [(int (word 7), 15); (empty (), 1)] [] [] =
    [Some ([], [])]);
  assert (equal_values [(int (word 7), 17)] [] [] = [None]);
  report "equalValues integers and empty values"

let test_equalValues_boxed_integer_range () =
  let open SM.Value in
  List.iter (fun (number, encoded) ->
    assert (equal_values [(int (word number), encoded)] [] [] = [None]))
    [(0x8000_0000, 1); (0x4000_0000, 0x8000_0001)];
  assert (equal_values [(int (word 0xffff_ffff), 0xffff_ffff)] [] [] =
    [Some ([], [])]);
  report "equalValues boxed integer range"

let test_equalValues_builtin () =
  let builtin = SM.Value.builtin (ProtoStd.ByteString.inj "print") in
  let closure captures = X86.MemObject.memClosure
    (word 99) (Std.list word captures) in
  assert (equal_values [(builtin, 20)] [] [(20, closure [])] =
    [Some ([], [])]);
  List.iter (fun (value, memory) ->
    assert (equal_values [(builtin, value)] [] memory = [None]))
    [(21, [(21, closure [])]); (20, [(20, closure [1])]);
     (20, [(20, X86.MemObject.memArray (Std.list word []))]);
     (20, [])];
  report "equalValues builtin closure"

let test_equalValues_nested_heap () =
  let open SM.Value in
  let pairs = [(array (word 4), 20)] in
  let smObjects = [(4, [string (word 5); int (word 7)]);
    (5, [int (word 65)])] in
  let x86Objects = [(20, X86.MemObject.memArray (Std.list word [22; 15]));
    (22, X86.MemObject.memString (ProtoStd.ByteString.inj "A"))] in
  assert (equal_values pairs smObjects x86Objects =
    [Some ([(5, 22); (4, 20)], [(22, 5); (20, 4)])]);
  assert (equal_values pairs smObjects
    [(20, X86.MemObject.memArray (Std.list word [22; 17]));
     (22, X86.MemObject.memString (ProtoStd.ByteString.inj "A"))] =
    [None]);
  report "equalValues traverses heap fields"

let test_equalValues_sexp () =
  let value = SM.Value.sexp (ProtoStd.ByteString.inj "ab") (word 4) in
  let object_ = X86.MemObject.memSexp (word 133) (Std.list word [17]) in
  assert (equal_values [(value, 20)] [(4, [SM.Value.int (word 8)])]
    [(20, object_)] = [Some ([(4, 20)], [(20, 4)])]);
  report "equalValues matches S-expression tag and field"

let test_equalValues_odd_heap_address () =
  let value = SM.Value.array (word 4) in
  let object_ = X86.MemObject.memArray (empty_list ()) in
  assert (equal_values [(value, 21)] [(4, [])] [(21, object_)] = [None]);
  report "equalValues rejects odd heap addresses"

let test_equalValues_sharing_and_cycles () =
  let open SM.Value in
  let smObjects = [(4, [array (word 4)])] in
  let x86Objects = [(20, X86.MemObject.memArray (Std.list word [20]))] in
  assert (equal_values [(array (word 4), 20)] smObjects x86Objects =
    [Some ([(4, 20)], [(20, 4)])]);
  assert (equal_values [(array (word 4), 20); (array (word 4), 22)]
    smObjects (x86Objects @ [(22, X86.MemObject.memArray (Std.list word [22]))])
    = [None]);
  report "equalValues cycles and shared references"

let test_equalValues_mapping_conflicts () =
  let value = SM.Value.array (word 4) in
  let mapping = address_mapping [(4, 20)] [(20, 4)] in
  assert (equal_values ~mapping [(value, 20)] [] [] =
    [Some ([(4, 20)], [(20, 4)])]);
  List.iter (fun mapping ->
    assert (equal_values ~mapping [(value, 20)] [] [] = [None]))
    [address_mapping [(4, 22)] [(20, 4)];
     address_mapping [(4, 20)] [(20, 5)];
     address_mapping [(4, 20)] [];
     address_mapping [] [(20, 4)]];
  report "equalValues bidirectional address mapping"

let equal_globals ?(mapping = address_mapping [] []) smGlobals addressMap
    x86Globals smObjects x86Objects =
  let smBindings = Std.list (fun (name, value) ->
    Std.pair (inj name) value) smGlobals in
  let store = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) smObjects in
  let smState = SM.Config.config (empty_list ()) (empty_list ()) smBindings
    (SM.Loc.loc (empty_list ()) (empty_list ()) (Std.Option.none ()))
    (empty_list ()) (empty_list ()) (SM.Store.store store) (word 5) in
  let addresses = Std.list (fun (name, address) ->
    Std.pair (inj name) (word address)) addressMap in
  let globals = Std.list (fun (address, value) ->
    Std.pair (word address) (word value)) x86Globals in
  let memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) x86Objects in
  let x86State = x86_state [] [] globals memory in
  Stream.take @@ run q
    (Equivalence.equalGlobals (empty_list ()) (empty_list ()) addresses
      smState x86State mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let test_equalGlobals_shared_heap () =
  let smGlobals = [("count", SM.Value.int (word 7));
    ("left", SM.Value.array (word 4));
    ("right", SM.Value.array (word 4))] in
  let addresses = [("count", 100); ("left", 104); ("right", 108)] in
  let x86Globals = [(100, 15); (104, 20); (108, 20)] in
  let x86Objects = [(20, X86.MemObject.memArray (empty_list ()))] in
  let mapping = address_mapping [(6, 30)] [(30, 6)] in
  assert (equal_globals ~mapping smGlobals addresses x86Globals
    [(4, [])] x86Objects =
    [Some ([(4, 20); (6, 30)], [(20, 4); (30, 6)])]);
  report "equalGlobals compares values and shares heap mapping"

let test_equalGlobals_mismatch_and_missing () =
  let smGlobals = [("g", SM.Value.int (word 7))] in
  List.iter (fun (addresses, globals) ->
    assert (equal_globals smGlobals addresses globals [] [] = [None]))
    [([("g", 100)], [(100, 17)]);
     ([], [(100, 15)]);
     ([("g", 100)], [])];
  assert (equal_globals
    [("g", SM.Value.int (word 7)); ("h", SM.Value.empty ())]
    [("g", 100)] [(100, 15)] [] [] = [None]);
  report "equalGlobals mismatch and missing global bindings"

let check_locals ?(mapping = address_mapping [] []) locals registers cells
    smObjects x86Objects =
  let localBindings = Std.list (fun (index, value) ->
    Std.pair (word index) value) locals in
  let store = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) smObjects in
  let smState = SM.Config.config (empty_list ()) (empty_list ())
    (empty_list ()) (SM.Loc.loc (empty_list ()) localBindings
      (Std.Option.none ())) (empty_list ()) (empty_list ())
    (SM.Store.store store) (word 5) in
  let memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) x86Objects in
  let x86State = x86_state registers cells (empty_list ()) memory in
  Stream.take @@ run q
    (Equivalence.checkLocals (empty_list ()) (empty_list ()) smState
      x86State mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let test_checkLocals_empty_and_filler () =
  let mapping = address_mapping [(6, 30)] [(30, 6)] in
  let registers = [(X86.Register.RBP, 100)] in
  assert (check_locals ~mapping [] registers [] [] [] =
    [Some ([(6, 30)], [(30, 6)])]);
  assert (check_locals [(0, SM.Value.empty ())] registers [] [] [] =
    [Some ([], [])]);
  report "checkLocals ignores empty slots and preserves mapping"

let test_checkLocals_mismatch () =
  assert (check_locals [(0, SM.Value.int (word 7))]
    [(X86.Register.RBP, 100)] [(96, 17)] [] [] = [None]);
  report "checkLocals mismatched value"

let check_args ?(mapping = address_mapping [] []) ?(hasFrame = true)
    ?argumentKeys values registers cells smObjects x86Objects =
  let indexedValues = match argumentKeys with
    | None -> List.mapi (fun index value -> index, value) values
    | Some keys -> List.combine keys values in
  let arguments = Std.list (fun (index, value) ->
    Std.pair (word index) value) indexedValues in
  let frames = if hasFrame then
    Std.list Fun.id [SM.Frame.frame (word 1)
      (SM.Loc.loc (empty_list ()) (empty_list ()) (Std.Option.none ()))
      (empty_list ())]
    else empty_list () in
  let store = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) smObjects in
  let smState = SM.Config.config frames (empty_list ()) (empty_list ())
    (SM.Loc.loc arguments (empty_list ()) (Std.Option.none ()))
    (empty_list ()) (empty_list ()) (SM.Store.store store) (word 5) in
  let memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) x86Objects in
  let x86State = x86_state registers cells (empty_list ()) memory in
  Stream.take @@ run q
    (Equivalence.checkArgs (empty_list ()) (empty_list ()) smState
      x86State mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let test_checkArgs_no_frame_or_values () =
  let mapping = address_mapping [(4, 20)] [(20, 4)] in
  assert (check_args ~mapping ~hasFrame:false [SM.Value.int (word 7)]
    [] [] [] [] = [Some ([(4, 20)], [(20, 4)])]);
  assert (check_args [] [] [] [] [] = [Some ([], [])]);
  report "checkArgs skips main and unused locations"

let test_checkArgs_registers () =
  let values = [SM.Value.int (word 1); SM.Value.int (word 2)] in
  let registers = [(X86.Register.RDI, 3); (X86.Register.RSI, 5)] in
  assert (check_args values registers [] [] [] = [Some ([], [])]);
  assert (check_args values [(X86.Register.RDI, 3)] [] [] [] = [None]);
  report "checkArgs reads only used argument registers"

let test_checkArgs_sparse_map_keys () =
  let values = [SM.Value.int (word 2); SM.Value.int (word 1)] in
  assert (check_args ~argumentKeys:[2; 0] values
    [(X86.Register.RDI, 3); (X86.Register.RSI, 5)] [] [] [] =
    [Some ([], [])]);
  report "checkArgs accepts sparse argument map keys"

let test_checkArgs_stack_spills () =
  let values = List.init 8 (fun number -> SM.Value.int (word (number + 1))) in
  let registers = [X86.Register.RDI, 3; X86.Register.RSI, 5;
    X86.Register.RDX, 7; X86.Register.RCX, 9;
    X86.Register.R8, 11; X86.Register.R9, 13; X86.Register.RBP, 100] in
  assert (check_args values registers [(116, 15); (124, 17)] [] [] =
    [Some ([], [])]);
  assert (check_args values registers [(116, 15); (124, 19)] [] [] = [None]);
  report "checkArgs stack argument addresses and order"

let test_checkArgs_missing_stack_location () =
  let values = List.init 7 (fun number -> SM.Value.int (word (number + 1))) in
  let registers = [X86.Register.RDI, 3; X86.Register.RSI, 5;
    X86.Register.RDX, 7; X86.Register.RCX, 9;
    X86.Register.R8, 11; X86.Register.R9, 13] in
  assert (check_args values (registers @ [X86.Register.RBP, 100]) [] [] [] =
    [None]);
  assert (check_args values registers [(116, 15)] [] [] = [None]);
  report "checkArgs missing stack cell or RBP"

let check_closure ?(mapping = address_mapping [] []) closure store registers memory =
  let activeClosure = match closure with
    | None -> Std.Option.none ()
    | Some address -> Std.Option.some (word address) in
  let bindings = Std.list (fun (address, captures) ->
    Std.pair (word address) (Std.list Fun.id captures)) store in
  let smState = SM.Config.config (empty_list ()) (empty_list ())
    (empty_list ())
    (SM.Loc.loc (empty_list ()) (empty_list ()) activeClosure)
    (empty_list ()) (empty_list ()) (SM.Store.store bindings) (word 9) in
  let objects = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) memory in
  let x86State = x86_state registers [] (empty_list ()) objects in
  Stream.take @@ run q
    (Equivalence.checkClosure (empty_list ()) (empty_list ())
      smState x86State mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let test_checkClosure_inactive_and_empty () =
  let mapping = address_mapping [(6, 30)] [(30, 6)] in
  let expected = [Some ([(6, 30)], [(30, 6)])] in
  assert (check_closure ~mapping None [] [] [] = expected);
  assert (check_closure ~mapping (Some 4) [(4, [])] [] [] = expected);
  report "checkClosure skips inactive and empty captures"

let test_checkClosure_capture_values () =
  let captures = [SM.Value.int (word 7); SM.Value.array (word 8)] in
  let closure = X86.MemObject.memClosure (word 99) (Std.list word [15; 22]) in
  let array = X86.MemObject.memArray (empty_list ()) in
  let store = [(4, captures); (8, [])] in
  let memory = [(20, closure); (22, array)] in
  assert (check_closure (Some 4) store [(X86.Register.R15, 20)] memory =
    [Some ([(8, 22); (4, 20)], [(22, 8); (20, 4)])]);
  let mapping = address_mapping [(4, 20); (8, 22)] [(20, 4); (22, 8)] in
  assert (check_closure ~mapping (Some 4) store [(X86.Register.R15, 20)]
    memory = [Some ([(4, 20); (8, 22)], [(20, 4); (22, 8)])]);
  report "checkClosure compares captures and preserves existing mapping"

let test_checkClosure_cycle () =
  let captured = SM.Value.closure (word 31) (word 4) in
  let object_ = X86.MemObject.memClosure (word 99) (Std.list word [20]) in
  assert (check_closure (Some 4) [(4, [captured])]
    [(X86.Register.R15, 20)] [(20, object_)] =
    [Some ([(4, 20)], [(20, 4)])]);
  report "checkClosure registers identity before cyclic captures"

let test_checkClosure_odd_address () =
  let captures = [SM.Value.int (word 7)] in
  let object_ = X86.MemObject.memClosure (word 99) (Std.list word [15]) in
  assert (check_closure (Some 4) [(4, captures)]
    [(X86.Register.R15, 21)] [(21, object_)] =
    [Some ([(4, 21)], [(21, 4)])]);
  report "checkClosure follows R15 without address validation"

let test_checkClosure_missing_locations () =
  let captures = [SM.Value.int (word 7)] in
  let closure = X86.MemObject.memClosure (word 99) (Std.list word [15]) in
  List.iter (fun (store, registers, memory) ->
    assert (check_closure (Some 4) store registers memory = [None]))
    [([], [], []);
     ([(4, captures)], [], [(20, closure)]);
     ([(4, captures)], [(X86.Register.R15, 20)], [])];
  report "checkClosure requires captures, R15 and heap object"

let test_checkClosure_wrong_object_or_captures () =
  let captures = [SM.Value.int (word 7)] in
  let register = [(X86.Register.R15, 20)] in
  let object_ values = X86.MemObject.memClosure
    (word 99) (Std.list word values) in
  List.iter (fun object_ ->
    assert (check_closure (Some 4) [(4, captures)] register
      [(20, object_)] = [None]))
    [X86.MemObject.memArray (empty_list ()); object_ [];
     object_ [17]];
  report "checkClosure rejects object kind, length and value mismatches"

let check_stack ?(mapping = address_mapping [] []) ?(callerTail = None)
    ?(localCount = 0) values registers cells smObjects x86Objects =
  let frames = match callerTail with
    | None -> empty_list ()
    | Some tail -> Std.list Fun.id [SM.Frame.frame (word 42)
        (SM.Loc.loc (empty_list ()) (empty_list ()) (Std.Option.none ()))
        (Std.list Fun.id tail)] in
  let locals = Std.list (fun index ->
    Std.pair (word index) (SM.Value.empty ()))
    (List.init localCount Fun.id) in
  let store = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) smObjects in
  let smState = SM.Config.config frames (Std.list Fun.id values)
    (empty_list ()) (SM.Loc.loc (empty_list ()) locals
      (Std.Option.none ())) (empty_list ()) (empty_list ())
    (SM.Store.store store) (word 9) in
  let memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) x86Objects in
  let x86State = x86_state registers cells (empty_list ()) memory in
  Stream.take @@ run q
    (Equivalence.checkStack (empty_list ()) (empty_list ()) smState
      x86State mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let test_checkStack_empty_and_saved_tail () =
  let mapping = address_mapping [(4, 20)] [(20, 4)] in
  assert (check_stack ~mapping [] [] [] [] [] =
    [Some ([(4, 20)], [(20, 4)])]);
  assert (check_stack ~callerTail:(Some [SM.Value.empty ()])
    [SM.Value.int (word 99)] [] [] [] [] = [Some ([], [])]);
  report "checkStack ignores saved caller operands"

let test_checkStack_current_prefix () =
  let values = [SM.Value.int (word 2); SM.Value.int (word 1);
    SM.Value.int (word 99)] in
  let registers = [X86.Register.R10, 3; X86.Register.R11, 5] in
  assert (check_stack ~callerTail:(Some [SM.Value.empty ()])
    values registers [] [] [] = [Some ([], [])]);
  report "checkStack compares current operands above saved caller tail"

let test_checkStack_register_order () =
  let values = List.rev (List.map (fun number -> SM.Value.int (word number))
    [1; 2; 3]) in
  let registers = [X86.Register.R10, 3; X86.Register.R11, 5;
    X86.Register.R12, 7] in
  assert (check_stack values registers [] [] [] = [Some ([], [])]);
  assert (check_stack values [X86.Register.R10, 7; X86.Register.R11, 5;
    X86.Register.R12, 3] [] [] [] = [None]);
  report "checkStack compares operands bottom first"

let test_checkStack_missing_register () =
  let values = [SM.Value.int (word 2); SM.Value.int (word 1)] in
  assert (check_stack values [X86.Register.R10, 3] [] [] [] = [None]);
  report "checkStack requires used operand registers"

let test_checkStack_spills_after_locals () =
  let values = List.rev (List.init 7 (fun index ->
    SM.Value.int (word (index + 1)))) in
  let registers = [X86.Register.R10, 3; X86.Register.R11, 5;
    X86.Register.R12, 7; X86.Register.R13, 9;
    X86.Register.R14, 11; X86.Register.RBP, 100] in
  assert (check_stack ~localCount:2 values registers
    [(76, 13); (68, 15)] [] [] = [Some ([], [])]);
  assert (check_stack ~localCount:2 values registers
    [(76, 15); (68, 13)] [] [] = [None]);
  report "checkStack reads spills below local slots"

let test_checkStack_missing_spill_location () =
  let values = List.rev (List.init 6 (fun index ->
    SM.Value.int (word (index + 1)))) in
  let registers = [X86.Register.R10, 3; X86.Register.R11, 5;
    X86.Register.R12, 7; X86.Register.R13, 9;
    X86.Register.R14, 11] in
  assert (check_stack values (registers @ [X86.Register.RBP, 100])
    [] [] [] = [None]);
  assert (check_stack values registers [(92, 13)] [] [] = [None]);
  report "checkStack requires used spill cells and RBP"

let test_checkStack_shared_register_and_spill () =
  let reference = SM.Value.array (word 4) in
  let bottomFirst = reference ::
    List.init 4 (fun index -> SM.Value.int (word (index + 2))) @
    [reference] in
  let registers = [X86.Register.R10, 20; X86.Register.R11, 5;
    X86.Register.R12, 7; X86.Register.R13, 9;
    X86.Register.R14, 11; X86.Register.RBP, 100] in
  assert (check_stack (List.rev bottomFirst) registers [(92, 20)]
    [(4, [])] [(20, X86.MemObject.memArray (empty_list ()))] =
    [Some ([(4, 20)], [(20, 4)])]);
  report "checkStack shares heap reference between register and spill"

let check_stack_frame ?(mapping = address_mapping [] []) ?(hasFrame = false)
    ?(closure = None) locals arguments stack registers cells store memory =
  let bindings values = Std.list (fun (index, value) ->
    Std.pair (word index) value) values in
  let frames = if hasFrame then Std.list Fun.id
    [SM.Frame.frame (word 2)
      (SM.Loc.loc (empty_list ()) (empty_list ()) (Std.Option.none ()))
      (empty_list ())]
    else empty_list () in
  let activeClosure = match closure with
    | None -> Std.Option.none ()
    | Some address -> Std.Option.some (word address) in
  let smStore = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) store in
  let smState = SM.Config.config frames (Std.list Fun.id stack)
    (empty_list ()) (SM.Loc.loc (bindings arguments) (bindings locals)
      activeClosure) (empty_list ()) (empty_list ())
    (SM.Store.store smStore) (word 9) in
  let x86Memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) memory in
  let x86State = x86_state registers cells (empty_list ()) x86Memory in
  Stream.take @@ run q
    (Equivalence.checkStackFrame (empty_list ()) (empty_list ()) smState
      x86State mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let test_checkStackFrame_frame_base () =
  let mapping = address_mapping [(6, 30)] [(30, 6)] in
  assert (check_stack_frame ~mapping [] [] []
    [X86.Register.RBP, 100] [(100, 104)] [] [] =
    [Some ([(6, 30)], [(30, 6)])]);
  assert (check_stack_frame [] [] []
    [X86.Register.RBP, 0xffff_fffc] [(0xffff_fffc, 0)] [] [] =
    [Some ([], [])]);
  report "checkStackFrame compares signed caller frame base"

let test_checkStackFrame_missing_or_invalid_base () =
  List.iter (fun (registers, cells) ->
    assert (check_stack_frame [] [] [] registers cells [] [] = [None]))
    [([], [(100, 104)]);
     ([(X86.Register.RBP, 100)], []);
     ([(X86.Register.RBP, 100)], [(100, 100)]);
     ([(X86.Register.RBP, 100)], [(100, 96)])];
  report "checkStackFrame requires a higher saved frame base"

let test_checkStackFrame_shared_identity () =
  let value = SM.Value.closure (word 42) (word 4) in
  let object_ = X86.MemObject.memClosure (word 99) (Std.list word [15]) in
  let registers = [X86.Register.RBP, 100; X86.Register.RDI, 20;
    X86.Register.R15, 20; X86.Register.R10, 20] in
  assert (check_stack_frame ~hasFrame:true ~closure:(Some 4)
    [(0, value)] [(0, value)] [value] registers
    [(100, 104); (92, 20)] [(4, [SM.Value.int (word 7)])]
    [(20, object_)] = [Some ([(4, 20)], [(20, 4)])]);
  report "checkStackFrame shares closure identity across all checks"

let test_checkStackFrame_late_conflicts () =
  let value = SM.Value.closure (word 42) (word 4) in
  let object_ = X86.MemObject.memClosure (word 99) (Std.list word [15]) in
  let registers = [X86.Register.RBP, 100; X86.Register.RDI, 20;
    X86.Register.R15, 20; X86.Register.R10, 20] in
  let compare registers = check_stack_frame ~hasFrame:true ~closure:(Some 4)
    [(0, value)] [(0, value)] [value] registers
    [(100, 104); (92, 20)] [(4, [SM.Value.int (word 7)])]
    [(20, object_); (22, object_)] in
  assert (compare (List.map (fun (register, value) ->
    register, if register = X86.Register.R15 then 22 else value)
    registers) = [None]);
  assert (compare (List.map (fun (register, value) ->
    register, if register = X86.Register.R10 then 22 else value)
    registers) = [None]);
  report "checkStackFrame passes address mapping to closure and stack"

let equal_frames ?(mapping = address_mapping [] []) instructions frames
    smStack environment store registers cells memory =
  let program = SM.Prog.make (Std.list Fun.id instructions)
    (word 0) (empty_list ()) in
  let bindings = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) store in
  let smState = SM.Config.config (Std.list Fun.id frames)
    (Std.list Fun.id smStack) (empty_list ()) environment
    (empty_list ()) (empty_list ()) (SM.Store.store bindings) (word 9) in
  let objects = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) memory in
  let x86State = x86_state registers cells (empty_list ()) objects in
  Stream.take @@ run q
    (Equivalence.equalFrames program (empty_list ()) smState x86State mapping)
    (fun answer -> answer#reify (Std.Option.prj_exn address_mapping_value))

let empty_frame_environment () =
  SM.Loc.loc (empty_list ()) (empty_list ()) (Std.Option.none ())

let test_equalFrames_main () =
  let mapping = address_mapping [(6, 30)] [(30, 6)] in
  assert (equal_frames ~mapping [] [] [] (empty_frame_environment ()) []
    [X86.Register.RBP, 0xffff_fffc] [(0xffff_fffc, 0)] [] =
    [Some ([(6, 30)], [(30, 6)])]);
  report "equalFrames stops after matching main frame"

let test_equalFrames_threads_mapping () =
  let value = SM.Value.array (word 4) in
  let currentLocals = Std.list Fun.id [Std.pair (word 0) value] in
  let current = SM.Loc.loc (empty_list ()) currentLocals
    (Std.Option.none ()) in
  let caller = empty_frame_environment () in
  let frame = SM.Frame.frame (word 1) caller (Std.list Fun.id [value]) in
  let cells = [(0xffff_fff0, 0xffff_fff8); (0xffff_fff8, 0);
    (0xffff_ffe8, 20); (0, 99); (8, 20); (16, 66); (24, 77)] in
  assert (equal_frames [SM.Insn.cONST (word 0)] [frame] [value] current
    [(4, [])] [X86.Register.RBP, 0xffff_fff0]
    cells [(20, X86.MemObject.memArray (empty_list ()))] =
    [Some ([(4, 20)], [(20, 4)])]);
  report "equalFrames shares one heap mapping across caller frames"

let test_equalFrames_rejects_mixed_endings () =
  let caller = empty_frame_environment () in
  let frame = SM.Frame.frame (word 1) caller (empty_list ()) in
  assert (equal_frames [SM.Insn.cONST (word 0)] [frame] [] caller []
    [X86.Register.RBP, 0xffff_fffc] [(0xffff_fffc, 0)] [] = [None]);
  assert (equal_frames [] [] [] caller [] [X86.Register.RBP, 0xffff_fff8]
    [(0xffff_fff8, 0xffff_fffc)] [] = [None]);
  report "equalFrames rejects one-sided frame termination"

let equals_states ?(smInputs = [1]) ?(smOutputs = [2]) ?(smGlobals = [])
    ?(smStack = []) ?(smStore = []) ?(environment = empty_frame_environment ())
    ?(frames = []) ?(instructions = []) ?(addresses = [])
    ?(x86Globals = []) ?(x86Memory = [])
    ~hasFrames ~lastCall registers cells =
  let program = SM.Prog.make (Std.list Fun.id instructions)
    (word 0) (empty_list ()) in
  let globals = Std.list (fun (name, value) -> Std.pair (inj name) value)
    smGlobals in
  let store = Std.list (fun (address, fields) ->
    Std.pair (word address) (Std.list Fun.id fields)) smStore in
  let smState = SM.Config.config (Std.list Fun.id frames)
    (Std.list Fun.id smStack) globals environment
    (Std.list word smInputs) (Std.list word smOutputs)
    (SM.Store.store store) (word 9) in
  let addressMap = Std.list (fun (name, address) ->
    Std.pair (inj name) (word address)) addresses in
  let globals = Std.list (fun (address, value) ->
    Std.pair (word address) (word value)) x86Globals in
  let memory = Std.list (fun (address, object_) ->
    Std.pair (word address) object_) x86Memory in
  let x86State = x86_state registers cells globals memory in
  Stream.take @@ run q
    (Equivalence.equalsStates program (empty_list ()) addressMap
      (inj hasFrames) (inj lastCall) smState x86State)
    (fun answer -> answer#reify OCanren.prj_exn)

let test_equalsStates_without_frames () =
  let open X86.Register in
  assert (equals_states ~hasFrames:false ~lastCall:false [(RBP, 0)] [] =
    [true]);
  assert (List.map (fun (lastCall, registers) ->
    equals_states ~hasFrames:false ~lastCall registers [])
    [(true, [(RBP, 0)]); (false, [(RBP, 4)]);
     (false, [])] = [[false]; [false]; [false]]);
  report "equalsStates without frames requires zero RBP and no call"

let test_equalsStates_io_and_globals () =
  let base = [X86.Register.RBP, 0] in
  assert (List.map (fun (inputs, outputs) ->
    equals_states ~smInputs:inputs ~smOutputs:outputs
      ~hasFrames:false ~lastCall:false base [])
    [([], [2]); ([1], [])] = [[false]; [false]]);
  assert (equals_states ~smGlobals:["count", SM.Value.int (word 7)]
    ~addresses:["count", 100] ~x86Globals:[100, 17]
    ~hasFrames:false ~lastCall:false base [] = [false]);
  report "equalsStates rejects I/O and global mismatches"

let test_equalsStates_current_frame () =
  let open X86.Register in
  let frameBase = 0xffff_fffc in
  assert (equals_states ~hasFrames:true ~lastCall:false
    [(RBP, frameBase)] [(frameBase, 0)] = [true]);
  assert (equals_states ~hasFrames:true ~lastCall:false
    [(RBP, 0)] [] = [false]);
  report "equalsStates compares the current frame"

let test_equalsStates_global_alias_in_frame () =
  let open X86.Register in
  let value = SM.Value.array (word 4) in
  let frameBase = 0xffff_fffc in
  let heap = X86.MemObject.memArray (empty_list ()) in
  assert (equals_states ~smGlobals:["array", value] ~smStack:[value]
    ~smStore:[4, []] ~addresses:["array", 100]
    ~x86Globals:[100, 20] ~x86Memory:[20, heap]
    ~hasFrames:true ~lastCall:false
    [(RBP, frameBase); (R10, 20)] [(frameBase, 0)] = [true]);
  assert (equals_states ~smGlobals:["array", value] ~smStack:[value]
    ~smStore:[4, []] ~addresses:["array", 100]
    ~x86Globals:[100, 20] ~x86Memory:[20, heap; 22, heap]
    ~hasFrames:true ~lastCall:false
    [(RBP, frameBase); (R10, 22)] [(frameBase, 0)] = [false]);
  report "equalsStates preserves heap identity across globals and frame"

let test_equalsStates_before_prologue () =
  let open X86.Register in
  assert (equals_states ~hasFrames:true ~lastCall:true
    [(RBP, 0); (RSP, 0xffff_fff8)] [(0xffff_fff8, 77)] = [true]);
  assert (equals_states ~hasFrames:true ~lastCall:true
    [(RBP, 0); (RSP, 0xffff_fff8)] [] = [false]);
  report "equalsStates checks the caller before a new prologue"

let test_equalsStates_before_prologue_shape () =
  let open X86.Register in
  let registers = [(RBP, 0); (RSP, 0xffff_fff8)] in
  let cells = [(0xffff_fff8, 77)] in
  let local = Std.list Fun.id [Std.pair (word 0) (SM.Value.int (word 3))] in
  let environment = SM.Loc.loc (empty_list ()) local (Std.Option.none ()) in
  assert (equals_states ~environment ~hasFrames:true ~lastCall:true
    registers cells = [false]);
  assert (equals_states ~smStack:[SM.Value.int (word 3)]
    ~hasFrames:true ~lastCall:true registers cells = [false]);
  report "equalsStates checks call-site locals and stack size"

let test_equalsStates_before_prologue_with_caller () =
  let open X86.Register in
  let frame = saved_register_frame 1 0 (Std.Option.none ()) [] in
  let instructions = [SM.Insn.cONST (word 0)] in
  let registers = [(RBP, 0xffff_fff0); (RSP, 0xffff_ffd8)] in
  let cells = [(0xffff_ffd8, 77); (0xffff_ffe0, 20);
    (0xffff_ffe8, 10); (0xffff_fff0, 0)] in
  assert (equals_states ~frames:[frame] ~instructions
    ~hasFrames:true ~lastCall:true registers cells = [true]);
  assert (equals_states ~frames:[frame] ~instructions
    ~hasFrames:true ~lastCall:true registers
    [(0xffff_ffd8, 77); (0xffff_ffe0, 20);
     (0xffff_ffe8, 10); (0xffff_fff0, 0xffff_fff0)] = [false]);
  report "equalsStates compares restored caller frame after a call"

let run_test () =
  List.iter (fun test -> test ()) [
    test_register_lists; test_x86WordSize; test_advanceStackPointer;
    test_savedSP; test_stackArgumentAddresses;
    test_stackArgumentAddresses_reverse;
    test_frameSlotAddress; test_operandSpillAddresses;
    test_callPaddingWords; test_returnSMToCaller; test_callStackArgumentCount;
    test_savedCallerRegisters_frame_layout;
    test_savedCallerRegisters_nested_frame;
    test_savedCallerRegisters_register_limits;
    test_savedCallerRegisters_missing_instruction;
    test_savedCallerRegisters_callClosure_and_capture;
    test_boxedCharacter; test_appendTagCharacter; test_boxedTag;
    test_heapFieldPairs_matches; test_heapFieldPairs_rejects;
    test_globalValuePair; test_globalValuePair_missing_name;
    test_localValuePair; test_localValuePair_recovers_base;
    test_restoreSavedRegister;
    test_restoreX86CallerRegistersAndStack_skips_arguments;
    test_restoreX86CallerRegistersAndStack_reverse_order;
    test_restoreX86CallerRegistersAndStack_missing_rsp;
    test_returnX86BeforePrologue_signed_stack_pointer;
    test_returnX86BeforePrologue_unready_stack_pointer;
    test_returnX86BeforePrologue_missing_locations;
    test_returnX86BeforePrologue_restores_saved_registers;
    test_returnX86ToCaller_main;
    test_returnX86ToCaller_restores_base;
    test_returnX86ToCaller_restores_saved_registers;
    test_returnX86ToCaller_missing_frame_base;
    test_equalValues_simple;
    test_equalValues_boxed_integer_range;
    test_equalValues_builtin; test_equalValues_nested_heap;
    test_equalValues_sexp; test_equalValues_odd_heap_address;
    test_equalValues_sharing_and_cycles; test_equalValues_mapping_conflicts;
    test_equalGlobals_shared_heap;
    test_equalGlobals_mismatch_and_missing;
    test_checkLocals_empty_and_filler;
    test_checkLocals_mismatch;
    test_checkArgs_no_frame_or_values;
    test_checkArgs_registers;
    test_checkArgs_sparse_map_keys;
    test_checkArgs_stack_spills;
    test_checkArgs_missing_stack_location;
    test_checkClosure_inactive_and_empty;
    test_checkClosure_capture_values;
    test_checkClosure_cycle;
    test_checkClosure_odd_address;
    test_checkClosure_missing_locations;
    test_checkClosure_wrong_object_or_captures;
    test_checkStack_empty_and_saved_tail;
    test_checkStack_current_prefix;
    test_checkStack_register_order;
    test_checkStack_missing_register;
    test_checkStack_spills_after_locals;
    test_checkStack_missing_spill_location;
    test_checkStack_shared_register_and_spill;
    test_checkStackFrame_frame_base;
    test_checkStackFrame_missing_or_invalid_base;
    test_checkStackFrame_shared_identity;
    test_checkStackFrame_late_conflicts;
    test_equalFrames_main; test_equalFrames_threads_mapping;
    test_equalFrames_rejects_mixed_endings;
    test_equalsStates_without_frames; test_equalsStates_io_and_globals;
    test_equalsStates_current_frame; test_equalsStates_global_alias_in_frame;
    test_equalsStates_before_prologue;
    test_equalsStates_before_prologue_shape;
    test_equalsStates_before_prologue_with_caller
  ]
