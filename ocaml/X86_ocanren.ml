open GT
open OCanren

module Register = struct
  @type t =
    RAX | RDI | RSI | RDX | RCX | RBP | RSP
  | R8 | R9 | R10 | R11 | R12 | R13 | R14 | R15
  with show

  @type logic = t OCanren.logic with show

  let rAX () = inj RAX
  let rDI () = inj RDI
  let rSI () = inj RSI
  let rDX () = inj RDX
  let rCX () = inj RCX
  let rBP () = inj RBP
  let rSP () = inj RSP
  let r8 () = inj R8
  let r9 () = inj R9
  let r10 () = inj R10
  let r11 () = inj R11
  let r12 () = inj R12
  let r13 () = inj R13
  let r14 () = inj R14
  let r15 () = inj R15

  let reify = reify
  let prj_exn = prj_exn
end

module Opnd = struct
  @type ('register, 'number) opnd_a =
    R of 'register | S of 'number | L of 'number
  | IR15 of 'number | IRIP of 'number
  with show, gmap

  @type t = (Register.t, int) opnd_a with show
  @type logic = (Register.logic, Word32.logic) opnd_a OCanren.logic with show

  let fmapt register number value =
    let open Env.Monad in
    return (gmap(opnd_a)) <*> register <*> number <*> value

  let prj_exn env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt Register.prj_exn
      (fun env value -> Word32.to_int @@ Word32.prj_exn env value)))) env

  let reify env =
    let open Env.Monad in
    (reify <..> (chain (Reifier.zed (Reifier.rework
      ~fv:(fmapt Register.reify Word32.reify))))) env

  let r register = inj (R register)
  let s number = inj (S number)
  let l number = inj (L number)
  let ir15 number = inj (IR15 number)
  let irip number = inj (IRIP number)
end

module Instr = struct
  @type ('operand, 'builtin_name, 'suffix, 'number, 'register) instr_a =
    Mov of 'operand * 'operand | Lea of 'operand * 'operand
  | Binop of 'builtin_name * 'operand * 'operand
  | IDiv of 'operand | Cltd | Set of 'suffix * 'register
  | Push of 'operand | Pop of 'operand
  | Call of 'number | Builtin of 'builtin_name | CallI of 'operand | Ret
  | CJmp of 'suffix * 'number | Jmp of 'number | JmpI of 'operand
  | Dec of 'operand | Or1 of 'operand | Sal1 of 'operand
  | Sar1 of 'operand | Repmovsl
  with show, gmap

  @type t = (Opnd.t, string, string, int, Register.t) instr_a with show
  @type logic = (Opnd.logic, ProtoStd.ByteString.logic, Std.String.logic,
    Word32.logic, Register.logic)
    instr_a OCanren.logic with show

  let fmapt operand builtin_name suffix number register value =
    let open Env.Monad in
    return (gmap(instr_a)) <*> operand <*> builtin_name <*> suffix <*> number
      <*> register <*> value

  let prj_exn env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt Opnd.prj_exn ProtoStd.ByteString.prj_exn
      Std.String.prj_exn
      (fun env value -> Word32.to_int @@ Word32.prj_exn env value)
      Register.prj_exn))) env

  let reify env =
    let open Env.Monad in
    (reify <..> (chain (Reifier.zed (Reifier.rework
      ~fv:(fmapt Opnd.reify ProtoStd.ByteString.reify Std.String.reify
        Word32.reify Register.reify))))) env

  let mov destination source = inj (Mov (destination, source))
  let lea destination source = inj (Lea (destination, source))
  let binop name destination source = inj (Binop (name, destination, source))
  let iDiv operand = inj (IDiv operand)
  let cltd () = inj Cltd
  let set name register = inj (Set (name, register))
  let push operand = inj (Push operand)
  let pop operand = inj (Pop operand)
  let call address = inj (Call address)
  let builtin name = inj (Builtin name)
  let callI operand = inj (CallI operand)
  let ret () = inj Ret
  let cJmp condition address = inj (CJmp (condition, address))
  let jmp address = inj (Jmp address)
  let jmpI operand = inj (JmpI operand)
  let dec operand = inj (Dec operand)
  let or1 operand = inj (Or1 operand)
  let sal1 operand = inj (Sal1 operand)
  let sar1 operand = inj (Sar1 operand)
  let repmovsl () = inj Repmovsl
end

module ExtInst = struct
  @type t = Instr.t * (int * string) option with show
  @type logic = (Instr.logic,
    (Word32.logic, Std.String.logic) Std.Pair.logic Std.Option.logic)
    Std.Pair.logic with show

  let prj_exn env = (Std.Pair.prj_exn Instr.prj_exn
    (Std.Option.prj_exn (Std.Pair.prj_exn
      (fun env value -> Word32.to_int @@ Word32.prj_exn env value)
      Std.String.prj_exn))) env

  let reify env = (Std.Pair.reify Instr.reify
    (Std.Option.reify (Std.Pair.reify Word32.reify Std.String.reify))) env

  let extInst instruction metadata = Std.pair instruction metadata
end

module ProgConfig = struct
  @type ('labels, 'main, 'strings, 'program, 'offsets) config_a =
    ProgConfig of 'labels * 'main * 'strings * 'program * 'offsets
  with show, gmap

  @type t = ((int * string) list, int, (int * string) list,
    ExtInst.t list, (int * ExtInst.t list) list) config_a with show
  @type logic = ((Word32.logic, Std.String.logic) Std.Pair.logic Std.List.logic,
    Word32.logic, (Word32.logic, ProtoStd.ByteString.logic) Std.Pair.logic Std.List.logic,
    ExtInst.logic Std.List.logic,
    (Word32.logic, ExtInst.logic Std.List.logic) Std.Pair.logic Std.List.logic)
    config_a OCanren.logic with show

  let fmapt labels main strings program offsets value =
    let open Env.Monad in
    return (gmap(config_a)) <*> labels <*> main <*> strings <*> program <*>
      offsets <*> value

  let prj_exn env =
    let open Env.Monad in
    let number env value = Word32.to_int @@ Word32.prj_exn env value in
    let names = Std.List.prj_exn (Std.Pair.prj_exn number Std.String.prj_exn) in
    let strings = Std.List.prj_exn
      (Std.Pair.prj_exn number ProtoStd.ByteString.prj_exn) in
    let program = Std.List.prj_exn ExtInst.prj_exn in
    let offsets = Std.List.prj_exn (Std.Pair.prj_exn number program) in
    (prj_exn <..> (chain (fmapt names number strings program offsets))) env

  let reify env =
    let open Env.Monad in
    let names = Std.List.reify (Std.Pair.reify Word32.reify Std.String.reify) in
    let strings = Std.List.reify
      (Std.Pair.reify Word32.reify ProtoStd.ByteString.reify) in
    let program = Std.List.reify ExtInst.reify in
    let offsets = Std.List.reify (Std.Pair.reify Word32.reify program) in
    (reify <..> (chain (Reifier.zed (Reifier.rework
      ~fv:(fmapt names Word32.reify strings program offsets))))) env

  let progConfig labels main strings program offsets =
    inj (ProgConfig (labels, main, strings, program, offsets))
end

let buildConfig program strings labels mainOff offsets config =
  ocanren {
    config == ProgConfig.ProgConfig
      (labels, mainOff, strings, program, offsets)
  }

let allRegisters registers =
  registers === Std.list
    (fun register -> Std.pair register (Word32.word 0))
    [Register.rAX (); Register.rDI (); Register.rSI (); Register.rDX ();
     Register.rCX (); Register.rBP (); Register.rSP (); Register.r8 ();
     Register.r9 (); Register.r10 (); Register.r11 (); Register.r12 ();
     Register.r13 (); Register.r14 (); Register.r15 ()]

module Stack = struct
  @type 'cells stack_a = Stack of 'cells with show, gmap

  @type t = (int * int) list stack_a with show
  @type logic = (Word32.logic, Word32.logic) Std.Pair.logic Std.List.logic
    stack_a OCanren.logic with show

  let fmapt cells value =
    let open Env.Monad in
    return (gmap(stack_a)) <*> cells <*> value

  let prj_exn env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt
        (Std.List.prj_exn (Std.Pair.prj_exn
          (fun env value -> Word32.to_int @@ Word32.prj_exn env value)
          (fun env value -> Word32.to_int @@ Word32.prj_exn env value)))))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt
        (Std.List.reify (Std.Pair.reify Word32.reify Word32.reify))))))) env

  let stack cells = inj (Stack cells)
end

let emptyStack stack = ocanren { stack == Stack.Stack [] }

module Flags = struct
  @type ('zf, 'sf, 'overflow, 'carry) flags_a =
    Flags of 'zf * 'sf * 'overflow * 'carry with show, gmap

  @type t = (bool, bool, bool, bool) flags_a with show
  @type logic = (Std.Bool.logic, Std.Bool.logic, Std.Bool.logic, Std.Bool.logic)
    flags_a OCanren.logic with show

  let fmapt zf sf overflow carry value =
    let open Env.Monad in
    return (gmap(flags_a)) <*> zf <*> sf <*> overflow <*> carry <*> value

  let prj_exn env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt Std.Bool.prj_exn Std.Bool.prj_exn
        Std.Bool.prj_exn Std.Bool.prj_exn))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt
        Std.Bool.reify Std.Bool.reify Std.Bool.reify Std.Bool.reify))))) env

  let flags zf sf overflow carry = inj (Flags (zf, sf, overflow, carry))
end

let noFlags flags = ocanren { flags == Flags.Flags (false, false, false, false) }

let flagsFromSub left right flags =
  ocanren {
    fresh difference, zero, sign, overflow, carry, leftNegative, rightNegative,
          sameOperandSigns, resultMatchesLeftSign, differentOperandSigns,
          resultDiffersFromLeftSign in
      Word32.subo left right difference &
      Word32.eqo difference !(Word32.word 0) zero &
      Word32.signed_lto left !(Word32.word 0) leftNegative &
      Word32.signed_lto right !(Word32.word 0) rightNegative &
      Word32.signed_lto difference !(Word32.word 0) sign &
      Std.eqo leftNegative rightNegative sameOperandSigns &
      Std.eqo sign leftNegative resultMatchesLeftSign &
      Std.Bool.noto sameOperandSigns differentOperandSigns &
      Std.Bool.noto resultMatchesLeftSign resultDiffersFromLeftSign &
      Std.Bool.ando differentOperandSigns resultDiffersFromLeftSign overflow &
      Word32.lto left right carry &
      flags == Flags.Flags (zero, sign, overflow, carry)
  }

let flagsFromLogic result flags =
  ocanren {
    fresh zero, sign in
      Word32.eqo result !(Word32.word 0) zero &
      Word32.signed_lto result !(Word32.word 0) sign &
      flags == Flags.Flags (zero, sign, false, false)
  }

let evalCond suffix flags result =
  let unknownSuffix = List.fold_right (fun known remaining ->
    Std.eqo suffix (inj known) (inj false) &&& remaining
  ) ["e"; "z"; "ne"; "nz"; "l"; "le"; "g"; "ge"] success in
  ocanren {
    fresh zero, sign, overflow, carry, notZero, sameSigns, differentSigns,
          lessOrEqual, greater in
      flags == Flags.Flags (zero, sign, overflow, carry) &
      Std.Bool.noto zero notZero &
      Std.eqo sign overflow sameSigns &
      Std.Bool.noto sameSigns differentSigns &
      Std.Bool.oro zero differentSigns lessOrEqual &
      Std.Bool.ando notZero sameSigns greater &
      {{suffix == !(inj "e") | suffix == !(inj "z")} & result == zero |
       {suffix == !(inj "ne") | suffix == !(inj "nz")} & result == notZero |
       suffix == !(inj "l") & result == differentSigns |
       suffix == !(inj "le") & result == lessOrEqual |
       suffix == !(inj "g") & result == greater |
       suffix == !(inj "ge") & result == sameSigns |
       result == false & unknownSuffix}
  }

let noOpBuiltinNames =
  ["__gc_init"; "set_args"; "Lbinoperror"; "Lbinoperror2"]

