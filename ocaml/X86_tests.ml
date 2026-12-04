open GT
open OCanren

module X86 = X86_ocanren

let expected_registers =
  let open X86.Register in
  [RAX; RDI; RSI; RDX; RCX; RBP; RSP;
   R8; R9; R10; R11; R12; R13; R14; R15]

let expected_map = List.map (fun register -> (register, 0)) expected_registers
let expected_no_op_builtins =
  ["__gc_init"; "set_args"; "Lbinoperror"; "Lbinoperror2"]

let logical_map entries =
  Std.list (fun (register, value) -> Std.pair (inj register) (Word32.word value)) entries

let logical_words = Std.list Word32.word

let logical_word_map entries =
  Std.list (fun (key, value) -> Std.pair (Word32.word key) (Word32.word value)) entries

let logical_name_map entries =
  Std.list (fun (key, name) -> Std.pair (Word32.word key) (inj name)) entries

let logical_byte_map entries =
  Std.list (fun (key, text) ->
    Std.pair (Word32.word key) (ProtoStd.ByteString.inj text)) entries

let debug_instruction = X86.ExtInst.extInst
  (X86.Instr.call (Word32.word 7))
  (Std.Option.some (Std.pair (Word32.word 12) (inj "call site")))

let program_fixture = Std.list (fun instruction -> instruction)
  [debug_instruction; X86.ExtInst.extInst (X86.Instr.ret ()) (Std.Option.none ())]

let labels_fixture = logical_name_map [(4, "entry")]
let strings_fixture = logical_byte_map [(2, "text")]
let offsets_fixture = Std.list
  (fun (offset, instructions) -> Std.pair (Word32.word offset) instructions)
  [(9, program_fixture)]

let state_fixture registers heap_top =
  X86.State.state registers
    (X86.Stack.stack (logical_word_map [(-8, 42)]))
    (logical_word_map [(3, 4)])
    (logical_words [5]) (logical_words [6])
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_)
      [(7, X86.MemObject.memArray (logical_words [8]))])
    heap_top
    (X86.Flags.flags (inj true) (inj false) (inj false) (inj true))

let word_prj_exn env value = Word32.to_int @@ Word32.prj_exn env value

