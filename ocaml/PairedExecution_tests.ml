module Paired = PairedExecution
module SM = SM_ocanren
module X86 = X86_ocanren

let report name = Printf.printf "PairedExecution %s: OK\n%!" name

let has_prefix prefix text =
  String.length text >= String.length prefix &&
  String.sub text 0 (String.length prefix) = prefix

let error_with_prefix prefix = function
  | Error message -> has_prefix prefix message
  | Ok _ -> false

let word32 number =
  String.init 4 (fun index ->
    Char.chr ((number lsr (8 * index)) land 0xff))

let minimal_bytecode =
  word32 5 ^ word32 0 ^ word32 1 ^ word32 0 ^ word32 0 ^
  "main\000" ^ "\x52" ^ word32 0 ^ word32 0 ^ "\x16\xff"

let minimal_assembly = "main:\n# BEGIN\nret\n"

let test_parsePrograms () =
  (match Paired.parsePrograms minimal_bytecode minimal_assembly "1 2" with
  | Ok programs ->
      assert (programs.Paired.input_values = [1; 2]);
      assert (List.length programs.Paired.x86_program = 1)
  | Error message -> failwith message);
  report "parsePrograms"

let test_parsePrograms_errors () =
  assert (error_with_prefix "Bytecode parse error: "
    (Paired.parsePrograms "" minimal_assembly ""));
  assert (error_with_prefix "Assembly parse error: "
    (Paired.parsePrograms minimal_bytecode ".set x, nonsense\n" ""));
  report "parsePrograms parser errors"

let test_parsePrograms_input_error () =
  assert (error_with_prefix "Input: invalid"
    (Paired.parsePrograms minimal_bytecode minimal_assembly "1 nope"));
  report "parsePrograms input error"

let test_parsePrograms_whitespace () =
  match Paired.parsePrograms minimal_bytecode minimal_assembly "1\0112\0123" with
  | Ok programs ->
      assert (programs.Paired.input_values = [1; 2; 3]);
      (match Paired.parsePrograms minimal_bytecode minimal_assembly "1\1602" with
      | Ok spaced -> assert (spaced.Paired.input_values = [1; 2])
      | Error message -> failwith message);
      report "parsePrograms Haskell whitespace"
  | Error message -> failwith message

let test_parsePrograms_number_syntax () =
  assert (List.for_all (fun token ->
    error_with_prefix "Input: invalid"
      (Paired.parsePrograms minimal_bytecode minimal_assembly token))
    ["1_0"; "+1"; "0b10"]);
  (match Paired.parsePrograms minimal_bytecode minimal_assembly "0x10 0o10" with
  | Ok programs -> assert (programs.Paired.input_values = [16; 8])
  | Error message -> failwith message);
  report "parsePrograms Haskell integer syntax"

let test_comparisonMaps () =
  let labels = [(-2, "data"); (0, "main");
    (4, "global_alpha"); (6, "global_beta")] in
  let comments = [" LD (Global (\"beta\"))";
    "ST (Global (\"alpha\"))"; "LDA (Global (\"beta\"))"] in
  (match Paired.comparisonMaps labels comments with
  | Ok (entry_names, global_addresses) ->
      assert (List.sort compare entry_names =
        [(0, "main"); (4, "global_alpha"); (6, "global_beta")]);
      assert (List.sort compare global_addresses =
        [("global_0", 6); ("global_1", 4)])
  | Error message -> failwith message);
  report "comparisonMaps order and names"

let test_comparisonMaps_errors () =
  assert (error_with_prefix "Missing X86 global label: "
    (Paired.comparisonMaps [] ["LD (Global (\"lost\"))"]));
  assert (error_with_prefix "Invalid global designation"
    (Paired.comparisonMaps [] ["LD (Global (oops))"]));
  report "comparisonMaps invalid comments"

let test_commentInstructionName () =
  assert (List.map Paired.commentInstructionName
    ["BINOP (+)"; "CALLC (2)"; "END"; " LD"] =
    ["BINOP"; "CALLC"; "END"; ""]);
  report "commentInstructionName"