let fixedBuiltinSymbols =
  [("Lread", "read"); ("Lwrite", "write"); ("Llength", "length");
     ("Btag", ".tag"); ("failure", "failure");
     ("Bstring", ".string"); ("Lstring", "string"); ("Belem", ".elem");
     ("Bsexp", ".sexp"); ("Barray", ".array"); ("Bclosure", ".closure");
     ("Barray_patt", ".array_patt"); ("Bstring_patt", ".string_patt");
     ("Bboxed_patt", ".boxed_patt"); ("Bunboxed_patt", ".unboxed_patt");
     ("Barray_tag_patt", ".array_tag_patt");
     ("Bstring_tag_patt", ".string_tag_patt");
     ("Bsexp_tag_patt", ".sexp_tag_patt");
     ("Bclosure_tag_patt", ".closure_tag_patt");
     ("Bsta", ".sta"); ("Lfailure", "failure");
     ("Bmatch_failure", ".match_failure")]

let builtinSymbolEntries =
  fixedBuiltinSymbols @ List.map (fun name -> name, name) noOpBuiltinNames

let noOpBuiltins names =
  names === Std.list ProtoStd.ByteString.inj noOpBuiltinNames

let builtinSymbols symbols =
  let fixedSymbols = Std.list
    (fun (symbol, builtin) ->
      Std.pair (inj symbol) (ProtoStd.ByteString.inj builtin))
    fixedBuiltinSymbols in
  let noOpSymbols = Std.list
    (fun name -> Std.pair (inj name) (ProtoStd.ByteString.inj name))
    noOpBuiltinNames in
  ocanren {
    Std.List.appendo !(fixedSymbols) !(noOpSymbols) symbols
  }

let builtinAtAddress config targetAddress result =
  ocanren {
    fresh labels, main, strings, program, offsets, foundLabel,
          labelAddress, labelName, symbols, foundBuiltin,
          symbolName, builtinName in
      config == ProgConfig.ProgConfig
        (labels, main, strings, program, offsets) &
      Word32.wordo targetAddress &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo targetAddress)
        labels foundLabel &
      {foundLabel == None & result == None |
       foundLabel == Some (Std.pair labelAddress labelName) &
       builtinSymbols symbols &
       Std.List.lookupo (ProtoStd.matchesBinding Std.eqo labelName)
         symbols foundBuiltin &
       {foundBuiltin == None & result == None |
        foundBuiltin == Some (Std.pair symbolName builtinName) &
        result == Some builtinName}}
  }

module MemObject = struct
  @type ('number, 'numbers, 'text) mem_object_a =
    MemArray of 'numbers
  | MemString of 'text
  | MemSexp of 'number * 'numbers
  | MemClosure of 'number * 'numbers
  with show, gmap

  @type t = (int, int list, string) mem_object_a with show
  @type logic = (Word32.logic, Word32.logic Std.List.logic,
    ProtoStd.ByteString.logic) mem_object_a OCanren.logic with show

  let fmapt number numbers text value =
    let open Env.Monad in
    return (gmap(mem_object_a)) <*> number <*> numbers <*> text <*> value

  let prj_exn env =
    let open Env.Monad in
    let number env value = Word32.to_int @@ Word32.prj_exn env value in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt number
        (Std.List.prj_exn number) ProtoStd.ByteString.prj_exn))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt
        Word32.reify (Std.List.reify Word32.reify)
        ProtoStd.ByteString.reify))))) env

  let memArray values = inj (MemArray values)
  let memString text = inj (MemString text)
  let memSexp tag fields = inj (MemSexp (tag, fields))
  let memClosure entry captures = inj (MemClosure (entry, captures))
end

let isArray object_ result =
  ocanren {
    fresh elements, text, tag, fields, entry, captures in
      {object_ == MemObject.MemArray elements & result == true |
       object_ == MemObject.MemString text & result == false |
       object_ == MemObject.MemSexp (tag, fields) & result == false |
       object_ == MemObject.MemClosure (entry, captures) & result == false}
  }

let isString object_ result =
  ocanren {
    fresh elements, text, tag, fields, entry, captures in
      {object_ == MemObject.MemArray elements & result == false |
       object_ == MemObject.MemString text & result == true |
       object_ == MemObject.MemSexp (tag, fields) & result == false |
       object_ == MemObject.MemClosure (entry, captures) & result == false}
  }

let isSexp object_ result =
  ocanren {
    fresh elements, text, tag, fields, entry, captures in
      {object_ == MemObject.MemArray elements & result == false |
       object_ == MemObject.MemString text & result == false |
       object_ == MemObject.MemSexp (tag, fields) & result == true |
       object_ == MemObject.MemClosure (entry, captures) & result == false}
  }

let isClosure object_ result =
  ocanren {
    fresh elements, text, tag, fields, entry, captures in
      {object_ == MemObject.MemArray elements & result == false |
       object_ == MemObject.MemString text & result == false |
       object_ == MemObject.MemSexp (tag, fields) & result == false |
       object_ == MemObject.MemClosure (entry, captures) & result == true}
  }

module State = struct
  @type ('regs, 'stack, 'globals, 'inputs, 'outputs, 'memory, 'heap_top, 'flags) state_a =
    State of 'regs * 'stack * 'globals * 'inputs * 'outputs * 'memory * 'heap_top * 'flags
  with show, gmap

  @type t = ((Register.t * int) list, Stack.t, (int * int) list, int list,
    int list, (int * MemObject.t) list, int, Flags.t) state_a with show
  @type logic = ((Register.logic, Word32.logic) Std.Pair.logic Std.List.logic,
    Stack.logic, (Word32.logic, Word32.logic) Std.Pair.logic Std.List.logic,
    Word32.logic Std.List.logic, Word32.logic Std.List.logic,
    (Word32.logic, MemObject.logic) Std.Pair.logic Std.List.logic,
    Word32.logic, Flags.logic) state_a OCanren.logic with show

  let fmapt regs stack globals inputs outputs memory heap_top flags value =
    let open Env.Monad in
    return (gmap(state_a)) <*> regs <*> stack <*> globals <*> inputs <*>
      outputs <*> memory <*> heap_top <*> flags <*> value

  let prj_exn env =
    let open Env.Monad in
    let number env value = Word32.to_int @@ Word32.prj_exn env value in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt
        (Std.List.prj_exn (Std.Pair.prj_exn Register.prj_exn number))
        Stack.prj_exn
        (Std.List.prj_exn (Std.Pair.prj_exn number number))
        (Std.List.prj_exn number)
        (Std.List.prj_exn number)
        (Std.List.prj_exn (Std.Pair.prj_exn number MemObject.prj_exn))
        number Flags.prj_exn))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt
        (Std.List.reify (Std.Pair.reify Register.reify Word32.reify))
        Stack.reify
        (Std.List.reify (Std.Pair.reify Word32.reify Word32.reify))
        (Std.List.reify Word32.reify)
        (Std.List.reify Word32.reify)
        (Std.List.reify (Std.Pair.reify Word32.reify MemObject.reify))
        Word32.reify Flags.reify))))) env

  let state regs stack globals inputs outputs memory heap_top flags =
    inj (State (regs, stack, globals, inputs, outputs, memory, heap_top, flags))
end

module Machine = struct
  @type ('rest, 'state) machine_a = Machine of 'rest * 'state
  with show, gmap

  @type t = (ExtInst.t list, State.t) machine_a with show
  @type logic = (ExtInst.logic Std.List.logic, State.logic)
    machine_a OCanren.logic with show

  let fmapt rest state value =
    let open Env.Monad in
    return (gmap(machine_a)) <*> rest <*> state <*> value

  let prj_exn env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt
      (Std.List.prj_exn ExtInst.prj_exn) State.prj_exn))) env

  let reify env =
    let open Env.Monad in
    (reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt
      (Std.List.reify ExtInst.reify) State.reify))))) env

  let machine rest state = inj (Machine (rest, state))
end

let initialState _config inputs state =
  ocanren {
    fresh registers, stack, flags in
      allRegisters registers &
      emptyStack stack &
      noFlags flags &
      state == State.State (registers, stack, [], inputs, [], [],
                            !(Word32.word 0), flags)
  }

let initialMachine config inputs machine =
  ocanren {
    fresh labels, main, strings, program, offsets, state in
      config == ProgConfig.ProgConfig
        (labels, main, strings, program, offsets) &
      initialState config inputs state &
      machine == Machine.Machine (program, state)
  }

let registerOf target state result =
  ocanren {
    fresh registers, stack, globals, inputs, outputs, memory, heap_top, flags,
          found, register, value in
      state == State.State (registers, stack, globals, inputs, outputs,
                           memory, heap_top, flags) &
      Std.List.lookupo (ProtoStd.matchesBinding Std.eqo target)
        registers found &
      {found == Some (Std.pair register value) & result == value |
       found == None & result == !(Word32.word 0)}
  }

let rspOf state result = registerOf (Register.rSP ()) state result
let rbpOf state result = registerOf (Register.rBP ()) state result
let nargsOf state result = registerOf (Register.r11 ()) state result

let boxInteger value result =
  ocanren {
    fresh retainedBits, discardedBit in
      Std.List.lengtho retainedBits !(Std.nat (Word32.width - 1)) &
      {discardedBit == false | discardedBit == true} &
      Std.List.appendo retainedBits [discardedBit] value &
      result == true :: retainedBits
  }

module InterpError = struct
  @type ('number, 'text, 'name) error_a = InvalidMemoryAddress of 'number
    | InvalidStackIndex of 'number
    | UnknownLabel of 'number
    | InvalidElement of 'number * 'number
    | StackUnderflow | DivisionByZero | DivisionOverflow | WriteToLiteral
    | MatchFailure
    | RuntimeFailure of 'text | WriteToRegister of 'text
    | UnknownBuiltin of 'name with show, gmap

  @type t = (int, string, string) error_a with show
  @type logic = (Word32.logic, ProtoStd.ByteString.logic,
    ProtoStd.ByteString.logic) error_a OCanren.logic
    with show

  let fmapt number text name value =
    let open Env.Monad in
    return (gmap(error_a)) <*> number <*> text <*> name <*> value

  let prj_exn env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt
      (fun env value -> Word32.to_int @@ Word32.prj_exn env value)
      ProtoStd.ByteString.prj_exn ProtoStd.ByteString.prj_exn))) env

  let reify env =
    let open Env.Monad in
    (reify <..> (chain (Reifier.zed (Reifier.rework
      ~fv:(fmapt Word32.reify ProtoStd.ByteString.reify
        ProtoStd.ByteString.reify))))) env

  let invalidMemoryAddress address = inj (InvalidMemoryAddress address)
  let invalidStackIndex index = inj (InvalidStackIndex index)
  let unknownLabel address = inj (UnknownLabel address)
  let invalidElement index length = inj (InvalidElement (index, length))
  let stackUnderflow () = inj StackUnderflow
  let writeToLiteral () = inj WriteToLiteral
  let matchFailure () = inj MatchFailure
  let runtimeFailure message = inj (RuntimeFailure message)
  let writeToRegister message = inj (WriteToRegister message)
  let unknownBuiltin name = inj (UnknownBuiltin name)
end

module InterpResult = struct
  @type ('error, 'value) result_a =
    ('error, 'value) ProtoStd.Result.result_a = Left of 'error | Right of 'value
  with show, gmap

  @type 'value t = (InterpError.t, 'value) result_a with show
  @type 'value logic = (InterpError.logic, 'value) result_a OCanren.logic with show

  let fmapt error value result =
    let open Env.Monad in
    return (gmap(result_a)) <*> error <*> value <*> result

  let prj_exn value_prj env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt InterpError.prj_exn value_prj))) env

  let reify value_reify env =
    let open Env.Monad in
    (reify <..> (chain (Reifier.zed (Reifier.rework
      ~fv:(fmapt InterpError.reify value_reify))))) env
end

let unboxInteger operationName value result =
  ocanren {
    fresh tagBit, payload, lowerBits, signBit, decoded, message in
      value == tagBit :: payload &
      Std.List.lengtho payload !(Std.nat (Word32.width - 1)) &
      {tagBit == true &
         Std.List.lengtho lowerBits !(Std.nat (Word32.width - 2)) &
         Std.List.appendo lowerBits [signBit] payload &
         Std.List.appendo payload [signBit] decoded &
         result == InterpResult.Right decoded |
       tagBit == false &
         result == InterpResult.Left (InterpError.RuntimeFailure message) &
         Std.List.appendo operationName
           !(ProtoStd.ByteString.inj ": expected tagged integer") message}
  }