let matching_maps entries =
  Stream.take @@ run q
    (fun result -> X86.allRegisters (logical_map entries) &&& (result === inj true))
    (fun answer -> answer#reify OCanren.prj_exn)

let test printer reifier goal () =
  Printf.printf "%s\n" (show(list) printer @@
    (Stream.take @@ run q goal (fun answer -> answer#reify reifier)))

let tests_prj_exn = [
  test (show(X86.Register.t)) X86.Register.prj_exn
    (fun register -> register === inj X86.Register.R15);
  test (show(X86.Opnd.t)) X86.Opnd.prj_exn
    (fun operand -> operand === X86.Opnd.s (Word32.word (-8)));
  test (show(X86.Instr.t)) X86.Instr.prj_exn
    (fun instruction -> instruction === X86.Instr.call (Word32.word 17));
  test (show(X86.ExtInst.t)) X86.ExtInst.prj_exn
    (fun instruction -> instruction === debug_instruction);
  test (show(X86.ProgConfig.t)) X86.ProgConfig.prj_exn
    (X86.buildConfig program_fixture strings_fixture labels_fixture
      (Word32.word 9) offsets_fixture);
  test (show(list) (show(Std.Pair.t) (show(X86.Register.t)) (show(int))))
    (Std.List.prj_exn (Std.Pair.prj_exn X86.Register.prj_exn word_prj_exn))
    X86.allRegisters;
  test (show(X86.Stack.t)) X86.Stack.prj_exn (fun stack -> ocanren {
    stack == X86.Stack.Stack [(!(Word32.word (-8)), !(Word32.word 42))] |
    X86.emptyStack stack
  });
  test (show(X86.Flags.t)) X86.Flags.prj_exn (fun flags -> ocanren {
    flags == X86.Flags.Flags (true, false, true, false) |
    X86.noFlags flags
  });
  test (show(list) (show(string))) (Std.List.prj_exn ProtoStd.ByteString.prj_exn)
    X86.noOpBuiltins;
  test (show(list) (show(Std.Pair.t) (show(string)) (show(string))))
    (Std.List.prj_exn
      (Std.Pair.prj_exn Std.String.prj_exn ProtoStd.ByteString.prj_exn))
    X86.builtinSymbols;
  test (show(X86.MemObject.t)) X86.MemObject.prj_exn (fun object_ -> ocanren {
    object_ == X86.MemObject.MemArray [!(Word32.word (-8)); !(Word32.word 42)] |
    object_ == X86.MemObject.MemString !(ProtoStd.ByteString.inj "A\000") |
    object_ == X86.MemObject.MemSexp (!(Word32.word 7), [!(Word32.word 1); !(Word32.word 2)]) |
    object_ == X86.MemObject.MemClosure (!(Word32.word 11), [])
  });
  test (show(X86.State.t)) X86.State.prj_exn
    (fun state -> state === state_fixture (logical_map [(X86.Register.RSP, -8)])
      (Word32.word 9));
  test (show(X86.Machine.t)) X86.Machine.prj_exn
    (fun machine -> machine === X86.Machine.machine program_fixture
      (state_fixture (logical_map [(X86.Register.RSP, -8)])
        (Word32.word 9)));
  test (show(X86.InterpError.t)) X86.InterpError.prj_exn
    (fun error -> ocanren {
      error == X86.InterpError.InvalidMemoryAddress !(Word32.word 3) |
      error == X86.InterpError.InvalidStackIndex !(Word32.word (-1)) |
      error == X86.InterpError.UnknownLabel !(Word32.word 9) |
      error == X86.InterpError.UnknownBuiltin !(ProtoStd.ByteString.inj "missing") |
      error == X86.InterpError.StackUnderflow |
      error == X86.InterpError.MatchFailure |
      error == X86.InterpError.DivisionByZero |
      error == X86.InterpError.DivisionOverflow |
      error == X86.InterpError.WriteToLiteral |
      error == X86.InterpError.WriteToRegister
        !(ProtoStd.ByteString.inj "cannot take address of register") |
      error == X86.InterpError.RuntimeFailure
        !(ProtoStd.ByteString.inj "write: expected tagged integer") |
      error == X86.InterpError.InvalidElement
        (!(Word32.word (-1)), !(Word32.word 2))
    });
  test (show(X86.InterpResult.t) (show(unit)))
    (X86.InterpResult.prj_exn OCanren.prj_exn)
    (fun result -> ocanren {
      result == X86.InterpResult.Left
        (X86.InterpError.InvalidMemoryAddress !(Word32.word 3)) |
      result == X86.InterpResult.Right ()
    })
]

let tests_reify = [
  test (show(X86.Register.logic)) X86.Register.reify
    (fun register -> register === inj X86.Register.R15);
  test (show(X86.Opnd.logic)) X86.Opnd.reify
    (fun operand -> call_fresh (fun offset -> ocanren {operand == X86.Opnd.S offset}));
  test (show(X86.Instr.logic)) X86.Instr.reify
    (fun instruction -> call_fresh (fun address -> ocanren {
      instruction == X86.Instr.Call address
    }));
  test (show(X86.ExtInst.logic)) X86.ExtInst.reify
    (fun instruction -> call_fresh (fun address -> ocanren {
      instruction == Std.pair (X86.Instr.Call address) None
    }));
  test (show(X86.ProgConfig.logic)) X86.ProgConfig.reify
    (fun config -> call_fresh (fun main_address -> ocanren {
      config == X86.ProgConfig.ProgConfig
        ([], main_address, [], [], [])
    }));
  test (show(Std.List.logic)
    (show(Std.Pair.logic) (show(X86.Register.logic)) (show(Word32.logic))))
    (Std.List.reify (Std.Pair.reify X86.Register.reify Word32.reify))
    X86.allRegisters;
  test (show(X86.Stack.logic)) X86.Stack.reify (fun stack -> ocanren {
    fresh address, value in
      stack == X86.Stack.Stack [(address, value)] |
      X86.emptyStack stack
  });
  test (show(X86.Flags.logic)) X86.Flags.reify (fun flags -> ocanren {
    fresh zero, carry in
      flags == X86.Flags.Flags (zero, false, true, carry) |
      X86.noFlags flags
  });
  test (show(Std.List.logic) (show(ProtoStd.ByteString.logic)))
    (Std.List.reify ProtoStd.ByteString.reify) X86.noOpBuiltins;
  test (show(Std.List.logic)
    (show(Std.Pair.logic)
      (show(logic) (show(string))) (show(ProtoStd.ByteString.logic))))
    (Std.List.reify (Std.Pair.reify Std.String.reify ProtoStd.ByteString.reify))
    X86.builtinSymbols;
  test (show(X86.MemObject.logic)) X86.MemObject.reify (fun object_ -> ocanren {
    fresh number, text, elements in
      object_ == X86.MemObject.MemArray [number] |
      object_ == X86.MemObject.MemString text |
      object_ == X86.MemObject.MemSexp (number, elements) |
      object_ == X86.MemObject.MemClosure (number, elements)
  });
  test (show(X86.State.logic)) X86.State.reify
    (fun state -> call_fresh (fun heap_top ->
      state === state_fixture (logical_map [(X86.Register.RSP, -8)]) heap_top));
  test (show(X86.Machine.logic)) X86.Machine.reify
    (fun machine -> call_fresh (fun state -> ocanren {
      machine == X86.Machine.Machine ([], state)
    }));
  test (show(X86.InterpError.logic)) X86.InterpError.reify
    (fun error -> ocanren {
      fresh address, index, length, character, name in
        error == X86.InterpError.InvalidMemoryAddress address |
        error == X86.InterpError.InvalidStackIndex index |
        error == X86.InterpError.UnknownLabel address |
        error == X86.InterpError.UnknownBuiltin name |
        error == X86.InterpError.StackUnderflow |
        error == X86.InterpError.MatchFailure |
        error == X86.InterpError.DivisionByZero |
        error == X86.InterpError.DivisionOverflow |
        error == X86.InterpError.WriteToLiteral |
        error == X86.InterpError.WriteToRegister [character] |
        error == X86.InterpError.RuntimeFailure [character] |
        error == X86.InterpError.InvalidElement (index, length)
    });
  test (show(X86.InterpResult.logic) (show(logic) (show(unit))))
    (X86.InterpResult.reify OCanren.reify)
    (fun result -> ocanren {
      fresh address in
        result == X86.InterpResult.Left
          (X86.InterpError.InvalidMemoryAddress address) |
        result == X86.InterpResult.Right ()
    })
]

let test_memObject_constructors () =
  let open X86.MemObject in
  let values = Std.list Word32.word [-8; 42] in
  let cases = [
    memArray values, MemArray [0xffff_fff8; 42];
    memString (ProtoStd.ByteString.inj "A\000"), MemString "A\000";
    memSexp (Word32.word 7) values, MemSexp (7, [0xffff_fff8; 42]);
    memClosure (Word32.word 11) (Std.list Word32.word []), MemClosure (11, [])
  ] in
  let actual = List.map (fun (object_, _) ->
    Stream.take @@ run q (fun result -> result === object_)
      (fun answer -> answer#reify prj_exn)) cases in
  assert (actual = List.map (fun (_, expected) -> [expected]) cases);
  Printf.printf "X86 MemObject logical constructors: OK\n%!"

let kind_objects = [
  X86.MemObject.memArray (logical_words [7]);
  X86.MemObject.memString (ProtoStd.ByteString.inj "A");
  X86.MemObject.memSexp (Word32.word 3) (logical_words [8]);
  X86.MemObject.memClosure (Word32.word 4) (logical_words [9])
]

let kind_results relation = List.map (fun object_ ->
  Stream.take @@ run q (relation object_)
    (fun answer -> answer#reify Std.Bool.prj_exn)) kind_objects

let test_isArray_classifies_objects () =
  assert (kind_results X86.isArray = [[true]; [false]; [false]; [false]]);
  Printf.printf "X86 isArray classifies all MemObject variants: OK\n%!"

let test_isString_classifies_objects () =
  assert (kind_results X86.isString = [[false]; [true]; [false]; [false]]);
  Printf.printf "X86 isString classifies all MemObject variants: OK\n%!"

let test_isSexp_classifies_objects () =
  assert (kind_results X86.isSexp = [[false]; [false]; [true]; [false]]);
  Printf.printf "X86 isSexp classifies all MemObject variants: OK\n%!"

let test_isClosure_classifies_objects () =
  assert (kind_results X86.isClosure = [[false]; [false]; [false]; [true]]);
  Printf.printf "X86 isClosure classifies all MemObject variants: OK\n%!"

let matching_kind_objects relation = Stream.take @@ run q
  (fun object_ -> ocanren {
    {object_ == X86.MemObject.MemArray [!(Word32.word 7)] |
     object_ == X86.MemObject.MemString !(ProtoStd.ByteString.inj "A") |
     object_ == X86.MemObject.MemSexp
       (!(Word32.word 3), [!(Word32.word 8)]) |
     object_ == X86.MemObject.MemClosure
       (!(Word32.word 4), [!(Word32.word 9)])} &
    relation object_ true
  })
  (fun answer -> answer#reify X86.MemObject.prj_exn)

let test_isArray_and_isString_filter_objects () =
  assert (matching_kind_objects X86.isArray = [X86.MemObject.MemArray [7]]);
  assert (matching_kind_objects X86.isString = [X86.MemObject.MemString "A"]);
  Printf.printf "X86 isArray and isString select matching objects: OK\n%!"

let test_isSexp_and_isClosure_filter_objects () =
  assert (matching_kind_objects X86.isSexp =
    [X86.MemObject.MemSexp (3, [8])]);
  assert (matching_kind_objects X86.isClosure =
    [X86.MemObject.MemClosure (4, [9])]);
  Printf.printf "X86 isSexp and isClosure select matching objects: OK\n%!"

let test_isArray_recovers_constructor_with_free_elements () =
  let actual = Stream.take @@ run q
    (fun object_ -> X86.isArray object_ (inj true))
    (fun answer -> answer#reify X86.MemObject.reify) in
  assert (match actual with
    | [OCanren.Value (X86.MemObject.MemArray (OCanren.Var (_, [])))] -> true
    | _ -> false);
  Printf.printf "X86 isArray leaves recovered array elements free: OK\n%!"

let test_noOpBuiltins_direct () =
  let actual = Stream.take @@ run q X86.noOpBuiltins
    (fun answer -> answer#reify (Std.List.prj_exn ProtoStd.ByteString.prj_exn)) in
  assert (actual = [expected_no_op_builtins]);
  Printf.printf "X86 noOpBuiltins contains the four expected names: OK\n%!"

let test_noOpBuiltins_inverse () =
  let actual = Stream.take @@ run q
    (fun name -> X86.noOpBuiltins
      (Std.List.cons (ProtoStd.ByteString.inj "__gc_init")
        (Std.List.cons name (Std.list ProtoStd.ByteString.inj ["Lbinoperror"; "Lbinoperror2"]))))
    (fun answer -> answer#reify ProtoStd.ByteString.prj_exn) in
  assert (actual = ["set_args"]);
  Printf.printf "X86 noOpBuiltins recovers set_args: OK\n%!"

let test_noOpBuiltins_rejects_changed_list () =
  let matches names = Stream.take @@ run q
    (fun result -> X86.noOpBuiltins (Std.list ProtoStd.ByteString.inj names) &&& (result === inj true))
    (fun answer -> answer#reify OCanren.prj_exn) in
  let actual = [matches ["__gc_init"; "set_args"; "Lbinoperror"];
                matches ["__gc_init"; "set_args"; "wrong"; "Lbinoperror2"]] in
  assert (actual = [[]; []]);
  Printf.printf "X86 noOpBuiltins rejects missing or changed names: OK\n%!"

let expected_builtin_symbols = [
  "Lread", "read"; "Lwrite", "write"; "Llength", "length";
  "Btag", ".tag"; "failure", "failure";
  "Bstring", ".string"; "Lstring", "string"; "Belem", ".elem";
  "Bsexp", ".sexp"; "Barray", ".array"; "Bclosure", ".closure";
  "Barray_patt", ".array_patt"; "Bstring_patt", ".string_patt";
  "Bboxed_patt", ".boxed_patt"; "Bunboxed_patt", ".unboxed_patt";
  "Barray_tag_patt", ".array_tag_patt";
  "Bstring_tag_patt", ".string_tag_patt";
  "Bsexp_tag_patt", ".sexp_tag_patt";
  "Bclosure_tag_patt", ".closure_tag_patt";
  "Bsta", ".sta"; "Lfailure", "failure";
  "Bmatch_failure", ".match_failure";
  "__gc_init", "__gc_init"; "set_args", "set_args";
  "Lbinoperror", "Lbinoperror"; "Lbinoperror2", "Lbinoperror2"
]

let test_builtinSymbols_matches_haskell_order () =
  let actual = Stream.take @@ run q X86.builtinSymbols
    (fun answer -> answer#reify
      (Std.List.prj_exn
        (Std.Pair.prj_exn Std.String.prj_exn ProtoStd.ByteString.prj_exn))) in
  assert (actual = [expected_builtin_symbols]);
  Printf.printf "X86 builtinSymbols preserves all Haskell symbols and order: OK\n%!"

let test_builtinSymbols_recovers_source_symbol () =
  let actual = Stream.take @@ run q
    (fun source ->
      let entries = List.mapi (fun index (symbol, builtin) ->
        Std.pair (if index = 3 then source else inj symbol) (ProtoStd.ByteString.inj builtin))
        expected_builtin_symbols in
      X86.builtinSymbols (Std.list Fun.id entries))
    (fun answer -> answer#reify Std.String.prj_exn) in
  assert (actual = ["Btag"]);
  Printf.printf "X86 builtinSymbols recovers Btag from its position: OK\n%!"

let test_builtinSymbols_recovers_builtin_name () =
  let actual = Stream.take @@ run q
    (fun name ->
      let entries = List.mapi (fun index (symbol, builtin) ->
        Std.pair (inj symbol) (if index = 20 then name else ProtoStd.ByteString.inj builtin))
        expected_builtin_symbols in
      X86.builtinSymbols (Std.list Fun.id entries))
    (fun answer -> answer#reify ProtoStd.ByteString.prj_exn) in
  assert (actual = ["failure"]);
  Printf.printf "X86 builtinSymbols recovers the Lfailure builtin name: OK\n%!"

let builtin_address_config = X86.ProgConfig.progConfig
  (logical_name_map
    [(2, "Lread"); (4, "Barray_tag_patt"); (6, "ordinary");
     (10, "Lfailure"); (12, "failure"); (14, "__gc_init")])
  (Word32.word 999) strings_fixture program_fixture offsets_fixture

let builtin_at_address address = Stream.take @@ run q
  (X86.builtinAtAddress builtin_address_config (Word32.word address))
  (fun answer -> answer#reify (Std.Option.prj_exn ProtoStd.ByteString.prj_exn))

let test_builtinAtAddress_resolves_builtin_labels () =
  assert (builtin_at_address 2 = [Some "read"]);
  assert (builtin_at_address 4 = [Some ".array_tag_patt"]);
  Printf.printf "X86 builtinAtAddress resolves builtin labels: OK\n%!"

let test_builtinAtAddress_resolves_no_op_symbol () =
  assert (builtin_at_address 14 = [Some "__gc_init"]);
  Printf.printf "X86 builtinAtAddress resolves no-op builtin symbols: OK\n%!"

let test_builtinAtAddress_returns_none_for_unknown_labels () =
  assert (builtin_at_address 6 = [None]);
  assert (builtin_at_address 8 = [None]);
  Printf.printf "X86 builtinAtAddress returns None for ordinary and absent labels: OK\n%!"

let test_builtinAtAddress_recovers_alias_addresses () =
  let actual = Stream.take @@ run q
    (fun address -> X86.builtinAtAddress builtin_address_config address
      (Std.Option.some (ProtoStd.ByteString.inj "failure")))
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [10; 12]);
  Printf.printf "X86 builtinAtAddress recovers both failure label addresses: OK\n%!"

let test_noFlags_direct () =
  let actual = Stream.take @@ run q X86.noFlags
    (fun answer -> answer#reify X86.Flags.prj_exn) in
  assert (actual = [X86.Flags.Flags (false, false, false, false)]);
  Printf.printf "X86 noFlags clears all four flags: OK\n%!"

let test_noFlags_inverse () =
  let recovered make = Stream.take @@ run q
    (fun flag -> X86.noFlags (make flag))
    (fun answer -> answer#reify Std.Bool.prj_exn) in
  let actual = List.map recovered [
    (fun flag -> X86.Flags.flags flag (inj false) (inj false) (inj false));
    (fun flag -> X86.Flags.flags (inj false) flag (inj false) (inj false));
    (fun flag -> X86.Flags.flags (inj false) (inj false) flag (inj false));
    (fun flag -> X86.Flags.flags (inj false) (inj false) (inj false) flag)
  ] in
  assert (actual = [[false]; [false]; [false]; [false]]);
  Printf.printf "X86 noFlags recovers each false flag: OK\n%!"

let test_noFlags_rejects_set_flag () =
  let actual = Stream.take @@ run q
    (fun result -> X86.noFlags
      (X86.Flags.flags (inj false) (inj false) (inj false) (inj true)) &&&
      (result === inj true))
    (fun answer -> answer#reify OCanren.prj_exn) in
  assert (actual = []);
  Printf.printf "X86 noFlags rejects a set carry flag: OK\n%!"

let flags_from_sub left right = Stream.take @@ run q
  (X86.flagsFromSub (Word32.word left) (Word32.word right))
  (fun answer -> answer#reify X86.Flags.prj_exn)

let test_flagsFromSub_cases () =
  let cases = [
    "zero", 5, 5, X86.Flags.Flags (true, false, false, false);
    "unsigned borrow", 0, -1, X86.Flags.Flags (false, false, false, true);
    "negative without overflow", -1, 1, X86.Flags.Flags (false, true, false, false);
    "positive to negative overflow", 0x7fff_ffff, -1,
      X86.Flags.Flags (false, true, true, true);
    "negative to positive overflow", 0x8000_0000, 1,
      X86.Flags.Flags (false, false, true, false)
  ] in
  List.iter (fun (name, left, right, expected) ->
    assert (flags_from_sub left right = [expected]);
    Printf.printf "X86 flagsFromSub %s: OK\n%!" name
  ) cases

let test_flagsFromSub_recovers_subtrahend () =
  let expected_flags = X86.Flags.flags (inj false) (inj true) (inj false) (inj true) in
  let actual = Stream.take @@ run q
    (fun right -> ocanren {
      {right == !(Word32.word 0) | right == !(Word32.word 1) |
       right == !(Word32.word 2)} &
      X86.flagsFromSub !(Word32.word 1) right expected_flags
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [2]);
  Printf.printf "X86 flagsFromSub recovers 2 from 1 - ? and the flags: OK\n%!"

let flags_from_logic result = Stream.take @@ run q
  (X86.flagsFromLogic (Word32.word result))
  (fun answer -> answer#reify X86.Flags.prj_exn)

let test_flagsFromLogic_cases () =
  let cases = [
    "zero", 0, X86.Flags.Flags (true, false, false, false);
    "positive", 7, X86.Flags.Flags (false, false, false, false);
    "negative", -1, X86.Flags.Flags (false, true, false, false)
  ] in
  List.iter (fun (name, value, expected) ->
    assert (flags_from_logic value = [expected]);
    Printf.printf "X86 flagsFromLogic %s: OK\n%!" name
  ) cases

let test_flagsFromLogic_recovers_negative_result () =
  let expected_flags = X86.Flags.flags (inj false) (inj true) (inj false) (inj false) in
  let actual = Stream.take @@ run q
    (fun result -> ocanren {
      {result == !(Word32.word 0) | result == !(Word32.word 7) |
       result == !(Word32.word (-1))} &
      X86.flagsFromLogic result expected_flags
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [0xffff_ffff]);
  Printf.printf "X86 flagsFromLogic recovers -1 from candidate results and flags: OK\n%!"

let eval_cond suffix flags = Stream.take @@ run q
  (X86.evalCond (inj suffix) flags)
  (fun answer -> answer#reify Std.Bool.prj_exn)

let test_evalCond_known_suffixes () =
  let zero = X86.Flags.flags (inj true) (inj false) (inj false) (inj true) in
  let greater = X86.Flags.flags (inj false) (inj false) (inj false) (inj false) in
  let less = X86.Flags.flags (inj false) (inj true) (inj false) (inj false) in
  let overflow = X86.Flags.flags (inj false) (inj true) (inj true) (inj false) in
  let reversedSigns = X86.Flags.flags (inj false) (inj false) (inj true) (inj false) in
  let cases = [
    ("e", zero, true); ("e", greater, false);
    ("z", zero, true); ("z", greater, false);
    ("ne", zero, false); ("ne", greater, true);
    ("nz", zero, false); ("nz", greater, true);
    ("l", less, true); ("l", reversedSigns, true); ("l", overflow, false);
    ("le", zero, true); ("le", greater, false); ("le", less, true);
    ("g", greater, true); ("g", overflow, true);
    ("g", zero, false); ("g", less, false);
    ("ge", greater, true); ("ge", overflow, true); ("ge", less, false)
  ] in
  assert (List.for_all (fun (suffix, flags, expected) ->
    eval_cond suffix flags = [expected]) cases);
  Printf.printf "X86 evalCond handles all eight condition suffixes: OK\n%!"

let test_evalCond_unknown_suffix () =
  let flags = X86.Flags.flags (inj true) (inj true) (inj false) (inj true) in
  assert (eval_cond "unknown" flags = [false]);
  Printf.printf "X86 evalCond rejects an unknown suffix: OK\n%!"

let test_evalCond_recovers_true_suffixes () =
  let flags = X86.Flags.flags (inj false) (inj true) (inj false) (inj true) in
  let actual = Stream.take @@ run q
    (fun suffix -> ocanren {
      {suffix == !(inj "e") | suffix == !(inj "z") |
       suffix == !(inj "ne") | suffix == !(inj "nz") |
       suffix == !(inj "l") | suffix == !(inj "le") |
       suffix == !(inj "g") | suffix == !(inj "ge") |
       suffix == !(inj "unknown")} &
      X86.evalCond suffix flags true
    })
    (fun answer -> answer#reify Std.String.prj_exn) in
  assert (List.sort String.compare actual = ["l"; "le"; "ne"; "nz"]);
  Printf.printf "X86 evalCond recovers true suffixes from flags: OK\n%!"

let test_emptyStack_direct () =
  let actual = Stream.take @@ run q X86.emptyStack
    (fun answer -> answer#reify X86.Stack.prj_exn) in
  assert (actual = [X86.Stack.Stack []]);
  Printf.printf "X86 emptyStack returns an empty stack: OK\n%!"

let test_stack_word32_projection () =
  let actual = Stream.take @@ run q
    (fun stack -> stack === X86.Stack.stack
      (Std.list (fun (address, value) -> Std.pair (Word32.word address) (Word32.word value))
        [(-8, -1)]))
    (fun answer -> answer#reify X86.Stack.prj_exn) in
  assert (actual = [X86.Stack.Stack [(0xffff_fff8, 0xffff_ffff)]]);
  Printf.printf "X86 stack projects Word32 address and value: OK\n%!"

let test_emptyStack_inverse () =
  let actual = Stream.take @@ run q
    (fun cells -> X86.emptyStack (X86.Stack.stack cells))
    (fun answer -> answer#reify
      (Std.List.prj_exn (Std.Pair.prj_exn Word32.prj_exn Word32.prj_exn))) in
  assert (actual = [[]]);
  Printf.printf "X86 emptyStack recovers empty cells: OK\n%!"

let test_emptyStack_rejects_nonempty () =
  let cells = Std.list (fun (address, value) -> Std.pair (Word32.word address) (Word32.word value)) [(0, 42)] in
  let actual = Stream.take @@ run q
    (fun result -> X86.emptyStack (X86.Stack.stack cells) &&& (result === inj true))
    (fun answer -> answer#reify OCanren.prj_exn) in
  assert (actual = []);
  Printf.printf "X86 emptyStack rejects occupied cells: OK\n%!"

let stack_state registers cells =
  X86.State.state (logical_map registers)
    (X86.Stack.stack (logical_word_map cells))
    (logical_word_map []) (logical_words []) (logical_words [])
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_) [])
    (Word32.word 0) (X86.Flags.flags (inj false) (inj false) (inj false) (inj false))

let expected_stack_state registers cells =
  let word number = number land 0xffff_ffff in
  X86.State.State
    (List.map (fun (register, value) -> register, word value) registers,
     X86.Stack.Stack (List.map (fun (address, value) -> word address, word value) cells),
     [], [], [], [], 0, X86.Flags.Flags (false, false, false, false))

let test_stackPush_updates_rsp_and_inserts_cell () =
  let actual = Stream.take @@ run q
    (X86.stackPush (Word32.word 42)
      (stack_state [(X86.Register.RAX, 5); (X86.Register.RSP, 0)] [(24, 7)]))
    (fun answer -> answer#reify X86.State.prj_exn) in
  assert (actual = [expected_stack_state
    [(X86.Register.RAX, 5); (X86.Register.RSP, -8)] [(24, 7); (-8, 42)]]);
  Printf.printf "X86 stackPush decrements RSP and inserts a stack cell: OK\n%!"

let test_stackPush_replaces_cell_at_new_rsp () =
  let actual = Stream.take @@ run q
    (X86.stackPush (Word32.word 42)
      (stack_state [(X86.Register.RSP, 0)] [(-8, 1); (24, 7)]))
    (fun answer -> answer#reify X86.State.prj_exn) in
  assert (actual = [expected_stack_state
    [(X86.Register.RSP, -8)] [(-8, 42); (24, 7)]]);
  Printf.printf "X86 stackPush replaces an occupied cell at the new RSP: OK\n%!"

let test_stackPush_defaults_missing_rsp_to_zero () =
  let actual = Stream.take @@ run q
    (X86.stackPush (Word32.word 42) (stack_state [(X86.Register.RAX, 5)] []))
    (fun answer -> answer#reify X86.State.prj_exn) in
  assert (actual = [expected_stack_state
    [(X86.Register.RAX, 5); (X86.Register.RSP, -8)] [(-8, 42)]]);
  Printf.printf "X86 stackPush starts at zero when RSP is absent: OK\n%!"

let popped state = Stream.take @@ run q (X86.stackPop state)
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn
      (Std.Pair.prj_exn word_prj_exn X86.State.prj_exn)))

let test_stackPop_reads_deletes_and_advances_rsp () =
  let actual = popped (stack_state
    [(X86.Register.RAX, 5); (X86.Register.RSP, -8)] [(-8, 42); (24, 7)]) in
  assert (actual = [X86.InterpResult.Right
    (42, expected_stack_state
      [(X86.Register.RAX, 5); (X86.Register.RSP, 0)] [(24, 7)])]);
  Printf.printf "X86 stackPop returns and removes the cell at RSP: OK\n%!"

let test_stackPop_reports_underflow () =
  assert (popped (stack_state [(X86.Register.RSP, -8)] [(24, 7)]) =
    [X86.InterpResult.Left X86.InterpError.StackUnderflow]);
  Printf.printf "X86 stackPop reports StackUnderflow for an empty RSP cell: OK\n%!"

let read_stack index state = Stream.take @@ run q
  (X86.stackRead (Word32.word index) state)
  (fun answer -> answer#reify (Std.Option.prj_exn word_prj_exn))

let test_stackRead_addresses_below_and_above_rbp () =
  let state = stack_state [(X86.Register.RBP, 32)]
    [(24, 11); (16, 22); (48, 33); (56, 44)] in
  assert (List.map (fun index -> read_stack index state) [0; 1; -1; -2] =
    [[Some 11]; [Some 22]; [Some 33]; [Some 44]]);
  Printf.printf "X86 stackRead maps positive and negative indices around RBP: OK\n%!"

let test_stackRead_missing_cell () =
  assert (read_stack 2 (stack_state [(X86.Register.RBP, 32)] [(24, 11)]) = [None]);
  Printf.printf "X86 stackRead returns None when the addressed cell is absent: OK\n%!"

let test_stackRead_defaults_missing_rbp_to_zero () =
  assert (read_stack 0 (stack_state [] [(-8, 17)]) = [Some 17]);
  Printf.printf "X86 stackRead starts at zero when RBP is absent: OK\n%!"

let written index value state = Stream.take @@ run q
  (X86.stackWrite (Word32.word index) (Word32.word value) state)
  (fun answer -> answer#reify X86.State.prj_exn)

let test_stackWrite_replaces_and_inserts_cells () =
  let state = stack_state [(X86.Register.RBP, 32); (X86.Register.RSP, 8)]
    [(24, 1); (48, 2)] in
  assert (written 0 5 state = [expected_stack_state
    [(X86.Register.RBP, 32); (X86.Register.RSP, 8)] [(24, 5); (48, 2)]]);
  assert (written (-2) 7 state = [expected_stack_state
    [(X86.Register.RBP, 32); (X86.Register.RSP, 8)] [(24, 1); (48, 2); (56, 7)]]);
  Printf.printf "X86 stackWrite replaces or inserts an RBP-relative cell: OK\n%!"

let test_stackWrite_recovers_written_value () =
  let original = stack_state [(X86.Register.RBP, 32)] [(24, 1)] in
  let updated = stack_state [(X86.Register.RBP, 32)] [(24, 5)] in
  let actual = Stream.take @@ run q
    (fun value -> X86.stackWrite (Word32.word 0) value original updated)
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [5]);
  Printf.printf "X86 stackWrite recovers the written value from the new state: OK\n%!"

let test_stackWrite_defaults_missing_rbp_to_zero () =
  assert (written 0 17 (stack_state [] []) =
    [expected_stack_state [] [(-8, 17)]]);
  Printf.printf "X86 stackWrite starts at zero when RBP is absent: OK\n%!"

let pushed_n values state = Stream.take @@ run q
  (X86.pushN (logical_words values) state)
  (fun answer -> answer#reify X86.State.prj_exn)

let popped_n count state = Stream.take @@ run q
  (X86.popN (Word32.word count) state)
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn
      (Std.Pair.prj_exn (Std.List.prj_exn word_prj_exn) X86.State.prj_exn)))

let test_pushN_places_values_from_new_rsp_upward () =
  let single = pushed_n [22] (stack_state [(X86.Register.RSP, 0)] []) in
  assert (single =
    [expected_stack_state [(X86.Register.RSP, -8)] [(-8, 22)]]);
  let actual = pushed_n [11; 22] (stack_state [(X86.Register.RSP, 0)] []) in
  assert (actual =
    [expected_stack_state [(X86.Register.RSP, -16)] [(-8, 22); (-16, 11)]]);
  Printf.printf "X86 pushN places its first value at the new RSP: OK\n%!"

let test_pushN_empty_inserts_missing_rsp () =
  assert (pushed_n [] (stack_state [] [(24, 7)]) =
    [expected_stack_state [(X86.Register.RSP, 0)] [(24, 7)]]);
  Printf.printf "X86 pushN [] inserts a missing zero-valued RSP: OK\n%!"

let test_pushN_wraps_addresses_and_replaces_cells () =
  assert (pushed_n [33; 44]
    (stack_state [(X86.Register.RSP, 8)] [(0, 1); (24, 7)]) =
    [expected_stack_state [(X86.Register.RSP, -8)]
      [(0, 44); (24, 7); (-8, 33)]]);
  Printf.printf "X86 pushN wraps addresses and replaces occupied cells: OK\n%!"

let test_pushN_recovers_first_value () =
  let original = stack_state [(X86.Register.RSP, 0)] [] in
  let updated = stack_state [(X86.Register.RSP, -16)] [(-8, 22); (-16, 11)] in
  let actual = Stream.take @@ run q
    (fun first -> X86.pushN (Std.List.cons first (logical_words [22]))
      original updated)
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [11]);
  Printf.printf "X86 pushN recovers a pushed value from the new state: OK\n%!"

let test_popN_reads_in_address_order_and_keeps_other_cells () =
  let state = stack_state [(X86.Register.RSP, -24)]
    [(-16, 22); (40, 7); (-24, 11); (-8, 33)] in
  assert (popped_n 3 state = [X86.InterpResult.Right
    ([11; 22; 33], expected_stack_state [(X86.Register.RSP, 0)] [(40, 7)])]);
  Printf.printf "X86 popN returns address-order values and keeps other cells: OK\n%!"

let test_popN_missing_middle_cell_reports_underflow () =
  let state = stack_state [(X86.Register.RSP, -16)]
    [(-16, 11); (24, 7)] in
  assert (popped_n 2 state = [X86.InterpResult.Left X86.InterpError.StackUnderflow]);
  Printf.printf "X86 popN reports StackUnderflow for a missing middle cell: OK\n%!"

let test_popN_zero_inserts_missing_rsp () =
  assert (popped_n 0 (stack_state [] [(24, 7)]) =
    [X86.InterpResult.Right
      ([], expected_stack_state [(X86.Register.RSP, 0)] [(24, 7)])]);
  Printf.printf "X86 popN 0 inserts a missing zero-valued RSP: OK\n%!"

let test_popN_negative_count_moves_rsp_without_popping () =
  assert (popped_n (-1)
    (stack_state [(X86.Register.RSP, 16)] [(16, 11); (24, 7)]) =
    [X86.InterpResult.Right
      ([], expected_stack_state [(X86.Register.RSP, 8)] [(16, 11); (24, 7)])]);
  Printf.printf "X86 popN -1 shifts RSP without reading or deleting cells: OK\n%!"

let test_popN_wraps_across_zero () =
  let state = stack_state [(X86.Register.RSP, -8)]
    [(-8, 33); (24, 7); (0, 44)] in
  assert (popped_n 2 state = [X86.InterpResult.Right
    ([33; 44], expected_stack_state [(X86.Register.RSP, 8)] [(24, 7)])]);
  Printf.printf "X86 popN reads across the Word32 wraparound: OK\n%!"

let popped_two state = Stream.take @@ run q (X86.popTwo state)
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn
      (Std.Pair.prj_exn
        (Std.Pair.prj_exn word_prj_exn word_prj_exn) X86.State.prj_exn)))

let popped_three state = Stream.take @@ run q (X86.popThree state)
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn
      (Std.Pair.prj_exn
        (Std.Triple.prj_exn word_prj_exn word_prj_exn word_prj_exn)
        X86.State.prj_exn)))

let stack_state_with_cell stack_pointer address value other_cells =
  X86.State.state (logical_map [(X86.Register.RSP, stack_pointer)])
    (X86.Stack.stack
      (Std.List.cons (Std.pair (Word32.word address) value)
        (logical_word_map other_cells)))
    (logical_word_map []) (logical_words []) (logical_words [])
    (Std.list (fun (key, object_) -> Std.pair (Word32.word key) object_) [])
    (Word32.word 0)
    (X86.Flags.flags (inj false) (inj false) (inj false) (inj false))

let test_popTwo_returns_top_values_and_remaining_state () =
  let state = stack_state [(X86.Register.RAX, 5); (X86.Register.RSP, -16)]
    [(-16, 11); (40, 7); (-8, 22)] in
  assert (popped_two state = [X86.InterpResult.Right
    ((11, 22), expected_stack_state
      [(X86.Register.RAX, 5); (X86.Register.RSP, 0)] [(40, 7)])]);
  Printf.printf "X86 popTwo returns top values in order and removes their cells: OK\n%!"

let test_popTwo_reports_underflow_for_missing_cells () =
  let states = [stack_state [(X86.Register.RSP, -16)] [];
    stack_state [(X86.Register.RSP, -16)] [(-16, 11)]] in
  assert (List.for_all (fun state -> popped_two state =
    [X86.InterpResult.Left X86.InterpError.StackUnderflow]) states);
  Printf.printf "X86 popTwo reports underflow for zero or one available cell: OK\n%!"

let test_popTwo_recovers_first_value () =
  let actual = Stream.take @@ run q
    (fun first -> X86.popTwo
      (stack_state_with_cell (-16) (-16) first [(-8, 22)])
      (inj (X86.InterpResult.Right (Std.pair
        (Std.pair (Word32.word 11) (Word32.word 22))
        (stack_state [(X86.Register.RSP, 0)] [])))))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [11]);
  Printf.printf "X86 popTwo recovers the first popped value: OK\n%!"

let test_popThree_returns_top_values_and_remaining_state () =
  let state = stack_state [(X86.Register.RSP, -24)]
    [(-16, 22); (40, 7); (-24, 11); (-8, 33)] in
  assert (popped_three state = [X86.InterpResult.Right
    ((11, 22, 33), expected_stack_state [(X86.Register.RSP, 0)] [(40, 7)])]);
  Printf.printf "X86 popThree returns top values in order and removes their cells: OK\n%!"

let test_popThree_reports_underflow_for_missing_cells () =
  let states = [stack_state [(X86.Register.RSP, -24)] [];
    stack_state [(X86.Register.RSP, -24)] [(-24, 11)];
    stack_state [(X86.Register.RSP, -24)] [(-24, 11); (-16, 22)]] in
  assert (List.for_all (fun state -> popped_three state =
    [X86.InterpResult.Left X86.InterpError.StackUnderflow]) states);
  Printf.printf "X86 popThree reports underflow for fewer than three cells: OK\n%!"

let test_popThree_recovers_third_value () =
  let actual = Stream.take @@ run q
    (fun third -> X86.popThree
      (stack_state_with_cell (-24) (-8) third [(-24, 11); (-16, 22)])
      (inj (X86.InterpResult.Right (Std.pair
        (Std.triple (Word32.word 11) (Word32.word 22) (Word32.word 33))
        (stack_state [(X86.Register.RSP, 0)] [])))))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [33]);
  Printf.printf "X86 popThree recovers the third popped value: OK\n%!"

let test_allRegisters_accepts_exact_map () =
  assert (matching_maps expected_map = [true]);
  Printf.printf "X86 allRegisters accepts its ground map: OK\n%!"

let test_allRegisters_recovers_first_key () =
  let actual = Stream.take @@ run q
    (fun register -> X86.allRegisters
      (Std.List.cons (Std.pair register (Word32.word 0))
        (logical_map (List.tl expected_map))))
    (fun answer -> answer#reify X86.Register.prj_exn) in
  assert (actual = [X86.Register.RAX]);
  Printf.printf "X86 allRegisters recovers the first register: OK\n%!"

let test_allRegisters_rejects_changed_value () =
  let changed = (X86.Register.RAX, 1) :: List.tl expected_map in
  assert (matching_maps changed = []);
  Printf.printf "X86 allRegisters rejects a nonzero register: OK\n%!"

let test_allRegisters_rejects_missing_key () =
  assert (matching_maps (List.tl expected_map) = []);
  Printf.printf "X86 allRegisters requires every register: OK\n%!"

let test_register_accessors () =
  let cases = [
    "rspOf", X86.rspOf, X86.Register.RSP, X86.Register.RAX, -8, 24;
    "rbpOf", X86.rbpOf, X86.Register.RBP, X86.Register.RSP, -16, 24;
    "nargsOf", X86.nargsOf, X86.Register.R11, X86.Register.RSP, 3, 4
  ] in
  let read relation registers = Stream.take @@ run q
    (fun value -> relation (state_fixture (logical_map registers) (Word32.word 9)) value)
    (fun answer -> answer#reify word_prj_exn) in
  List.iter (fun (name, relation, target, other, stored, recovered) ->
    let inverse = Stream.take @@ run q
      (fun value -> relation
        (state_fixture
          (Std.List.cons (Std.pair (inj target) value) (logical_map []))
          (Word32.word 9)) (Word32.word recovered))
      (fun answer -> answer#reify word_prj_exn) in
    assert ((read relation [(other, 13); (target, stored)],
      read relation [(other, 1)], read relation [], inverse) =
      ([stored land 0xffff_ffff], [0], [0], [recovered]));
    Printf.printf "X86 %s reads, defaults to zero and recovers its register: OK\n%!" name
  ) cases

let boxed_integer value = Stream.take @@ run q
  (X86.boxInteger (Word32.word value))
  (fun answer -> answer#reify word_prj_exn)

let test_boxInteger_cases () =
  let cases = [
    "zero", 0, 1; "one", 1, 3; "positive", 7, 15;
    "negative one", -1, 0xffff_ffff; "negative two", -2, 0xffff_fffd;
    "discarded high bit", 0x8000_0000, 1;
    "retained bit 30", 0x4000_0000, 0x8000_0001
  ] in
  List.iter (fun (name, value, expected) ->
    assert (boxed_integer value = [expected]);
    Printf.printf "X86 boxInteger %s: OK\n%!" name
  ) cases

let test_boxInteger_recovers_both_preimages () =
  let actual = Stream.take @@ run q
    (fun value -> X86.boxInteger value (Word32.word 7))
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [3; 0x8000_0003]);
  Printf.printf "X86 boxInteger recovers both values with the same tagged result: OK\n%!"

let test_boxInteger_rejects_even_result () =
  let actual = Stream.take @@ run q
    (fun value -> X86.boxInteger value (Word32.word 2))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = []);
  Printf.printf "X86 boxInteger rejects an even tagged result: OK\n%!"

let unboxed operation_name value = Stream.take @@ run q
  (X86.unboxInteger (ProtoStd.ByteString.inj operation_name) (Word32.word value))
  (fun answer -> answer#reify (X86.InterpResult.prj_exn word_prj_exn))

let test_unboxInteger_cases () =
  let open X86.InterpResult in
  let invalid name = Left (X86.InterpError.RuntimeFailure
    (name ^ ": expected tagged integer")) in
  let cases = [
    "tagged zero", "write", 1, Right 0;
    "positive", "write", 5, Right 2;
    "negative", "write", -3, Right 0xffff_fffe;
    "sign extension", "write", 0x8000_0001, Right 0xc000_0000;
    "even zero", "write", 0, invalid "write";
    "even negative", "write", -2, invalid "write";
    "custom error name", "custom operation", 2, invalid "custom operation"
  ] in
  List.iter (fun (name, operation, value, expected) ->
    assert (unboxed operation value = [expected]);
    Printf.printf "X86 unboxInteger %s: OK\n%!" name
  ) cases

let test_unboxInteger_recovers_tagged_value () =
  let actual = Stream.take @@ run q
    (fun value -> ocanren {
      X86.unboxInteger !(ProtoStd.ByteString.inj "write") value
        (X86.InterpResult.Right !(Word32.word (-2)))
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [0xffff_fffd]);
  Printf.printf "X86 unboxInteger recovers -3 from decoded -2: OK\n%!"

let test_unboxInteger_recovers_operation_name () =
  let actual = Stream.take @@ run q
    (fun name -> ocanren {
      X86.unboxInteger name !(Word32.word 0)
        (X86.InterpResult.Left (X86.InterpError.RuntimeFailure
          !(ProtoStd.ByteString.inj "demo: expected tagged integer")))
    })
    (fun answer -> answer#reify ProtoStd.ByteString.prj_exn) in
  assert (actual = ["demo"]);
  Printf.printf "X86 unboxInteger recovers the operation name from its error: OK\n%!"

let indexed_words index values = Stream.take @@ run q
  (X86.indexedValue (Word32.word index) (logical_words values))
  (fun answer -> answer#reify (X86.InterpResult.prj_exn word_prj_exn))

let test_indexedValue_cases () =
  let open X86.InterpResult in
  let invalid index length = Left (X86.InterpError.InvalidElement (index, length)) in
  let cases = [
    "first", 0, [11; 22; 33], Right 11;
    "middle", 1, [11; 22; 33], Right 22;
    "last", 2, [11; 22; 33], Right 33;
    "empty", 0, [], invalid 0 0;
    "past end", 2, [11; 22], invalid 2 2;
    "negative", -1, [11; 22], invalid 0xffff_ffff 2;
    "sign bit", 0x8000_0000, [11; 22], invalid 0x8000_0000 2
  ] in
  List.iter (fun (name, index, values, expected) ->
    assert (indexed_words index values = [expected]);
    Printf.printf "X86 indexedValue %s: OK\n%!" name
  ) cases

let test_indexedValue_recovers_duplicate_indices () =
  let elements = logical_words [7; 3; 7] in
  let actual = Stream.take @@ run q
    (fun index -> ocanren {
      X86.indexedValue index elements
        (X86.InterpResult.Right !(Word32.word 7))
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [0; 2]);
  Printf.printf "X86 indexedValue recovers both indices of the same value: OK\n%!"

let test_indexedValue_polymorphic_bool () =
  let actual = Stream.take @@ run q
    (X86.indexedValue (Word32.word 1) (Std.list inj [false; true]))
    (fun answer -> answer#reify
      (X86.InterpResult.prj_exn Std.Bool.prj_exn)) in
  assert (actual = [X86.InterpResult.Right true]);
  Printf.printf "X86 indexedValue accepts a logical bool list: OK\n%!"

let replaced_words index replacement values = Stream.take @@ run q
  (X86.replaceElement (Word32.word index) (Word32.word replacement)
    (logical_words values))
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn (Std.List.prj_exn word_prj_exn)))

let test_replaceElement_cases () =
  let open X86.InterpResult in
  let invalid index length = Left (X86.InterpError.InvalidElement (index, length)) in
  let cases = [
    "first", 0, [1; 2; 3], Right [9; 2; 3];
    "middle", 1, [1; 2; 3], Right [1; 9; 3];
    "last", 2, [1; 2; 3], Right [1; 2; 9];
    "empty", 0, [], invalid 0 0;
    "past end", 2, [1; 2], invalid 2 2;
    "negative", -1, [1; 2], invalid 0xffff_ffff 2;
    "sign bit", 0x8000_0000, [1; 2], invalid 0x8000_0000 2
  ] in
  List.iter (fun (name, index, values, expected) ->
    assert (replaced_words index 9 values = [expected]);
    Printf.printf "X86 replaceElement %s: OK\n%!" name
  ) cases

let test_replaceElement_recovers_index () =
  let actual = Stream.take @@ run q
    (fun index -> ocanren {
      X86.replaceElement index !(Word32.word 9) [!(Word32.word 1); !(Word32.word 2);
        !(Word32.word 3)]
        (X86.InterpResult.Right [!(Word32.word 1); !(Word32.word 9);
          !(Word32.word 3)])
    }) (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [1]);
  Printf.printf "X86 replaceElement recovers the changed index: OK\n%!"

let test_replaceElement_recovers_new_value () =
  let actual = Stream.take @@ run q
    (fun replacement -> ocanren {
      X86.replaceElement !(Word32.word 1) replacement
        [!(Word32.word 1); !(Word32.word 2); !(Word32.word 3)]
        (X86.InterpResult.Right [!(Word32.word 1); !(Word32.word 9);
          !(Word32.word 3)])
    }) (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [9]);
  Printf.printf "X86 replaceElement recovers the replacement value: OK\n%!"

let test_replaceElement_recovers_original_list () =
  let actual = Stream.take @@ run q
    (fun elements -> ocanren {
      X86.replaceElement !(Word32.word 1) !(Word32.word 9) elements
        (X86.InterpResult.Right [!(Word32.word 1); !(Word32.word 9);
          !(Word32.word 3)])
    }) (fun answer -> answer#reify (Std.List.reify Word32.reify)) in
  let old_values = Stream.take @@ run q
    (fun previous -> ocanren {
      X86.replaceElement !(Word32.word 1) !(Word32.word 9)
        [!(Word32.word 1); previous; !(Word32.word 3)]
        (X86.InterpResult.Right [!(Word32.word 1); !(Word32.word 9);
          !(Word32.word 3)])
    }) (fun answer -> answer#reify Word32.reify) in
  assert (List.length actual = 1);
  assert (match old_values with [Var _] -> true | _ -> false);
  Printf.printf "X86 replaceElement returns one symbolic original list: OK\n%!"

let test_replaceElement_polymorphic_bool () =
  let actual = Stream.take @@ run q
    (X86.replaceElement (Word32.word 1) (inj true) (Std.list inj [true; false]))
    (fun answer -> answer#reify
      (X86.InterpResult.prj_exn (Std.List.prj_exn Std.Bool.prj_exn))) in
  assert (actual = [X86.InterpResult.Right [true; true]]);
  Printf.printf "X86 replaceElement accepts a logical bool list: OK\n%!"

let decoded_tag_name tag = Stream.take @@ run q
  (X86.decodeTagName (Word32.word tag))
  (fun answer -> answer#reify ProtoStd.ByteString.prj_exn)

let tag_for_name name = Stream.take @@ run q
  (fun tag -> X86.decodeTagName tag (ProtoStd.ByteString.inj name))
  (fun answer -> answer#reify word_prj_exn)

let test_decodeTagName_forward_cases () =
  let cases = [
    0, ""; 1, "a"; 26, "z"; 27, "A"; 52, "Z";
    53, "0"; 62, "9"; 63, "'";
    64, "a_"; 65, "aa"; 4096, "a__"; -1, "c'''''"
  ] in
  List.iter (fun (tag, name) ->
    assert (decoded_tag_name tag = [name]);
    Printf.printf "X86 decodeTagName maps %d to %s: OK\n%!" tag name
  ) cases

let test_decodeTagName_inverse_cases () =
  let cases = ["a", 1; "a_", 64; "", 0; "c'''''", 0xffff_ffff] in
  List.iter (fun (name, tag) ->
    assert (tag_for_name name = [tag]);
    Printf.printf "X86 decodeTagName recovers %s: OK\n%!" name
  ) cases

let test_decodeTagName_rejects_leading_zero_digit () =
  assert (tag_for_name "_" = []);
  assert (tag_for_name "_a" = []);
  Printf.printf "X86 decodeTagName rejects a leading underscore digit: OK\n%!"

let check_address address = Stream.take @@ run q
  (X86.checkAddr (Word32.word address))
  (fun answer -> answer#reify (X86.InterpResult.prj_exn OCanren.prj_exn))

let test_checkAddr_even () =
  let actual = List.map check_address [0; 2; -8] in
  assert (actual = List.map (fun _ -> [X86.InterpResult.Right ()]) [0; 2; -8]);
  Printf.printf "X86 checkAddr accepts zero, positive and negative even addresses: OK\n%!"

let test_checkAddr_odd () =
  let actual = List.map check_address [1; -1] in
  assert (actual = [
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 1)];
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 0xffff_ffff)]
  ]);
  Printf.printf "X86 checkAddr returns the odd address in its error: OK\n%!"

let test_checkAddr_inverse () =
  let recover result = Stream.take @@ run q
    (fun address -> ocanren {
      {address == !(Word32.word 2) | address == !(Word32.word 3)} &
      X86.checkAddr address result
    })
    (fun answer -> answer#reify word_prj_exn) in
  let actual = [recover (inj (X86.InterpResult.Right (inj ())));
                recover (inj (X86.InterpResult.Left
                  (X86.InterpError.invalidMemoryAddress (Word32.word 3))))] in
  assert (actual = [[2]; [3]]);
  Printf.printf "X86 checkAddr recovers the matching address from either result: OK\n%!"

let allocation_state memory heap_top =
  X86.State.state (logical_map [(X86.Register.RSP, -8)])
    (X86.Stack.stack (logical_word_map [(-8, 42)]))
    (logical_word_map [(3, 4)])
    (logical_words [5]) (logical_words [6])
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_) memory)
    (Word32.word heap_top)
    (X86.Flags.flags (inj true) (inj false) (inj false) (inj true))

let expected_allocation_state memory heap_top =
  X86.State.State
    ([(X86.Register.RSP, 0xffff_fff8)],
     X86.Stack.Stack [(0xffff_fff8, 42)], [(3, 4)], [5], [6], memory,
     heap_top, X86.Flags.Flags (true, false, false, true))

let read_memory address state = Stream.take @@ run q
  (X86.readMem (Word32.word address) state)
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn X86.MemObject.prj_exn))

let written_memory address object_ state = Stream.take @@ run q
  (X86.writeMem (Word32.word address) object_ state)
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn X86.State.prj_exn))

let test_readMem_finds_even_addresses () =
  let array = X86.MemObject.memArray (logical_words [8]) in
  let closure = X86.MemObject.memClosure (Word32.word 12) (logical_words [3]) in
  let state = allocation_state [(2, array); (-2, closure)] 9 in
  assert (read_memory 2 state =
    [X86.InterpResult.Right (X86.MemObject.MemArray [8])]);
  assert (read_memory (-2) state =
    [X86.InterpResult.Right (X86.MemObject.MemClosure (12, [3]))]);
  Printf.printf "X86 readMem finds even addresses, including the Word32 boundary: OK\n%!"

let test_readMem_rejects_odd_and_missing_addresses () =
  let string = X86.MemObject.memString (ProtoStd.ByteString.inj "present") in
  let state = allocation_state [(3, string)] 9 in
  assert (read_memory 3 state =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 3)]);
  assert (read_memory 4 state =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 4)]);
  Printf.printf "X86 readMem rejects odd addresses before lookup and absent even addresses: OK\n%!"

let test_readMem_recovers_matching_addresses () =
  let array = X86.MemObject.memArray (logical_words [8]) in
  let state = allocation_state [(2, array); (4, array)] 9 in
  let actual = Stream.take @@ run q
    (fun address -> ocanren {
      X86.readMem address !(state)
        (X86.InterpResult.Right (X86.MemObject.MemArray [!(Word32.word 8)]))
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [2; 4]);
  Printf.printf "X86 readMem recovers every address of a matching object: OK\n%!"

let matched_object state address predicate = Stream.take @@ run q
  (X86.matchObject state (Word32.word address) predicate)
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn Std.Bool.prj_exn))

let test_matchObject_applies_relational_predicate () =
  let state = allocation_state
    [(2, X86.MemObject.memArray (logical_words [8]));
     (4, X86.MemObject.memString (ProtoStd.ByteString.inj "text"))] 9 in
  assert (matched_object state 2 X86.isArray = [X86.InterpResult.Right true]);
  assert (matched_object state 4 X86.isArray = [X86.InterpResult.Right false]);
  Printf.printf "X86 matchObject applies the relational predicate to stored objects: OK\n%!"

let test_matchObject_odd_value_skips_memory_and_predicate () =
  let state = allocation_state
    [(3, X86.MemObject.memArray (logical_words [8]))] 9 in
  let require_true _ matches = matches === inj true in
  assert (matched_object state 3 require_true = [X86.InterpResult.Right false]);
  Printf.printf "X86 matchObject returns false for an odd value without running the predicate: OK\n%!"

let test_matchObject_propagates_missing_memory_error () =
  let state = allocation_state [] 9 in
  assert (matched_object state 2 X86.isArray =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 2)]);
  Printf.printf "X86 matchObject propagates an absent even address: OK\n%!"

let test_matchObject_recovers_matching_addresses () =
  let state = allocation_state
    [(2, X86.MemObject.memArray (logical_words [8]));
     (4, X86.MemObject.memString (ProtoStd.ByteString.inj "text"));
     (6, X86.MemObject.memArray (logical_words []))] 9 in
  let actual = Stream.take @@ run q
    (fun address -> ocanren {
      X86.matchObject !(state) address X86.isArray
        (X86.InterpResult.Right true)
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [2; 6]);
  Printf.printf "X86 matchObject recovers addresses satisfying the predicate: OK\n%!"

let rendered_builtin_value state visited value = Stream.take @@ run q
  (X86.renderBuiltinValue state (logical_words visited) (Word32.word value))
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn ProtoStd.ByteString.prj_exn))

let test_renderBuiltinValue_renders_tagged_integers () =
  let state = allocation_state [] 0 in
  assert (rendered_builtin_value state [] 7 = [X86.InterpResult.Right "3"]);
  assert (rendered_builtin_value state [] (-5) = [X86.InterpResult.Right "-3"]);
  Printf.printf "X86 renderBuiltinValue renders positive and negative tagged integers: OK\n%!"

let test_renderBuiltinValue_renders_strings_and_arrays () =
  let state = allocation_state
    [(2, X86.MemObject.memString (ProtoStd.ByteString.inj "A\000"));
     (4, X86.MemObject.memArray (logical_words [7; 2]))] 0 in
  assert (rendered_builtin_value state [] 2 = [X86.InterpResult.Right "\"A\000\""]);
  assert (rendered_builtin_value state [] 4 = [X86.InterpResult.Right "[3, \"A\000\"]"]);
  Printf.printf "X86 renderBuiltinValue quotes strings and renders nested arrays: OK\n%!"

let test_renderBuiltinValue_renders_closure_and_sexp () =
  let state = allocation_state
    [(2, X86.MemObject.memClosure (Word32.word 0x20) (logical_words [3]));
     (4, X86.MemObject.memSexp (Word32.word 3) (logical_words [7; 9]))] 0 in
  assert (rendered_builtin_value state [] 2 =
    [X86.InterpResult.Right "<closure 0x20, 1>"]);
  assert (rendered_builtin_value state [] 4 =
    [X86.InterpResult.Right "a (3, 4)"]);
  Printf.printf "X86 renderBuiltinValue renders closures and ordinary sexps: OK\n%!"

let test_renderBuiltinValue_renders_empty_array_and_closure () =
  let state = allocation_state
    [(2, X86.MemObject.memArray (logical_words []));
     (4, X86.MemObject.memClosure (Word32.word 0x20) (logical_words []))] 0 in
  assert (rendered_builtin_value state [] 2 = [X86.InterpResult.Right "[]"]);
  assert (rendered_builtin_value state [] 4 =
    [X86.InterpResult.Right "<closure 0x20>"]);
  Printf.printf "X86 renderBuiltinValue renders empty arrays and closures: OK\n%!"

let test_renderBuiltinValue_renders_empty_sexp_and_rejects_even_tag () =
  let state = allocation_state
    [(2, X86.MemObject.memSexp (Word32.word 3) (logical_words []));
     (4, X86.MemObject.memSexp (Word32.word 2) (logical_words []))] 0 in
  assert (rendered_builtin_value state [] 2 = [X86.InterpResult.Right "a"]);
  assert (rendered_builtin_value state [] 4 =
    [X86.InterpResult.Left
      (X86.InterpError.RuntimeFailure "string tag: expected tagged integer")]);
  Printf.printf "X86 renderBuiltinValue renders empty sexps and rejects even tags: OK\n%!"

let test_renderBuiltinValue_renders_cons_list () =
  let consTag = Word32.word 1_697_575 in
  let state = allocation_state
    [(2, X86.MemObject.memSexp consTag (logical_words [3; 4]));
     (4, X86.MemObject.memSexp consTag (logical_words [5; 1]));
     (6, X86.MemObject.memSexp consTag (logical_words []))] 0 in
  assert (rendered_builtin_value state [] 2 =
    [X86.InterpResult.Right "{1, 2}"]);
  assert (rendered_builtin_value state [] 6 =
    [X86.InterpResult.Right "{}"]);
  Printf.printf "X86 renderBuiltinValue renders nonempty and empty cons lists: OK\n%!"

let test_renderBuiltinValue_detects_object_and_list_cycles () =
  let consTag = Word32.word 1_697_575 in
  let state = allocation_state
    [(2, X86.MemObject.memArray (logical_words [2]));
     (4, X86.MemObject.memSexp consTag (logical_words [3; 4]))] 0 in
  assert (rendered_builtin_value state [] 2 =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure "string: cyclic object")]);
  assert (rendered_builtin_value state [] 4 =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure "string: cyclic list")]);
  Printf.printf "X86 renderBuiltinValue detects object and list cycles: OK\n%!"

let test_renderBuiltinValue_reports_missing_and_invalid_list_tail () =
  let consTag = Word32.word 1_697_575 in
  let state = allocation_state
    [(2, X86.MemObject.memSexp consTag (logical_words [3; 4]));
     (4, X86.MemObject.memArray (logical_words []))] 0 in
  assert (rendered_builtin_value state [] 6 =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 6)]);
  assert (rendered_builtin_value state [] 2 =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure "string: invalid list tail")]);
  Printf.printf "X86 renderBuiltinValue reports missing objects and invalid list tails: OK\n%!"

let test_renderBuiltinValue_rejects_bad_cons_fields_and_prioritizes_cycle () =
  let state = allocation_state
    [(2, X86.MemObject.memSexp (Word32.word 1_697_575) (logical_words [3]));
     (4, X86.MemObject.memSexp (Word32.word 1_697_575) (logical_words [3; 5; 7]))] 0 in
  let invalidFields = [X86.InterpResult.Left
    (X86.InterpError.RuntimeFailure "string: invalid cons fields")] in
  assert (List.for_all (fun address ->
    rendered_builtin_value state [] address = invalidFields) [2; 4]);
  assert (rendered_builtin_value state [6] 6 =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure "string: cyclic object")]);
  Printf.printf "X86 renderBuiltinValue rejects malformed cons and prioritizes visited: OK\n%!"

let test_renderBuiltinValue_recovers_object_address () =
  let state = allocation_state
    [(2, X86.MemObject.memString (ProtoStd.ByteString.inj "A"));
     (4, X86.MemObject.memString (ProtoStd.ByteString.inj "B"))] 0 in
  let actual = Stream.take @@ run q
    (fun value -> ocanren {
      {value == !(Word32.word 2) | value == !(Word32.word 4)} &
      X86.renderBuiltinValue !(state) [] value
        (X86.InterpResult.Right !(ProtoStd.ByteString.inj "\"A\""))
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [2]);
  Printf.printf "X86 renderBuiltinValue recovers a matching object address: OK\n%!"

let rendered_list_fields state visited fields = Stream.take @@ run q
  (X86.renderListFields state (logical_words visited) (logical_words fields))
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn
      (Std.List.prj_exn ProtoStd.ByteString.prj_exn)))

let test_renderListFields_empty_and_odd_tail () =
  let state = allocation_state [] 0 in
  assert (rendered_list_fields state [] [] = [X86.InterpResult.Right []]);
  assert (rendered_list_fields state [] [3; 1] =
    [X86.InterpResult.Right ["1"]]);
  Printf.printf "X86 renderListFields handles empty fields and an odd tail: OK\n%!"

let test_renderListFields_follows_cons_chain () =
  let state = allocation_state
    [(4, X86.MemObject.memSexp (Word32.word 1_697_575)
      (logical_words [5; 1]))] 0 in
  assert (rendered_list_fields state [] [3; 4] =
    [X86.InterpResult.Right ["1"; "2"]]);
  Printf.printf "X86 renderListFields follows a cons chain in order: OK\n%!"

let test_renderListFields_rejects_bad_field_counts () =
  let state = allocation_state [] 0 in
  let invalid = [X86.InterpResult.Left
    (X86.InterpError.RuntimeFailure "string: invalid cons fields")] in
  assert (List.for_all (fun fields ->
    rendered_list_fields state [] fields = invalid) [[3]; [3; 5; 7]]);
  Printf.printf "X86 renderListFields rejects one or three fields: OK\n%!"

let test_renderListFields_reports_missing_and_wrong_tail () =
  let state = allocation_state
    [(4, X86.MemObject.memArray (logical_words []))] 0 in
  assert (rendered_list_fields state [] [3; 6] =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 6)]);
  assert (rendered_list_fields state [] [3; 4] =
    [X86.InterpResult.Left
      (X86.InterpError.RuntimeFailure "string: invalid list tail")]);
  Printf.printf "X86 renderListFields reports missing and non-sexp tails: OK\n%!"