let test_endsX86Batch () =
  let cases = [
    (Some (1, "CONST"), Some (2, "BINOP"), true);
    (Some (1, "CONST"), Some (1, "BINOP"), false);
    (Some (1, "END"), Some (2, "CALL"), false);
    (Some (1, "CONST"), Some (2, "unsupported"), false);
    (Some (1, "CONST"), None, false)
  ] in
  List.iter (fun (previous, next, expected) ->
    assert (Paired.endsX86Batch previous next = expected)) cases;
  report "endsX86Batch"

let sm_state stack =
  SM.Config.Config ([], stack, [], SM.Loc.Loc ([], [], None),
    [], [], SM.Store.Store [], 0)

let test_isFunctionCall () =
  let direct = SM.Insn.CALL (3, 0) in
  let indirect = SM.Insn.CALLC 1 in
  let builtin = sm_state [SM.Value.Int 1; SM.Value.Builtin "read"] in
  let closure = sm_state [SM.Value.Int 1; SM.Value.Closure (3, 4)] in
  assert (Paired.isFunctionCall direct builtin);
  assert (List.map (fun (instruction, state) ->
    Paired.isFunctionCall instruction state)
    [(indirect, builtin); (indirect, closure);
     (SM.Insn.DROP, closure)] = [false; true; false]);
  report "isFunctionCall"

let test_runX86Batch () =
  let first = X86.Instr.Mov (X86.Opnd.L 7, X86.Opnd.R X86.Register.RAX),
    Some (1, "CONST 7") in
  let second = X86.Instr.Ret, Some (2, "END") in
  let state = X86.State.State (
    [X86.Register.RAX, 0], X86.Stack.Stack [], [], [], [], [], 0,
    X86.Flags.Flags (false, false, false, false)) in
  let config = Paired.x86_config [first; second] [0, "main"] [] 0 in
  (match Paired.runX86Batch config (X86.Machine.Machine ([first; second], state)) with
  | Ok (X86.Machine.Machine (remaining, X86.State.State (registers, _, _, _, _, _, _, _)),
      last) ->
      assert (remaining = [second] && last = first);
      assert (List.assoc X86.Register.RAX registers = 7)
  | Error message -> failwith message);
  report "runX86Batch stops before next SM comment"

let test_runX86Batch_empty () =
  let state = X86.State.State (
    [], X86.Stack.Stack [], [], [], [], [], 0,
    X86.Flags.Flags (false, false, false, false)) in
  assert (error_with_prefix "Cannot start an X86 batch"
    (Paired.runX86Batch (Paired.x86_config [] [] [] 0)
      (X86.Machine.Machine ([], state))));
  report "runX86Batch empty program"

let test_runX86Batch_tail_builtin () =
  let after_call = X86.Instr.Mov
    (X86.Opnd.L 7, X86.Opnd.R X86.Register.RAX), Some (2, "CALL 0") in
  let next = X86.Instr.Ret, Some (3, "RET") in
  List.iter (fun jump ->
    let instructions = [jump; after_call; next] in
    let state = X86.State.State (
      [X86.Register.RSP, 0xffff_fffc; X86.Register.RAX, 4],
      X86.Stack.Stack [0xffff_fffc, 1], [], [], [], [], 0,
      X86.Flags.Flags (false, false, false, false)) in
    let config = Paired.x86_config instructions
      [0, "main"; 4, "__gc_init"] [] 0 in
    match Paired.runX86Batch config
      (X86.Machine.Machine (instructions, state)) with
    | Ok (X86.Machine.Machine (remaining, X86.State.State (registers, _, _, _, _, _, _, _)),
        last) ->
        assert (remaining = [next] && last = after_call);
        assert (List.assoc X86.Register.RAX registers = 7)
    | Error message -> failwith message)
    [X86.Instr.Jmp 4, Some (1, "PATT");
     X86.Instr.JmpI (X86.Opnd.R X86.Register.RAX), Some (1, "PATT")];
  report "runX86Batch continues after tail builtin"