let indexedValue elementIndex elements result =
  ocanren {
    fresh lengthNat, length, prefix, selected, suffix, indexNat in
      Std.List.lengtho elements lengthNat &
      Word32.from_nato lengthNat length &
      {result == InterpResult.Right selected &
       Std.List.appendo prefix (selected :: suffix) elements &
       Std.List.lengtho prefix indexNat &
       Word32.from_nato indexNat elementIndex &
       Word32.signed_lto elementIndex !(Word32.word 0) false |
       result == InterpResult.Left (InterpError.InvalidElement (elementIndex, length)) &
       {Word32.signed_lto elementIndex !(Word32.word 0) true |
        Word32.signed_lto elementIndex !(Word32.word 0) false &
        Word32.lto elementIndex length false}}
  }

let replaceElement elementIndex newValue elements result =
  let rec replaceFrom position original updated =
    ocanren {
      fresh previousValue, originalTail, updatedValue, updatedTail in
        original == previousValue :: originalTail &
        updated == updatedValue :: updatedTail &
        {Word32.eqo elementIndex !(Word32.word position) true &
         updatedValue == newValue & originalTail == updatedTail |
         Word32.gto elementIndex !(Word32.word position) true &
         updatedValue == previousValue &
         replaceFrom !(position + 1) originalTail updatedTail}
    }
  in
  ocanren {
    fresh lengthNat, length, updated in
      {result == InterpResult.Right updated &
       replaceFrom !(0) elements updated &
       Word32.signed_lto elementIndex !(Word32.word 0) false |
       result == InterpResult.Left (InterpError.InvalidElement (elementIndex, length)) &
       Std.List.lengtho elements lengthNat &
       Word32.from_nato lengthNat length &
       {Word32.signed_lto elementIndex !(Word32.word 0) true |
        Word32.signed_lto elementIndex !(Word32.word 0) false &
        Word32.lto elementIndex length false}}
  }

let decodeTagName tag result =
  let alphabet = ProtoStd.ByteString.inj
    "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'" in
  let zeroBits count = Std.list inj (List.init count (fun _ -> false)) in
  let rec boundedLength maximum characters =
    if maximum = 0 then ocanren { characters == [] }
    else ocanren {
      characters == [] |
      fresh character, rest in
        characters == character :: rest &
        boundedLength !(maximum - 1) rest
    }
  in
  let rec decodeDigits remainingDigits remainingTag characters =
    if remainingDigits = 0 then ocanren {
      remainingTag == !(Word32.word 0) & characters == []
    } else
    ocanren {
      fresh isZero, digitBits, higherBits, digit, nextTag, character,
            precedingCharacters in
        Word32.eqo remainingTag !(Word32.word 0) isZero &
        {isZero == true & characters == [] |
         isZero == false &
         Std.List.lengtho digitBits !(Std.nat 6) &
         Std.List.lengtho higherBits !(Std.nat (Word32.width - 6)) &
         Std.List.appendo digitBits higherBits remainingTag &
         Std.List.appendo digitBits !(zeroBits (Word32.width - 6)) digit &
         Std.List.appendo higherBits !(zeroBits 6) nextTag &
         boundedLength !(remainingDigits - 1) precedingCharacters &
         Std.List.appendo precedingCharacters [character] characters &
         indexedValue digit alphabet (InterpResult.Right character) &
         decodeDigits !(remainingDigits - 1) nextTag precedingCharacters}
    }
  in
  decodeDigits ((Word32.width + 5) / 6) tag result

let checkAddr address result =
  ocanren {
    fresh least_bit, remaining_bits in
      Word32.wordo address &
      address == least_bit :: remaining_bits &
      {least_bit == false & result == InterpResult.Right () |
       least_bit == true &
       result == InterpResult.Left (InterpError.InvalidMemoryAddress address)}
  }

let readMem address state result =
  ocanren {
    fresh checked, registers, stack, globals, inputs, outputs, memory,
          heapTop, flags, found, storedAddress, object_ in
      checkAddr address checked &
      {checked == InterpResult.Left (InterpError.InvalidMemoryAddress address) &
       result == InterpResult.Left (InterpError.InvalidMemoryAddress address) |
       checked == InterpResult.Right () &
       state == State.State (registers, stack, globals, inputs, outputs,
                             memory, heapTop, flags) &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo address)
         memory found &
       {found == Some (Std.pair storedAddress object_) &
        result == InterpResult.Right object_ |
        found == None &
        result == InterpResult.Left (InterpError.InvalidMemoryAddress address)}}
  }

let matchObject state value predicate result =
  ocanren {
    fresh leastBit, remainingBits in
      Word32.wordo value &
      value == leastBit :: remainingBits &
      {leastBit == true & result == InterpResult.Right false |
       leastBit == false &
       fresh memoryResult, memoryError, object_, matches in
         readMem value state memoryResult &
         {memoryResult == InterpResult.Left memoryError &
          result == InterpResult.Left memoryError |
          memoryResult == InterpResult.Right object_ &
          predicate object_ matches &
          result == InterpResult.Right matches}}
  }

let readConst config address result =
  ocanren {
    fresh labels, main, strings, program, offsets, found,
          boundAddress, text in
      config == ProgConfig.ProgConfig
        (labels, main, strings, program, offsets) &
      Word32.wordo address &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo address)
        strings found &
      {found == Some (Std.pair boundAddress text) &
       result == InterpResult.Right text |
       found == None &
       result == InterpResult.Left (InterpError.InvalidMemoryAddress address)}
  }

let writeMem address object_ state result =
  ocanren {
    fresh checked, registers, stack, globals, inputs, outputs, memory,
          heapTop, flags, updatedMemory in
      checkAddr address checked &
      {checked == InterpResult.Left (InterpError.InvalidMemoryAddress address) &
       result == InterpResult.Left (InterpError.InvalidMemoryAddress address) |
       checked == InterpResult.Right () &
       state == State.State (registers, stack, globals, inputs, outputs,
                             memory, heapTop, flags) &
       ProtoStd.insertBinding Word32.eqo address object_ memory updatedMemory &
       result == InterpResult.Right
         (State.State (registers, stack, globals, inputs, outputs,
                       updatedMemory, heapTop, flags))}
  }

let lookupOff config offset result =
  ocanren {
    fresh labels, main, strings, program, offsets, found,
          boundOffset, instructions in
      config == ProgConfig.ProgConfig
        (labels, main, strings, program, offsets) &
      Word32.wordo offset &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo offset)
        offsets found &
      {found == Some (Std.pair boundOffset instructions) &
       result == InterpResult.Right instructions |
       found == None &
       result == InterpResult.Left (InterpError.UnknownLabel offset)}
  }

let stackPush value state updatedState =
  let stackPointerRegister = Register.rSP () in
  ocanren {
    fresh registers, stackCells, globals, inputs, outputs, memory, heapTop,
          flags, stackPointer, nextStackPointer, updatedRegisters,
          updatedStackCells in
      state == State.State (registers, Stack.Stack stackCells, globals,
                            inputs, outputs, memory, heapTop, flags) &
      updatedState == State.State
        (updatedRegisters, Stack.Stack updatedStackCells, globals,
         inputs, outputs, memory, heapTop, flags) &
      rspOf state stackPointer &
      Word32.subo stackPointer !(Word32.word 8) nextStackPointer &
      ProtoStd.insertBinding Std.eqo !(stackPointerRegister) nextStackPointer
        registers updatedRegisters &
      ProtoStd.insertBinding Word32.eqo nextStackPointer value
        stackCells updatedStackCells
  }

let stackPop state result =
  let stackPointerRegister = Register.rSP () in
  let rec deleteCell address cells updatedCells =
    ocanren {
      fresh cellAddress, cellValue, remainingCells, updatedRemaining, same in
        cells == (cellAddress, cellValue) :: remainingCells &
        Word32.eqo cellAddress address same &
        {same == true & updatedCells == remainingCells |
         same == false &
         updatedCells == (cellAddress, cellValue) :: updatedRemaining &
         deleteCell address remainingCells updatedRemaining}
    }
  in
  ocanren {
    fresh registers, stackCells, globals, inputs, outputs, memory, heapTop,
          flags, stackPointer, found, cellAddress, value,
          nextStackPointer, updatedRegisters, updatedStackCells in
      state == State.State (registers, Stack.Stack stackCells, globals,
                            inputs, outputs, memory, heapTop, flags) &
      rspOf state stackPointer &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo stackPointer)
        stackCells found &
      {found == None & result == InterpResult.Left InterpError.StackUnderflow |
       found == Some (Std.pair cellAddress value) &
       Word32.addo stackPointer !(Word32.word 8) nextStackPointer &
       ProtoStd.insertBinding Std.eqo !(stackPointerRegister)
         nextStackPointer registers updatedRegisters &
       deleteCell stackPointer stackCells updatedStackCells &
       result == InterpResult.Right
         (Std.pair value (State.State
           (updatedRegisters, Stack.Stack updatedStackCells, globals,
            inputs, outputs, memory, heapTop, flags)))}
  }

let stackAddress index state address =
  ocanren {
    fresh framePointer, negative, magnitude, oneMore, displacement in
      rbpOf state framePointer &
      Word32.signed_lto index !(Word32.word 0) negative &
      {negative == false &
       Word32.addo index !(Word32.word 1) oneMore &
       Word32.mulo oneMore !(Word32.word 8) displacement &
       Word32.subo framePointer displacement address |
       negative == true &
       Word32.subo !(Word32.word 0) index magnitude &
       Word32.addo magnitude !(Word32.word 1) oneMore &
       Word32.mulo oneMore !(Word32.word 8) displacement &
       Word32.addo framePointer displacement address}
  }

let stackRead index state result =
  ocanren {
    fresh registers, stackCells, globals, inputs, outputs, memory, heapTop,
          flags, address, found, cellAddress, value in
      state == State.State (registers, Stack.Stack stackCells, globals,
                            inputs, outputs, memory, heapTop, flags) &
      stackAddress index state address &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo address)
        stackCells found &
      {found == Some (Std.pair cellAddress value) & result == Some value |
       found == None & result == None}
  }

let stackWrite index value state updatedState =
  ocanren {
    fresh registers, stackCells, globals, inputs, outputs, memory, heapTop,
          flags, address, updatedStackCells in
      state == State.State (registers, Stack.Stack stackCells, globals,
                            inputs, outputs, memory, heapTop, flags) &
      updatedState == State.State
        (registers, Stack.Stack updatedStackCells, globals,
         inputs, outputs, memory, heapTop, flags) &
      stackAddress index state address &
      ProtoStd.insertBinding Word32.eqo address value
        stackCells updatedStackCells
  }

let setStackPointer stackPointer state updatedState =
  let stackPointerRegister = Register.rSP () in
  ocanren {
    fresh registers, stack, globals, inputs, outputs, memory, heapTop,
          flags, updatedRegisters in
      state == State.State (registers, stack, globals, inputs, outputs,
                            memory, heapTop, flags) &
      ProtoStd.insertBinding Std.eqo !(stackPointerRegister) stackPointer
        registers updatedRegisters &
      updatedState == State.State
        (updatedRegisters, stack, globals, inputs, outputs, memory, heapTop, flags)
  }

let popN count state result =
  let rec popPositive remaining currentState currentResult =
    ocanren {
      fresh isZero in
        Word32.eqo remaining !(Word32.word 0) isZero &
        {isZero == true &
         currentResult == InterpResult.Right (Std.pair [] currentState) |
         isZero == false &
         fresh nextCount, popped, value, nextState, remainingResult,
               remainingValues, finalState in
           Word32.subo remaining !(Word32.word 1) nextCount &
           stackPop currentState popped &
           {popped == InterpResult.Left InterpError.StackUnderflow &
            currentResult == InterpResult.Left InterpError.StackUnderflow |
            popped == InterpResult.Right (Std.pair value nextState) &
            popPositive nextCount nextState remainingResult &
            {remainingResult == InterpResult.Left InterpError.StackUnderflow &
             currentResult == InterpResult.Left InterpError.StackUnderflow |
             remainingResult == InterpResult.Right
               (Std.pair remainingValues finalState) &
             currentResult == InterpResult.Right
               (Std.pair (value :: remainingValues) finalState)}}}
    }
  in
  ocanren {
    fresh positive, stackPointer, displacement, nextStackPointer, updatedState in
      Word32.signed_lto !(Word32.word 0) count positive &
      {positive == true & popPositive count state result |
       positive == false &
       rspOf state stackPointer &
       Word32.mulo count !(Word32.word 8) displacement &
       Word32.addo stackPointer displacement nextStackPointer &
       setStackPointer nextStackPointer state updatedState &
       result == InterpResult.Right (Std.pair [] updatedState)}
  }