let test_renderListFields_detects_cycle_before_memory_lookup () =
  let state = allocation_state
    [(4, X86.MemObject.memSexp (Word32.word 1_697_575)
      (logical_words [5; 4]))] 0 in
  let cyclic = [X86.InterpResult.Left
    (X86.InterpError.RuntimeFailure "string: cyclic list")] in
  assert (rendered_list_fields state [] [3; 4] = cyclic);
  assert (rendered_list_fields (allocation_state [] 0) [6] [3; 6] = cyclic);
  Printf.printf "X86 renderListFields detects a cyclic tail before memory lookup: OK\n%!"

let test_renderListFields_recovers_first_value () =
  let state = allocation_state [] 0 in
  let actual = Stream.take @@ run q
    (fun first -> ocanren {
      {first == !(Word32.word 3) | first == !(Word32.word 5)} &
      X86.renderListFields !(state) [] [first; !(Word32.word 1)]
        (X86.InterpResult.Right [!(ProtoStd.ByteString.inj "1")])
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [3]);
  Printf.printf "X86 renderListFields recovers a value from rendered text: OK\n%!"

let test_writeMem_replaces_and_inserts_even_addresses () =
  let old = X86.MemObject.memArray (logical_words [8]) in
  let new_object = X86.MemObject.memString (ProtoStd.ByteString.inj "new") in
  let state = allocation_state [(2, old); (4, old)] 9 in
  assert (written_memory 2 new_object state = [X86.InterpResult.Right
    (expected_allocation_state
      [(2, X86.MemObject.MemString "new"); (4, X86.MemObject.MemArray [8])] 9)]);
  assert (written_memory 6 new_object state = [X86.InterpResult.Right
    (expected_allocation_state
      [(2, X86.MemObject.MemArray [8]); (4, X86.MemObject.MemArray [8]);
       (6, X86.MemObject.MemString "new")] 9)]);
  Printf.printf "X86 writeMem replaces or inserts an even address and preserves state: OK\n%!"

let test_writeMem_rejects_odd_address_even_if_occupied () =
  let old = X86.MemObject.memArray (logical_words [8]) in
  let new_object = X86.MemObject.memString (ProtoStd.ByteString.inj "new") in
  assert (written_memory 3 new_object (allocation_state [(3, old)] 9) =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 3)]);
  Printf.printf "X86 writeMem rejects an odd occupied address: OK\n%!"

