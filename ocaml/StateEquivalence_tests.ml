open OCanren

module X86 = X86_ocanren
module SM = SM_ocanren
module Equivalence = StateEquivalence

let word = Word32.word
let empty_list () = Std.list Fun.id []
let word_value env bits = Word32.to_int (Word32.prj_exn env bits)
let value_word_pair = Std.Pair.prj_exn SM.Value.prj_exn word_value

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
  assert (word_answers Equivalence.x86WordSize = [4]);
  report "x86WordSize"

let test_advanceStackPointer () =
  assert (word_answers (Equivalence.advanceStackPointer (word 100) (word 3)) = [112]);
  assert (word_answers (fun pointer ->
    Equivalence.advanceStackPointer pointer (word 3) (word 112)) = [100]);
  report "advanceStackPointer"

let test_savedSP () =
  assert (word_answers (Equivalence.savedSP (word 100)) = [108]);
  assert (word_answers (Equivalence.savedSP (word 0xffff_fffc)) = [4]);
  report "savedSP"

let test_frameSlotAddress () =
  assert (word_answers (Equivalence.frameSlotAddress (word 100) (word 2)) = [88]);
  assert (word_answers (Equivalence.frameSlotAddress (word 0) (word 0)) =
    [0xffff_fffc]);
  report "frameSlotAddress"

let test_operandSpillAddresses () =
  let actual = Stream.take ~n:1 @@ run q
    (fun addresses -> Equivalence.operandSpillAddresses
      (word 100) (word 2) addresses &&&
      Std.List.lengtho addresses (Std.nat 3))
    (fun answer -> List.map Word32.to_int
      (answer#reify (Std.List.prj_exn Word32.prj_exn))) in
  assert (actual = [[88; 84; 80]]);
  assert (not (succeeds (Equivalence.operandSpillAddresses
    (word 100) (word 2) (Std.list word [88; 80]))));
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
  assert (local_value_pair 100 2 [(92, 1); (88, 15)] =
    [Some (SM.Value.Empty, 15)]);
  assert (local_value_pair 100 2 [(92, 1)] = [None]);
  report "localValuePair"

let test_localValuePair_recovers_base () =
  let state = x86_state [] [(88, 15)] (empty_list ()) (empty_list ()) in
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
    [(RSP, 104); (R10, 77); (RAX, 9)],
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

let run_test () =
  List.iter (fun test -> test ()) [
    test_register_lists; test_x86WordSize; test_advanceStackPointer;
    test_savedSP; test_frameSlotAddress; test_operandSpillAddresses;
    test_callPaddingWords; test_returnSMToCaller; test_callStackArgumentCount;
    test_boxedCharacter; test_appendTagCharacter; test_boxedTag;
    test_heapFieldPairs_matches; test_heapFieldPairs_rejects;
    test_globalValuePair; test_globalValuePair_missing_name;
    test_localValuePair; test_localValuePair_recovers_base;
    test_restoreSavedRegister
  ]