let popTwo state result =
  ocanren {
    fresh popped, firstValue, secondValue, remainingState in
      popN !(Word32.word 2) state popped &
      {popped == InterpResult.Left InterpError.StackUnderflow &
       result == InterpResult.Left InterpError.StackUnderflow |
       popped == InterpResult.Right
         (Std.pair [firstValue; secondValue] remainingState) &
       result == InterpResult.Right
         (Std.pair (Std.pair firstValue secondValue) remainingState)}
  }

let popThree state result =
  ocanren {
    fresh popped, firstValue, secondValue, thirdValue, remainingState in
      popN !(Word32.word 3) state popped &
      {popped == InterpResult.Left InterpError.StackUnderflow &
       result == InterpResult.Left InterpError.StackUnderflow |
       popped == InterpResult.Right
         (Std.pair [firstValue; secondValue; thirdValue] remainingState) &
       result == InterpResult.Right
         (Std.pair (Std.triple firstValue secondValue thirdValue) remainingState)}
  }

let pushN values state updatedState =
  let rec insertValues address remaining originalCells updatedCells =
    ocanren {
      {remaining == [] & updatedCells == originalCells |
       fresh value, tail, nextAddress, afterTail in
         remaining == value :: tail &
         Word32.addo address !(Word32.word 8) nextAddress &
         insertValues nextAddress tail originalCells afterTail &
         ProtoStd.insertBinding Word32.eqo address value
           afterTail updatedCells}
    }
  in
  ocanren {
    fresh registers, stackCells, globals, inputs, outputs, memory, heapTop,
          flags, stackPointer, countNat, count, displacement, nextStackPointer,
          updatedRegisters, updatedStackCells in
      state == State.State (registers, Stack.Stack stackCells, globals,
                            inputs, outputs, memory, heapTop, flags) &
      updatedState == State.State
        (updatedRegisters, Stack.Stack updatedStackCells, globals,
         inputs, outputs, memory, heapTop, flags) &
      rspOf state stackPointer &
      Std.List.lengtho values countNat &
      Word32.from_nato countNat count &
      Word32.mulo count !(Word32.word 8) displacement &
      Word32.subo stackPointer displacement nextStackPointer &
      setStackPointer nextStackPointer state
        (State.State (updatedRegisters, Stack.Stack stackCells, globals,
          inputs, outputs, memory, heapTop, flags)) &
      insertValues nextStackPointer values stackCells updatedStackCells
  }

let readInt state operand result =
  let readRegister register =
    ocanren {
      fresh value in
        registerOf register state value &
        result == InterpResult.Right value
    }
  in
  let readStack index =
    ocanren {
      fresh found, value in
        stackRead index state found &
        {found == Some value & result == InterpResult.Right value |
         found == None &
         result == InterpResult.Left (InterpError.InvalidStackIndex index)}
    }
  in
  let readLiteral value =
    ocanren {
      Word32.wordo value & result == InterpResult.Right value
    }
  in
  let readGlobal address =
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            flags, found, storedAddress, value in
        Word32.wordo address &
        state == State.State (registers, stack, globals, inputs, outputs,
                              memory, heapTop, flags) &
        Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo address)
          globals found &
        {found == Some (Std.pair storedAddress value) &
         result == InterpResult.Right value |
         found == None &
         result == InterpResult.Left (InterpError.InvalidMemoryAddress address)}
    }
  in
  let readClosure offset =
    let closureRegister = Register.r15 () in
    ocanren {
      fresh address, memoryResult, memoryError, object_, entry, captures,
            lowBits, highBits, highPrefix, sign, quotient, captureIndex in
        registerOf !(closureRegister) state address &
        readMem address state memoryResult &
        {memoryResult == InterpResult.Left memoryError &
         result == InterpResult.Left memoryError |
         memoryResult == InterpResult.Right object_ &
         {object_ == MemObject.MemClosure (entry, captures) &
          Std.List.lengtho lowBits !(Std.nat 3) &
          Std.List.lengtho highBits !(Std.nat (Word32.width - 3)) &
          Std.List.appendo lowBits highBits offset &
          Std.List.lengtho highPrefix !(Std.nat (Word32.width - 4)) &
          Std.List.appendo highPrefix [sign] highBits &
          Std.List.appendo highBits [sign; sign; sign] quotient &
          Word32.subo quotient !(Word32.word 1) captureIndex &
          indexedValue captureIndex captures result |
          isClosure object_ false &
          result == InterpResult.Left (InterpError.InvalidMemoryAddress address)}}
    }
  in
  ocanren {
    fresh register, index, value, address, offset in
      {operand == Opnd.R register & readRegister register |
       operand == Opnd.S index & readStack index |
       operand == Opnd.L value & readLiteral value |
       operand == Opnd.IRIP address & readGlobal address |
       operand == Opnd.IR15 offset & readClosure offset}
  }

let indirectTargetAddress state operand result =
  ocanren {
    fresh readResult, readError, operandValue, registers, stack, globals,
          inputs, outputs, memory, heapTop, flags, found, storedAddress,
          object_, codeAddress, captures in
      readInt state operand readResult &
      {readResult == InterpResult.Left readError &
       result == InterpResult.Left readError |
       readResult == InterpResult.Right operandValue &
       state == State.State (registers, stack, globals, inputs, outputs,
                             memory, heapTop, flags) &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo operandValue)
         memory found &
       {found == None & result == InterpResult.Right operandValue |
        found == Some (Std.pair storedAddress object_) &
        {object_ == MemObject.MemClosure (codeAddress, captures) &
         result == InterpResult.Right codeAddress |
         isClosure object_ false &
         result == InterpResult.Right operandValue}}}
  }

let readAddr state operand result =
  let readStack index =
    ocanren {
      fresh framePointer, nextIndex, displacement, address in
        rbpOf state framePointer &
        Word32.addo index !(Word32.word 1) nextIndex &
        Word32.mulo nextIndex !(Word32.word 8) displacement &
        Word32.subo framePointer displacement address &
        result == InterpResult.Right address
    }
  in
  let readLiteral value =
    ocanren {
      Word32.wordo value & result == InterpResult.Right value
    }
  in
  let readRegister _register =
    ocanren {
      result == InterpResult.Left (InterpError.WriteToRegister
        !(ProtoStd.ByteString.inj "cannot take address of register"))
    }
  in
  let readGlobal address =
    ocanren {
      Word32.wordo address & result == InterpResult.Right address
    }
  in
  let readClosure offset =
    ocanren {
      Word32.wordo offset &
      result == InterpResult.Left
        (InterpError.InvalidMemoryAddress !(Word32.word (-1)))
    }
  in
  ocanren {
    fresh register, index, value, address, offset in
      {operand == Opnd.S index & readStack index |
       operand == Opnd.L value & readLiteral value |
       operand == Opnd.R register & readRegister register |
       operand == Opnd.IRIP address & readGlobal address |
       operand == Opnd.IR15 offset & readClosure offset}
  }

let writeClosureCapture state byteOffset newValue result =
  let closureRegister = Register.r15 () in
  let invalidOffset =
    ocanren {
      fresh belowMinimum, lowBits, highBits, firstBit, secondBit,
            thirdBit, anyLow, otherLow in
        Word32.signed_lto byteOffset !(Word32.word 8) belowMinimum &
        Std.List.lengtho lowBits !(Std.nat 3) &
        Std.List.lengtho highBits !(Std.nat (Word32.width - 3)) &
        Std.List.appendo lowBits highBits byteOffset &
        lowBits == [firstBit; secondBit; thirdBit] &
        Std.Bool.oro firstBit secondBit otherLow &
        Std.Bool.oro otherLow thirdBit anyLow &
        Std.Bool.oro belowMinimum anyLow true
    }
  in
  let validOffset =
    ocanren {
      fresh lowBits, highBits in
        Word32.signed_lto byteOffset !(Word32.word 8) false &
        Std.List.lengtho highBits !(Std.nat (Word32.width - 3)) &
        Std.List.appendo lowBits highBits byteOffset &
        lowBits == [false; false; false]
    }
  in
  let invalidCase =
    ocanren {
      invalidOffset &
      result == InterpResult.Left (InterpError.RuntimeFailure
        !(ProtoStd.ByteString.inj "Invalid closure capture offset"))
    }
  in
  let validCase =
    ocanren {
      fresh closureAddress, closureResult, memoryError, object_,
           codeAddress, capturedValues, lowBits, highBits, shifted, captureIndex,
           replacementResult, replacementError, updatedValues, updatedObject in
       validOffset &
       registerOf !(closureRegister) state closureAddress &
       readMem closureAddress state closureResult &
       {closureResult == InterpResult.Left memoryError &
        result == InterpResult.Left memoryError |
        closureResult == InterpResult.Right object_ &
        {object_ == MemObject.MemClosure (codeAddress, capturedValues) &
         Std.List.lengtho lowBits !(Std.nat 3) &
         Std.List.lengtho highBits !(Std.nat (Word32.width - 3)) &
         Std.List.appendo lowBits highBits byteOffset &
         Std.List.appendo highBits [false; false; false] shifted &
         Word32.subo shifted !(Word32.word 1) captureIndex &
         replaceElement captureIndex newValue capturedValues
           replacementResult &
         {replacementResult == InterpResult.Left replacementError &
          result == InterpResult.Left replacementError |
          replacementResult == InterpResult.Right updatedValues &
          updatedObject == MemObject.MemClosure (codeAddress, updatedValues) &
          writeMem closureAddress updatedObject state result} |
         isClosure object_ false &
         result == InterpResult.Left
           (InterpError.InvalidMemoryAddress closureAddress)}}
    }
  in
  ocanren {invalidCase | validCase}

let writeInt state operand value result =
  let writeRegister register =
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            flags, updatedRegisters in
        state == State.State (registers, stack, globals, inputs, outputs,
                              memory, heapTop, flags) &
        ProtoStd.insertBinding Std.eqo register value
          registers updatedRegisters &
        result == InterpResult.Right
          (State.State (updatedRegisters, stack, globals, inputs, outputs,
                        memory, heapTop, flags))
    }
  in
  let writeStack index =
    ocanren {
      fresh updatedState in
        stackWrite index value state updatedState &
        result == InterpResult.Right updatedState
    }
  in
  let writeLiteral _literal =
    ocanren {result == InterpResult.Left InterpError.WriteToLiteral}
  in
  let writeGlobal address =
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            flags, updatedGlobals in
        Word32.wordo address &
        state == State.State (registers, stack, globals, inputs, outputs,
                              memory, heapTop, flags) &
        ProtoStd.insertBinding Word32.eqo address value
          globals updatedGlobals &
        result == InterpResult.Right
          (State.State (registers, stack, updatedGlobals, inputs, outputs,
                        memory, heapTop, flags))
    }
  in
  let writeClosure offset = writeClosureCapture state offset value result in
  ocanren {
    fresh register, index, literal, address, offset in
      {operand == Opnd.R register & writeRegister register |
       operand == Opnd.S index & writeStack index |
       operand == Opnd.L literal & writeLiteral literal |
       operand == Opnd.IRIP address & writeGlobal address |
       operand == Opnd.IR15 offset & writeClosure offset}
  }

let writeRax state value result =
  let destination = Opnd.r (Register.rAX ()) in
  ocanren { writeInt state !(destination) value result }

let returnBoolean value state result =
  ocanren {
    fresh integer, boxed in
      {value == true & integer == !(Word32.word 1) |
       value == false & integer == !(Word32.word 0)} &
      boxInteger integer boxed &
      writeRax state boxed result
  }