let test_writeMem_accepts_wrapped_even_address () =
  let object_ = X86.MemObject.memArray (logical_words [8]) in
  assert (written_memory (-2) object_ (allocation_state [] 9) =
    [X86.InterpResult.Right (expected_allocation_state
      [(0xffff_fffe, X86.MemObject.MemArray [8])] 9)]);
  Printf.printf "X86 writeMem stores at the maximum even Word32 address: OK\n%!"

let test_writeMem_recovers_written_object () =
  let old = X86.MemObject.memArray (logical_words [8]) in
  let new_object = X86.MemObject.memString (ProtoStd.ByteString.inj "new") in
  let initial = allocation_state [(2, old)] 9 in
  let updated = allocation_state [(2, new_object)] 9 in
  let actual = Stream.take @@ run q
    (fun object_ -> X86.writeMem (Word32.word 2) object_ initial
      (inj (X86.InterpResult.Right updated)))
    (fun answer -> answer#reify X86.MemObject.prj_exn) in
  assert (actual = [X86.MemObject.MemString "new"]);
  Printf.printf "X86 writeMem recovers the written object from the updated state: OK\n%!"

let allocated object_ state = Stream.take @@ run q
  (X86.alloc object_ state)
  (fun answer -> answer#reify (Std.Pair.prj_exn word_prj_exn X86.State.prj_exn))

let test_alloc_empty_memory () =
  let actual = allocated (X86.MemObject.memString (ProtoStd.ByteString.inj "A")) (allocation_state [] 0) in
  let expected = expected_allocation_state [(0, X86.MemObject.MemString "A")] 2 in
  assert (actual = [(0, expected)]);
  Printf.printf "X86 alloc inserts into empty memory and advances heap top: OK\n%!"

let test_alloc_preserves_state () =
  let old_object = X86.MemObject.memArray (logical_words [8]) in
  let new_object = X86.MemObject.memClosure (Word32.word 12) (logical_words [3]) in
  let actual = allocated new_object (allocation_state [(7, old_object)] 9) in
  let expected = expected_allocation_state
    [(7, X86.MemObject.MemArray [8]); (9, X86.MemObject.MemClosure (12, [3]))] 11 in
  assert (actual = [(9, expected)]);
  Printf.printf "X86 alloc keeps existing memory and other state fields: OK\n%!"

let test_alloc_replaces_existing_address () =
  let old_object = X86.MemObject.memArray (logical_words [8]) in
  let new_object = X86.MemObject.memString (ProtoStd.ByteString.inj "new") in
  let actual = allocated new_object (allocation_state [(7, old_object); (9, old_object)] 9) in
  let expected = expected_allocation_state
    [(7, X86.MemObject.MemArray [8]); (9, X86.MemObject.MemString "new")] 11 in
  assert (actual = [(9, expected)]);
  Printf.printf "X86 alloc replaces an occupied heap-top address without duplicating it: OK\n%!"

let test_alloc_heap_top_wraps () =
  let object_ = X86.MemObject.memArray (logical_words []) in
  let actual = allocated object_ (allocation_state [] 0xffff_fffe) in
  let expected = expected_allocation_state
    [(0xffff_fffe, X86.MemObject.MemArray [])] 0 in
  assert (actual = [(0xffff_fffe, expected)]);
  Printf.printf "X86 alloc advances heap top modulo 2^32: OK\n%!"

let test_alloc_recovers_object () =
  let expected_object = X86.MemObject.memString (ProtoStd.ByteString.inj "back") in
  let expected_state = allocation_state [(0, expected_object)] 2 in
  let actual = Stream.take @@ run q
    (fun object_ -> X86.alloc object_ (allocation_state [] 0)
      (Std.pair (Word32.word 0) expected_state))
    (fun answer -> answer#reify X86.MemObject.prj_exn) in
  assert (actual = [X86.MemObject.MemString "back"]);
  Printf.printf "X86 alloc recovers the allocated object from its result: OK\n%!"

let returned_allocated object_ state = Stream.take @@ run q
  (X86.returnAllocated object_ state)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))

let expected_return_allocated_state memory heap_top address =
  X86.State.State
    ([(X86.Register.RSP, 0xffff_fff8); (X86.Register.RAX, address)],
     X86.Stack.Stack [(0xffff_fff8, 42)], [(3, 4)], [5], [6], memory,
     heap_top, X86.Flags.Flags (true, false, false, true))

let test_returnAllocated_writes_address_and_preserves_state () =
  let object_ = X86.MemObject.memString (ProtoStd.ByteString.inj "A") in
  let expected = expected_return_allocated_state
    [(0, X86.MemObject.MemString "A")] 2 0 in
  assert (returned_allocated object_ (allocation_state [] 0) =
    [X86.InterpResult.Right expected]);
  Printf.printf "X86 returnAllocated writes the new address to RAX and preserves state: OK\n%!"

let test_returnAllocated_recovers_object () =
  let expected_object = X86.MemObject.memString (ProtoStd.ByteString.inj "back") in
  let expected_state = X86.State.state
    (logical_map [(X86.Register.RSP, -8); (X86.Register.RAX, 0)])
    (X86.Stack.stack (logical_word_map [(-8, 42)]))
    (logical_word_map [(3, 4)]) (logical_words [5]) (logical_words [6])
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_)
      [(0, expected_object)])
    (Word32.word 2)
    (X86.Flags.flags (inj true) (inj false) (inj false) (inj true)) in
  let actual = Stream.take @@ run q
    (fun object_ -> X86.returnAllocated object_ (allocation_state [] 0)
      (inj (X86.InterpResult.Right expected_state)))
    (fun answer -> answer#reify X86.MemObject.prj_exn) in
  assert (actual = [X86.MemObject.MemString "back"]);
  Printf.printf "X86 returnAllocated recovers the allocated object: OK\n%!"

let signed_division high_half low_half divisor = Stream.take @@ run q
  (X86.signedDivide128 (Word32.word high_half) (Word32.word low_half)
    (Word32.word divisor))
  (fun answer -> answer#reify (X86.InterpResult.prj_exn
    (Std.Pair.prj_exn word_prj_exn word_prj_exn)))

let test_signedDivide128_cases () =
  let open X86.InterpResult in
  let overflow = Left X86.InterpError.DivisionOverflow in
  let cases = [
    "positive dividend, negative divisor", 0, 7, -3,
      Right (0xffff_fffe, 1);
    "negative remainder", -1, 0xffff_fff9, 3,
      Right (0xffff_fffe, 0xffff_ffff);
    "unsigned low half", 0, 0xffff_ffff, 2,
      Right (0x7fff_ffff, 1);
    "positive high half", 1, 0, 0x7fff_ffff, Right (2, 2);
    "negative high half", -2, 0, 0x7fff_ffff,
      Right (0xffff_fffc, 0xffff_fffc);
    "minimum quotient", -1, 0x8000_0000, 1, Right (0x8000_0000, 0);
    "maximum quotient", 0, 0x7fff_ffff, 1, Right (0x7fff_ffff, 0);
    "positive overflow", 0, 0x8000_0000, 1, overflow;
    "negative overflow", -1, 0x7fff_ffff, 1, overflow;
    "large overflow", 1, 0x8000_0000, 1, overflow;
    "minimum divided by -1", -1, 0x8000_0000, -1, overflow;
    "zero divisor before overflow", 0, 0x8000_0000, 0,
      Left X86.InterpError.DivisionByZero
  ] in
  List.iter (fun (name, high, low, divisor, expected) ->
    assert (signed_division high low divisor = [expected]);
    Printf.printf "X86 signedDivide128 %s: OK\n%!" name
  ) cases

let test_signedDivide128_inverse_divisor () =
  let actual = Stream.take @@ run q
    (fun divisor -> ocanren {
      {divisor == !(Word32.word 2) | divisor == !(Word32.word 3)} &
      X86.signedDivide128 !(Word32.word 0) !(Word32.word 7) divisor
        (X86.InterpResult.Right (Std.pair !(Word32.word 2) !(Word32.word 1)))
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [3]);
  Printf.printf "X86 signedDivide128 recovers a divisor from quotient and remainder: OK\n%!"

let test_buildConfig_field_order () =
  let actual = Stream.take @@ run q
    (X86.buildConfig program_fixture strings_fixture labels_fixture
      (Word32.word 9) offsets_fixture)
    (fun answer -> answer#reify X86.ProgConfig.prj_exn) in
  let expected_program =
    [X86.Instr.Call 7, Some (12, "call site"); X86.Instr.Ret, None] in
  assert (actual = [X86.ProgConfig.ProgConfig
    ([(4, "entry")], 9, [(2, "text")], expected_program,
      [(9, expected_program)])]);
  Printf.printf "X86 buildConfig preserves Haskell field order and list maps: OK\n%!"

let test_buildConfig_recovers_main_address () =
  let expected_config = X86.ProgConfig.progConfig labels_fixture (Word32.word 9)
    strings_fixture program_fixture offsets_fixture in
  let actual = Stream.take @@ run q
    (fun main_address -> X86.buildConfig program_fixture strings_fixture
      labels_fixture main_address offsets_fixture expected_config)
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [9]);
  Printf.printf "X86 buildConfig recovers its main address: OK\n%!"

let initial_state config inputs = Stream.take @@ run q
  (X86.initialState config (logical_words inputs))
  (fun answer -> answer#reify X86.State.prj_exn)

let expected_initial_state inputs = X86.State.State
  (expected_map, X86.Stack.Stack [], [], inputs, [], [], 0,
   X86.Flags.Flags (false, false, false, false))

let test_initialState_initializes_all_fields () =
  let config = X86.ProgConfig.progConfig labels_fixture (Word32.word 9)
    strings_fixture program_fixture offsets_fixture in
  assert (initial_state config [0; -1] =
    [expected_initial_state [0; 0xffff_ffff]]);
  Printf.printf "X86 initialState initializes all eight state fields: OK\n%!"

let test_initialState_ignores_program_config () =
  let empty_config = X86.ProgConfig.progConfig [] (Word32.word 0) [] [] [] in
  let populated_config = X86.ProgConfig.progConfig labels_fixture
    (Word32.word 9) strings_fixture program_fixture offsets_fixture in
  let expected = [expected_initial_state []] in
  assert (initial_state empty_config [] = expected);
  assert (initial_state populated_config [] = expected);
  Printf.printf "X86 initialState does not depend on program configuration: OK\n%!"

let test_initialState_recovers_inputs () =
  let config = X86.ProgConfig.progConfig [] (Word32.word 0) [] [] [] in
  let expected_state = X86.State.state (logical_map expected_map)
    (X86.Stack.stack (logical_word_map [])) (logical_word_map [])
    (logical_words [7; -1]) (logical_words [])
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_) [])
    (Word32.word 0)
    (X86.Flags.flags (inj false) (inj false) (inj false) (inj false)) in
  let actual = Stream.take @@ run q
    (fun inputs -> X86.initialState config inputs expected_state)
    (fun answer -> answer#reify (Std.List.prj_exn word_prj_exn)) in
  assert (actual = [[7; 0xffff_ffff]]);
  Printf.printf "X86 initialState recovers its input list: OK\n%!"

let initial_machine config inputs = Stream.take @@ run q
  (X86.initialMachine config (logical_words inputs))
  (fun answer -> answer#reify X86.Machine.prj_exn)

let logical_initial_state inputs = X86.State.state
  (logical_map expected_map)
  (X86.Stack.stack (logical_word_map [])) (logical_word_map [])
  (logical_words inputs) (logical_words [])
  (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_) [])
  (Word32.word 0)
  (X86.Flags.flags (inj false) (inj false) (inj false) (inj false))

let test_initialMachine_uses_program_and_initial_state () =
  let config = X86.ProgConfig.progConfig labels_fixture (Word32.word 9)
    strings_fixture program_fixture offsets_fixture in
  let expected_program =
    [X86.Instr.Call 7, Some (12, "call site"); X86.Instr.Ret, None] in
  assert (initial_machine config [0; -1] = [X86.Machine.Machine
    (expected_program, expected_initial_state [0; 0xffff_ffff])]);
  Printf.printf "X86 initialMachine uses the program and initializes state: OK\n%!"

let test_initialMachine_accepts_empty_program () =
  let config = X86.ProgConfig.progConfig labels_fixture (Word32.word 9)
    strings_fixture (Std.list Fun.id []) offsets_fixture in
  assert (initial_machine config [] =
    [X86.Machine.Machine ([], expected_initial_state [])]);
  Printf.printf "X86 initialMachine accepts an empty program: OK\n%!"

let test_initialMachine_recovers_program () =
  let expected_machine = X86.Machine.machine program_fixture
    (logical_initial_state []) in
  let actual = Stream.take @@ run q
    (fun program -> X86.initialMachine
      (X86.ProgConfig.progConfig labels_fixture (Word32.word 9)
        strings_fixture program offsets_fixture)
      (logical_words []) expected_machine)
    (fun answer -> answer#reify (Std.List.prj_exn X86.ExtInst.prj_exn)) in
  assert (actual = [[X86.Instr.Call 7, Some (12, "call site");
    X86.Instr.Ret, None]]);
  Printf.printf "X86 initialMachine recovers the program from its result: OK\n%!"

let read_const_config = X86.ProgConfig.progConfig labels_fixture
  (Word32.word 9)
  (logical_byte_map [(0, ""); (2, "text"); (3, "odd"); (4, "odd")])
  program_fixture offsets_fixture

let read_const address = Stream.take @@ run q
  (X86.readConst read_const_config (Word32.word address))
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn ProtoStd.ByteString.prj_exn))

let test_readConst_finds_empty_and_nonempty_strings () =
  assert (read_const 0 = [X86.InterpResult.Right ""]);
  assert (read_const 2 = [X86.InterpResult.Right "text"]);
  Printf.printf "X86 readConst finds empty and nonempty constants: OK\n%!"

let test_readConst_accepts_odd_address () =
  assert (read_const 3 = [X86.InterpResult.Right "odd"]);
  Printf.printf "X86 readConst accepts an odd address present in cfgStrings: OK\n%!"

let test_readConst_reports_missing_address () =
  assert (read_const 1 =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 1)]);
  assert (read_const (-1) =
    [X86.InterpResult.Left
      (X86.InterpError.InvalidMemoryAddress 0xffff_ffff)]);
  Printf.printf "X86 readConst reports missing addresses: OK\n%!"

let test_readConst_recovers_address () =
  let actual = Stream.take @@ run q
    (fun address -> ocanren {
      X86.readConst read_const_config address
        (X86.InterpResult.Right !(ProtoStd.ByteString.inj "odd"))
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [3; 4]);
  Printf.printf "X86 readConst recovers both addresses of a constant: OK\n%!"

let test_readConst_recovers_string () =
  let actual = Stream.take @@ run q
    (fun content -> ocanren {
      X86.readConst read_const_config !(Word32.word 2)
        (X86.InterpResult.Right content)
    })
    (fun answer -> answer#reify ProtoStd.ByteString.prj_exn) in
  assert (actual = ["text"]);
  Printf.printf "X86 readConst recovers the constant at an address: OK\n%!"

let lookup_off_config = X86.ProgConfig.progConfig labels_fixture
  (Word32.word 9) strings_fixture program_fixture
  (Std.list (fun (offset, instructions) ->
    Std.pair (Word32.word offset) instructions)
    [(0, Std.List.nil ()); (3, program_fixture); (9, program_fixture);
     (-1, Std.list (fun instruction -> instruction)
       [X86.ExtInst.extInst (X86.Instr.ret ()) (Std.Option.none ())])])

let lookup_off offset = Stream.take @@ run q
  (X86.lookupOff lookup_off_config (Word32.word offset))
  (fun answer -> answer#reify
    (X86.InterpResult.prj_exn (Std.List.prj_exn X86.ExtInst.prj_exn)))

let expected_program =
  [X86.Instr.Call 7, Some (12, "call site"); X86.Instr.Ret, None]

let test_lookupOff_finds_empty_and_nonempty_suffixes () =
  assert (lookup_off 0 = [X86.InterpResult.Right []]);
  assert (lookup_off 9 = [X86.InterpResult.Right expected_program]);
  Printf.printf "X86 lookupOff finds empty and nonempty instruction suffixes: OK\n%!"

let test_lookupOff_accepts_odd_and_wrapped_offsets () =
  assert (lookup_off 3 = [X86.InterpResult.Right expected_program]);
  assert (lookup_off (-1) = [X86.InterpResult.Right [X86.Instr.Ret, None]]);
  Printf.printf "X86 lookupOff accepts odd and maximum Word32 offsets: OK\n%!"

let test_lookupOff_reports_missing_offset () =
  assert (lookup_off 1 =
    [X86.InterpResult.Left (X86.InterpError.UnknownLabel 1)]);
  Printf.printf "X86 lookupOff reports UnknownLabel for a missing offset: OK\n%!"

let test_lookupOff_recovers_matching_offsets () =
  let actual = Stream.take @@ run q
    (fun offset -> ocanren {
      fresh instructions in
        instructions == !(program_fixture) &
        X86.lookupOff lookup_off_config offset
          (X86.InterpResult.Right instructions)
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [3; 9]);
  Printf.printf "X86 lookupOff recovers all offsets sharing a suffix: OK\n%!"

let test_lookupOff_recovers_instruction_suffix () =
  let actual = Stream.take @@ run q
    (fun instructions -> ocanren {
      X86.lookupOff lookup_off_config !(Word32.word 3)
        (X86.InterpResult.Right instructions)
    })
    (fun answer -> answer#reify (Std.List.prj_exn X86.ExtInst.prj_exn)) in
  assert (actual = [expected_program]);
  Printf.printf "X86 lookupOff recovers the suffix at an offset: OK\n%!"

let read_int_state registers cells globals memory =
  X86.State.state (logical_map registers)
    (X86.Stack.stack (logical_word_map cells)) (logical_word_map globals)
    (logical_words []) (logical_words [])
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_) memory)
    (Word32.word 0) (X86.Flags.flags (inj false) (inj false) (inj false) (inj false))

let read_int state operand = Stream.take @@ run q
  (X86.readInt state operand)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn word_prj_exn))

let test_readInt_register_value_and_default () =
  let state = read_int_state [(X86.Register.RAX, -1)] [] [] [] in
  assert (read_int state (X86.Opnd.r (X86.Register.rAX ())) =
    [X86.InterpResult.Right 0xffff_ffff]);
  assert (read_int state (X86.Opnd.r (X86.Register.rDI ())) =
    [X86.InterpResult.Right 0]);
  Printf.printf "X86 readInt reads a register and defaults a missing one to zero: OK\n%!"

let test_readInt_stack_value_and_missing_index () =
  let state = read_int_state [(X86.Register.RBP, 32)] [(24, 11); (48, 22)] [] [] in
  assert (read_int state (X86.Opnd.s (Word32.word 0)) =
    [X86.InterpResult.Right 11]);
  assert (read_int state (X86.Opnd.s (Word32.word (-2))) =
    [X86.InterpResult.Left (X86.InterpError.InvalidStackIndex 0xffff_fffe)]);
  Printf.printf "X86 readInt reads RBP-relative stack cells and reports their index: OK\n%!"

let test_readInt_literal_preserves_word () =
  let state = read_int_state [] [] [] [] in
  assert (read_int state (X86.Opnd.l (Word32.word (-1))) =
    [X86.InterpResult.Right 0xffff_ffff]);
  Printf.printf "X86 readInt returns a literal Word32 unchanged: OK\n%!"

