open GT
open OCanren

module Bits = Word32
module Word32 = Word32_abstract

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

  @type t = (Register.t, Word32.t) opnd_a with show
  @type logic = (Register.logic, Word32.logic) opnd_a OCanren.logic with show

  let fmapt register number value =
    let open Env.Monad in
    return (gmap(opnd_a)) <*> register <*> number <*> value

  let prj_exn env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt Register.prj_exn
      Word32.prj_exn))) env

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
  @type ('operand, 'builtin_name) instr_a =
    Mov of 'operand * 'operand | Lea of 'operand * 'operand
  | Binop of 'builtin_name * 'operand * 'operand
  with show, gmap

  @type t = (Opnd.t, string) instr_a with show
  @type logic = (Opnd.logic, ProtoStd.ByteString.logic)
    instr_a OCanren.logic with show

  let fmapt operand builtin_name value =
    let open Env.Monad in
    return (gmap(instr_a)) <*> operand <*> builtin_name <*> value

  let prj_exn env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt Opnd.prj_exn ProtoStd.ByteString.prj_exn))) env

  let reify env =
    let open Env.Monad in
    (reify <..> (chain (Reifier.zed (Reifier.rework
      ~fv:(fmapt Opnd.reify ProtoStd.ByteString.reify))))) env

  let mov destination source = inj (Mov (destination, source))
  let lea destination source = inj (Lea (destination, source))
  let binop name destination source = inj (Binop (name, destination, source))
end

module ExtInst = struct
  @type t = Instr.t * (Word32.t * string) option with show
  @type logic = (Instr.logic,
    (Word32.logic, Std.String.logic) Std.Pair.logic Std.Option.logic)
    Std.Pair.logic with show

  let prj_exn env = (Std.Pair.prj_exn Instr.prj_exn
    (Std.Option.prj_exn (Std.Pair.prj_exn
      Word32.prj_exn
      Std.String.prj_exn))) env

  let reify env = (Std.Pair.reify Instr.reify
    (Std.Option.reify (Std.Pair.reify Word32.reify Std.String.reify))) env

  let extInst instruction metadata = Std.pair instruction metadata
end

module ProgConfig = struct
  @type ('labels, 'main, 'strings, 'program, 'offsets) config_a =
    ProgConfig of 'labels * 'main * 'strings * 'program * 'offsets
  with show, gmap

  @type t = ((Word32.t * string) list, Word32.t, (Word32.t * string) list,
    ExtInst.t list, (Word32.t * ExtInst.t list) list) config_a with show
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
    let number = Word32.prj_exn in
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

  @type t = (Word32.t * Word32.t) list stack_a with show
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
          Word32.prj_exn
          Word32.prj_exn))))) env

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

module MemObject = struct
  @type ('number, 'numbers, 'text) mem_object_a =
    MemArray of 'numbers
  | MemString of 'text
  | MemSexp of 'number * 'numbers
  | MemClosure of 'number * 'numbers
  with show, gmap

  @type t = (Word32.t, Word32.t list, string) mem_object_a with show
  @type logic = (Word32.logic, Word32.logic Std.List.logic,
    ProtoStd.ByteString.logic) mem_object_a OCanren.logic with show

  let fmapt number numbers text value =
    let open Env.Monad in
    return (gmap(mem_object_a)) <*> number <*> numbers <*> text <*> value

  let prj_exn env =
    let open Env.Monad in
    let number = Word32.prj_exn in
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

  @type t = ((Register.t * Word32.t) list, Stack.t, (Word32.t * Word32.t) list, Word32.t list,
    Word32.t list, (Word32.t * MemObject.t) list, Word32.t, Flags.t) state_a with show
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
    let number = Word32.prj_exn in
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
    fresh doubled in
      Word32.addo value value doubled &
      Word32.addo doubled !(Word32.word 1) result &
      Word32.normal_formo value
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

  @type t = (Word32.t, string, string) error_a with show
  @type logic = (Word32.logic, ProtoStd.ByteString.logic,
    ProtoStd.ByteString.logic) error_a OCanren.logic
    with show

  let fmapt number text name value =
    let open Env.Monad in
    return (gmap(error_a)) <*> number <*> text <*> name <*> value

  let prj_exn env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt
      Word32.prj_exn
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

let constant value =
  Fresh.one (fun bits -> Word32.constanto value bits)

let indexedValue elementIndex elements result =
  let module Word32 = Bits in
  ocanren {
    fresh lengthNat, length, index, errorLength, prefix, selected, suffix, indexNat in
      Std.List.lengtho elements lengthNat &
      Word32.from_nato lengthNat length &
      Word32_abstract.constanto errorLength length &
      {result == InterpResult.Right selected &
       Std.List.appendo prefix (selected :: suffix) elements &
       Std.List.lengtho prefix indexNat &
       Word32.from_nato indexNat elementIndex &
       Word32.signed_lto elementIndex !(Word32.word 0) false |
       result == InterpResult.Left (InterpError.InvalidElement (index, errorLength)) &
       Word32_abstract.constanto index elementIndex &
       {Word32.signed_lto elementIndex !(Word32.word 0) true |
        Word32.signed_lto elementIndex !(Word32.word 0) false &
        Word32.lto elementIndex length false}}
  }

let replaceElement elementIndex newValue elements result =
  let module Word32 = Bits in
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
    fresh lengthNat, length, index, errorLength, updated in
      {result == InterpResult.Right updated &
       replaceFrom !(0) elements updated &
       Word32.signed_lto elementIndex !(Word32.word 0) false |
       result == InterpResult.Left (InterpError.InvalidElement (index, errorLength)) &
       Word32_abstract.constanto index elementIndex &
       Std.List.lengtho elements lengthNat &
       Word32.from_nato lengthNat length &
       Word32_abstract.constanto errorLength length &
       {Word32.signed_lto elementIndex !(Word32.word 0) true |
        Word32.signed_lto elementIndex !(Word32.word 0) false &
        Word32.lto elementIndex length false}}
  }