let objectPattern state predicate result =
  let argument = Opnd.r (Register.rDI ()) in
  ocanren {
    fresh readResult, readError, value, matchResult, matchError, matches in
      readInt state !(argument) readResult &
      {readResult == InterpResult.Left readError &
       result == InterpResult.Left readError |
       readResult == InterpResult.Right value &
       matchObject state value predicate matchResult &
       {matchResult == InterpResult.Left matchError &
        result == InterpResult.Left matchError |
        matchResult == InterpResult.Right matches &
        returnBoolean matches state result}}
  }

let readBuiltinArgument state argumentIndex result =
  let argumentRegister = Opnd.r (Register.rDI ()) in
  ocanren {
    fresh addressResult, argumentsAddress, displacement, slotAddress,
          registers, cells, globals, inputs, outputs, memory, heapTop,
          flags, found, storedAddress, value in
      readInt state !(argumentRegister) addressResult &
      addressResult == InterpResult.Right argumentsAddress &
      Word32.mulo argumentIndex !(Word32.word 8) displacement &
      Word32.addo argumentsAddress displacement slotAddress &
      state == State.State (registers, Stack.Stack cells, globals, inputs,
                            outputs, memory, heapTop, flags) &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo slotAddress)
        cells found &
      {found == Some (Std.pair storedAddress value) &
       result == InterpResult.Right value |
       found == None & result == InterpResult.Left InterpError.StackUnderflow}
  }

let builtinArgumentCount state result =
  let countRegister = Opnd.r (Register.rSI ()) in
  let operationName = ProtoStd.ByteString.inj "builtin argument count" in
  ocanren {
    fresh readResult, encodedCount, decodedResult, decodeError,
          argumentCount, negative in
      readInt state !(countRegister) readResult &
      readResult == InterpResult.Right encodedCount &
      unboxInteger !(operationName) encodedCount decodedResult &
      {decodedResult == InterpResult.Left decodeError &
       result == InterpResult.Left decodeError |
       decodedResult == InterpResult.Right argumentCount &
       Word32.signed_lto argumentCount !(Word32.word 0) negative &
       {negative == true &
        result == InterpResult.Left (InterpError.RuntimeFailure
          !(ProtoStd.ByteString.inj "negative builtin argument count")) |
        negative == false & result == InterpResult.Right argumentCount}}
  }

let fillStackFromFiller config state result =
  let countOperand = Opnd.r (Register.rCX ()) in
  let sourceOperand = Opnd.r (Register.rSI ()) in
  let destinationOperand = Opnd.r (Register.rDI ()) in
  let countRegister = Register.rCX () in
  let sourceRegister = Register.rSI () in
  let destinationRegister = Register.rDI () in
  let fillerLabel = inj "filler" in
  let rec fillCells remaining address fillerValue cells updatedCells =
    ocanren {
      fresh isZero in
        Word32.eqo remaining !(Word32.word 0) isZero &
        {isZero == true & updatedCells == cells |
         isZero == false &
         fresh afterInsert, nextAddress, nextCount in
           ProtoStd.insertBinding Word32.eqo address fillerValue cells
             afterInsert &
           Word32.addo address !(Word32.word 8) nextAddress &
           Word32.subo remaining !(Word32.word 1) nextCount &
           fillCells nextCount nextAddress fillerValue afterInsert updatedCells}
    }
  in
  let negativeCount wordCount =
    ocanren {
      Word32.signed_lto wordCount !(Word32.word 0) true &
      result == InterpResult.Left (InterpError.RuntimeFailure
        !(ProtoStd.ByteString.inj "Repmovsl: negative word count"))
    }
  in
  let zeroCount wordCount =
    ocanren {
      Word32.eqo wordCount !(Word32.word 0) true &
      result == InterpResult.Right state
    }
  in
  let positiveCount wordCount sourceAddress destinationAddress =
    ocanren {
      fresh labels, main, strings, program, offsets, foundLabel,
            labelAddress, labelName, matchesFiller, fillerResult,
            fillerError, fillerValue, registers, cells, globals, inputs,
            outputs, memory, heapTop, flags, updatedCells,
            displacement, nextSource, nextDestination, afterDestination,
            afterSource, updatedRegisters in
        Word32.signed_lto !(Word32.word 0) wordCount true &
        config == ProgConfig.ProgConfig
          (labels, main, strings, program, offsets) &
        Std.List.lookupo
          (ProtoStd.matchesBinding Word32.eqo sourceAddress)
          labels foundLabel &
        {foundLabel == None &
         result == InterpResult.Left (InterpError.RuntimeFailure
           !(ProtoStd.ByteString.inj "Repmovsl: expected filler source")) |
         foundLabel == Some (Std.pair labelAddress labelName) &
         Std.eqo labelName !(fillerLabel) matchesFiller &
         {matchesFiller == false &
          result == InterpResult.Left (InterpError.RuntimeFailure
            !(ProtoStd.ByteString.inj "Repmovsl: expected filler source")) |
          matchesFiller == true &
          readInt state (Opnd.IRIP sourceAddress) fillerResult &
          {fillerResult == InterpResult.Left fillerError &
           result == InterpResult.Left fillerError |
           fillerResult == InterpResult.Right fillerValue &
           state == State.State (registers, Stack.Stack cells, globals,
                                 inputs, outputs, memory, heapTop, flags) &
           fillCells wordCount destinationAddress fillerValue cells
             updatedCells &
           Word32.mulo wordCount !(Word32.word 8) displacement &
           Word32.addo sourceAddress displacement nextSource &
           Word32.addo destinationAddress displacement nextDestination &
           ProtoStd.insertBinding Std.eqo !(destinationRegister)
             nextDestination registers afterDestination &
           ProtoStd.insertBinding Std.eqo !(sourceRegister)
             nextSource afterDestination afterSource &
           ProtoStd.insertBinding Std.eqo !(countRegister)
             !(Word32.word 0) afterSource updatedRegisters &
           result == InterpResult.Right
             (State.State (updatedRegisters, Stack.Stack updatedCells,
                           globals, inputs, outputs, memory, heapTop,
                           flags))}}}
    }
  in
  ocanren {
    fresh countResult, sourceResult, destinationResult, wordCount,
          sourceAddress, destinationAddress in
      readInt state !(countOperand) countResult &
      countResult == InterpResult.Right wordCount &
      readInt state !(sourceOperand) sourceResult &
      sourceResult == InterpResult.Right sourceAddress &
      readInt state !(destinationOperand) destinationResult &
      destinationResult == InterpResult.Right destinationAddress &
      {negativeCount wordCount | zeroCount wordCount |
       positiveCount wordCount sourceAddress destinationAddress}
  }

let renderRelations state =
  let rec showDigits radix digitCode places started number output =
    match places with
    | [] -> ocanren {number == !(Word32.word 0) & output == []}
    | place :: remaining ->
        let maximumDigit = if radix = 10 && place = 1_000_000_000 then 4
          else radix - 1 in
        conde (List.init (maximumDigit + 1) (fun digit ->
          let emit = started || digit <> 0 || remaining = [] in
          ocanren {
            fresh remainder, tail in
              {!(inj emit) == true &
               output == !(Word32.word (digitCode digit)) :: tail |
               !(inj emit) == false & output == tail} &
              Word32.lto number !(Word32.word (digit * place)) false &
              Word32.subo number !(Word32.word (digit * place)) remainder &
              Word32.lto remainder !(Word32.word place) true &
              showDigits !(radix) !(digitCode) !(remaining)
                !(started || digit <> 0) remainder tail
          }))
  in
  let showSigned number output =
    let places = [1_000_000_000; 100_000_000; 10_000_000;
      1_000_000; 100_000; 10_000; 1_000; 100; 10; 1] in
    let radix = 10 in
    let digitCode digit = 48 + digit in
    let notStarted = false in
    ocanren {
      fresh negative, magnitude, digits in
        Word32.signed_lto number !(Word32.word 0) negative &
        {negative == true &
         Word32.subo !(Word32.word 0) number magnitude &
         output == !(Word32.word 45) :: digits |
         negative == false & magnitude == number & output == digits} &
        showDigits !(radix) !(digitCode) !(places)
          !(notStarted) magnitude digits
    }
  in
  let showHex number output =
    let places = [0x1000_0000; 0x100_0000; 0x10_0000; 0x1_0000;
      0x1000; 0x100; 0x10; 1] in
    let hexCode digit = if digit < 10 then 48 + digit else 87 + digit in
    showDigits 16 hexCode places false number output
  in
  let rec joinTexts texts output =
    ocanren {
      {texts == [] & output == [] |
       fresh first in texts == [first] & output == first |
       fresh first, second, rest, afterFirst, afterSeparator in
         texts == first :: second :: rest &
         Std.List.appendo first afterFirst output &
         Std.List.appendo !(ProtoStd.ByteString.inj ", ")
           afterSeparator afterFirst &
         joinTexts (second :: rest) afterSeparator}
    }
  in
  let rec renderValue visited value result =
    let oddCase = ocanren {
      fresh remainingBits, decoded, number, text in
        value == true :: remainingBits &
        unboxInteger !(ProtoStd.ByteString.inj "string") value decoded &
        decoded == InterpResult.Right number &
        showSigned number text & result == InterpResult.Right text
    } in
    let evenCase = ocanren {
      fresh remainingBits, found, memoryResult, memoryError, object_,
            ancestors, characters, elements, codeAddress, captures,
            tag, fields in
        value == false :: remainingBits &
        Std.List.lookupo (Word32.eqo value) visited found &
        {found == Some value &
         result == InterpResult.Left (InterpError.RuntimeFailure
           !(ProtoStd.ByteString.inj "string: cyclic object")) |
         found == None &
         readMem value state memoryResult &
         {memoryResult == InterpResult.Left memoryError &
          result == InterpResult.Left memoryError |
          memoryResult == InterpResult.Right object_ &
          ancestors == value :: visited &
          {object_ == MemObject.MemString characters &
           renderString characters result |
           object_ == MemObject.MemArray elements &
           renderArray ancestors elements result |
           object_ == MemObject.MemClosure (codeAddress, captures) &
           renderClosure ancestors codeAddress captures result |
           object_ == MemObject.MemSexp (tag, fields) &
           renderSexp ancestors tag fields result}}}
    } in
    Word32.wordo value &&& conde [oddCase; evenCase]
  and renderValues visited values result =
    ocanren {
      {values == [] & result == InterpResult.Right [] |
       fresh first, remaining, firstResult, firstError, firstText,
             restResult, restError, restTexts in
         values == first :: remaining &
         renderValue visited first firstResult &
         {firstResult == InterpResult.Left firstError &
          result == InterpResult.Left firstError |
          firstResult == InterpResult.Right firstText &
          renderValues visited remaining restResult &
          {restResult == InterpResult.Left restError &
           result == InterpResult.Left restError |
           restResult == InterpResult.Right restTexts &
           result == InterpResult.Right (firstText :: restTexts)}}}
    }
  and renderListFields visited fields result =
    ocanren {
      {fields == [] & result == InterpResult.Right [] |
       fresh firstValue, remainingList, firstResult, firstError, firstText,
             leastBit, remainingBits, found, memoryResult, memoryError,
             object_, tag, nextFields, nextResult, nextError, nextTexts in
         fields == [firstValue; remainingList] &
         renderValue visited firstValue firstResult &
         {firstResult == InterpResult.Left firstError &
          result == InterpResult.Left firstError |
          firstResult == InterpResult.Right firstText &
          Word32.wordo remainingList &
          remainingList == leastBit :: remainingBits &
          {leastBit == true &
           result == InterpResult.Right [firstText] |
           leastBit == false &
           Std.List.lookupo (Word32.eqo remainingList) visited found &
           {found == Some remainingList &
            result == InterpResult.Left (InterpError.RuntimeFailure
              !(ProtoStd.ByteString.inj "string: cyclic list")) |
            found == None &
            readMem remainingList state memoryResult &
            {memoryResult == InterpResult.Left memoryError &
             result == InterpResult.Left memoryError |
             memoryResult == InterpResult.Right object_ &
             {object_ == MemObject.MemSexp (tag, nextFields) &
              renderListFields (remainingList :: visited) nextFields nextResult &
              {nextResult == InterpResult.Left nextError &
               result == InterpResult.Left nextError |
               nextResult == InterpResult.Right nextTexts &
               result == InterpResult.Right (firstText :: nextTexts)} |
              isSexp object_ false &
              result == InterpResult.Left (InterpError.RuntimeFailure
                !(ProtoStd.ByteString.inj "string: invalid list tail"))}}}}} |
       fresh only in
         fields == [only] &
         result == InterpResult.Left (InterpError.RuntimeFailure
           !(ProtoStd.ByteString.inj "string: invalid cons fields")) |
       fresh first, second, third, rest in
         fields == first :: second :: third :: rest &
         result == InterpResult.Left (InterpError.RuntimeFailure
           !(ProtoStd.ByteString.inj "string: invalid cons fields"))}
    }
  and renderString characters result =
    ocanren {
      fresh quoted, output in
        Std.List.appendo characters !(ProtoStd.ByteString.inj "\"") quoted &
        Std.List.appendo !(ProtoStd.ByteString.inj "\"") quoted output &
        result == InterpResult.Right output
    }
  and renderArray visited elements result =
    ocanren {
      fresh renderedResult, renderError, texts, joined, closed, output in
        renderValues visited elements renderedResult &
        {renderedResult == InterpResult.Left renderError &
         result == InterpResult.Left renderError |
         renderedResult == InterpResult.Right texts &
         joinTexts texts joined &
         Std.List.appendo joined !(ProtoStd.ByteString.inj "]") closed &
         Std.List.appendo !(ProtoStd.ByteString.inj "[") closed output &
         result == InterpResult.Right output}
    }
  and renderClosure visited codeAddress captures result =
    ocanren {
      fresh renderedResult, renderError, texts, hexDigits, hexAddress,
            joined, closed, output in
        renderValues visited captures renderedResult &
        {renderedResult == InterpResult.Left renderError &
         result == InterpResult.Left renderError |
         renderedResult == InterpResult.Right texts &
         showHex codeAddress hexDigits &
         Std.List.appendo !(ProtoStd.ByteString.inj "0x")
           hexDigits hexAddress &
         joinTexts (hexAddress :: texts) joined &
         Std.List.appendo joined !(ProtoStd.ByteString.inj ">") closed &
         Std.List.appendo !(ProtoStd.ByteString.inj "<closure ")
           closed output &
         result == InterpResult.Right output}
    }
  and renderSexp visited encodedTag fields result =
    ocanren {
      fresh tagResult, tagError, tag, tagName, isCons,
            renderedResult, renderError, texts, joined, closed,
            named, output in
        unboxInteger !(ProtoStd.ByteString.inj "string tag")
          encodedTag tagResult &
        {tagResult == InterpResult.Left tagError &
         result == InterpResult.Left tagError |
         tagResult == InterpResult.Right tag &
         decodeTagName tag tagName &
         Std.eqo tagName !(ProtoStd.ByteString.inj "cons") isCons &
         {isCons == true &
          renderListFields visited fields renderedResult &
          {renderedResult == InterpResult.Left renderError &
           result == InterpResult.Left renderError |
           renderedResult == InterpResult.Right texts &
           joinTexts texts joined &
           Std.List.appendo joined !(ProtoStd.ByteString.inj "}") closed &
           Std.List.appendo !(ProtoStd.ByteString.inj "{") closed output &
           result == InterpResult.Right output} |
          isCons == false &
          {fields == [] & result == InterpResult.Right tagName |
           fresh first, rest in
             fields == first :: rest &
             renderValues visited fields renderedResult &
             {renderedResult == InterpResult.Left renderError &
              result == InterpResult.Left renderError |
              renderedResult == InterpResult.Right texts &
              joinTexts texts joined &
              Std.List.appendo joined !(ProtoStd.ByteString.inj ")") closed &
              Std.List.appendo !(ProtoStd.ByteString.inj " (") closed named &
              Std.List.appendo tagName named output &
              result == InterpResult.Right output}}}}
    }
  in
  (renderValue, renderListFields)