let test_readInt_global_value_and_missing_address () =
  let state = read_int_state [] [] [(3, 42)] [] in
  assert (read_int state (X86.Opnd.irip (Word32.word 3)) =
    [X86.InterpResult.Right 42]);
  assert (read_int state (X86.Opnd.irip (Word32.word 4)) =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 4)]);
  Printf.printf "X86 readInt reads globals without a parity check: OK\n%!"

let test_readInt_closure_captures () =
  let closure = X86.MemObject.memClosure (Word32.word 100) (logical_words [7; 8]) in
  let state = read_int_state [(X86.Register.R15, 2)] [] [] [(2, closure)] in
  assert (List.map (fun offset -> read_int state (X86.Opnd.ir15 (Word32.word offset)))
    [8; 15; 16] = List.map (fun value -> [X86.InterpResult.Right value]) [7; 7; 8]);
  Printf.printf "X86 readInt selects captures using floor(offset / 8) - 1: OK\n%!"

let test_readInt_closure_invalid_capture_indices () =
  let closure = X86.MemObject.memClosure (Word32.word 100) (logical_words [7; 8]) in
  let state = read_int_state [(X86.Register.R15, 2)] [] [] [(2, closure)] in
  assert (read_int state (X86.Opnd.ir15 (Word32.word 24)) =
    [X86.InterpResult.Left (X86.InterpError.InvalidElement (2, 2))]);
  assert (read_int state (X86.Opnd.ir15 (Word32.word (-1))) =
    [X86.InterpResult.Left (X86.InterpError.InvalidElement (0xffff_fffe, 2))]);
  Printf.printf "X86 readInt rejects out-of-range captures, including negative offsets: OK\n%!"

let test_readInt_closure_address_errors () =
  let array = X86.MemObject.memArray (logical_words [7]) in
  let occupied = read_int_state [(X86.Register.R15, 2)] [] [] [(2, array)] in
  let missing = read_int_state [(X86.Register.R15, 4)] [] [] [] in
  assert (read_int occupied (X86.Opnd.ir15 (Word32.word 8)) =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 2)]);
  assert (read_int missing (X86.Opnd.ir15 (Word32.word 8)) =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 4)]);
  Printf.printf "X86 readInt reports a non-closure or missing closure address: OK\n%!"

let test_readInt_closure_rejects_odd_address () =
  let closure = X86.MemObject.memClosure (Word32.word 100) (logical_words [7]) in
  let state = read_int_state [(X86.Register.R15, 3)] [] [] [(3, closure)] in
  assert (read_int state (X86.Opnd.ir15 (Word32.word 8)) =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 3)]);
  Printf.printf "X86 readInt rejects an odd closure address before lookup: OK\n%!"

let test_readInt_closure_defaults_missing_r15_to_zero () =
  let closure = X86.MemObject.memClosure (Word32.word 100) (logical_words [7]) in
  let state = read_int_state [] [] [] [(0, closure)] in
  assert (read_int state (X86.Opnd.ir15 (Word32.word 8)) =
    [X86.InterpResult.Right 7]);
  Printf.printf "X86 readInt uses address zero when R15 is absent: OK\n%!"

let test_readInt_recovers_literal () =
  let state = read_int_state [] [] [] [] in
  let actual = Stream.take @@ run q
    (fun literal -> ocanren {
      X86.readInt !(state) (X86.Opnd.L literal)
        (X86.InterpResult.Right !(Word32.word 42))
    }) (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [42]);
  Printf.printf "X86 readInt recovers a literal from its result: OK\n%!"

let test_readInt_rejects_malformed_word () =
  let state = read_int_state [] [] [] [] in
  let malformed = Std.list inj [true] in
  let answers operand = Stream.take @@ run q (X86.readInt state operand)
    (fun answer -> answer#reify (X86.InterpResult.reify Word32.reify)) in
  assert (answers (X86.Opnd.l malformed) = []);
  assert (answers (X86.Opnd.irip malformed) = []);
  Printf.printf "X86 readInt rejects malformed literal and global address words: OK\n%!"

let indirect_target state operand = Stream.take @@ run q
  (X86.indirectTargetAddress state operand)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn word_prj_exn))

let test_indirectTargetAddress_follows_closure_from_register () =
  let closure = X86.MemObject.memClosure (Word32.word 40) (logical_words [7]) in
  let state = read_int_state [(X86.Register.RAX, 2)] [] [] [(2, closure)] in
  assert (indirect_target state (X86.Opnd.r (X86.Register.rAX ())) =
    [X86.InterpResult.Right 40]);
  Printf.printf "X86 indirectTargetAddress follows a closure read through a register: OK\n%!"

let test_indirectTargetAddress_accepts_odd_closure_address () =
  let closure = X86.MemObject.memClosure (Word32.word 50) (logical_words []) in
  let state = read_int_state [] [] [] [(3, closure)] in
  assert (indirect_target state (X86.Opnd.l (Word32.word 3)) =
    [X86.InterpResult.Right 50]);
  Printf.printf "X86 indirectTargetAddress looks up odd addresses without checkAddr: OK\n%!"

let test_indirectTargetAddress_keeps_nonclosure_and_missing_values () =
  let array = X86.MemObject.memArray (logical_words [7]) in
  let state = read_int_state [] [] [] [(4, array)] in
  assert (indirect_target state (X86.Opnd.l (Word32.word 4)) =
    [X86.InterpResult.Right 4]);
  assert (indirect_target state (X86.Opnd.l (Word32.word 6)) =
    [X86.InterpResult.Right 6]);
  Printf.printf "X86 indirectTargetAddress keeps nonclosure and missing addresses: OK\n%!"

let test_indirectTargetAddress_propagates_readInt_errors () =
  let state = read_int_state [] [] [] [] in
  assert (indirect_target state (X86.Opnd.s (Word32.word 0)) =
    [X86.InterpResult.Left (X86.InterpError.InvalidStackIndex 0)]);
  assert (indirect_target state (X86.Opnd.irip (Word32.word 7)) =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 7)]);
  Printf.printf "X86 indirectTargetAddress propagates operand read errors: OK\n%!"

let test_indirectTargetAddress_recovers_closure_operand_address () =
  let closure = X86.MemObject.memClosure (Word32.word 40) (logical_words []) in
  let state = read_int_state [] [] [] [(2, closure); (4, closure)] in
  let actual = Stream.take @@ run q
    (fun address -> ocanren {
      {address == !(Word32.word 2) |
       address == !(Word32.word 4) |
       address == !(Word32.word 6)} &
      X86.indirectTargetAddress !(state) (X86.Opnd.L address)
        (X86.InterpResult.Right !(Word32.word 40))
    }) (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [2; 4]);
  Printf.printf "X86 indirectTargetAddress recovers matching closure addresses: OK\n%!"

let read_addr state operand = Stream.take @@ run q
  (X86.readAddr state operand)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn word_prj_exn))

let test_readAddr_stack_addresses () =
  let state = read_int_state [(X86.Register.RBP, 32)] [] [] [] in
  let actual = List.map (fun index ->
    read_addr state (X86.Opnd.s (Word32.word index))) [0; 1; -1; -2] in
  assert (actual = List.map (fun address -> [X86.InterpResult.Right address])
    [24; 16; 32; 40]);
  Printf.printf "X86 readAddr computes RBP-relative addresses for both index signs: OK\n%!"

let test_readAddr_stack_defaults_missing_rbp () =
  let state = read_int_state [] [] [] [] in
  assert (read_addr state (X86.Opnd.s (Word32.word 0)) =
    [X86.InterpResult.Right 0xffff_fff8]);
  Printf.printf "X86 readAddr uses zero when RBP is absent: OK\n%!"

let test_readAddr_literal_and_global_addresses () =
  let state = read_int_state [] [] [] [] in
  assert (read_addr state (X86.Opnd.l (Word32.word (-1))) =
    [X86.InterpResult.Right 0xffff_ffff]);
  assert (read_addr state (X86.Opnd.irip (Word32.word 3)) =
    [X86.InterpResult.Right 3]);
  Printf.printf "X86 readAddr returns literal and odd global addresses unchanged: OK\n%!"

let test_readAddr_register_error () =
  let state = read_int_state [(X86.Register.RAX, 42)] [] [] [] in
  assert (read_addr state (X86.Opnd.r (X86.Register.rAX ())) =
    [X86.InterpResult.Left
      (X86.InterpError.WriteToRegister "cannot take address of register")]);
  Printf.printf "X86 readAddr rejects a register operand: OK\n%!"

let test_readAddr_closure_error () =
  let state = read_int_state [] [] [] [] in
  assert (read_addr state (X86.Opnd.ir15 (Word32.word 8)) =
    [X86.InterpResult.Left
      (X86.InterpError.InvalidMemoryAddress 0xffff_ffff)]);
  assert (read_addr state (X86.Opnd.ir15 (Word32.word (-1))) =
    [X86.InterpResult.Left
      (X86.InterpError.InvalidMemoryAddress 0xffff_ffff)]);
  Printf.printf "X86 readAddr rejects an IR15 operand with sentinel address -1: OK\n%!"

let test_readAddr_recovers_global_address () =
  let state = read_int_state [] [] [] [] in
  let actual = Stream.take @@ run q
    (fun address -> ocanren {
      X86.readAddr !(state) (X86.Opnd.IRIP address)
        (X86.InterpResult.Right !(Word32.word 3))
    }) (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [3]);
  Printf.printf "X86 readAddr recovers a global address from its result: OK\n%!"

let test_readAddr_rejects_malformed_word () =
  let state = read_int_state [] [] [] [] in
  let malformed = Std.list inj [true] in
  let answers operand = Stream.take @@ run q (X86.readAddr state operand)
    (fun answer -> answer#reify (X86.InterpResult.reify Word32.reify)) in
  assert (answers (X86.Opnd.l malformed) = []);
  assert (answers (X86.Opnd.irip malformed) = []);
  Printf.printf "X86 readAddr rejects malformed literal and global address words: OK\n%!"

let capture_state registers memory = read_int_state registers [] [] memory

let capture_result state offset value = Stream.take @@ run q
  (X86.writeClosureCapture state (Word32.word offset) (Word32.word value))
  (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))

let capture_closure values =
  X86.MemObject.memClosure (Word32.word 100) (logical_words values)

let expected_capture_state registers memory = X86.State.State
  (registers, X86.Stack.Stack [], [], [], [], memory, 0,
   X86.Flags.Flags (false, false, false, false))

let test_writeClosureCapture_updates_first_and_middle_captures () =
  let state = capture_state [(X86.Register.R15, 2)]
    [(2, capture_closure [10; 20; 30])] in
  let expected values = [X86.InterpResult.Right (expected_capture_state
    [(X86.Register.R15, 2)] [(2, X86.MemObject.MemClosure (100, values))])] in
  assert (capture_result state 8 7 = expected [7; 20; 30]);
  assert (capture_result state 16 7 = expected [10; 7; 30]);
  Printf.printf "X86 writeClosureCapture replaces first and middle captures: OK\n%!"

let test_writeClosureCapture_updates_last_and_preserves_state () =
  let original = read_int_state
    [(X86.Register.RAX, 5); (X86.Register.R15, 2)] [(16, 11)] [(3, 4)]
    [(2, capture_closure [10; 20; 30])] in
  let expected = X86.State.State
    ([(X86.Register.RAX, 5); (X86.Register.R15, 2)],
     X86.Stack.Stack [(16, 11)], [(3, 4)], [], [],
     [(2, X86.MemObject.MemClosure (100, [10; 20; 7]))], 0,
     X86.Flags.Flags (false, false, false, false)) in
  assert (capture_result original 24 7 = [X86.InterpResult.Right expected]);
  Printf.printf "X86 writeClosureCapture updates the last capture and preserves state: OK\n%!"

let test_writeClosureCapture_rejects_invalid_offsets () =
  let state = capture_state [] [] in
  let offsets = [0; 7; 9; -1; -8; -0x8000_0000] in
  let expected = [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
    "Invalid closure capture offset")] in
  assert (List.for_all (fun offset -> capture_result state offset 7 = expected) offsets);
  Printf.printf "X86 writeClosureCapture reports invalid offsets before memory lookup: OK\n%!"

let test_writeClosureCapture_reports_missing_and_odd_addresses () =
  let missing = capture_state [(X86.Register.R15, 4)] [] in
  let odd = capture_state [(X86.Register.R15, 3)]
    [(3, capture_closure [10])] in
  assert (capture_result missing 8 7 =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 4)]);
  assert (capture_result odd 8 7 =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 3)]);
  Printf.printf "X86 writeClosureCapture propagates missing and odd closure addresses: OK\n%!"

let test_writeClosureCapture_rejects_nonclosure_and_missing_capture () =
  let nonclosure = capture_state [(X86.Register.R15, 2)]
    [(2, X86.MemObject.memArray (logical_words [10]))] in
  let short = capture_state [(X86.Register.R15, 2)]
    [(2, capture_closure [10; 20])] in
  assert (capture_result nonclosure 8 7 =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 2)]);
  assert (capture_result short 24 7 =
    [X86.InterpResult.Left (X86.InterpError.InvalidElement (2, 2))]);
  Printf.printf "X86 writeClosureCapture rejects nonclosures and absent capture slots: OK\n%!"

let test_writeClosureCapture_defaults_missing_r15_to_zero () =
  let state = capture_state [] [(0, capture_closure [10])] in
  let expected = expected_capture_state []
    [(0, X86.MemObject.MemClosure (100, [7]))] in
  assert (capture_result state 8 7 = [X86.InterpResult.Right expected]);
  Printf.printf "X86 writeClosureCapture defaults missing R15 to zero: OK\n%!"

let test_writeClosureCapture_recovers_new_value () =
  let original = capture_state [(X86.Register.R15, 2)]
    [(2, capture_closure [10; 20])] in
  let updated = capture_state [(X86.Register.R15, 2)]
    [(2, capture_closure [10; 7])] in
  let actual = Stream.take @@ run q
    (fun value -> X86.writeClosureCapture original (Word32.word 16)
      value (inj (X86.InterpResult.Right updated)))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [7]);
  Printf.printf "X86 writeClosureCapture recovers the written capture value: OK\n%!"

let written_int state operand value = Stream.take @@ run q
  (X86.writeInt state operand (Word32.word value))
  (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))

let test_writeInt_replaces_register_and_preserves_state () =
  let object_ = X86.MemObject.memArray (logical_words [8]) in
  let state = read_int_state
    [(X86.Register.RAX, 5); (X86.Register.RBP, 32)]
    [(24, 11)] [(3, 4)] [(2, object_)] in
  let expected = X86.State.State
    ([(X86.Register.RAX, 7); (X86.Register.RBP, 32)],
     X86.Stack.Stack [(24, 11)], [(3, 4)], [], [],
     [(2, X86.MemObject.MemArray [8])], 0,
     X86.Flags.Flags (false, false, false, false)) in
  assert (written_int state (X86.Opnd.r (X86.Register.rAX ())) 7 =
    [X86.InterpResult.Right expected]);
  Printf.printf "X86 writeInt replaces a register and preserves other state: OK\n%!"

let test_writeInt_inserts_missing_register () =
  let state = stack_state [] [] in
  assert (written_int state (X86.Opnd.r (X86.Register.rDI ())) 7 =
    [X86.InterpResult.Right
      (expected_stack_state [(X86.Register.RDI, 7)] [])]);
  Printf.printf "X86 writeInt inserts a missing register: OK\n%!"

let test_writeInt_writes_stack_slots () =
  let state = stack_state [(X86.Register.RBP, 32)] [(24, 11)] in
  assert (written_int state (X86.Opnd.s (Word32.word 0)) 7 =
    [X86.InterpResult.Right
      (expected_stack_state [(X86.Register.RBP, 32)] [(24, 7)])]);
  assert (written_int state (X86.Opnd.s (Word32.word (-1))) 9 =
    [X86.InterpResult.Right
      (expected_stack_state [(X86.Register.RBP, 32)] [(24, 11); (48, 9)])]);
  Printf.printf "X86 writeInt writes RBP-relative stack slots: OK\n%!"

let test_writeInt_rejects_literal () =
  let state = stack_state [] [] in
  assert (written_int state (X86.Opnd.l (Word32.word 42)) 7 =
    [X86.InterpResult.Left X86.InterpError.WriteToLiteral]);
  Printf.printf "X86 writeInt rejects a literal destination: OK\n%!"

let test_writeInt_writes_global_at_odd_address () =
  let state = read_int_state [(X86.Register.RAX, 5)] [(16, 11)]
    [(3, 4)] [] in
  let expected = X86.State.State
    ([(X86.Register.RAX, 5)], X86.Stack.Stack [(16, 11)],
     [(3, 7)], [], [], [], 0,
     X86.Flags.Flags (false, false, false, false)) in
  assert (written_int state (X86.Opnd.irip (Word32.word 3)) 7 =
    [X86.InterpResult.Right expected]);
  Printf.printf "X86 writeInt replaces an odd-addressed global: OK\n%!"

let test_writeInt_inserts_global () =
  let state = read_int_state [] [] [(3, 4)] [] in
  let expected = X86.State.State
    ([], X86.Stack.Stack [], [(3, 4); (5, 9)], [], [], [], 0,
     X86.Flags.Flags (false, false, false, false)) in
  assert (written_int state (X86.Opnd.irip (Word32.word 5)) 9 =
    [X86.InterpResult.Right expected]);
  Printf.printf "X86 writeInt inserts a global without a parity check: OK\n%!"

let test_writeInt_writes_closure_capture () =
  let state = capture_state [(X86.Register.R15, 2)]
    [(2, capture_closure [10; 20])] in
  let expected = expected_capture_state [(X86.Register.R15, 2)]
    [(2, X86.MemObject.MemClosure (100, [7; 20]))] in
  assert (written_int state (X86.Opnd.ir15 (Word32.word 8)) 7 =
    [X86.InterpResult.Right expected]);
  Printf.printf "X86 writeInt updates a closure capture through IR15: OK\n%!"

let test_writeInt_propagates_closure_errors () =
  let state = capture_state [(X86.Register.R15, 2)] [] in
  assert (written_int state (X86.Opnd.ir15 (Word32.word 7)) 9 =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      "Invalid closure capture offset")]);
  assert (written_int state (X86.Opnd.ir15 (Word32.word 8)) 9 =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 2)]);
  Printf.printf "X86 writeInt preserves closure error order: OK\n%!"

let test_writeInt_recovers_register_value () =
  let original = stack_state [(X86.Register.RAX, 5)] [] in
  let updated = stack_state [(X86.Register.RAX, 7)] [] in
  let actual = Stream.take @@ run q
    (fun value -> X86.writeInt original (X86.Opnd.r (X86.Register.rAX ()))
      value (inj (X86.InterpResult.Right updated)))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [7]);
  Printf.printf "X86 writeInt recovers the written register value: OK\n%!"

let returned_boolean value state = Stream.take @@ run q
  (X86.returnBoolean (inj value) state)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))

let patterned_object state predicate = Stream.take @@ run q
  (X86.objectPattern state predicate)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))

let pattern_state registers memory =
  read_int_state registers [(24, 11)] [(3, 4)] memory

let expected_pattern_state registers memory =
  X86.State.State
    (registers, X86.Stack.Stack [(24, 11)], [(3, 4)], [], [], memory, 0,
     X86.Flags.Flags (false, false, false, false))

let test_returnBoolean_true_preserves_other_state () =
  let object_ = X86.MemObject.memArray (logical_words [8]) in
  let state = pattern_state
    [(X86.Register.RAX, 9); (X86.Register.RDI, 2)] [(2, object_)] in
  let expected = expected_pattern_state
    [(X86.Register.RAX, 3); (X86.Register.RDI, 2)]
    [(2, X86.MemObject.MemArray [8])] in
  assert (returned_boolean true state = [X86.InterpResult.Right expected]);
  Printf.printf "X86 returnBoolean boxes true and preserves other state: OK\n%!"

let test_returnBoolean_false () =
  let state = pattern_state [(X86.Register.RAX, 9)] [] in
  let expected = expected_pattern_state [(X86.Register.RAX, 1)] [] in
  assert (returned_boolean false state = [X86.InterpResult.Right expected]);
  Printf.printf "X86 returnBoolean boxes false: OK\n%!"

let test_returnBoolean_recovers_boolean () =
  let state = pattern_state [(X86.Register.RAX, 9)] [] in
  let expected = pattern_state [(X86.Register.RAX, 3)] [] in
  let actual = Stream.take @@ run q
    (fun value -> X86.returnBoolean value state
      (inj (X86.InterpResult.Right expected)))
    (fun answer -> answer#reify Std.Bool.prj_exn) in
  assert (actual = [true]);
  Printf.printf "X86 returnBoolean recovers true from the updated state: OK\n%!"

let test_objectPattern_true_preserves_other_state () =
  let object_ = X86.MemObject.memArray (logical_words [8]) in
  let state = pattern_state
    [(X86.Register.RAX, 9); (X86.Register.RDI, 2)] [(2, object_)] in
  let expected = expected_pattern_state
    [(X86.Register.RAX, 3); (X86.Register.RDI, 2)]
    [(2, X86.MemObject.MemArray [8])] in
  assert (patterned_object state X86.isArray = [X86.InterpResult.Right expected]);
  Printf.printf "X86 objectPattern returns true for an array and preserves state: OK\n%!"

let test_objectPattern_false_for_other_object () =
  let object_ = X86.MemObject.memString (ProtoStd.ByteString.inj "text") in
  let state = pattern_state
    [(X86.Register.RAX, 9); (X86.Register.RDI, 2)] [(2, object_)] in
  let expected = expected_pattern_state
    [(X86.Register.RAX, 1); (X86.Register.RDI, 2)]
    [(2, X86.MemObject.MemString "text")] in
  assert (patterned_object state X86.isArray = [X86.InterpResult.Right expected]);
  Printf.printf "X86 objectPattern returns false for another object type: OK\n%!"

let test_objectPattern_false_for_odd_immediate () =
  let state = pattern_state
    [(X86.Register.RAX, 9); (X86.Register.RDI, 3)] [] in
  let expected = expected_pattern_state
    [(X86.Register.RAX, 1); (X86.Register.RDI, 3)] [] in
  assert (patterned_object state X86.isArray = [X86.InterpResult.Right expected]);
  Printf.printf "X86 objectPattern returns false for an odd immediate: OK\n%!"

let test_objectPattern_propagates_missing_address () =
  let state = pattern_state [(X86.Register.RAX, 9); (X86.Register.RDI, 2)] [] in
  assert (patterned_object state X86.isArray =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 2)]);
  Printf.printf "X86 objectPattern propagates a missing even address: OK\n%!"