let checkAddr address result =
  ocanren {
    fresh bits, least_bit, remaining_bits in
      Word32.constanto address bits &
      bits == least_bit :: remaining_bits &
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
    fresh framePointer, indexBits, negative, magnitude, oneMore, displacement in
      rbpOf state framePointer &
      Word32.constanto index indexBits &
      Bits.signed_lto indexBits !(Bits.word 0) negative &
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
      constant value & result == InterpResult.Right value
    }
  in
  let readGlobal address =
    ocanren {
      fresh registers, stack, globals, inputs, outputs, memory, heapTop,
            flags, found, storedAddress, value in
        constant address &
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
    let module Word32 = Bits in
    let closureRegister = Register.r15 () in
    ocanren {
      fresh address, memoryResult, memoryError, object_, entry, captures,
            offsetBits, lowBits, highBits, highPrefix, sign, quotient, captureIndex in
        registerOf !(closureRegister) state address &
        readMem address state memoryResult &
        {memoryResult == InterpResult.Left memoryError &
         result == InterpResult.Left memoryError |
         memoryResult == InterpResult.Right object_ &
         {object_ == MemObject.MemClosure (entry, captures) &
          Word32_abstract.constanto offset offsetBits &
          Std.List.lengtho lowBits !(Std.nat 3) &
          Std.List.lengtho highBits !(Std.nat (Word32.width - 3)) &
          Std.List.appendo lowBits highBits offsetBits &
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

let readAddr state operand result =
  let readStack index =
    ocanren {
      fresh framePointer, nextIndex, displacement, address in
        rbpOf state framePointer &
        constant index &
        Word32.addo index !(Word32.word 1) nextIndex &
        Word32.mulo nextIndex !(Word32.word 8) displacement &
        Word32.subo framePointer displacement address &
        result == InterpResult.Right address
    }
  in
  let readLiteral value =
    ocanren {
      constant value & result == InterpResult.Right value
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
      constant address & result == InterpResult.Right address
    }
  in
  let readClosure offset =
    ocanren {
      constant offset &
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
  let module Word32 = Bits in
  let closureRegister = Register.r15 () in
  let invalidOffset byteOffset =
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
  let validOffset byteOffset =
    ocanren {
      fresh lowBits, highBits in
        Word32.signed_lto byteOffset !(Word32.word 8) false &
        Std.List.lengtho highBits !(Std.nat (Word32.width - 3)) &
        Std.List.appendo lowBits highBits byteOffset &
        lowBits == [false; false; false]
    }
  in
  let invalidCase byteOffset =
    ocanren {
      invalidOffset byteOffset &
      result == InterpResult.Left (InterpError.RuntimeFailure
        !(ProtoStd.ByteString.inj "Invalid closure capture offset"))
    }
  in
  let validCase byteOffset =
    ocanren {
      fresh closureAddress, closureResult, memoryError, object_,
           codeAddress, capturedValues, lowBits, highBits, shifted, captureIndex,
           replacementResult, replacementError, updatedValues, updatedObject in
       validOffset byteOffset &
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
  ocanren {
    fresh bits in
      Word32_abstract.constanto byteOffset bits &
      {invalidCase bits | validCase bits}
  }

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
        constant address &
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
      ["+"; "-"; "*"] in
    let calculate left right =
      ocanren {
        fresh value in
          {operator == !(ProtoStd.ByteString.inj "+") & Word32.addo left right value &
           write state destination value remaining |
           operator == !(ProtoStd.ByteString.inj "-") & Word32.subo right left value &
           write state destination value remaining |
           operator == !(ProtoStd.ByteString.inj "*") & Word32.mulo left right value &
           write state destination value remaining |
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
  let noInstruction _instructions =
    ocanren {
      result == InterpResult.Left
        (InterpError.InvalidMemoryAddress !(Word32.word (-1)))
    }
  in
  ocanren {
    {instructions == [] & noInstruction instructions |
     fresh instruction, metadata, remaining, source, destination, operator in
       instructions == (instruction, metadata) :: remaining &
       {instruction == Instr.Mov (source, destination) &
        mov source destination remaining |
        instruction == Instr.Lea (source, destination) &
        lea source destination remaining |
        instruction == Instr.Binop (operator, source, destination) &
        binop operator source destination remaining}}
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