let renderBuiltinValue state visited value result =
  let renderValue, _ = renderRelations state in
  renderValue visited value result

let renderListFields state visited fields result =
  let _, renderFields = renderRelations state in
  renderFields visited fields result

let alloc object_ state result =
  ocanren {
    fresh registers, stack, globals, inputs, outputs, memory, address,
          updatedMemory, nextAddress, flags in
      state == State.State (registers, stack, globals, inputs, outputs,
                            memory, address, flags) &
      result == Std.pair address
        (State.State (registers, stack, globals, inputs, outputs,
                      updatedMemory, nextAddress, flags)) &
      Word32.addo address !(Word32.word 2) nextAddress &
      ProtoStd.insertBinding Word32.eqo address object_ memory updatedMemory
  }

let returnAllocated object_ state result =
  ocanren {
    fresh address, allocatedState in
      alloc object_ state (Std.pair address allocatedState) &
      writeRax allocatedState address result
  }

let dispatchBuiltin config name state result =
  let readRegister register continuation target =
    let operand = Opnd.r register in
    ocanren {
      fresh readResult in
        readInt state !(operand) readResult &
        ProtoStd.bind target readResult (Fun.flip continuation target)
    }
  in
  let readArgument index continuation target =
    ocanren {
      fresh readResult in
        readBuiltinArgument state index readResult &
        ProtoStd.bind target readResult (Fun.flip continuation target)
    }
  in
  let readObject address continuation target =
    ocanren {
      fresh readResult in
        readMem address state readResult &
        ProtoStd.bind target readResult (Fun.flip continuation target)
    }
  in
  let decodeBuiltinInteger operation encoded continuation target =
    ocanren {
      fresh decoded in
        unboxInteger !(ProtoStd.ByteString.inj operation) encoded decoded &
        ProtoStd.bind target decoded (Fun.flip continuation target)
    }
  in
  let rec readArguments index count target =
    let consume value restResult =
      let prepend tail output =
        ocanren {output == InterpResult.Right (value :: tail)}
      in
      ocanren {
        fresh nextIndex, remainingCount, tailResult in
          Word32.addo index !(Word32.word 1) nextIndex &
          Word32.subo count !(Word32.word 1) remainingCount &
          readArguments nextIndex remainingCount tailResult &
          ProtoStd.bind restResult tailResult (Fun.flip prepend restResult)
      }
    in
    ocanren {
      fresh isZero in
        Word32.eqo count !(Word32.word 0) isZero &
        {isZero == true & target == InterpResult.Right [] |
         isZero == false &
         readArgument index consume target}
    }
  in
  let rec beforeNul source prefix =
    ocanren {
      {source == [] & prefix == [] |
       fresh remaining in
         source == !(Word32.word 0) :: remaining & prefix == [] |
       fresh character, remaining, prefixTail in
         source == character :: remaining &
         Word32.eqo character !(Word32.word 0) false &
         prefix == character :: prefixTail &
         beforeNul remaining prefixTail}
    }
  in
  let readBuiltin target =
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            flags, inputValue, remainingInput, boxed in
        state == State.State (registers, stack, globals, inputs, outputs,
                              memory, heapTop, flags) &
        {inputs == [] & target == InterpResult.Left
           (InterpError.RuntimeFailure
             !(ProtoStd.ByteString.inj "read: no input available")) |
         inputs == inputValue :: remainingInput &
         boxInteger inputValue boxed &
         writeRax (State.State (registers, stack, globals, remainingInput,
           outputs, memory, heapTop, flags)) boxed target}
    }
  in
  let writeBuiltin target =
    readRegister (Register.rDI ()) (fun argument output ->
      decodeBuiltinInteger "write" argument (fun outputValue next ->
        ocanren {
          fresh registers, stack, globals, inputs, outputs, memory,
                heapTop, flags, updatedOutputs in
            state == State.State (registers, stack, globals, inputs,
                                   outputs, memory, heapTop, flags) &
            Std.List.appendo outputs [outputValue] updatedOutputs &
            writeRax (State.State (registers, stack, globals, inputs,
              updatedOutputs, memory, heapTop, flags))
              !(Word32.word 1) next
        }) output) target
  in
  let lengthBuiltin target =
    let objectLength object_ length =
      ocanren {
        fresh characters, elements, tag, fields, codeAddress, captures,
              countNat, count in
          {object_ == MemObject.MemString characters &
           Std.List.lengtho characters countNat &
           Word32.from_nato countNat length |
           object_ == MemObject.MemArray elements &
           Std.List.lengtho elements countNat &
           Word32.from_nato countNat length |
           object_ == MemObject.MemSexp (tag, fields) &
           Std.List.lengtho fields countNat &
           Word32.from_nato countNat length |
           object_ == MemObject.MemClosure (codeAddress, captures) &
           Std.List.lengtho captures countNat &
           Word32.from_nato countNat count &
           Word32.addo count !(Word32.word 1) length}
      }
    in
    readRegister (Register.rDI ()) (fun address output ->
      readObject address (fun object_ next ->
        ocanren {
          fresh length, boxed in
            objectLength object_ length &
            boxInteger length boxed &
            writeRax state boxed next
        }) output) target
  in
  let tagBuiltin target =
    let matchesTag expectedTag expectedCount object_ matches =
      ocanren {
        fresh actualTag, fields, countNat, count, sameTag, sameCount in
          {object_ == MemObject.MemSexp (actualTag, fields) &
           Std.List.lengtho fields countNat &
           Word32.from_nato countNat count &
           Word32.eqo actualTag expectedTag sameTag &
           Word32.eqo count expectedCount sameCount &
           Std.Bool.ando sameTag sameCount matches |
           isSexp object_ false & matches == false}
      }
    in
    let returnMatch yes output = returnBoolean yes state output in
    readRegister (Register.rDI ()) (fun value next ->
      readRegister (Register.rSI ()) (fun expectedTag afterTag ->
        readRegister (Register.rDX ()) (fun encodedCount afterCount ->
          decodeBuiltinInteger ".tag field count" encodedCount
            (fun count afterDecode ->
              decodeBuiltinInteger ".tag tag" expectedTag
                (fun _tag output ->
                  ocanren {
                    fresh matched in
                      matchObject state value
                        (matchesTag expectedTag count) matched &
                      ProtoStd.bind output matched (Fun.flip returnMatch output)
                  }) afterDecode) afterCount) afterTag) next) target
  in
  let constantStringBuiltin target =
    let allocatePrefix characters next =
      ocanren {
        fresh prefix in
          beforeNul characters prefix &
          returnAllocated (MemObject.MemString prefix) state next
      }
    in
    readArgument (Word32.word 0) (fun address output ->
      ocanren {
        fresh charactersResult in
          readConst config address charactersResult &
          ProtoStd.bind output charactersResult (Fun.flip allocatePrefix output)
      }) target
  in
  let stringBuiltin target =
    let allocateString characters next =
      returnAllocated (MemObject.memString characters) state next
    in
    readArgument (Word32.word 0) (fun value output ->
      ocanren {
        fresh rendered in
          renderBuiltinValue state [] value rendered &
          ProtoStd.bind output rendered (Fun.flip allocateString output)
      }) target
  in
  let elemBuiltin target =
    let boxCharacter character result =
      ocanren {
        fresh boxed in
          boxInteger character boxed &
          result == InterpResult.Right boxed
      }
    in
    let writeValue value output = writeRax state value output in
    let select object_ index output =
      ocanren {
        fresh elements, tag, fields, codeAddress, captures, characters,
              selected in
          {object_ == MemObject.MemArray elements &
           indexedValue index elements output |
           object_ == MemObject.MemSexp (tag, fields) &
           indexedValue index fields output |
           object_ == MemObject.MemClosure (codeAddress, captures) &
           indexedValue index (codeAddress :: captures) output |
           object_ == MemObject.MemString characters &
           indexedValue index characters selected &
           ProtoStd.bind output selected (Fun.flip boxCharacter output)}
      }
    in
    readRegister (Register.rDI ()) (fun address next ->
      readRegister (Register.rSI ()) (fun encodedIndex afterIndex ->
        decodeBuiltinInteger ".elem" encodedIndex (fun index afterDecode ->
          readObject address (fun object_ afterObject ->
            ocanren {
              fresh selected in
                select object_ index selected &
                ProtoStd.bind afterObject selected (Fun.flip writeValue afterObject)
            }) afterDecode) afterIndex) next) target
  in
  let sexpBuiltin target =
    let readFields fieldCount output =
      let allocate fields tag final =
        let acceptTag _decoded final =
          returnAllocated (MemObject.memSexp tag fields) state final
        in
        decodeBuiltinInteger ".sexp tag" tag acceptTag final
      in
      let consume fields afterFields =
        readArgument fieldCount (allocate fields) afterFields
      in
      ocanren {
        fresh fieldsResult in
          readArguments !(Word32.word 0) fieldCount fieldsResult &
          ProtoStd.bind output fieldsResult (Fun.flip consume output)
      }
    in
    let counted count output =
      ocanren {
        fresh missing, fieldCount in
          Word32.lto count !(Word32.word 1) missing &
          {missing == true & output == InterpResult.Left
             (InterpError.RuntimeFailure
               !(ProtoStd.ByteString.inj ".sexp: missing tag")) |
           missing == false &
           Word32.subo count !(Word32.word 1) fieldCount &
           readFields fieldCount output}
      }
    in
    ocanren {
      fresh countResult in
        builtinArgumentCount state countResult &
        ProtoStd.bind target countResult (Fun.flip counted target)
    }
  in
  let arrayBuiltin target =
    let allocate elements next =
      returnAllocated (MemObject.memArray elements) state next
    in
    let counted count output =
      ocanren {
        fresh elementsResult in
          readArguments !(Word32.word 0) count elementsResult &
          ProtoStd.bind output elementsResult (Fun.flip allocate output)
      }
    in
    ocanren {
      fresh countResult in
        builtinArgumentCount state countResult &
        ProtoStd.bind target countResult (Fun.flip counted target)
    }
  in
  let closureBuiltin target =
    let counted captureCount output =
      readArgument (Word32.word 0) (fun codeAddress afterAddress ->
        let allocate captures next =
          returnAllocated
            (MemObject.memClosure codeAddress captures) state next
        in
        ocanren {
          fresh capturesResult in
            readArguments !(Word32.word 1) captureCount capturesResult &
            ProtoStd.bind afterAddress capturesResult (Fun.flip allocate afterAddress)
        }) output
    in
    ocanren {
      fresh countResult in
        builtinArgumentCount state countResult &
        ProtoStd.bind target countResult (Fun.flip counted target)
    }
  in
  let arrayPatternBuiltin target =
    let returnMatch yes output = returnBoolean yes state output in
    readRegister (Register.rDI ()) (fun value next ->
      readRegister (Register.rSI ()) (fun encodedLength afterLength ->
        decodeBuiltinInteger ".array_patt" encodedLength (fun expectedLength afterDecode ->
          let predicate object_ matches =
            ocanren {
              fresh elements, countNat, count in
                {object_ == MemObject.MemArray elements &
                 Std.List.lengtho elements countNat &
                 Word32.from_nato countNat count &
                 Word32.eqo count expectedLength matches |
                 isArray object_ false & matches == false}
            }
          in
          ocanren {
            fresh matched in
              matchObject state value predicate matched &
              ProtoStd.bind afterDecode matched (Fun.flip returnMatch afterDecode)
          }) afterLength) next) target
  in
  let stringPatternBuiltin target =
    let returnMatch yes output = returnBoolean yes state output in
    readRegister (Register.rDI ()) (fun value next ->
      readRegister (Register.rSI ()) (fun patternAddress afterAddress ->
        let matchesExpected expected object_ matches =
          ocanren {
            fresh actual in
              {object_ == MemObject.MemString actual &
               Std.eqo actual expected matches |
               isString object_ false & matches == false}
          }
        in
        let checkExpected expected afterPattern =
          ocanren {
            fresh matched in
              matchObject state value (matchesExpected expected) matched &
              ProtoStd.bind afterPattern matched (Fun.flip returnMatch afterPattern)
          }
        in
        readObject patternAddress (fun patternObject afterPattern ->
          ocanren {
            fresh expected in
              {patternObject == MemObject.MemString expected &
               checkExpected expected afterPattern |
               isString patternObject false &
               afterPattern == InterpResult.Left
                 (InterpError.RuntimeFailure
                   !(ProtoStd.ByteString.inj
                     ".string_patt: expected string pattern"))}
          }) afterAddress) next) target
  in
  let boxedPatternBuiltin target =
    readRegister (Register.rDI ()) (fun value output ->
      ocanren {
        fresh leastBit, remainingBits, boxed in
          Word32.wordo value & value == leastBit :: remainingBits &
          Std.Bool.noto leastBit boxed &
          returnBoolean boxed state output
      }) target
  in
  let unboxedPatternBuiltin target =
    readRegister (Register.rDI ()) (fun value output ->
      ocanren {
        fresh leastBit, remainingBits in
          Word32.wordo value & value == leastBit :: remainingBits &
          returnBoolean leastBit state output
      }) target
  in
  let arrayTagPatternBuiltin target = objectPattern state isArray target in
  let stringTagPatternBuiltin target = objectPattern state isString target in
  let sexpTagPatternBuiltin target = objectPattern state isSexp target in
  let closureTagPatternBuiltin target = objectPattern state isClosure target in
  let staBuiltin target =
    let updateArray index newValue elements updated =
      let wrap changed output =
        ocanren {output == InterpResult.Right (MemObject.MemArray changed)}
      in
      ocanren {
        fresh replaced in
          replaceElement index newValue elements replaced &
          ProtoStd.bind updated replaced (Fun.flip wrap updated)
      }
    in
    let updateSexp index newValue tag fields updated =
      let wrap changed output =
        ocanren {output == InterpResult.Right (MemObject.MemSexp (tag, changed))}
      in
      ocanren {
        fresh replaced in
          replaceElement index newValue fields replaced &
          ProtoStd.bind updated replaced (Fun.flip wrap updated)
      }
    in
    let updateString index newValue characters updated =
      let wrap changed output =
        ocanren {output == InterpResult.Right (MemObject.MemString changed)}
      in
      let replaceCode decoded output =
        ocanren {
          fresh lowBits, highBits, encodedCharacter, replaced in
            Std.List.lengtho lowBits !(Std.nat 8) &
            Std.List.lengtho highBits !(Std.nat 24) &
            Std.List.appendo lowBits highBits decoded &
            Std.List.appendo lowBits
              !(Std.list inj (List.init 24 (fun _ -> false)))
              encodedCharacter &
            replaceElement index encodedCharacter characters replaced &
            ProtoStd.bind output replaced (Fun.flip wrap output)
        }
      in
      ocanren {
        fresh characterCode in
          unboxInteger !(ProtoStd.ByteString.inj ".sta character")
            newValue characterCode &
          ProtoStd.bind updated characterCode (Fun.flip replaceCode updated)
      }
    in
    let updateObject index newValue object_ updated =
      ocanren {
        fresh elements, fields, tag, characters in
          {object_ == MemObject.MemArray elements &
           updateArray index newValue elements updated |
           object_ == MemObject.MemSexp (tag, fields) &
           updateSexp index newValue tag fields updated |
           object_ == MemObject.MemString characters &
           updateString index newValue characters updated |
           isArray object_ false & isSexp object_ false &
           isString object_ false &
           updated == InterpResult.Left
             (InterpError.RuntimeFailure
               !(ProtoStd.ByteString.inj
                 ".sta: expected array, S-expression or string"))}
      }
    in
    readRegister (Register.rDI ()) (fun address next ->
      readRegister (Register.rSI ()) (fun encodedIndex afterIndex ->
        readRegister (Register.rDX ()) (fun newValue afterValue ->
          decodeBuiltinInteger ".sta" encodedIndex (fun index afterDecode ->
            readObject address (fun object_ afterObject ->
              let writeState updatedState output =
                writeRax updatedState newValue output
              in
              let writeChanged changed afterUpdate =
                ocanren {
                  fresh written in
                    writeMem address changed state written &
                    ProtoStd.bind afterUpdate written (Fun.flip writeState afterUpdate)
                }
              in
              ocanren {
                fresh updatedObject in
                  updateObject index newValue object_ updatedObject &
                  ProtoStd.bind afterObject updatedObject (Fun.flip writeChanged afterObject)
              }) afterDecode) afterValue) afterIndex) next) target
  in
  let failureBuiltin target =
    readRegister (Register.rDI ()) (fun address output ->
      let failedMessage object_ afterObject =
        ocanren {
          fresh characters in
            {object_ == MemObject.MemString characters &
             afterObject == InterpResult.Left
               (InterpError.RuntimeFailure characters) |
             isString object_ false &
             afterObject == InterpResult.Left
               (InterpError.RuntimeFailure
                 !(ProtoStd.ByteString.inj
                   "failure: expected message string"))}
        }
      in
      ocanren {
        fresh labels, main, strings, program, offsets, found,
              boundAddress, message in
          config == ProgConfig.ProgConfig
            (labels, main, strings, program, offsets) &
          Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo address)
            strings found &
          {found == Some (Std.pair boundAddress message) &
           output == InterpResult.Left (InterpError.RuntimeFailure message) |
           found == None &
           readObject address failedMessage output}
      }) target
  in
  let matchFailureBuiltin target =
    ocanren {target == InterpResult.Left InterpError.MatchFailure}
  in
  let noOpBuiltin target =
    ocanren {
      fresh names, found in
        noOpBuiltins names &
        Std.List.lookupo (Std.eqo name) names found &
        found == Some name & target == InterpResult.Right state
    }
  in
  let unknownBuiltin target =
    let known = Std.list ProtoStd.ByteString.inj
      ["read"; "write"; "length"; ".tag"; ".string"; "string";
       ".elem"; ".sexp"; ".array"; ".closure"; ".array_patt";
       ".string_patt"; ".boxed_patt"; ".unboxed_patt";
       ".array_tag_patt"; ".string_tag_patt"; ".sexp_tag_patt";
       ".closure_tag_patt"; ".sta"; "failure"; ".match_failure"] in
    ocanren {
      fresh knownMatch, noOpNames, noOpMatch in
        Std.List.lookupo (Std.eqo name) !(known) knownMatch &
        knownMatch == None & noOpBuiltins noOpNames &
        Std.List.lookupo (Std.eqo name) noOpNames noOpMatch &
        noOpMatch == None &
        target == InterpResult.Left (InterpError.UnknownBuiltin name)
    }
  in
  conde [
    ocanren {name == !(ProtoStd.ByteString.inj "read") & readBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj "write") & writeBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj "length") & lengthBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".tag") & tagBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".string") & constantStringBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj "string") & stringBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".elem") & elemBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".sexp") & sexpBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".array") & arrayBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".closure") & closureBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".array_patt") & arrayPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".string_patt") & stringPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".boxed_patt") & boxedPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".unboxed_patt") & unboxedPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".array_tag_patt") & arrayTagPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".string_tag_patt") & stringTagPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".sexp_tag_patt") & sexpTagPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".closure_tag_patt") & closureTagPatternBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".sta") & staBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj "failure") & failureBuiltin result};
    ocanren {name == !(ProtoStd.ByteString.inj ".match_failure") & matchFailureBuiltin result};
    noOpBuiltin result;
    unknownBuiltin result
  ]