let test_objectPattern_recovers_predicate_result () =
  let object_ = X86.MemObject.memArray (logical_words [8]) in
  let state = pattern_state
    [(X86.Register.RAX, 9); (X86.Register.RDI, 2)] [(2, object_)] in
  let expected = pattern_state
    [(X86.Register.RAX, 3); (X86.Register.RDI, 2)]
    [(2, object_)] in
  let actual = Stream.take @@ run q
    (fun matches -> X86.objectPattern state
      (fun stored_object predicate_result -> ocanren {
        X86.isArray stored_object predicate_result &
        predicate_result == matches
      })
      (inj (X86.InterpResult.Right expected)))
    (fun answer -> answer#reify Std.Bool.prj_exn) in
  assert (actual = [true]);
  Printf.printf "X86 objectPattern recovers the relational predicate result: OK\n%!"

let builtin_argument state index = Stream.take @@ run q
  (X86.readBuiltinArgument state (Word32.word index))
  (fun answer -> answer#reify (X86.InterpResult.prj_exn word_prj_exn))

let builtin_argument_count state = Stream.take @@ run q
  (X86.builtinArgumentCount state)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn word_prj_exn))

let test_readBuiltinArgument_uses_rdi_stack_base () =
  let state = read_int_state [(X86.Register.RDI, 24); (X86.Register.RSI, 99)]
    [(16, 44); (24, 11); (32, 22); (72, 66)] [] [] in
  assert (List.map (builtin_argument state) [0; 1; 6; -1] =
    [[X86.InterpResult.Right 11]; [X86.InterpResult.Right 22];
     [X86.InterpResult.Right 66]; [X86.InterpResult.Right 44]]);
  Printf.printf "X86 readBuiltinArgument reads every index from RDI-based stack cells: OK\n%!"

let test_readBuiltinArgument_wraps_address_and_defaults_rdi () =
  let wrapped = read_int_state [(X86.Register.RDI, -8)] [(0, 42)] [] [] in
  let missing_rdi = read_int_state [] [(0, 7)] [] [] in
  assert (builtin_argument wrapped 1 = [X86.InterpResult.Right 42]);
  assert (builtin_argument missing_rdi 0 = [X86.InterpResult.Right 7]);
  Printf.printf "X86 readBuiltinArgument wraps addresses and defaults absent RDI to zero: OK\n%!"

let test_readBuiltinArgument_reports_missing_cell () =
  let state = read_int_state [(X86.Register.RDI, 24)] [(24, 11)] [] [] in
  assert (builtin_argument state 1 =
    [X86.InterpResult.Left X86.InterpError.StackUnderflow]);
  Printf.printf "X86 readBuiltinArgument reports missing stack cells: OK\n%!"

let test_readBuiltinArgument_recovers_index () =
  let state = read_int_state [(X86.Register.RDI, 24)]
    [(24, 11); (32, 22); (40, 33)] [] [] in
  let actual = Stream.take @@ run q
    (fun index -> ocanren {
      {index == !(Word32.word 0) |
       index == !(Word32.word 1) |
       index == !(Word32.word 2)} &
      X86.readBuiltinArgument !(state) index
        (X86.InterpResult.Right !(Word32.word 22))
    }) (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [1]);
  Printf.printf "X86 readBuiltinArgument recovers a matching stack index: OK\n%!"

let test_builtinArgumentCount_decodes_zero_and_positive () =
  assert (builtin_argument_count (read_int_state [(X86.Register.RSI, 1)] [] [] []) =
    [X86.InterpResult.Right 0]);
  assert (builtin_argument_count (read_int_state [(X86.Register.RSI, 7)] [] [] []) =
    [X86.InterpResult.Right 3]);
  Printf.printf "X86 builtinArgumentCount unboxes zero and positive counts from RSI: OK\n%!"

let test_builtinArgumentCount_rejects_negative_count () =
  let state = read_int_state [(X86.Register.RSI, -3)] [] [] [] in
  assert (builtin_argument_count state =
    [X86.InterpResult.Left
      (X86.InterpError.RuntimeFailure "negative builtin argument count")]);
  Printf.printf "X86 builtinArgumentCount rejects a negative decoded count: OK\n%!"

let test_builtinArgumentCount_rejects_untagged_count () =
  let even = read_int_state [(X86.Register.RSI, 4)] [] [] [] in
  let missing = read_int_state [] [] [] [] in
  let expected = [X86.InterpResult.Left
    (X86.InterpError.RuntimeFailure
      "builtin argument count: expected tagged integer")] in
  assert (builtin_argument_count even = expected);
  assert (builtin_argument_count missing = expected);
  Printf.printf "X86 builtinArgumentCount forwards unbox errors, including absent RSI: OK\n%!"

let test_builtinArgumentCount_recovers_encoded_rsi () =
  let actual = Stream.take @@ run q
    (fun encoded ->
      let state = X86.State.state
        (Std.List.cons (Std.pair (X86.Register.rSI ()) encoded) (logical_map []))
        (X86.Stack.stack (logical_word_map [])) (logical_word_map [])
        (logical_words []) (logical_words [])
        (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_) [])
        (Word32.word 0)
        (X86.Flags.flags (inj false) (inj false) (inj false) (inj false)) in
      X86.builtinArgumentCount state
        (inj (X86.InterpResult.Right (Word32.word 3))))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [7]);
  Printf.printf "X86 builtinArgumentCount recovers tagged RSI from a decoded count: OK\n%!"

let filler_config labels =
  X86.ProgConfig.progConfig (logical_name_map labels) (Word32.word 0)
    (logical_name_map []) (Std.list Fun.id []) (Std.list Fun.id [])

let fill_stack config state = Stream.take @@ run q
  (X86.fillStackFromFiller config state)
  (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))

let filler_state registers cells globals =
  X86.State.state (logical_map registers)
    (X86.Stack.stack (logical_word_map cells)) (logical_word_map globals)
    (logical_words [5]) (logical_words [6])
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_)
      [(7, X86.MemObject.memArray (logical_words [8]))])
    (Word32.word 9)
    (X86.Flags.flags (inj true) (inj false) (inj false) (inj true))

let expected_filler_state registers cells globals =
  let word number = number land 0xffff_ffff in
  X86.State.State
    (List.map (fun (register, value) -> register, word value) registers,
     X86.Stack.Stack (List.map (fun (address, value) -> word address, word value) cells),
     List.map (fun (address, value) -> word address, word value) globals,
     [5], [6], [(7, X86.MemObject.MemArray [8])], 9,
     X86.Flags.Flags (true, false, false, true))

let test_fillStackFromFiller_rejects_negative_count () =
  let state = filler_state [(X86.Register.RCX, -1)] [] [] in
  assert (fill_stack (filler_config []) state =
    [X86.InterpResult.Left
      (X86.InterpError.RuntimeFailure "Repmovsl: negative word count")]);
  Printf.printf "X86 fillStackFromFiller rejects a negative word count: OK\n%!"

let test_fillStackFromFiller_zero_count_preserves_state () =
  let registers = [(X86.Register.RAX, 77); (X86.Register.RCX, 0)] in
  let cells = [(16, 9)] in
  let globals = [(20, 99)] in
  assert (fill_stack (filler_config []) (filler_state registers cells globals) =
    [X86.InterpResult.Right (expected_filler_state registers cells globals)]);
  Printf.printf "X86 fillStackFromFiller leaves the entire state unchanged for zero words: OK\n%!"

let test_fillStackFromFiller_missing_count_defaults_to_zero () =
  let registers = [(X86.Register.RAX, 77); (X86.Register.RSI, 12)] in
  let cells = [(16, 9)] in
  assert (fill_stack (filler_config []) (filler_state registers cells []) =
    [X86.InterpResult.Right (expected_filler_state registers cells [])]);
  Printf.printf "X86 fillStackFromFiller treats absent RCX as zero: OK\n%!"

let test_fillStackFromFiller_rejects_wrong_source_label () =
  let state = filler_state
    [(X86.Register.RCX, 1); (X86.Register.RSI, 12); (X86.Register.RDI, 24)]
    [] [(12, 42)] in
  let expected = [X86.InterpResult.Left
    (X86.InterpError.RuntimeFailure "Repmovsl: expected filler source")] in
  assert (fill_stack (filler_config []) state = expected);
  assert (fill_stack (filler_config [(12, "other")]) state = expected);
  Printf.printf "X86 fillStackFromFiller requires the filler source label: OK\n%!"

let test_fillStackFromFiller_reports_missing_global () =
  let state = filler_state
    [(X86.Register.RCX, 1); (X86.Register.RSI, 12); (X86.Register.RDI, 24)]
    [] [] in
  assert (fill_stack (filler_config [(12, "filler")]) state =
    [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 12)]);
  Printf.printf "X86 fillStackFromFiller reports a missing filler global: OK\n%!"

let test_fillStackFromFiller_fills_words_and_preserves_other_state () =
  let registers =
    [(X86.Register.RAX, 77); (X86.Register.RCX, 3);
     (X86.Register.RSI, 12); (X86.Register.RDI, 24)] in
  let cells = [(16, 9); (24, 1); (32, 2); (48, 4)] in
  let globals = [(12, 42); (20, 99)] in
  assert (fill_stack (filler_config [(12, "filler")])
    (filler_state registers cells globals) =
    [X86.InterpResult.Right (expected_filler_state
      [(X86.Register.RAX, 77); (X86.Register.RCX, 0);
       (X86.Register.RSI, 36); (X86.Register.RDI, 48)]
      [(16, 9); (24, 42); (32, 42); (48, 4); (40, 42)] globals)]);
  Printf.printf "X86 fillStackFromFiller fills three words and preserves other state: OK\n%!"

let test_fillStackFromFiller_wraps_addresses () =
  let registers =
    [(X86.Register.RCX, 2); (X86.Register.RSI, -8); (X86.Register.RDI, -8)] in
  assert (fill_stack (filler_config [(-8, "filler")])
    (filler_state registers [(-8, 1); (24, 2)] [(-8, 55)]) =
    [X86.InterpResult.Right (expected_filler_state
      [(X86.Register.RCX, 0); (X86.Register.RSI, 8); (X86.Register.RDI, 8)]
      [(-8, 55); (24, 2); (0, 55)] [(-8, 55)])]);
  Printf.printf "X86 fillStackFromFiller wraps Word32 addresses: OK\n%!"

let builtin_config config =
  X86.buildConfig (Std.list Fun.id [])
    (logical_byte_map [(4, "A\000ignored"); (6, "boom")])
    (logical_name_map []) (Word32.word 0) (Std.list Fun.id []) config

let builtin_state registers cells inputs outputs memory heap_top =
  X86.State.state (logical_map registers)
    (X86.Stack.stack (logical_word_map cells)) (logical_word_map [])
    (logical_words inputs) (logical_words outputs)
    (Std.list (fun (address, object_) -> Std.pair (Word32.word address) object_) memory)
    (Word32.word heap_top)
    (X86.Flags.flags (inj false) (inj false) (inj false) (inj false))

let expected_builtin_state registers cells inputs outputs memory heap_top =
  X86.State.State (registers, X86.Stack.Stack cells, [], inputs, outputs,
    memory, heap_top, X86.Flags.Flags (false, false, false, false))

let test_writeRax_updates_register () =
  let state = builtin_state [(X86.Register.RDI, 24)] [] [7] [] [] 8 in
  let actual = Stream.take @@ run q
    (X86.writeRax state (Word32.word 5))
    (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn)) in
  assert (actual = [X86.InterpResult.Right
    (expected_builtin_state [(X86.Register.RDI, 24); (X86.Register.RAX, 5)]
      [] [7] [] [] 8)]);
  Printf.printf "X86 writeRax writes the value and preserves other fields: OK\n%!"

let dispatch_builtin name state = Stream.take @@ run q
  (fun result -> ocanren {
    fresh config in
      builtin_config config &
      X86.dispatchBuiltin config !(ProtoStd.ByteString.inj name) state result
  })
  (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))

let test_dispatchBuiltin_read_and_write () =
  let read_state = builtin_state [(X86.Register.RAX, 0)] [] [7] [] [] 8 in
  let write_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 15)] [] [] [3] [] 8 in
  assert (dispatch_builtin "read" read_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 15)] [] [] [] [] 8)]);
  assert (dispatch_builtin "write" write_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 1); (X86.Register.RDI, 15)] [] [] [3; 7] [] 8)]);
  Printf.printf "X86 dispatchBuiltin reads and writes tagged integers: OK\n%!"

let test_dispatchBuiltin_read_without_input () =
  let state = builtin_state [] [] [] [] [] 0 in
  assert (dispatch_builtin "read" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      "read: no input available")]);
  Printf.printf "X86 dispatchBuiltin reports empty input: OK\n%!"

let test_dispatchBuiltin_write_rejects_untagged_argument () =
  let state = builtin_state [(X86.Register.RDI, 2)] [] [] [] [] 8 in
  assert (dispatch_builtin "write" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      "write: expected tagged integer")]);
  Printf.printf "X86 dispatchBuiltin rejects untagged write arguments: OK\n%!"

let test_dispatchBuiltin_length_and_tag () =
  let array = X86.MemObject.memArray (logical_words [11; 13]) in
  let sexp = X86.MemObject.memSexp (Word32.word 13) (logical_words [11; 13]) in
  let length_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2)] [] [] [] [(2, array)] 8 in
  let tag_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2);
     (X86.Register.RSI, 13); (X86.Register.RDX, 5)]
    [] [] [] [(2, sexp)] 8 in
  assert (dispatch_builtin "length" length_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 5); (X86.Register.RDI, 2)]
      [] [] [] [(2, X86.MemObject.MemArray [11; 13])] 8)]);
  assert (dispatch_builtin ".tag" tag_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 3); (X86.Register.RDI, 2);
       (X86.Register.RSI, 13); (X86.Register.RDX, 5)]
      [] [] [] [(2, X86.MemObject.MemSexp (13, [11; 13]))] 8)]);
  Printf.printf "X86 dispatchBuiltin computes length and matches S-expression tags: OK\n%!"

let test_dispatchBuiltin_length_counts_closure_entry () =
  let closure = X86.MemObject.memClosure (Word32.word 12) (logical_words [17; 19]) in
  let state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2)] [] [] [] [(2, closure)] 8 in
  assert (dispatch_builtin "length" state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 7); (X86.Register.RDI, 2)] [] [] []
      [(2, X86.MemObject.MemClosure (12, [17; 19]))] 8)]);
  Printf.printf "X86 dispatchBuiltin counts the closure entry plus its captures: OK\n%!"

let test_dispatchBuiltin_string_allocations () =
  let source = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 24)] [(24, 4)] [] [] [] 8 in
  let rendered = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 24)] [(24, 15)] [] [] [] 8 in
  assert (dispatch_builtin ".string" source =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 8); (X86.Register.RDI, 24)] [(24, 4)] [] []
      [(8, X86.MemObject.MemString "A")] 10)]);
  assert (dispatch_builtin "string" rendered =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 8); (X86.Register.RDI, 24)] [(24, 15)] [] []
      [(8, X86.MemObject.MemString "7")] 10)]);
  Printf.printf "X86 dispatchBuiltin allocates constant and rendered strings: OK\n%!"

let test_dispatchBuiltin_elem () =
  let array = X86.MemObject.memArray (logical_words [11; 17]) in
  let state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2); (X86.Register.RSI, 3)]
    [] [] [] [(2, array)] 8 in
  assert (dispatch_builtin ".elem" state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 17); (X86.Register.RDI, 2); (X86.Register.RSI, 3)]
      [] [] [] [(2, X86.MemObject.MemArray [11; 17])] 8)]);
  Printf.printf "X86 dispatchBuiltin reads an indexed array element: OK\n%!"

let test_dispatchBuiltin_elem_other_objects () =
  let cases =
    [X86.MemObject.memSexp (Word32.word 13) (logical_words [11; 17]),
      X86.MemObject.MemSexp (13, [11; 17]), 17;
     X86.MemObject.memClosure (Word32.word 12) (logical_words [17]),
      X86.MemObject.MemClosure (12, [17]), 17;
     X86.MemObject.memString (ProtoStd.ByteString.inj "AB"),
      X86.MemObject.MemString "AB", 133] in
  let actual = List.map (fun (object_, _, _) ->
    dispatch_builtin ".elem" (builtin_state
      [(X86.Register.RAX, 0); (X86.Register.RDI, 2); (X86.Register.RSI, 3)]
      [] [] [] [(2, object_)] 8)) cases in
  let expected = List.map (fun (_, object_, element) ->
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, element); (X86.Register.RDI, 2);
       (X86.Register.RSI, 3)] [] [] [] [(2, object_)] 8)]) cases in
  assert (actual = expected);
  Printf.printf "X86 dispatchBuiltin reads S-expression, closure and string elements: OK\n%!"

let test_dispatchBuiltin_elem_reports_past_end_index () =
  let array = X86.MemObject.memArray (logical_words [11; 17]) in
  let state = builtin_state
    [(X86.Register.RDI, 2); (X86.Register.RSI, 5)]
    [] [] [] [(2, array)] 8 in
  assert (dispatch_builtin ".elem" state =
    [X86.InterpResult.Left (X86.InterpError.InvalidElement (2, 2))]);
  Printf.printf "X86 dispatchBuiltin reports an out-of-range element index: OK\n%!"

let test_dispatchBuiltin_sexp_array_closure () =
  let sexp_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 24); (X86.Register.RSI, 5)]
    [(24, 15); (32, 13)] [] [] [] 8 in
  let array_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 24); (X86.Register.RSI, 5)]
    [(24, 11); (32, 13)] [] [] [] 8 in
  let closure_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 24); (X86.Register.RSI, 3)]
    [(24, 12); (32, 13)] [] [] [] 8 in
  let actual = List.map (fun (name, state) -> dispatch_builtin name state)
    [".sexp", sexp_state; ".array", array_state; ".closure", closure_state] in
  let expected =
    [[X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 8); (X86.Register.RDI, 24); (X86.Register.RSI, 5)]
      [(24, 15); (32, 13)] [] []
      [(8, X86.MemObject.MemSexp (13, [15]))] 10)];
     [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 8); (X86.Register.RDI, 24); (X86.Register.RSI, 5)]
      [(24, 11); (32, 13)] [] []
      [(8, X86.MemObject.MemArray [11; 13])] 10)];
     [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 8); (X86.Register.RDI, 24); (X86.Register.RSI, 3)]
      [(24, 12); (32, 13)] [] []
      [(8, X86.MemObject.MemClosure (12, [13]))] 10)]] in
  assert (actual = expected);
  Printf.printf "X86 dispatchBuiltin allocates S-expressions, arrays and closures: OK\n%!"

let test_dispatchBuiltin_sexp_and_closure_need_required_arguments () =
  let state = builtin_state [(X86.Register.RDI, 24); (X86.Register.RSI, 1)]
    [] [] [] [] 8 in
  assert (dispatch_builtin ".sexp" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      ".sexp: missing tag")]);
  assert (dispatch_builtin ".closure" state =
    [X86.InterpResult.Left X86.InterpError.StackUnderflow]);
  Printf.printf "X86 dispatchBuiltin requires a tag and a closure code address: OK\n%!"

let test_dispatchBuiltin_allocates_empty_array_and_closure () =
  let array_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 24); (X86.Register.RSI, 1)]
    [] [] [] [] 8 in
  let closure_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 24); (X86.Register.RSI, 1)]
    [(24, 12)] [] [] [] 8 in
  assert (dispatch_builtin ".array" array_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 8); (X86.Register.RDI, 24); (X86.Register.RSI, 1)]
      [] [] [] [(8, X86.MemObject.MemArray [])] 10)]);
  assert (dispatch_builtin ".closure" closure_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 8); (X86.Register.RDI, 24); (X86.Register.RSI, 1)]
      [(24, 12)] [] [] [(8, X86.MemObject.MemClosure (12, []))] 10)]);
  Printf.printf "X86 dispatchBuiltin allocates an empty array and closure without captures: OK\n%!"

let test_dispatchBuiltin_array_and_string_patterns () =
  let array = X86.MemObject.memArray (logical_words [11; 13]) in
  let array_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2); (X86.Register.RSI, 5)]
    [] [] [] [(2, array)] 8 in
  let string = X86.MemObject.memString (ProtoStd.ByteString.inj "yes") in
  let string_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2); (X86.Register.RSI, 4)]
    [] [] [] [(2, string); (4, string)] 8 in
  assert (dispatch_builtin ".array_patt" array_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 3); (X86.Register.RDI, 2); (X86.Register.RSI, 5)]
      [] [] [] [(2, X86.MemObject.MemArray [11; 13])] 8)]);
  assert (dispatch_builtin ".string_patt" string_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 3); (X86.Register.RDI, 2); (X86.Register.RSI, 4)]
      [] [] [] [(2, X86.MemObject.MemString "yes");
                (4, X86.MemObject.MemString "yes")] 8)]);
  Printf.printf "X86 dispatchBuiltin matches array length and string contents: OK\n%!"

let test_dispatchBuiltin_boxed_and_unboxed_patterns () =
  let boxed = builtin_state [(X86.Register.RAX, 0); (X86.Register.RDI, 2)]
    [] [] [] [] 8 in
  let unboxed = builtin_state [(X86.Register.RAX, 0); (X86.Register.RDI, 3)]
    [] [] [] [] 8 in
  assert (dispatch_builtin ".boxed_patt" boxed =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 3); (X86.Register.RDI, 2)] [] [] [] [] 8)]);
  assert (dispatch_builtin ".unboxed_patt" unboxed =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 3); (X86.Register.RDI, 3)] [] [] [] [] 8)]);
  Printf.printf "X86 dispatchBuiltin matches even and odd values: OK\n%!"

let test_dispatchBuiltin_object_type_patterns () =
  let cases =
    [".array_tag_patt", X86.MemObject.memArray (logical_words [11]),
      X86.MemObject.MemArray [11];
     ".string_tag_patt", X86.MemObject.memString (ProtoStd.ByteString.inj "a"),
      X86.MemObject.MemString "a";
     ".sexp_tag_patt", X86.MemObject.memSexp (Word32.word 13) (logical_words []),
      X86.MemObject.MemSexp (13, []);
     ".closure_tag_patt", X86.MemObject.memClosure (Word32.word 12) (logical_words []),
      X86.MemObject.MemClosure (12, [])] in
  let actual = List.map (fun (name, object_, _) ->
    dispatch_builtin name (builtin_state
      [(X86.Register.RAX, 0); (X86.Register.RDI, 2)] [] [] [] [(2, object_)] 8)) cases in
  let expected = List.map (fun (_, _, object_) ->
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 3); (X86.Register.RDI, 2)]
      [] [] [] [(2, object_)] 8)]) cases in
  assert (actual = expected);
  Printf.printf "X86 dispatchBuiltin recognizes all four object types: OK\n%!"

