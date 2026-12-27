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
  test_invalid_terms ();
  test_sm ();
  test_x86 ();
  test_x86_state ();
  test_serialization ();
  test_sm_serialization ();
  test_synthesis ()