let jumpToAddress config state targetAddress result =
  let finish nextState instructions =
    ocanren {result == InterpResult.Right (Std.pair nextState instructions)}
  in
  let jumpToInstruction =
    ocanren {
      fresh lookupResult in
        lookupOff config targetAddress lookupResult &
        ProtoStd.bind result lookupResult (finish state)
    }
  in
  let jumpToBuiltin builtinName =
    let afterPop returned =
      ocanren {
        fresh returnAddress, callerState, lookupResult in
          returned == Std.pair returnAddress callerState &
          lookupOff config returnAddress lookupResult &
          ProtoStd.bind result lookupResult (finish callerState)
      }
    in
    let afterDispatch returnedState =
      ocanren {
        fresh popped in
          stackPop returnedState popped &
          ProtoStd.bind result popped afterPop
      }
    in
    ocanren {
      fresh dispatched in
        dispatchBuiltin config builtinName state dispatched &
        ProtoStd.bind result dispatched afterDispatch
    }
  in
  ocanren {
    fresh builtinName, resolved in
      builtinAtAddress config targetAddress resolved &
      {resolved == Some builtinName & jumpToBuiltin builtinName |
       resolved == None & jumpToInstruction}
  }

let signedDivide128 highHalf lowHalf divisor result =
  ocanren {
    fresh divisorIsZero in
      Word32.wordo highHalf & Word32.wordo lowHalf &
      Word32.eqo divisor !(Word32.word 0) divisorIsZero &
      {divisorIsZero == true & result == InterpResult.Left InterpError.DivisionByZero |
       divisorIsZero == false &
       fresh quotient, remainder, overflow in
         Word32.signed_divmod64o highHalf lowHalf divisor quotient remainder overflow &
         {overflow == true & result == InterpResult.Left InterpError.DivisionOverflow |
          overflow == false & result == InterpResult.Right (Std.pair quotient remainder)}}
  }