let test_dispatchBuiltin_sta_array () =
  let array = X86.MemObject.memArray (logical_words [11; 13]) in
  let state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2);
     (X86.Register.RSI, 3); (X86.Register.RDX, 17)]
    [] [] [] [(2, array)] 8 in
  assert (dispatch_builtin ".sta" state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 17); (X86.Register.RDI, 2);
       (X86.Register.RSI, 3); (X86.Register.RDX, 17)]
      [] [] [] [(2, X86.MemObject.MemArray [11; 17])] 8)]);
  Printf.printf "X86 dispatchBuiltin stores an indexed array element: OK\n%!"

let test_dispatchBuiltin_sta_sexp_and_string () =
  let sexp = X86.MemObject.memSexp (Word32.word 13) (logical_words [11; 13]) in
  let string = X86.MemObject.memString (ProtoStd.ByteString.inj "AB") in
  let registers =
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2);
     (X86.Register.RSI, 3); (X86.Register.RDX, 135)] in
  let expected_registers =
    [(X86.Register.RAX, 135); (X86.Register.RDI, 2);
     (X86.Register.RSI, 3); (X86.Register.RDX, 135)] in
  let actual = List.map (fun object_ ->
    dispatch_builtin ".sta" (builtin_state registers [] [] [] [(2, object_)] 8))
    [sexp; string] in
  let expected = List.map (fun object_ ->
    [X86.InterpResult.Right (expected_builtin_state expected_registers
      [] [] [] [(2, object_)] 8)])
    [X86.MemObject.MemSexp (13, [11; 135]); X86.MemObject.MemString "AC"] in
  assert (actual = expected);
  Printf.printf "X86 dispatchBuiltin writes S-expression and string elements: OK\n%!"

let test_dispatchBuiltin_sta_rejects_closure () =
  let closure = X86.MemObject.memClosure (Word32.word 12) (logical_words []) in
  let state = builtin_state
    [(X86.Register.RDI, 2); (X86.Register.RSI, 1); (X86.Register.RDX, 3)]
    [] [] [] [(2, closure)] 8 in
  assert (dispatch_builtin ".sta" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      ".sta: expected array, S-expression or string")]);
  Printf.printf "X86 dispatchBuiltin rejects writes into closures: OK\n%!"

let test_dispatchBuiltin_sta_reports_past_end_index () =
  let array = X86.MemObject.memArray (logical_words [11; 13]) in
  let state = builtin_state
    [(X86.Register.RDI, 2); (X86.Register.RSI, 5); (X86.Register.RDX, 17)]
    [] [] [] [(2, array)] 8 in
  assert (dispatch_builtin ".sta" state =
    [X86.InterpResult.Left (X86.InterpError.InvalidElement (2, 2))]);
  Printf.printf "X86 dispatchBuiltin rejects an out-of-range store index: OK\n%!"

let test_dispatchBuiltin_failure_from_heap () =
  let message = X86.MemObject.memString (ProtoStd.ByteString.inj "heap error") in
  let state = builtin_state [(X86.Register.RDI, 2)] [] [] []
    [(2, message)] 8 in
  assert (dispatch_builtin "failure" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure "heap error")]);
  Printf.printf "X86 dispatchBuiltin reads failure messages from heap strings: OK\n%!"

let test_dispatchBuiltin_failure_rejects_nonstring_heap_object () =
  let object_ = X86.MemObject.memArray (logical_words []) in
  let state = builtin_state [(X86.Register.RDI, 2)] [] [] []
    [(2, object_)] 8 in
  assert (dispatch_builtin "failure" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      "failure: expected message string")]);
  Printf.printf "X86 dispatchBuiltin rejects nonstring failure messages: OK\n%!"

let test_dispatchBuiltin_string_pattern_rejects_nonstring () =
  let pattern = X86.MemObject.memArray (logical_words []) in
  let state = builtin_state
    [(X86.Register.RDI, 3); (X86.Register.RSI, 2)] [] [] []
    [(2, pattern)] 8 in
  assert (dispatch_builtin ".string_patt" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      ".string_patt: expected string pattern")]);
  Printf.printf "X86 dispatchBuiltin rejects nonstring patterns before matching values: OK\n%!"

let test_dispatchBuiltin_failure_and_noops () =
  let state = builtin_state [(X86.Register.RDI, 6)] [] [] [] [] 8 in
  let no_op = builtin_state [] [] [] [] [] 8 in
  assert (dispatch_builtin "failure" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure "boom")]);
  assert (List.map (fun name -> dispatch_builtin name no_op)
    ["__gc_init"; "set_args"; "Lbinoperror"; "Lbinoperror2"] =
    List.init 4 (fun _ -> [X86.InterpResult.Right
      (expected_builtin_state [] [] [] [] [] 8)]));
  Printf.printf "X86 dispatchBuiltin propagates failure and preserves no-op states: OK\n%!"

let test_dispatchBuiltin_match_failure_and_unknown () =
  let state = builtin_state [] [] [] [] [] 8 in
  assert (dispatch_builtin ".match_failure" state =
    [X86.InterpResult.Left X86.InterpError.MatchFailure]);
  assert (dispatch_builtin "not-a-builtin" state =
    [X86.InterpResult.Left (X86.InterpError.UnknownBuiltin "not-a-builtin")]);
  Printf.printf "X86 dispatchBuiltin distinguishes match failure and unknown names: OK\n%!"

let test_dispatchBuiltin_tag_checks_inputs_before_odd_value () =
  let state = builtin_state
    [(X86.Register.RDI, 3); (X86.Register.RSI, 2); (X86.Register.RDX, 4)]
    [] [] [] [] 8 in
  assert (dispatch_builtin ".tag" state =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      ".tag field count: expected tagged integer")]);
  Printf.printf "X86 dispatchBuiltin checks tag field count before odd-value match: OK\n%!"

let test_dispatchBuiltin_tag_and_array_pattern_mismatches () =
  let array = X86.MemObject.memArray (logical_words [11]) in
  let tag_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 3);
     (X86.Register.RSI, 13); (X86.Register.RDX, 1)] [] [] [] [] 8 in
  let array_state = builtin_state
    [(X86.Register.RAX, 0); (X86.Register.RDI, 2);
     (X86.Register.RSI, 5)] [] [] [] [(2, array)] 8 in
  assert (dispatch_builtin ".tag" tag_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 1); (X86.Register.RDI, 3);
       (X86.Register.RSI, 13); (X86.Register.RDX, 1)] [] [] [] [] 8)]);
  assert (dispatch_builtin ".array_patt" array_state =
    [X86.InterpResult.Right (expected_builtin_state
      [(X86.Register.RAX, 1); (X86.Register.RDI, 2);
       (X86.Register.RSI, 5)] [] [] []
      [(2, X86.MemObject.MemArray [11])] 8)]);
  Printf.printf "X86 dispatchBuiltin returns boxed false for pattern mismatches: OK\n%!"

let test_dispatchBuiltin_recovers_builtin_name () =
  let state = builtin_state [(X86.Register.RAX, 0)] [] [7] [] [] 8 in
  let updated = builtin_state [(X86.Register.RAX, 15)] [] [] [] [] 8 in
  let actual = Stream.take @@ run q
    (fun name -> ocanren {
      fresh config in
      {name == !(ProtoStd.ByteString.inj "read") | name == !(ProtoStd.ByteString.inj "write")} &
      builtin_config config &
      X86.dispatchBuiltin config name state
        (X86.InterpResult.Right updated)
    })
    (fun answer -> answer#reify ProtoStd.ByteString.prj_exn) in
  assert (actual = ["read"]);
  Printf.printf "X86 dispatchBuiltin recovers the builtin name from state transition: OK\n%!"

let jump_config labels offsets config =
  X86.buildConfig (Std.list Fun.id []) (logical_byte_map [])
    (logical_name_map labels) (Word32.word 0)
    (Std.list (fun (address, instructions) ->
      Std.pair (Word32.word address) instructions) offsets) config

let jump_to_address labels offsets state address = Stream.take @@ run q
  (fun result -> ocanren {
    fresh config in
      jump_config labels offsets config &
      X86.jumpToAddress config state !(Word32.word address) result
  })
  (fun answer -> answer#reify (X86.InterpResult.prj_exn
    (Std.Pair.prj_exn X86.State.prj_exn
      (Std.List.prj_exn X86.ExtInst.prj_exn))))

let test_jumpToAddress_direct_preserves_state () =
  let state = builtin_state [(X86.Register.RSP, 24)] [(24, 9)] [7] [] [] 8 in
  let expected = expected_builtin_state
    [(X86.Register.RSP, 24)] [(24, 9)] [7] [] [] 8 in
  assert (jump_to_address [(3, "userFunction")]
    [(3, program_fixture)] state 3 =
    [X86.InterpResult.Right (expected, expected_program)]);
  Printf.printf "X86 jumpToAddress preserves state at an ordinary label: OK\n%!"

let test_jumpToAddress_direct_reports_missing_target () =
  let state = builtin_state [] [] [] [] [] 8 in
  assert (jump_to_address [] [] state 4 =
    [X86.InterpResult.Left (X86.InterpError.UnknownLabel 4)]);
  Printf.printf "X86 jumpToAddress reports a missing ordinary target: OK\n%!"

let test_jumpToAddress_builtin_returns_to_caller () =
  let state = builtin_state
    [(X86.Register.RSP, 24); (X86.Register.RAX, 0)] [(24, 9)] [7] [] [] 8 in
  let expected = expected_builtin_state
    [(X86.Register.RSP, 32); (X86.Register.RAX, 15)] [] [] [] [] 8 in
  assert (jump_to_address [(100, "Lread")] [(9, program_fixture)]
    state 100 = [X86.InterpResult.Right (expected, expected_program)]);
  Printf.printf "X86 jumpToAddress runs a builtin and resumes the caller: OK\n%!"

let test_jumpToAddress_builtin_preserves_dispatch_error () =
  let state = builtin_state [(X86.Register.RSP, 24)] [] [] [] [] 8 in
  assert (jump_to_address [(100, "Lread")] [] state 100 =
    [X86.InterpResult.Left (X86.InterpError.RuntimeFailure
      "read: no input available")]);
  Printf.printf "X86 jumpToAddress reports builtin errors before popping: OK\n%!"

let test_jumpToAddress_builtin_reports_stack_underflow () =
  let state = builtin_state [(X86.Register.RSP, 24)] [] [7] [] [] 8 in
  assert (jump_to_address [(100, "Lread")] [] state 100 =
    [X86.InterpResult.Left X86.InterpError.StackUnderflow]);
  Printf.printf "X86 jumpToAddress reports a missing return address: OK\n%!"

let test_jumpToAddress_builtin_reports_missing_continuation () =
  let state = builtin_state [(X86.Register.RSP, 24)] [(24, 9)] [7] [] [] 8 in
  assert (jump_to_address [(100, "Lread")] [] state 100 =
    [X86.InterpResult.Left (X86.InterpError.UnknownLabel 9)]);
  Printf.printf "X86 jumpToAddress reports an unknown return address: OK\n%!"

let test_jumpToAddress_recovers_ordinary_targets () =
  let state = builtin_state [] [] [] [] [] 8 in
  let offsets = [(3, program_fixture); (5, program_fixture)] in
  let setup config = jump_config [] offsets config in
  let actual = Stream.take @@ run q
    (fun address -> ocanren {
      fresh config, callerState, instructions in
        setup config &
        X86.jumpToAddress config state address
          (X86.InterpResult.Right (Std.pair callerState instructions)) &
        instructions == !(program_fixture)
    })
    (fun answer -> answer#reify word_prj_exn) in
  assert (List.sort Stdlib.compare actual = [3; 5]);
  Printf.printf "X86 jumpToAddress recovers ordinary targets from a continuation: OK\n%!"

let step_fixture ?(registers = []) ?(cells = []) ?(globals = [(12, 42)])
    ?(inputs = [7]) ?(outputs = [6])
    ?(flags = X86.Flags.Flags (true, false, true, true)) () =
  let X86.Flags.Flags (zero, sign, overflow, carry) = flags in
  let logical = X86.State.state (logical_map registers)
    (X86.Stack.stack (logical_word_map cells)) (logical_word_map globals)
    (logical_words inputs) (logical_words outputs) (Std.List.nil ()) (Word32.word 8)
    (X86.Flags.flags (inj zero) (inj sign) (inj overflow) (inj carry)) in
  let expected = X86.State.State (registers, X86.Stack.Stack cells, globals,
    inputs, outputs, [], 8, flags) in
  logical, expected

let step_tail = Std.list Fun.id
  [X86.ExtInst.extInst (X86.Instr.dec (X86.Opnd.r (X86.Register.r10 ())))
     (Std.Option.some (Std.pair (Word32.word 90) (inj "next")));
   X86.ExtInst.extInst (X86.Instr.ret ()) (Std.Option.none ())]

let expected_step_tail =
  [X86.Instr.Dec (X86.Opnd.R X86.Register.R10), Some (90, "next"); X86.Instr.Ret, None]

let step_target = Std.list Fun.id
  [X86.ExtInst.extInst (X86.Instr.cltd ()) (Std.Option.none ())]

let expected_step_target = [X86.Instr.Cltd, None]

let step_instructions instruction =
  Std.List.cons (X86.ExtInst.extInst instruction
    (Std.Option.some (Std.pair (Word32.word 80) (inj "current")))) step_tail

let step_config instruction =
  X86.ProgConfig.progConfig (logical_name_map [(100, "Lread"); (12, "filler")])
    (Word32.word 0) (logical_byte_map [])
    (Std.List.cons (X86.ExtInst.extInst (X86.Instr.ret ()) (Std.Option.none ()))
      (step_instructions instruction))
    (Std.list (fun (address, rest) -> Std.pair (Word32.word address) rest)
      [(3, step_target); (2, step_tail); (9, Std.List.nil ())])

let check_step description instruction (state, _) expected =
  let actual = Stream.take @@ run q
    (X86.step (step_config instruction) state (step_instructions instruction))
    (fun answer -> answer#reify (X86.InterpResult.prj_exn
      (Std.Pair.prj_exn X86.State.prj_exn (Std.List.prj_exn X86.ExtInst.prj_exn)))) in
  if actual <> [expected] then
    Printf.printf "X86 step %s: unexpected %s\n%!" description
      (show(list) (show(X86.InterpResult.t)
        (show(Std.Pair.t) (show(X86.State.t)) (show(list) (show(X86.ExtInst.t))))) actual);
  assert (actual = [expected]);
  Printf.printf "X86 step %s: OK\n%!" description

let test_step_data_and_arithmetic () =
  let open X86.Register in
  let register value = X86.Opnd.r (inj value) in
  let literal value = X86.Opnd.l (Word32.word value) in
  let unchanged = X86.Flags.Flags (true, false, true, true) in
  let positive = X86.Flags.Flags (false, false, false, false) in
  let zero = X86.Flags.Flags (true, false, false, false) in
  List.iter (fun (name, instruction, before, after, flags) ->
    check_step name instruction (step_fixture ~registers:before ())
      (X86.InterpResult.Right (snd (step_fixture ~registers:after ~flags ()), expected_step_tail)))
    [("Mov reads first operand and writes second", X86.Instr.mov (literal 42) (register RAX),
      [(RAX, 9)], [(RAX, 42)], unchanged);
     ("Lea computes frame slot address", X86.Instr.lea (X86.Opnd.s (Word32.word 1)) (register RAX),
      [(RBP, 64); (RAX, 9)], [(RBP, 64); (RAX, 48)], unchanged);
     ("Binop addition preserves flags", X86.Instr.binop (ProtoStd.ByteString.inj "+") (literal 3) (register RAX),
      [(RAX, 10)], [(RAX, 13)], unchanged);
     ("Binop subtraction computes destination minus source", X86.Instr.binop (ProtoStd.ByteString.inj "-") (literal 3) (register RAX),
      [(RAX, 10)], [(RAX, 7)], unchanged);
     ("Binop multiplication", X86.Instr.binop (ProtoStd.ByteString.inj "*") (literal 3) (register RAX),
      [(RAX, 10)], [(RAX, 30)], unchanged);
     ("Binop and updates flags", X86.Instr.binop (ProtoStd.ByteString.inj "&&") (literal 3) (register RAX),
      [(RAX, 10)], [(RAX, 2)], positive);
     ("Binop or updates flags", X86.Instr.binop (ProtoStd.ByteString.inj "!!") (literal 3) (register RAX),
      [(RAX, 10)], [(RAX, 11)], positive);
     ("Binop xor sets zero", X86.Instr.binop (ProtoStd.ByteString.inj "^") (literal 10) (register RAX),
      [(RAX, 10)], [(RAX, 0)], zero);
     ("cmp updates flags without writing destination", X86.Instr.binop (ProtoStd.ByteString.inj "cmp") (literal 11) (register RAX),
      [(RAX, 10)], [(RAX, 10)], X86.Flags.Flags (false, true, false, true));
     ("test updates flags without writing destination", X86.Instr.binop (ProtoStd.ByteString.inj "test") (literal 1) (register RAX),
      [(RAX, 10)], [(RAX, 10)], zero);
     ("IDiv stores quotient and remainder", X86.Instr.iDiv (literal 3),
      [(RAX, 20); (RDX, 0)], [(RAX, 6); (RDX, 2)], unchanged);
     ("Cltd sign extends negative RAX", X86.Instr.cltd (),
      [(RAX, 0xffff_fffe); (RDX, 17)], [(RAX, 0xffff_fffe); (RDX, 0xffff_ffff)], unchanged);
     ("Cltd clears RDX for nonnegative RAX", X86.Instr.cltd (),
      [(RAX, 17); (RDX, 0xffff_ffff)], [(RAX, 17); (RDX, 0)], unchanged);
     ("Set replaces only low byte", X86.Instr.set (inj "e") (inj RAX),
      [(RAX, 0x1234)], [(RAX, 0x1201)], unchanged);
     ("Set false clears only low byte", X86.Instr.set (inj "ne") (inj RAX),
      [(RAX, 0x1234)], [(RAX, 0x1200)], unchanged);
     ("Dec wraps zero", X86.Instr.dec (register RAX),
      [(RAX, 0)], [(RAX, 0xffff_ffff)], unchanged);
     ("Or1 sets low bit and flags", X86.Instr.or1 (register RAX),
      [(RAX, 8)], [(RAX, 9)], positive);
     ("Sal1 discards high bit", X86.Instr.sal1 (register RAX),
      [(RAX, 0x8000_0001)], [(RAX, 2)], unchanged);
     ("Sar1 retains sign", X86.Instr.sar1 (register RAX),
      [(RAX, 0xffff_fffd)], [(RAX, 0xffff_fffe)], unchanged)]

let test_step_memory_and_stack () =
  let open X86.Register in
  List.iter (fun (name, instruction, before, after) ->
    check_step name instruction before (X86.InterpResult.Right (snd after, expected_step_tail)))
    [("Mov stores into global", X86.Instr.mov (X86.Opnd.l (Word32.word 55)) (X86.Opnd.irip (Word32.word 12)),
       step_fixture (), step_fixture ~globals:[(12, 55)] ());
     ("Push decrements RSP and stores value", X86.Instr.push (X86.Opnd.l (Word32.word 55)),
       step_fixture ~registers:[(RSP, 24)] ~cells:[(32, 99)] (),
       step_fixture ~registers:[(RSP, 16)] ~cells:[(32, 99); (16, 55)] ());
     ("Pop reads then removes stack cell", X86.Instr.pop (X86.Opnd.r (inj RAX)),
       step_fixture ~registers:[(RSP, 24); (RAX, 1)] ~cells:[(24, 55); (32, 99)] (),
       step_fixture ~registers:[(RSP, 32); (RAX, 55)] ~cells:[(32, 99)] ());
     ("Repmovsl fills words and advances registers", X86.Instr.repmovsl (),
       step_fixture ~registers:[(RCX, 2); (RSI, 12); (RDI, 24)] ~cells:[(24, 0); (40, 99)] (),
       step_fixture ~registers:[(RCX, 0); (RSI, 28); (RDI, 40)] ~cells:[(24, 42); (40, 99); (32, 42)] ())]

let test_step_control_flow () =
  let open X86.Register in
  List.iter (fun (name, instruction, before, after, rest) ->
    check_step name instruction before (X86.InterpResult.Right (snd after, rest)))
    [("Call pushes offset derived from program and suffix lengths", X86.Instr.call (Word32.word 3),
       step_fixture ~registers:[(RSP, 24)] (),
       step_fixture ~registers:[(RSP, 16)] ~cells:[(16, 2)] (), expected_step_target);
     ("CallI resolves ordinary target and pushes return offset", X86.Instr.callI (X86.Opnd.r (inj RAX)),
       step_fixture ~registers:[(RSP, 24); (RAX, 3)] (),
       step_fixture ~registers:[(RSP, 16); (RAX, 3)] ~cells:[(16, 2)] (), expected_step_target);
     ("CallI builtin does not push a return offset", X86.Instr.callI (X86.Opnd.l (Word32.word 100)),
       step_fixture ~registers:[(RSP, 24); (RAX, 0)] (),
       step_fixture ~registers:[(RSP, 24); (RAX, 15)] ~inputs:[] (), expected_step_tail);
     ("Builtin read consumes input", X86.Instr.builtin (ProtoStd.ByteString.inj "read"),
       step_fixture ~registers:[(RAX, 0)] (),
       step_fixture ~registers:[(RAX, 15)] ~inputs:[] (), expected_step_tail);
     ("Ret pops return offset and selects continuation", X86.Instr.ret (),
       step_fixture ~registers:[(RSP, 24)] ~cells:[(24, 3)] (),
       step_fixture ~registers:[(RSP, 32)] (), expected_step_target);
     ("CJmp taken selects target", X86.Instr.cJmp (inj "e") (Word32.word 3),
       step_fixture (), step_fixture (), expected_step_target);
     ("CJmp not taken ignores missing target", X86.Instr.cJmp (inj "ne") (Word32.word 88),
       step_fixture (), step_fixture (), expected_step_tail);
     ("Jmp selects target", X86.Instr.jmp (Word32.word 3),
       step_fixture (), step_fixture (), expected_step_target);
     ("JmpI selects indirect target", X86.Instr.jmpI (X86.Opnd.r (inj RAX)),
       step_fixture ~registers:[(RAX, 3)] (), step_fixture ~registers:[(RAX, 3)] (), expected_step_target);
     ("Jmp builtin runs and returns through stack", X86.Instr.jmp (Word32.word 100),
       step_fixture ~registers:[(RSP, 24); (RAX, 0)] ~cells:[(24, 3)] (),
       step_fixture ~registers:[(RSP, 32); (RAX, 15)] ~inputs:[] (), expected_step_target)]