let test_returnsFromTailBuiltin () =
  let state = X86.State.State (
    [], X86.Stack.Stack [], [], [], [], [], 0,
    X86.Flags.Flags (false, false, false, false)) in
  let config = Paired.x86_config [] [10, "Lread"] [] 0 in
  let jump = X86.Instr.Jmp 10, None in
  assert (Paired.returnsFromTailBuiltin config jump state
    (Some (2, "CALL 0")));
  assert (not (Paired.returnsFromTailBuiltin config jump state
    (Some (2, "CONST 0"))));
  report "returnsFromTailBuiltin call boundary"

let test_runSMLineAndDrop () =
  let program = SM.Prog.MkProg (
    [SM.Insn.LINE 7; SM.Insn.DROP; SM.Insn.CONST 4], 0, []) in
  assert (Paired.runSMLineAndDrop program
    (sm_state [SM.Value.Int 9]) 0 = Ok (sm_state [], 2));
  report "runSMLineAndDrop skips LINE and DROP"

let test_runPaired_requires_main () =
  match Paired.parsePrograms minimal_bytecode minimal_assembly "" with
  | Error message -> failwith message
  | Ok programs ->
      assert (Paired.runPaired { programs with Paired.x86_label_names = [] } =
        Error "Assembly has no valid main entry");
      report "runPaired validates main"

let test_runPaired_finish_order () =
  let programs = {
    Paired.sm_program = SM.Prog.MkProg ([SM.Insn.BEGIN (0, 0)], 0, []);
    x86_program = [
      X86.Instr.Mov (X86.Opnd.L 0, X86.Opnd.R X86.Register.RAX),
        Some (1, "BEGIN");
      X86.Instr.Ret, Some (2, "CONST")
    ];
    x86_comments = [];
    x86_label_names = [0, "main"];
    x86_string_constants = [];
    x86_global_initial_values = [];
    input_values = []
  } in
  assert (Paired.runPaired programs = Error "SM finished before X86");
  report "runPaired catches SM finishing first"

let test_runPaired_state_mismatch () =
  let programs = {
    Paired.sm_program = SM.Prog.MkProg ([SM.Insn.BEGIN (0, 0)], 0, []);
    x86_program = [
      X86.Instr.Mov (X86.Opnd.L 4, X86.Opnd.R X86.Register.RBP),
        Some (1, "BEGIN");
      X86.Instr.Ret, Some (1, "BEGIN")
    ];
    x86_comments = [];
    x86_label_names = [0, "main"];
    x86_string_constants = [];
    x86_global_initial_values = [];
    input_values = []
  } in
  assert (error_with_prefix "State mismatch" (Paired.runPaired programs));
  report "runPaired detects differing frame base"

let test_runPaired_minimal () =
  let programs = {
    Paired.sm_program = SM.Prog.MkProg ([SM.Insn.BEGIN (0, 0)], 0, []);
    x86_program = [X86.Instr.Ret, Some (1, "BEGIN")];
    x86_comments = [];
    x86_label_names = [0, "main"];
    x86_string_constants = [];
    x86_global_initial_values = [];
    input_values = []
  } in
  assert (Paired.runPaired programs = Ok ());
  report "runPaired minimal matched execution"

let run_test () =
  List.iter (fun test -> test ()) [
    test_parsePrograms; test_parsePrograms_errors;
    test_parsePrograms_input_error; test_parsePrograms_whitespace;
    test_parsePrograms_number_syntax;
    test_comparisonMaps;
    test_comparisonMaps_errors; test_commentInstructionName;
    test_endsX86Batch; test_isFunctionCall;
    test_runX86Batch; test_runX86Batch_empty;
    test_runX86Batch_tail_builtin;
    test_returnsFromTailBuiltin; test_runSMLineAndDrop;
    test_runPaired_requires_main; test_runPaired_finish_order;
    test_runPaired_state_mismatch; test_runPaired_minimal
  ]