let step config state instructions result =
  let finish remaining updated =
    ocanren {result == InterpResult.Right (Std.pair updated remaining)}
  in
  let read operand continuation =
    Fresh.one (fun readResult ->
      readInt state operand readResult &&&
      ProtoStd.bind result readResult continuation)
  in
  let write source destination value remaining =
    Fresh.one (fun written ->
      writeInt source destination value written &&&
      ProtoStd.bind result written (finish remaining))
  in
  let withFlags flags updated =
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            previousFlags in
        state == State.State (registers, stack, globals, inputs, outputs,
                              memory, heapTop, previousFlags) &
        updated == State.State (registers, stack, globals, inputs, outputs,
                                memory, heapTop, flags)
    }
  in
  let returnOffset remaining address =
    ocanren {
      fresh labels, main, strings, program, offsets, programLength,
            remainingLength, programCount, remainingCount in
        config == ProgConfig.ProgConfig
          (labels, main, strings, program, offsets) &
        Std.List.lengtho program programLength &
        Std.List.lengtho remaining remainingLength &
        Word32.from_nato programLength programCount &
        Word32.from_nato remainingLength remainingCount &
        Word32.subo programCount remainingCount address
    }
  in
  let mov source destination remaining =
    read source (fun value -> write state destination value remaining)
  in
  let lea source destination remaining =
    Fresh.one (fun addressResult ->
      readAddr state source addressResult &&&
      ProtoStd.bind result addressResult
        (fun address -> write state destination address remaining))
  in
  let binop operator source destination remaining =
    let knownOperators = Std.list ProtoStd.ByteString.inj
      ["+"; "-"; "*"; "&&"; "!!"; "^"; "cmp"; "test"] in
    let updateLogic value =
      ocanren {
        fresh flags, updated in
          flagsFromLogic value flags &
          withFlags flags updated &
          write updated destination value remaining
      }
    in
    let compare left right =
      ocanren {
        fresh flags, updated in
          flagsFromSub right left flags &
          withFlags flags updated & finish remaining updated
      }
    in
    let test left right =
      ocanren {
        fresh value, flags, updated in
          Word32.ando left right value &
          flagsFromLogic value flags &
          withFlags flags updated & finish remaining updated
      }
    in
    let calculate left right =
      ocanren {
        fresh value in
          {operator == !(ProtoStd.ByteString.inj "+") & Word32.addo left right value &
           write state destination value remaining |
           operator == !(ProtoStd.ByteString.inj "-") & Word32.subo right left value &
           write state destination value remaining |
           operator == !(ProtoStd.ByteString.inj "*") & Word32.mulo left right value &
           write state destination value remaining |
           operator == !(ProtoStd.ByteString.inj "&&") & Word32.ando left right value &
           updateLogic value |
           operator == !(ProtoStd.ByteString.inj "!!") & Word32.oro left right value &
           updateLogic value |
           operator == !(ProtoStd.ByteString.inj "^") & Word32.xoro left right value &
           updateLogic value |
           operator == !(ProtoStd.ByteString.inj "cmp") & compare left right |
           operator == !(ProtoStd.ByteString.inj "test") & test left right |
           fresh known, message in
             Std.List.lookupo (Std.eqo operator) !(knownOperators) known &
             known == None &
             Std.List.appendo !(ProtoStd.ByteString.inj "binop ") operator
               message &
             result == InterpResult.Left (InterpError.UnknownBuiltin message)}
      }
    in
    read source (fun left ->
      read destination (fun right -> calculate left right))
  in
  let idiv operand remaining =
    let accumulatorRegister = Register.rAX () in
    let remainderRegister = Register.rDX () in
    let writeQuotient quotient firstState =
      let accumulator = Opnd.r (Register.rAX ()) in
      ocanren {write firstState !(accumulator) quotient remaining}
    in
    let writeDivision divided =
      let remainderRegister = Opnd.r (Register.rDX ()) in
      ocanren {
        fresh quotient, remainder, firstWrite in
          divided == Std.pair quotient remainder &
          writeInt state !(remainderRegister) remainder firstWrite &
          ProtoStd.bind result firstWrite (writeQuotient quotient)
      }
    in
    let divide divisor =
      ocanren {
        fresh lowHalf, highHalf, divided in
          registerOf !(accumulatorRegister) state lowHalf &
          registerOf !(remainderRegister) state highHalf &
          signedDivide128 highHalf lowHalf divisor divided &
          ProtoStd.bind result divided writeDivision
      }
    in
    read operand divide
  in
  let cltd remaining =
    let accumulatorRegister = Register.rAX () in
    let destination = Opnd.r (Register.rDX ()) in
    ocanren {
      fresh accumulator, negative, extension in
        registerOf !(accumulatorRegister) state accumulator &
        Word32.signed_lto accumulator !(Word32.word 0) negative &
        {negative == true & extension == !(Word32.word (-1)) |
         negative == false & extension == !(Word32.word 0)} &
        write state !(destination) extension remaining
    }
  in
  let set suffix register remaining =
    let destination = Opnd.r register in
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            flags, condition, current, lowByte, updated in
        state == State.State (registers, stack, globals, inputs, outputs,
                              memory, heapTop, flags) &
        evalCond suffix flags condition &
        registerOf register state current &
        {condition == true & lowByte == !(Word32.word 1) |
         condition == false & lowByte == !(Word32.word 0)} &
        Word32.set_low_byteo current lowByte updated &
        write state !(destination) updated remaining
    }
  in
  let push source remaining =
    read source (fun value ->
      Fresh.one (fun updated ->
        stackPush value state updated &&& finish remaining updated))
  in
  let pop destination remaining =
    let afterPop popped =
      ocanren {
        fresh value, updated in
          popped == Std.pair value updated &
          write updated destination value remaining
      }
    in
    Fresh.one (fun popped ->
      stackPop state popped &&& ProtoStd.bind result popped afterPop)
  in
  let call address remaining =
    let afterLookup target =
      ocanren {
        fresh returnAddress, updated in
          returnOffset remaining returnAddress &
          stackPush returnAddress state updated & finish target updated
      }
    in
    Fresh.one (fun lookedUp ->
      lookupOff config address lookedUp &&&
      ProtoStd.bind result lookedUp afterLookup)
  in
  let builtin name remaining =
    Fresh.one (fun dispatched ->
      dispatchBuiltin config name state dispatched &&&
      ProtoStd.bind result dispatched (finish remaining))
  in
  let callI operand remaining =
    let afterAddress targetAddress =
      let builtinTarget builtinName =
        Fresh.one (fun dispatched ->
          dispatchBuiltin config builtinName state dispatched &&&
          ProtoStd.bind result dispatched (finish remaining))
      in
      let ordinaryTarget =
        let afterLookup target =
          ocanren {
            fresh returnAddress, updated in
              returnOffset remaining returnAddress &
              stackPush returnAddress state updated & finish target updated
          }
        in
        Fresh.one (fun lookedUp ->
          lookupOff config targetAddress lookedUp &&&
          ProtoStd.bind result lookedUp afterLookup)
      in
      ocanren {
        fresh found, builtinName in
          builtinAtAddress config targetAddress found &
          {found == Some builtinName & builtinTarget builtinName |
           found == None & ordinaryTarget}
      }
    in
    Fresh.one (fun addressResult ->
      indirectTargetAddress state operand addressResult &&&
      ProtoStd.bind result addressResult afterAddress)
  in
  let ret _remaining =
    let afterPop popped =
      let afterLookup callerState target = finish target callerState in
      ocanren {
        fresh returnAddress, callerState, lookedUp in
          popped == Std.pair returnAddress callerState &
          lookupOff config returnAddress lookedUp &
          ProtoStd.bind result lookedUp (afterLookup callerState)
      }
    in
    Fresh.one (fun popped ->
      stackPop state popped &&& ProtoStd.bind result popped afterPop)
  in
  let cjmp suffix address remaining =
    let afterLookup target = finish target state in
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            flags, condition in
        state == State.State (registers, stack, globals, inputs, outputs,
                              memory, heapTop, flags) &
        evalCond suffix flags condition &
        {condition == false & finish remaining state |
         condition == true &
         fresh lookedUp in
           lookupOff config address lookedUp &
           ProtoStd.bind result lookedUp afterLookup}
    }
  in
  let jmp address _remaining = jumpToAddress config state address result in
  let jmpI operand _remaining =
    Fresh.one (fun addressResult ->
      indirectTargetAddress state operand addressResult &&&
      ProtoStd.bind result addressResult
        (fun address -> jumpToAddress config state address result))
  in
  let dec operand remaining =
    read operand (fun value ->
      ocanren {
        fresh decreased in
          Word32.subo value !(Word32.word 1) decreased &
          write state operand decreased remaining
      })
  in
  let or1 operand remaining =
    read operand (fun value ->
      ocanren {
        fresh combined, flags, updated in
          Word32.oro value !(Word32.word 1) combined &
          flagsFromLogic combined flags &
          withFlags flags updated &
          write updated operand combined remaining
      })
  in
  let sal1 operand remaining =
    read operand (fun value ->
      ocanren {
        fresh shifted in
          Word32.sal1o value shifted &
          write state operand shifted remaining
      })
  in
  let sar1 operand remaining =
    read operand (fun value ->
      ocanren {
        fresh shifted in
          Word32.sar1o value shifted &
          write state operand shifted remaining
      })
  in
  let repmovsl remaining =
    Fresh.one (fun filled ->
      fillStackFromFiller config state filled &&&
      ProtoStd.bind result filled (finish remaining))
  in
  let noInstruction _instructions =
    ocanren {
      result == InterpResult.Left
        (InterpError.InvalidMemoryAddress !(Word32.word (-1)))
    }
  in
  ocanren {
    {instructions == [] & noInstruction instructions |
     fresh instruction, metadata, remaining, source, destination, operator,
           address, name, suffix, register, operand in
       instructions == (instruction, metadata) :: remaining &
       {instruction == Instr.Mov (source, destination) &
        mov source destination remaining |
        instruction == Instr.Lea (source, destination) &
        lea source destination remaining |
        instruction == Instr.Binop (operator, source, destination) &
        binop operator source destination remaining |
        instruction == Instr.IDiv operand & idiv operand remaining |
        instruction == Instr.Cltd & cltd remaining |
        instruction == Instr.Set (suffix, register) &
        set suffix register remaining |
        instruction == Instr.Push source & push source remaining |
        instruction == Instr.Pop destination & pop destination remaining |
        instruction == Instr.Call address & call address remaining |
        instruction == Instr.Builtin name & builtin name remaining |
        instruction == Instr.CallI operand & callI operand remaining |
        instruction == Instr.Ret & ret remaining |
        instruction == Instr.CJmp (suffix, address) &
        cjmp suffix address remaining |
        instruction == Instr.Jmp address & jmp address remaining |
        instruction == Instr.JmpI operand & jmpI operand remaining |
        instruction == Instr.Dec operand & dec operand remaining |
        instruction == Instr.Or1 operand & or1 operand remaining |
        instruction == Instr.Sal1 operand & sal1 operand remaining |
        instruction == Instr.Sar1 operand & sar1 operand remaining |
        instruction == Instr.Repmovsl & repmovsl remaining}}
  }

let rec runInterp config machine result =
  let continueStep pair =
    ocanren {
      fresh state, instructions in
        pair == Std.pair state instructions &
        runInterp config (Machine.Machine (instructions, state)) result
    }
  in
  ocanren {
    fresh instructions, state in
      machine == Machine.Machine (instructions, state) &
      {instructions == [] & result == InterpResult.Right state |
       fresh instruction, remaining, stepped in
         instructions == instruction :: remaining &
         step config state instructions stepped &
         ProtoStd.bind result stepped continueStep}
  }
