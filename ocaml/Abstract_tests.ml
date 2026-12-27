open OCanren

module Poly = Word32_abstract
module X86 = X86_ocanren_abstract
module Synthesis = SynthesizeX86_abstract

let expect name expected actual =
  if actual <> expected then failwith ("Abstract: " ^ name);
  Printf.printf "Abstract %s: OK\n%!" name

let check_polynomial ?n name expected goal =
  let actual = Stream.take ?n @@ run q goal (fun answer -> answer#reify Poly.prj_exn) in
  expect name [expected] actual

let test_arithmetic () =
  let a = Poly.symbol 0 and b = Poly.symbol 1 in
  check_polynomial "injecting a zero constant yields the empty polynomial" []
    (fun result -> result === Poly.inj [([], 0)]);
  check_polynomial "sorted terms and constant last"
    [([0; 1; 2], 3); ([1; 2], 5); ([], 1)]
    (Poly.addo (Poly.inj [([1; 2], 5); ([], 1)]) (Poly.inj [([0; 1; 2], 3)]));
  check_polynomial "like terms wrap to zero"
    [([1], 1)] (Poly.addo (Poly.inj [([0], 0xffff_ffff); ([1], 1)]) a);
  check_polynomial "subtraction negates unmatched terms"
    [([0], 0xffff_ffff); ([1], 1)] (Poly.subo b a);
  check_polynomial "self subtraction" [] (Poly.subo a a);
  let sum = Poly.inj [([0], 1); ([1], 1)] in
  check_polynomial "inverse addition recovers a missing operand" [([1], 1)]
    (fun missing -> Poly.addo a missing sum);
  check_polynomial "inverse subtraction recovers the minuend" [([0], 1); ([1], 1)]
    (fun missing -> Poly.subo missing b a);
  check_polynomial ~n:1 "inverse multiplication recovers B from A * B" [([1], 1)]
    (fun missing -> Poly.mulo a missing (Poly.inj [([0; 1], 1)]));
  check_polynomial "square merges mixed terms and preserves repeated symbols"
    [([0; 0], 1); ([0; 1], 2); ([1; 1], 1)] (Poly.mulo sum sum);
  check_polynomial "multiplication by zero" [] (Poly.mulo sum (Poly.word 0));
  check_polynomial "coefficient overflow removes product" []
    (Poly.mulo (Poly.inj [([1], 0x8000_0000)]) (Poly.word 2))

let test_to_int () =
  expect "to_int extracts 3 from A + 3" 3 (Poly.to_int [([0], 1); ([], 3)]);
  expect "to_int returns zero for A" 0 (Poly.to_int [([0], 1)])

let test_invalid_terms () =
  List.iter (fun (name, terms) ->
    let rejected = try ignore (Poly.inj terms); false with Invalid_argument _ -> true in
    expect name true rejected)
    [("negative symbol", [([-1], 1)]);
     ("zero coefficient", [([0], 0)]);
     ("coefficient outside Word32", [([], 0x1_0000_0000)]);
     ("unsorted symbols", [([1; 0], 1)]);
     ("duplicate monomials", [([0], 1); ([0], 2)]);
     ("unsorted terms", [([], 1); ([0], 1)])]

let raw_polynomial terms : Poly.injected =
  Std.list (fun (symbols, coefficient) ->
    Std.pair (Std.list Std.nat symbols) (Word32.word coefficient)) terms

let test_normal_form () =
  let check name expected polynomial =
    let actual = Stream.take @@ run q
      (fun result -> Poly.normal_formo polynomial &&& (result === inj true))
      (fun answer -> answer#reify OCanren.prj_exn) in
    expect name expected actual
  in
  check "empty polynomial is normal" [true] (raw_polynomial []);
  check "normal form allows repeated factors and a final constant" [true]
    (raw_polynomial [([1; 1], 2); ([1; 2], 3); ([0], 1); ([], 7)]);
  List.iter (fun (name, terms) -> check name [] (raw_polynomial terms))
    [("normal form rejects explicit zero", [([], 0)]);
     ("normal form rejects a zero coefficient in the tail", [([0], 1); ([], 0)]);
     ("normal form rejects descending factors", [([2; 1], 1)]);
     ("normal form rejects repeated monomials", [([0], 1); ([0], 2)]);
     ("normal form rejects increasing degrees", [([0], 1); ([1; 2], 2)]);
     ("normal form rejects reversed lexicographic order", [([0; 2], 1); ([0; 1], 2)])];
  List.iter (fun width ->
    let bits = Std.list inj (List.init width (fun _ -> true)) in
    check (Printf.sprintf "normal form rejects a %d-bit coefficient" width) []
      (Std.list Fun.id [Std.pair (Std.List.nil ()) bits])) [31; 33]

let test_equality () =
  let check name expected left right =
    let actual = Stream.take @@ run q (Poly.eqo left right)
      (fun answer -> answer#reify OCanren.prj_exn) in
    expect name expected actual
  in
  let value = Poly.inj [([0], 2); ([], 1)] in
  check "equal normal forms" [true] value (raw_polynomial [([0], 2); ([], 1)]);
  check "equality compares coefficients" [false] value (Poly.inj [([0], 2); ([], 3)]);
  check "equality compares symbols" [false] value (Poly.inj [([1], 2); ([], 1)]);
  let invalid = raw_polynomial [([1; 0], 2)] in
  check "identical malformed terms have no equality result" [] invalid invalid;
  check "equality rejects a malformed left operand" [] invalid value;
  check "equality rejects a malformed right operand" [] value invalid

let test_addition () =
  let left = Poly.inj [([0; 1], 2); ([2], 3); ([], 1)] in
  let right = Poly.inj [([0; 1], 0xffff_fffe); ([0; 2], 4); ([], 7)] in
  check_polynomial "addition cancels the leading term and merges constants"
    [([0; 2], 4); ([2], 3); ([], 8)] (Poly.addo left right)

let test_multiplication () =
  let left = Poly.inj [([0], 1); ([1], 1); ([], 1)] in
  let right = Poly.inj [([0], 1); ([1], 0xffff_ffff); ([], 2)] in
  check_polynomial "column products cancel AB and combine linear terms"
    [([0; 0], 1); ([1; 1], 0xffff_ffff); ([0], 3); ([1], 1); ([], 2)]
    (Poly.mulo left right);
  check_polynomial "a zero left factor removes all columns" []
    (Poly.mulo (Poly.word 0) right)

let test_sm () =
  let open SM_ocanren_abstract in
  let eval operators stack =
    let program = Prog.make (Std.list (fun op -> Insn.bINOP (inj op)) operators)
      (Word32.word 0) (Std.List.nil ()) in
    let state = Config.config (Std.List.nil ()) (Std.list Value.int stack)
      (Std.List.nil ()) (Loc.loc (Std.List.nil ()) (Std.List.nil ()) (Std.Option.none ()))
      (Std.List.nil ()) (Std.List.nil ()) (Store.store (Std.List.nil ())) (Word32.word 0) in
    Stream.take @@ run q (SM.eval program state (Word32.word 0))
      (fun answer -> answer#reify (SM.prj_exn Config.prj_exn))
  in
  let a = Poly.symbol 0 and b = Poly.symbol 1 in
  let expected = Config.Config ([],
    [Value.Int [([0; 2], 1); ([1; 2], 0xffff_ffff); ([], 1)]; Value.Int [([], 31)]],
    [], Loc.Loc ([], [], None), [], [], Store.Store [], 0) in
  expect "SM computes 1 + C * (A - B) and keeps the remaining stack"
    [SM.Right expected] (eval ["-"; "*"; "+"] [b; a; Poly.symbol 2; Poly.word 1; Poly.word 31]);
  expect "SM rejects division" [SM.Left "unknown binary operator"] (eval ["/"] [a; b]);
  expect "SM detects a missing operand" [SM.Left "BINOP: stack underflow"] (eval ["+"] [a])

let x86_state ?(cells = []) registers =
  X86.State.State (registers, X86.Stack.Stack cells, [], [], [], [], [],
    X86.Flags.Flags (true, false, true, true))

let test_x86 () =
  let open X86.Register in
  let state value =
    x86_state ~cells:[([([2], 1); ([], 0xffff_fff0)], [([3], 7)])]
      [(RAX, value); (RDI, [([0], 1)]); (RSI, [([1], 1)]); (RBP, [([2], 1)])] in
  let before = state [] in
  let run_program code =
    let instructions = Std.list (fun instruction ->
      X86.ExtInst.extInst instruction (Std.Option.none ())) code in
    let config = X86.ProgConfig.progConfig (Std.List.nil ()) (Poly.word 0)
      (Std.List.nil ()) instructions (Std.List.nil ()) in
    let machine = X86.Machine.machine instructions (PairedExecution_abstract.x86_state before) in
    Stream.take @@ run q (X86.runInterp config machine)
      (fun answer -> answer#reify (X86.InterpResult.prj_exn X86.State.prj_exn))
  in
  let rax = X86.Opnd.r (inj RAX) and rsi = X86.Opnd.r (inj RSI) in
  let binop name = X86.Instr.binop (ProtoStd.ByteString.inj name) rsi rax in
  let result value = [X86.InterpResult.Right (state value)] in
  expect "x86 mov and arithmetic compute (A + B) * B - B without changing flags"
    (result [([0; 1], 1); ([1; 1], 1); ([1], 0xffff_ffff)])
    (run_program [X86.Instr.mov (X86.Opnd.r (inj RDI)) rax; binop "+"; binop "*"; binop "-"]);
  expect "x86 lea computes symbolic RBP - 16 for slot 1"
    (result [([2], 1); ([], 0xffff_fff0)])
    (run_program [X86.Instr.lea (X86.Opnd.s (Poly.word 1)) rax]);
  expect "x86 mov reads slot 1 through its symbolic address"
    (result [([3], 7)]) (run_program [X86.Instr.mov (X86.Opnd.s (Poly.word 1)) rax]);
  let X86.State.State (registers, stack, globals, inputs, outputs, memory, heap_top, flags) = before in
  let updated = X86.Stack.Stack [([([2], 1); ([], 0xffff_fff0)], [([1], 1)])] in
  expect "x86 mov replaces stack slot 1 with RSI"
    [X86.InterpResult.Right (X86.State.State (registers, updated, globals, inputs, outputs, memory, heap_top, flags))]
    (run_program [X86.Instr.mov rsi (X86.Opnd.s (Poly.word 1))]);
  expect "x86 mov stores RSI at global address 8"
    [X86.InterpResult.Right (X86.State.State (registers, stack, [([([], 8)], [([1], 1)])], inputs, outputs, memory, heap_top, flags))]
    (run_program [X86.Instr.mov rsi (X86.Opnd.irip (Poly.word 8))]);
  expect "x86 rejects comparison"
    [X86.InterpResult.Left (X86.InterpError.UnknownBuiltin "binop cmp")] (run_program [binop "cmp"])

let test_x86_state () =
  let state : X86.State.t = X86.State.State ([(X86.Register.R15, [([], 16)])],
    X86.Stack.Stack [([([], 8)], [([0], 2)])], [([([], 4)], [([], 7)])],
    [[([], 2)]], [[]], [([([], 16)], X86.MemObject.MemClosure ([([], 9)], [[([1], 3)]]))],
    [([], 32)], X86.Flags.Flags (true, false, false, true)) in
  let actual = Stream.take @@ run q
    (fun result -> result === PairedExecution_abstract.x86_state state)
    (fun answer -> answer#reify X86.State.prj_exn) in
  expect "x86_state preserves all fields including closure captures and flags" [state] actual

let test_serialization () =
  let open X86.Register in
  let polynomial = [([], 42)] in
  let state = X86.State.State ([(RAX, polynomial); (RDI, [([], 0)])],
    X86.Stack.Stack [([([], 8)], polynomial)], [([([], 4)], [([], 7)])],
    [[([], 2)]], [[([], 0)]], [([([], 16)], X86.MemObject.MemArray [polynomial])],
    [([], 24)], X86.Flags.Flags (true, false, true, true)) in
  let text value = Printf.sprintf
    "(x86-state-v1 (registers ((rax %s) (rdi 0))) (stack ((8 42))) (globals ((4 7))) (inputs (2)) (outputs (0)) (memory ((16 (mem-array (42))))) (heap-top 24) (flags (zf true) (sf false) (of true) (cf true)))" value in
  expect "x86 reads integer atoms as constants" (Ok state)
    (State_text_abstract.deserialize_x86 (text "42"));
  expect "x86 writes integer atoms" (Sexplib.Sexp.of_string (text "42"))
    (Sexplib.Sexp.of_string (State_text_abstract.serialize_x86 state));
  expect "x86 rejects polynomial lists in dumps" true
    (Result.is_error (State_text_abstract.deserialize_x86 (text "(((0) 1))")))

let test_symbolic_serialization () =
  let state = x86_state [(X86.Register.RAX, [([0], 1); ([], 3)]); (X86.Register.RDI, [([0], 1)])] in
  let expected = "(x86-state-v1 (registers ((rax 3) (rdi 0))) (stack ()) (globals ()) (inputs ()) (outputs ()) (memory ()) (heap-top 0) (flags (zf true) (sf false) (of true) (cf true)))" in
  expect "x86 dumps contain only the constant terms of A + 3 and A"
    (Sexplib.Sexp.of_string expected) (Sexplib.Sexp.of_string (State_text_abstract.serialize_x86 state))

let test_sm_serialization () =
  let open SM_ocanren_abstract in
  let polynomial = [([], 42)] in
  let caller = Loc.Loc ([], [], None) in
  let saved = [Value.Int polynomial] in
  let environment = Loc.Loc ([(0, Value.Int polynomial)], [(0, Value.Array 1)], Some 0) in
  let state = Config.Config ([Frame.Frame (17, caller, saved)], Value.Closure (9, 0) :: saved,
    [("g", Value.Int polynomial)], environment, [polynomial], [[([], 0)]],
    Store.Store [(0, [Value.Int polynomial]); (1, [Value.Int [([], 0)]])], 2) in
  expect "SM constants and concrete addresses round trip" (Ok state)
    (State_text_abstract.deserialize_sm (State_text_abstract.serialize_sm state));
  let text value = Printf.sprintf
    "(sm-state-v1 (frames ()) (stack ((int %s))) (globals ()) (environment (loc (arguments ()) (locals ()) (closure none))) (inputs (0)) (outputs (7)) (store ()) (next-id 0))" value in
  let decode value = State_text_abstract.deserialize_sm (text value) in
  let expected value = Config.Config ([], [Value.Int [([], value)]], [], caller, [[([], 0)]], [[([], 7)]], Store.Store [], 0) in
  expect "SM reads integer atoms as constants" (Ok (expected 42)) (decode "42");
  expect "SM reads -1 as the maximum Word32" (Ok (expected 0xffff_ffff)) (decode "-1");
  expect "SM wraps 2^32 to a zero constant" (Ok (expected 0)) (decode "4294967296");
  expect "SM writes integer atoms" (Sexplib.Sexp.of_string (text "42"))
    (Sexplib.Sexp.of_string (State_text_abstract.serialize_sm (expected 42)));
  expect "SM rejects polynomial lists in dumps" true
    (Result.is_error (decode "(((0) 1))"))

let test_synthesis () =
  let open X86.Register in
  let state value = x86_state [(RAX, value); (RDI, [([1], 1)])] in
  let before = state [([0], 1)] and after = state [([0; 1], 1)] in
  expect "empty program cannot change RAX" None (Synthesis.recover_at_length before after 0);
  expect "synthesis finds a register product"
    (Some [X86.Instr.Binop ("*", X86.Opnd.R RDI, X86.Opnd.R RAX)])
    (Synthesis.recover_at_length before after 1)

let () =
  test_arithmetic ();
  test_to_int ();
  test_invalid_terms ();
  test_normal_form ();
  test_equality ();
  test_addition ();
  test_multiplication ();
  test_sm ();
  test_x86 ();
  test_x86_state ();
  test_serialization ();
  test_symbolic_serialization ();
  test_sm_serialization ();
  test_synthesis ()