let test_step_errors () =
  let open X86.Register in
  List.iter (fun (name, instruction, before, error) ->
    check_step name instruction before (X86.InterpResult.Left error))
    [("Mov rejects literal destination", X86.Instr.mov (X86.Opnd.l (Word32.word 1)) (X86.Opnd.l (Word32.word 2)),
       step_fixture (), X86.InterpError.WriteToLiteral);
     ("Mov forwards missing global read", X86.Instr.mov (X86.Opnd.irip (Word32.word 88)) (X86.Opnd.l (Word32.word 2)),
       step_fixture (), X86.InterpError.InvalidMemoryAddress 88);
     ("IDiv rejects zero divisor", X86.Instr.iDiv (X86.Opnd.l (Word32.word 0)),
       step_fixture ~registers:[(RAX, 20); (RDX, 0)] (), X86.InterpError.DivisionByZero);
     ("IDiv rejects quotient overflow", X86.Instr.iDiv (X86.Opnd.l (Word32.word 1)),
       step_fixture ~registers:[(RAX, 0); (RDX, 1)] (), X86.InterpError.DivisionOverflow);
     ("Binop includes unknown operator in error", X86.Instr.binop (ProtoStd.ByteString.inj "???")
        (X86.Opnd.l (Word32.word 1)) (X86.Opnd.r (inj RAX)),
       step_fixture ~registers:[(RAX, 2)] (), X86.InterpError.UnknownBuiltin "binop ???");
     ("Binop read error precedes unknown operator", X86.Instr.binop (ProtoStd.ByteString.inj "???")
        (X86.Opnd.irip (Word32.word 88)) (X86.Opnd.r (inj RAX)),
       step_fixture ~registers:[(RAX, 2)] (), X86.InterpError.InvalidMemoryAddress 88);
     ("Pop reports stack underflow before destination error", X86.Instr.pop (X86.Opnd.l (Word32.word 2)),
       step_fixture ~registers:[(RSP, 24)] (), X86.InterpError.StackUnderflow);
     ("Call rejects missing target", X86.Instr.call (Word32.word 88),
       step_fixture (), X86.InterpError.UnknownLabel 88);
     ("Ret forwards missing continuation", X86.Instr.ret (),
       step_fixture ~registers:[(RSP, 24)] ~cells:[(24, 88)] (), X86.InterpError.UnknownLabel 88);
     ("Builtin forwards dispatch error", X86.Instr.builtin (ProtoStd.ByteString.inj "read"),
       step_fixture ~inputs:[] (), X86.InterpError.RuntimeFailure "read: no input available")]

let test_step_empty_instructions () =
  let instruction = X86.Instr.ret () in
  let state, _ = step_fixture () in
  let actual = Stream.take @@ run q
    (X86.step (step_config instruction) state (Std.List.nil ()))
    (fun answer -> answer#reify (X86.InterpResult.prj_exn
      (Std.Pair.prj_exn X86.State.prj_exn (Std.List.prj_exn X86.ExtInst.prj_exn)))) in
  assert (actual = [X86.InterpResult.Left (X86.InterpError.InvalidMemoryAddress 0xffff_ffff)]);
  Printf.printf "X86 step rejects an empty instruction list: OK\n%!"

let test_step_recovers_mov_literal () =
  let state, _ = step_fixture ~registers:[(X86.Register.RAX, 9)] () in
  let updated, _ = step_fixture ~registers:[(X86.Register.RAX, 42)] () in
  let actual = Stream.take @@ run q
    (fun number ->
      let instruction = X86.Instr.mov (X86.Opnd.l number) (X86.Opnd.r (X86.Register.rAX ())) in
      X86.step (step_config instruction) state (step_instructions instruction)
        (inj (X86.InterpResult.Right (Std.pair updated step_tail))))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [42]);
  Printf.printf "X86 step recovers Mov literal from final state: OK\n%!"

let run_interp_config program offsets =
  X86.ProgConfig.progConfig (logical_name_map []) (Word32.word 0)
    (logical_byte_map []) program offsets

let test_runInterp_empty_program () =
  let state, expected = step_fixture ~registers:[(X86.Register.RAX, 7)] () in
  let machine = X86.Machine.machine (Std.List.nil ()) state in
  let actual = Stream.take @@ run q
    (X86.runInterp (run_interp_config (Std.List.nil ()) (Std.List.nil ())) machine)
    (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn)) in
  assert (actual = [X86.InterpResult.Right expected]);
  Printf.printf "X86 runInterp returns the initial state for an empty program: OK\n%!"

let test_runInterp_executes_successive_instructions () =
  let open X86.Register in
  let state, _ = step_fixture ~registers:[(RAX, 3)] () in
  let _, expected = step_fixture ~registers:[(RAX, 9)] () in
  let instructions = Std.list Fun.id
    [X86.ExtInst.extInst
       (X86.Instr.mov (X86.Opnd.l (Word32.word 5)) (X86.Opnd.r (inj RAX)))
       (Std.Option.none ());
     X86.ExtInst.extInst
       (X86.Instr.binop (ProtoStd.ByteString.inj "+")
          (X86.Opnd.l (Word32.word 4)) (X86.Opnd.r (inj RAX)))
       (Std.Option.none ())] in
  let machine = X86.Machine.machine instructions state in
  let actual = Stream.take @@ run q
    (X86.runInterp (run_interp_config instructions (Std.List.nil ())) machine)
    (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn)) in
  assert (actual = [X86.InterpResult.Right expected]);
  Printf.printf "X86 runInterp executes successive instructions: OK\n%!"

let test_runInterp_stops_at_error () =
  let state, _ = step_fixture ~registers:[(X86.Register.RAX, 3)] () in
  let instructions = Std.list Fun.id
    [X86.ExtInst.extInst
       (X86.Instr.mov (X86.Opnd.l (Word32.word 5))
          (X86.Opnd.r (X86.Register.rAX ()))) (Std.Option.none ());
     X86.ExtInst.extInst
       (X86.Instr.mov (X86.Opnd.l (Word32.word 1))
          (X86.Opnd.l (Word32.word 2))) (Std.Option.none ())] in
  let machine = X86.Machine.machine instructions state in
  let actual = Stream.take @@ run q
    (X86.runInterp (run_interp_config instructions (Std.List.nil ())) machine)
    (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn)) in
  assert (actual = [X86.InterpResult.Left X86.InterpError.WriteToLiteral]);
  Printf.printf "X86 runInterp propagates an error from a later instruction: OK\n%!"

let test_runInterp_follows_jump_target () =
  let state, _ = step_fixture ~registers:[(X86.Register.RAX, 3)] () in
  let _, expected = step_fixture ~registers:[(X86.Register.RAX, 17)] () in
  let target = Std.list Fun.id
    [X86.ExtInst.extInst
       (X86.Instr.mov (X86.Opnd.l (Word32.word 17))
          (X86.Opnd.r (X86.Register.rAX ()))) (Std.Option.none ())] in
  let instructions = Std.list Fun.id
    [X86.ExtInst.extInst (X86.Instr.jmp (Word32.word 3)) (Std.Option.none ());
     X86.ExtInst.extInst
       (X86.Instr.mov (X86.Opnd.l (Word32.word 99))
          (X86.Opnd.r (X86.Register.rAX ()))) (Std.Option.none ())] in
  let offsets = Std.list (fun (address, rest) -> Std.pair (Word32.word address) rest)
    [(3, target)] in
  let machine = X86.Machine.machine instructions state in
  let actual = Stream.take @@ run q
    (X86.runInterp (run_interp_config instructions offsets) machine)
    (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn)) in
  assert (actual = [X86.InterpResult.Right expected]);
  Printf.printf "X86 runInterp continues at the jump target: OK\n%!"

let test_runInterp_recovers_mov_literal () =
  let state, _ = step_fixture ~registers:[(X86.Register.RAX, 3)] () in
  let updated, _ = step_fixture ~registers:[(X86.Register.RAX, 42)] () in
  let actual = Stream.take @@ run q
    (fun number ->
      let instruction = X86.Instr.mov (X86.Opnd.l number)
        (X86.Opnd.r (X86.Register.rAX ())) in
      let instructions = Std.List.cons
        (X86.ExtInst.extInst instruction (Std.Option.none ())) (Std.List.nil ()) in
      X86.runInterp (run_interp_config instructions (Std.List.nil ()))
        (X86.Machine.machine instructions state)
        (inj (X86.InterpResult.Right updated)))
    (fun answer -> answer#reify word_prj_exn) in
  assert (actual = [42]);
  Printf.printf "X86 runInterp recovers a literal from the final state: OK\n%!"

let run_test () =
  test_runInterp_empty_program ();
  test_runInterp_executes_successive_instructions ();
  test_runInterp_stops_at_error ();
  test_runInterp_follows_jump_target ();
  test_runInterp_recovers_mov_literal ();
  test_step_data_and_arithmetic ();
  test_step_memory_and_stack ();
  test_step_control_flow ();
  test_step_errors ();
  test_step_empty_instructions ();
  test_step_recovers_mov_literal ();
  List.iter (fun test -> test ()) tests_prj_exn;
  List.iter (fun test -> test ()) tests_reify;
  test_memObject_constructors ();
  test_isArray_classifies_objects ();
  test_isString_classifies_objects ();
  test_isSexp_classifies_objects ();
  test_isClosure_classifies_objects ();
  test_isArray_and_isString_filter_objects ();
  test_isSexp_and_isClosure_filter_objects ();
  test_isArray_recovers_constructor_with_free_elements ();
  test_noOpBuiltins_direct ();
  test_noOpBuiltins_inverse ();
  test_noOpBuiltins_rejects_changed_list ();
  test_builtinSymbols_matches_haskell_order ();
  test_builtinSymbols_recovers_source_symbol ();
  test_builtinSymbols_recovers_builtin_name ();
  test_builtinAtAddress_resolves_builtin_labels ();
  test_builtinAtAddress_resolves_no_op_symbol ();
  test_builtinAtAddress_returns_none_for_unknown_labels ();
  test_builtinAtAddress_recovers_alias_addresses ();
  test_emptyStack_direct ();
  test_stack_word32_projection ();
  test_emptyStack_inverse ();
  test_emptyStack_rejects_nonempty ();
  test_stackPush_updates_rsp_and_inserts_cell ();
  test_stackPush_replaces_cell_at_new_rsp ();
  test_stackPush_defaults_missing_rsp_to_zero ();
  test_stackPop_reads_deletes_and_advances_rsp ();
  test_stackPop_reports_underflow ();
  test_stackRead_addresses_below_and_above_rbp ();
  test_stackRead_missing_cell ();
  test_stackRead_defaults_missing_rbp_to_zero ();
  test_stackWrite_replaces_and_inserts_cells ();
  test_stackWrite_recovers_written_value ();
  test_stackWrite_defaults_missing_rbp_to_zero ();
  test_pushN_empty_inserts_missing_rsp ();
  test_pushN_places_values_from_new_rsp_upward ();
  test_pushN_wraps_addresses_and_replaces_cells ();
  test_pushN_recovers_first_value ();
  test_popN_reads_in_address_order_and_keeps_other_cells ();
  test_popN_missing_middle_cell_reports_underflow ();
  test_popN_zero_inserts_missing_rsp ();
  test_popN_negative_count_moves_rsp_without_popping ();
  test_popN_wraps_across_zero ();
  test_popTwo_returns_top_values_and_remaining_state ();
  test_popTwo_reports_underflow_for_missing_cells ();
  test_popTwo_recovers_first_value ();
  test_popThree_returns_top_values_and_remaining_state ();
  test_popThree_reports_underflow_for_missing_cells ();
  test_popThree_recovers_third_value ();
  test_noFlags_direct ();
  test_noFlags_inverse ();
  test_noFlags_rejects_set_flag ();
  test_flagsFromSub_cases ();
  test_flagsFromSub_recovers_subtrahend ();
  test_flagsFromLogic_cases ();
  test_flagsFromLogic_recovers_negative_result ();
  test_evalCond_known_suffixes ();
  test_evalCond_unknown_suffix ();
  test_evalCond_recovers_true_suffixes ();
  test_allRegisters_accepts_exact_map ();
  test_allRegisters_recovers_first_key ();
  test_allRegisters_rejects_changed_value ();
  test_allRegisters_rejects_missing_key ();
  test_register_accessors ();
  test_boxInteger_cases ();
  test_boxInteger_recovers_both_preimages ();
  test_boxInteger_rejects_even_result ();
  test_unboxInteger_cases ();
  test_unboxInteger_recovers_tagged_value ();
  test_unboxInteger_recovers_operation_name ();
  test_indexedValue_cases ();
  test_indexedValue_recovers_duplicate_indices ();
  test_indexedValue_polymorphic_bool ();
  test_replaceElement_cases ();
  test_replaceElement_recovers_index ();
  test_replaceElement_recovers_new_value ();
  test_replaceElement_recovers_original_list ();
  test_replaceElement_polymorphic_bool ();
  test_decodeTagName_forward_cases ();
  test_decodeTagName_inverse_cases ();
  test_decodeTagName_rejects_leading_zero_digit ();
  test_checkAddr_even ();
  test_checkAddr_odd ();
  test_checkAddr_inverse ();
  test_readMem_finds_even_addresses ();
  test_readMem_rejects_odd_and_missing_addresses ();
  test_readMem_recovers_matching_addresses ();
  test_matchObject_applies_relational_predicate ();
  test_matchObject_odd_value_skips_memory_and_predicate ();
  test_matchObject_propagates_missing_memory_error ();
  test_matchObject_recovers_matching_addresses ();
  test_renderBuiltinValue_renders_tagged_integers ();
  test_renderBuiltinValue_renders_strings_and_arrays ();
  test_renderBuiltinValue_renders_closure_and_sexp ();
  test_renderBuiltinValue_renders_empty_array_and_closure ();
  test_renderBuiltinValue_renders_empty_sexp_and_rejects_even_tag ();
  test_renderBuiltinValue_renders_cons_list ();
  test_renderBuiltinValue_detects_object_and_list_cycles ();
  test_renderBuiltinValue_reports_missing_and_invalid_list_tail ();
  test_renderBuiltinValue_rejects_bad_cons_fields_and_prioritizes_cycle ();
  test_renderBuiltinValue_recovers_object_address ();
  test_renderListFields_empty_and_odd_tail ();
  test_renderListFields_follows_cons_chain ();
  test_renderListFields_rejects_bad_field_counts ();
  test_renderListFields_reports_missing_and_wrong_tail ();
  test_renderListFields_detects_cycle_before_memory_lookup ();
  test_renderListFields_recovers_first_value ();
  test_writeMem_replaces_and_inserts_even_addresses ();
  test_writeMem_rejects_odd_address_even_if_occupied ();
  test_writeMem_accepts_wrapped_even_address ();
  test_writeMem_recovers_written_object ();
  test_alloc_empty_memory ();
  test_alloc_preserves_state ();
  test_alloc_replaces_existing_address ();
  test_alloc_heap_top_wraps ();
  test_alloc_recovers_object ();
  test_returnAllocated_writes_address_and_preserves_state ();
  test_returnAllocated_recovers_object ();
  test_signedDivide128_cases ();
  test_signedDivide128_inverse_divisor ();
  test_buildConfig_field_order ();
  test_buildConfig_recovers_main_address ();
  test_initialState_initializes_all_fields ();
  test_initialState_ignores_program_config ();
  test_initialState_recovers_inputs ();
  test_initialMachine_uses_program_and_initial_state ();
  test_initialMachine_accepts_empty_program ();
  test_initialMachine_recovers_program ();
  test_readConst_finds_empty_and_nonempty_strings ();
  test_readConst_accepts_odd_address ();
  test_readConst_reports_missing_address ();
  test_readConst_recovers_address ();
  test_readConst_recovers_string ();
  test_lookupOff_finds_empty_and_nonempty_suffixes ();
  test_lookupOff_accepts_odd_and_wrapped_offsets ();
  test_lookupOff_reports_missing_offset ();
  test_lookupOff_recovers_matching_offsets ();
  test_lookupOff_recovers_instruction_suffix ();
  test_readInt_register_value_and_default ();
  test_readInt_stack_value_and_missing_index ();
  test_readInt_literal_preserves_word ();
  test_readInt_global_value_and_missing_address ();
  test_readInt_closure_captures ();
  test_readInt_closure_invalid_capture_indices ();
  test_readInt_closure_address_errors ();
  test_readInt_closure_rejects_odd_address ();
  test_readInt_closure_defaults_missing_r15_to_zero ();
  test_readInt_recovers_literal ();
  test_readInt_rejects_malformed_word ();
  test_indirectTargetAddress_follows_closure_from_register ();
  test_indirectTargetAddress_accepts_odd_closure_address ();
  test_indirectTargetAddress_keeps_nonclosure_and_missing_values ();
  test_indirectTargetAddress_propagates_readInt_errors ();
  test_indirectTargetAddress_recovers_closure_operand_address ();
  test_readAddr_stack_addresses ();
  test_readAddr_stack_defaults_missing_rbp ();
  test_readAddr_literal_and_global_addresses ();
  test_readAddr_register_error ();
  test_readAddr_closure_error ();
  test_readAddr_recovers_global_address ();
  test_readAddr_rejects_malformed_word ();
  test_writeClosureCapture_updates_first_and_middle_captures ();
  test_writeClosureCapture_updates_last_and_preserves_state ();
  test_writeClosureCapture_rejects_invalid_offsets ();
  test_writeClosureCapture_reports_missing_and_odd_addresses ();
  test_writeClosureCapture_rejects_nonclosure_and_missing_capture ();
  test_writeClosureCapture_defaults_missing_r15_to_zero ();
  test_writeClosureCapture_recovers_new_value ();
  test_writeInt_replaces_register_and_preserves_state ();
  test_writeInt_inserts_missing_register ();
  test_writeInt_writes_stack_slots ();
  test_writeInt_rejects_literal ();
  test_writeInt_writes_global_at_odd_address ();
  test_writeInt_inserts_global ();
  test_writeInt_writes_closure_capture ();
  test_writeInt_propagates_closure_errors ();
  test_writeInt_recovers_register_value ();
  test_returnBoolean_true_preserves_other_state ();
  test_returnBoolean_false ();
  test_returnBoolean_recovers_boolean ();
  test_objectPattern_true_preserves_other_state ();
  test_objectPattern_false_for_other_object ();
  test_objectPattern_false_for_odd_immediate ();
  test_objectPattern_propagates_missing_address ();
  test_objectPattern_recovers_predicate_result ();
  test_readBuiltinArgument_uses_rdi_stack_base ();
  test_readBuiltinArgument_wraps_address_and_defaults_rdi ();
  test_readBuiltinArgument_reports_missing_cell ();
  test_readBuiltinArgument_recovers_index ();
  test_builtinArgumentCount_decodes_zero_and_positive ();
  test_builtinArgumentCount_rejects_negative_count ();
  test_builtinArgumentCount_rejects_untagged_count ();
  test_builtinArgumentCount_recovers_encoded_rsi ();
  test_fillStackFromFiller_rejects_negative_count ();
  test_fillStackFromFiller_zero_count_preserves_state ();
  test_fillStackFromFiller_missing_count_defaults_to_zero ();
  test_fillStackFromFiller_rejects_wrong_source_label ();
  test_fillStackFromFiller_reports_missing_global ();
  test_fillStackFromFiller_fills_words_and_preserves_other_state ();
  test_fillStackFromFiller_wraps_addresses ();
  test_writeRax_updates_register ();
  test_dispatchBuiltin_read_and_write ();
  test_dispatchBuiltin_read_without_input ();
  test_dispatchBuiltin_write_rejects_untagged_argument ();
  test_dispatchBuiltin_length_and_tag ();
  test_dispatchBuiltin_length_counts_closure_entry ();
  test_dispatchBuiltin_string_allocations ();
  test_dispatchBuiltin_elem ();
  test_dispatchBuiltin_elem_other_objects ();
  test_dispatchBuiltin_elem_reports_past_end_index ();
  test_dispatchBuiltin_sexp_array_closure ();
  test_dispatchBuiltin_sexp_and_closure_need_required_arguments ();
  test_dispatchBuiltin_allocates_empty_array_and_closure ();
  test_dispatchBuiltin_array_and_string_patterns ();
  test_dispatchBuiltin_boxed_and_unboxed_patterns ();
  test_dispatchBuiltin_object_type_patterns ();
  test_dispatchBuiltin_sta_array ();
  test_dispatchBuiltin_sta_sexp_and_string ();
  test_dispatchBuiltin_sta_rejects_closure ();
  test_dispatchBuiltin_sta_reports_past_end_index ();
  test_dispatchBuiltin_failure_from_heap ();
  test_dispatchBuiltin_failure_rejects_nonstring_heap_object ();
  test_dispatchBuiltin_string_pattern_rejects_nonstring ();
  test_dispatchBuiltin_failure_and_noops ();
  test_dispatchBuiltin_match_failure_and_unknown ();
  test_dispatchBuiltin_tag_checks_inputs_before_odd_value ();
  test_dispatchBuiltin_tag_and_array_pattern_mismatches ();
  test_dispatchBuiltin_recovers_builtin_name ();
  test_jumpToAddress_direct_preserves_state ();
  test_jumpToAddress_direct_reports_missing_target ();
  test_jumpToAddress_builtin_returns_to_caller ();
  test_jumpToAddress_builtin_preserves_dispatch_error ();
  test_jumpToAddress_builtin_reports_stack_underflow ();
  test_jumpToAddress_builtin_reports_missing_continuation ();
  test_jumpToAddress_recovers_ordinary_targets ()
