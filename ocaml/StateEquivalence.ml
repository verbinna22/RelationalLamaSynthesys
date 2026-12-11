open OCanren

module X86 = X86_ocanren
module SM = SM_ocanren

let argumentRegisters registers =
  registers === Std.list Fun.id
    [X86.Register.rDI (); X86.Register.rSI (); X86.Register.rDX ();
     X86.Register.rCX (); X86.Register.r8 (); X86.Register.r9 ()]

let operandRegisters registers =
  registers === Std.list Fun.id
    [X86.Register.r10 (); X86.Register.r11 (); X86.Register.r12 ();
     X86.Register.r13 (); X86.Register.r14 ()]

3let x86WordSize size = size === Word32.word 8

let advanceStackPointer stackPointer wordCount nextStackPointer =
  ocanren {
    fresh wordSize, byteCount in
      x86WordSize wordSize &
      Word32.mulo wordCount wordSize byteCount &
      Word32.addo stackPointer byteCount nextStackPointer
  }

let savedSP frameBase savedPointer =
  advanceStackPointer frameBase (Word32.word 2) savedPointer

let rec stackArgumentAddresses frameBase addresses =
  ocanren {
    addresses == [] |
    fresh address, remaining, nextFrameBase in
      addresses == address :: remaining &
      savedSP frameBase address &
      advanceStackPointer frameBase !(Word32.word 1) nextFrameBase &
      stackArgumentAddresses nextFrameBase remaining
  }

let frameSlotAddress frameBase slotIndex address =
  ocanren {
    fresh slotCount in
      Word32.addo slotIndex !(Word32.word 1) slotCount &
      advanceStackPointer address slotCount frameBase
  }

let rec operandSpillAddresses frameBase localCount addresses =
  ocanren {
    addresses == [] |
    fresh address, remaining, nextIndex in
      addresses == address :: remaining &
      frameSlotAddress frameBase localCount address &
      Word32.addo localCount !(Word32.word 1) nextIndex &
      operandSpillAddresses frameBase nextIndex remaining
  }

let callPaddingWords savedRegisterCount stackArgumentCount paddingWords =
  ocanren {
    fresh totalCount in
      Word32.addo savedRegisterCount stackArgumentCount totalCount &
      Word32.ando totalCount !(Word32.word 1) paddingWords
  }

let returnSMToCaller state result =
  ocanren {
    fresh frames, stack, globals, environment, inputs, outputs, store, nextId in
      state == SM.Config.Config (frames, stack, globals, environment,
        inputs, outputs, store, nextId) &
      {frames == [] & result == None |
       fresh returnAddress, callerLocals, stackBeforeCall, remainingFrames in
         frames == (SM.Frame.Frame (returnAddress, callerLocals, stackBeforeCall))
           :: remainingFrames &
         result == Some (SM.Config.Config (remainingFrames, stackBeforeCall,
           globals, callerLocals, inputs, outputs, store, nextId))}
  }

let callStackArgumentCount state result =
  ocanren {
    fresh frames, stack, globals, arguments, locals, closure, inputs, outputs,
          store, nextId, registers, argumentCountNat, registerCountNat,
          argumentCount, registerCount, hasStackArguments in
      state == SM.Config.Config (frames, stack, globals,
        SM.Loc.Loc (arguments, locals, closure), inputs, outputs, store, nextId) &
      argumentRegisters registers &
      Std.List.lengtho arguments argumentCountNat &
      Std.List.lengtho registers registerCountNat &
      Word32.from_nato argumentCountNat argumentCount &
      Word32.from_nato registerCountNat registerCount &
      Word32.gto argumentCount registerCount hasStackArguments &
      {hasStackArguments == false & result == !(Word32.word 0) |
       hasStackArguments == true & Word32.subo argumentCount registerCount result}
  }

let savedCallerRegisters program state result =
  let isCallClosure instruction answer =
    ocanren {
      fresh text, bytes, first, second, pattern, designation, designations in
        {instruction == SM.Insn.CALLC first & answer == true |
         answer == false &
         {instruction == SM.Insn.BINOP text |
          instruction == SM.Insn.CONST first |
          instruction == SM.Insn.STRING bytes |
          instruction == SM.Insn.SEXP (bytes, first) |
          instruction == SM.Insn.LD designation |
          instruction == SM.Insn.ST designation |
          instruction == SM.Insn.STA |
          instruction == SM.Insn.ELEM |
          instruction == SM.Insn.JMP first |
          instruction == SM.Insn.CJMP (text, first) |
          instruction == SM.Insn.BEGIN (first, second) |
          instruction == SM.Insn.END |
          instruction == SM.Insn.CLOSURE (first, designations) |
          instruction == SM.Insn.CALL (first, second) |
          instruction == SM.Insn.BUILTIN (bytes, first) |
          instruction == SM.Insn.CALL_TAIL (first, second) |
          instruction == SM.Insn.CALLC_TAIL first |
          instruction == SM.Insn.BUILTIN_TAIL (bytes, first) |
          instruction == SM.Insn.RET |
          instruction == SM.Insn.DROP |
          instruction == SM.Insn.DUP |
          instruction == SM.Insn.SWAP |
          instruction == SM.Insn.TAG (bytes, first) |
          instruction == SM.Insn.ARRAY first |
          instruction == SM.Insn.PATT pattern |
          instruction == SM.Insn.FAIL (first, second) |
          instruction == SM.Insn.LINE first}}
    }
  in
  let closureRegisters closure bindings registers =
    ocanren {
      closure == None & registers == [] |
      fresh closureId, found, captures in
        closure == Some closureId &
        Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo closureId)
          bindings found &
        found == Some (Std.pair closureId captures) &
        {captures == [] & registers == [] |
         fresh first, rest in
           captures == first :: rest & registers == [X86.Register.R15]}
    }
  in
  let registerPrefix count registers prefix =
    ocanren {
      fresh availableCount, fits, suffix in
        Std.List.lengtho registers availableCount &
        Std.Nat.leo count availableCount fits &
        {fits == true &
         Std.List.appendo prefix suffix registers &
         Std.List.lengtho prefix count |
         fits == false & prefix == registers}
    }
  in
  ocanren {
    fresh instructions, entry, names, frames, stack, globals, environment,
          inputs, outputs, bindings, nextId in
      program == SM.Prog.MkProg (instructions, entry, names) &
      state == SM.Config.Config (frames, stack, globals, environment,
        inputs, outputs, SM.Store.Store bindings, nextId) &
      {frames == [] & result == [] |
       fresh returnAddress, callerLocals, callerStack, olderFrames,
             callerArgs, callerLocalValues, callerClosure, olderStackSize,
             callerStackSize, baseOperandCount, extraOperandCount,
             operandCount, callerArgumentCount, previousAddress,
             foundInstruction, instruction, closureCall, argumentRegistersList,
             operandRegistersList, closureSaved, argumentSaved, operandSaved,
             beforeOperands in
         frames == (SM.Frame.Frame (returnAddress, callerLocals, callerStack))
           :: olderFrames &
         callerLocals == SM.Loc.Loc (callerArgs, callerLocalValues,
           callerClosure) &
         {olderFrames == [] & olderStackSize == !(Std.nat 0) &
          callerArgumentCount == !(Std.nat 2) |
          fresh olderAddress, olderLocals, olderStack, rest in
            olderFrames == (SM.Frame.Frame (olderAddress, olderLocals,
              olderStack)) :: rest &
            Std.List.lengtho olderStack olderStackSize &
            Std.List.lengtho callerArgs callerArgumentCount} &
         Std.List.lengtho callerStack callerStackSize &
         Std.Nat.addo olderStackSize baseOperandCount callerStackSize &
         Word32.subo returnAddress !(Word32.word 1) previousAddress &
         SM.Prog.lookupInstruction instructions previousAddress
           foundInstruction &
         {foundInstruction == None & extraOperandCount == !(Std.nat 0) |
          foundInstruction == Some instruction &
          isCallClosure instruction closureCall &
          {closureCall == false & extraOperandCount == !(Std.nat 0) |
           closureCall == true & extraOperandCount == !(Std.nat 1)}} &
         Std.Nat.addo baseOperandCount extraOperandCount operandCount &
         closureRegisters callerClosure bindings closureSaved &
         argumentRegisters argumentRegistersList &
         operandRegisters operandRegistersList &
         registerPrefix callerArgumentCount argumentRegistersList argumentSaved &
         registerPrefix operandCount operandRegistersList operandSaved &
         Std.List.appendo closureSaved argumentSaved beforeOperands &
         Std.List.appendo beforeOperands operandSaved result}
  }

let boxedCharacter characterCode boxedValue =
  ocanren {
    Word32.lto characterCode !(Word32.word 256) true &
    X86.boxInteger characterCode boxedValue
  }

let tagAlphabet =
  List.of_seq (String.to_seq
    "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'")
  |> List.mapi (fun index character ->
       Std.pair (Word32.word (Char.code character)) (Word32.word index))
  |> Std.list Fun.id

let appendTagCharacter accumulatedHash character result =
  ocanren {
    fresh found, characterIndex, shiftedHash, nextHash in
      Std.List.lookupo
        (ProtoStd.matchesBinding Word32.eqo character) tagAlphabet found &
      {found == None & result == None |
       found == Some (Std.pair character characterIndex) &
       Word32.mulo accumulatedHash !(Word32.word 64) shiftedHash &
       Word32.addo shiftedHash characterIndex nextHash &
       result == Some nextHash}
  }

let boxedTag tag result =
  let rec hashCharacters remaining characters accumulatedHash hashed =
    if remaining = 0 then ocanren { hashed == Some accumulatedHash }
    else ocanren {
      characters == [] & hashed == Some accumulatedHash |
      fresh character, tail, nextHashResult, nextHash in
        characters == character :: tail &
        appendTagCharacter accumulatedHash character nextHashResult &
        {nextHashResult == None & hashed == None |
         nextHashResult == Some nextHash &
         hashCharacters !(remaining - 1) tail nextHash hashed}
    }
  in
  ocanren {
    fresh hashResult, hash, boxed in
      hashCharacters !(5) tag !(Word32.word 0) hashResult &
      {hashResult == None & result == None |
       hashResult == Some hash & X86.boxInteger hash boxed & result == Some boxed}
  }

let heapFieldPairs smValue smAddress x86Value smState x86State result =
  let objectKind object_ kind =
    ocanren {
      fresh elements, text, tag, fields, entry, captures in
        object_ == X86.MemObject.MemString text & kind == !(Word32.word 1) |
        object_ == X86.MemObject.MemArray elements & kind == !(Word32.word 2) |
        object_ == X86.MemObject.MemSexp (tag, fields) & kind == !(Word32.word 3) |
        object_ == X86.MemObject.MemClosure (entry, captures) & kind == !(Word32.word 4)
    }
  in
  let matchingFields object_ fieldsResult =
    ocanren {
      fresh smKind, x86Kind, sameKind, text, elements, tag, actualTag,
            fields, entry, x86Entry, captures, valueAddress,
            expectedTagResult, expectedTag, sameTag in
        SM.Value.kind smValue smKind & objectKind object_ x86Kind &
        Word32.eqo smKind x86Kind sameKind &
        {sameKind == false & fieldsResult == None |
         sameKind == true &
         {smValue == SM.Value.String valueAddress &
          object_ == X86.MemObject.MemString text &
          Std.List.mapo boxedCharacter text fields & fieldsResult == Some fields |
          smValue == SM.Value.Array valueAddress &
          object_ == X86.MemObject.MemArray elements & fieldsResult == Some elements |
          smValue == SM.Value.Sexp (tag, valueAddress) &
          object_ == X86.MemObject.MemSexp (actualTag, fields) &
          boxedTag tag expectedTagResult &
          {expectedTagResult == None & fieldsResult == None |
           expectedTagResult == Some expectedTag &
           Word32.eqo expectedTag actualTag sameTag &
           {sameTag == true & fieldsResult == Some fields |
            sameTag == false & fieldsResult == None}} |
          smValue == SM.Value.Closure (entry, valueAddress) &
          object_ == X86.MemObject.MemClosure (x86Entry, captures) &
          fieldsResult == Some captures}}
    }
  in
  let rec zipFields smFields x86Fields pairs =
    ocanren {
      smFields == [] & x86Fields == [] & pairs == [] |
      fresh smField, smTail, x86Field, x86Tail, pairTail in
        smFields == smField :: smTail & x86Fields == x86Field :: x86Tail &
        pairs == (smField, x86Field) :: pairTail &
        zipFields smTail x86Tail pairTail
    }
  in
  ocanren {
    fresh frames, stack, globals, environment, inputs, outputs, bindings, nextId,
          registers, x86Stack, x86Globals, x86Inputs, x86Outputs, memory,
          heapTop, flags, foundSM, foundX86, storedSMAddress, storedX86Address,
          smFields, object_, fieldsResult, x86Fields, smLength, x86Length,
          sameLength, pairs in
      smState == SM.Config.Config (frames, stack, globals, environment,
        inputs, outputs, SM.Store.Store bindings, nextId) &
      x86State == X86.State.State (registers, x86Stack, x86Globals, x86Inputs,
        x86Outputs, memory, heapTop, flags) &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo smAddress)
        bindings foundSM &
      Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo x86Value)
        memory foundX86 &
      {foundSM == None & result == None |
       foundSM == Some (Std.pair storedSMAddress smFields) &
       {foundX86 == None & result == None |
        foundX86 == Some (Std.pair storedX86Address object_) &
        matchingFields object_ fieldsResult &
        {fieldsResult == None & result == None |
         fieldsResult == Some x86Fields &
         Std.List.lengtho smFields smLength &
         Std.List.lengtho x86Fields x86Length &
         Std.eqo smLength x86Length sameLength &
         {sameLength == false & result == None |
          sameLength == true & zipFields smFields x86Fields pairs &
          result == Some pairs}}}}
  }

let rec equalValues functionNames entryNames smState x86State valuePairs
    addressMapping result =
  let continueIf remainingPairs mapping valuesMatch result =
    ocanren {
      {valuesMatch == false & result == None |
       valuesMatch == true &
       equalValues functionNames entryNames smState x86State remainingPairs
         mapping result}
    }
  in
  let compareHeapReference smValue smAddress x86Value remainingPairs mapping result =
    ocanren {
      fresh smToX86, x86ToSM, foundX86, foundSM, mappedX86, mappedSM,
            sameX86, sameSM, samePair, addressCheck, fieldResult,
            fields, pendingPairs, extendedMapping in
        mapping == Std.pair smToX86 x86ToSM &
        Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo smAddress)
          smToX86 foundX86 &
        Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo x86Value)
          x86ToSM foundSM &
        {foundX86 == Some (Std.pair smAddress mappedX86) &
         foundSM == Some (Std.pair x86Value mappedSM) &
         Word32.eqo mappedX86 x86Value sameX86 &
         Word32.eqo mappedSM smAddress sameSM &
         Std.Bool.ando sameX86 sameSM samePair &
         continueIf remainingPairs mapping samePair result |
         foundX86 == None & foundSM == None &
         X86.checkAddr x86Value addressCheck &
         {addressCheck == X86.InterpResult.Left
            (X86.InterpError.InvalidMemoryAddress x86Value) & result == None |
          addressCheck == X86.InterpResult.Right () &
          extendedMapping == Std.pair
            ((smAddress, x86Value) :: smToX86)
            ((x86Value, smAddress) :: x86ToSM) &
          heapFieldPairs smValue smAddress x86Value smState x86State fieldResult &
          {fieldResult == None & result == None |
           fieldResult == Some fields &
           Std.List.appendo fields remainingPairs pendingPairs &
           equalValues functionNames entryNames smState x86State pendingPairs
             extendedMapping result}} |
         foundX86 == None & foundSM == Some (Std.pair x86Value mappedSM) &
         result == None |
         foundX86 == Some (Std.pair smAddress mappedX86) & foundSM == None &
         result == None}
    }
  in
  ocanren {
    valuePairs == [] & result == Some addressMapping |
    fresh smValue, x86Value, remainingPairs, number, name, address,
          tag, entry, boxed, valuesMatch, memoryResult, memoryError,
          object_, objectIsClosure, captured, closureEntry, valueBits,
          payloadSign, wordSign, representable in
      valuePairs == (smValue, x86Value) :: remainingPairs &
      {smValue == SM.Value.Int number &
       Std.List.lengtho valueBits !(Std.nat (Word32.width - 2)) &
       Std.List.appendo valueBits [payloadSign; wordSign] number &
       Std.eqo payloadSign wordSign representable &
       {representable == false & result == None |
        representable == true &
        X86.boxInteger number boxed &
        Word32.eqo boxed x86Value valuesMatch &
        continueIf remainingPairs addressMapping valuesMatch result} |
       smValue == SM.Value.Empty &
       Word32.eqo x86Value !(Word32.word 1) valuesMatch &
       continueIf remainingPairs addressMapping valuesMatch result |
       smValue == SM.Value.Builtin name &
       X86.readMem x86Value x86State memoryResult &
       {memoryResult == X86.InterpResult.Left memoryError & result == None |
        memoryResult == X86.InterpResult.Right object_ &
        X86.isClosure object_ objectIsClosure &
        {objectIsClosure == false & result == None |
         objectIsClosure == true &
         object_ == X86.MemObject.MemClosure (closureEntry, captured) &
         {captured == [] &
          continueIf remainingPairs addressMapping true result |
          fresh head, tail in captured == head :: tail & result == None}}} |
       smValue == SM.Value.String address &
       compareHeapReference smValue address x86Value remainingPairs
         addressMapping result |
       smValue == SM.Value.Array address &
       compareHeapReference smValue address x86Value remainingPairs
         addressMapping result |
       smValue == SM.Value.Sexp (tag, address) &
       compareHeapReference smValue address x86Value remainingPairs
         addressMapping result |
       smValue == SM.Value.Closure (entry, address) &
       compareHeapReference smValue address x86Value remainingPairs
         addressMapping result}
  }

let globalValuePair globalNameToAddress x86State globalBinding result =
  ocanren {
    fresh globalName, smValue, registers, stack, globals, inputs, outputs,
          memory, heapTop, flags, foundAddress, globalAddress, foundValue,
          x86Value in
      globalBinding == Std.pair globalName smValue &
      x86State == X86.State.State (registers, stack, globals, inputs, outputs,
        memory, heapTop, flags) &
      Std.List.lookupo (ProtoStd.matchesBinding Std.eqo globalName)
        globalNameToAddress foundAddress &
      {foundAddress == None & result == None |
       foundAddress == Some (Std.pair globalName globalAddress) &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo globalAddress)
         globals foundValue &
       {foundValue == None & result == None |
        foundValue == Some (Std.pair globalAddress x86Value) &
        result == Some (Std.pair smValue x86Value)}}
  }

let rec collectPairs pairOfBinding bindings collected =
  ocanren {
    bindings == [] & collected == Some [] |
    fresh binding, remaining, pairResult, pair, tailResult, tailPairs in
      bindings == binding :: remaining &
      pairOfBinding binding pairResult &
      {pairResult == None & collected == None |
       pairResult == Some pair &
       collectPairs pairOfBinding remaining tailResult &
       {tailResult == None & collected == None |
        tailResult == Some tailPairs & collected == Some (pair :: tailPairs)}}
  }

let equalGlobals functionNames entryNames globalNameToAddress smState x86State
    addressMapping result =
  ocanren {
    fresh frames, stack, globals, environment, inputs, outputs, store,
          nextId, collected, pairs in
      smState == SM.Config.Config (frames, stack, globals, environment,
        inputs, outputs, store, nextId) &
      collectPairs (globalValuePair globalNameToAddress x86State) globals
        collected &
      {collected == None & result == None |
       collected == Some pairs &
       equalValues functionNames entryNames smState x86State pairs
         addressMapping result}
  }

let localValuePair frameBase x86State localBinding result =
  ocanren {
    fresh localIndex, smValue, slotAddress, registers, cells, globals,
          inputs, outputs, memory, heapTop, flags, foundCell, x86Value in
      localBinding == Std.pair localIndex smValue &
      x86State == X86.State.State (registers, X86.Stack.Stack cells, globals,
        inputs, outputs, memory, heapTop, flags) &
      {result == Some (Std.pair smValue x86Value) &
       foundCell == Some (Std.pair slotAddress x86Value) &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo slotAddress)
         cells foundCell &
       frameSlotAddress frameBase localIndex slotAddress |
       result == None & frameSlotAddress frameBase localIndex slotAddress &
       foundCell == None &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo slotAddress)
         cells foundCell}
  }

let checkLocals functionNames entryNames smState x86State addressMapping result =
  let basePointerRegister = X86.Register.rBP () in
  let keepNonempty binding keep =
    ocanren {
      fresh index, value, kind, isEmpty in
        binding == Std.pair index value &
        SM.Value.kind value kind &
        Word32.eqo kind !(Word32.word 6) isEmpty &
        Std.Bool.noto isEmpty keep
    }
  in
  ocanren {
    fresh frames, stack, globals, arguments, locals, closure, inputs,
          outputs, store, nextId, registers, x86Stack, x86Globals,
          x86Inputs, x86Outputs, memory, heapTop, flags, foundBase,
          frameBase, activeLocals, collected, pairs in
      smState == SM.Config.Config (frames, stack, globals,
        SM.Loc.Loc (arguments, locals, closure), inputs, outputs, store,
        nextId) &
      x86State == X86.State.State (registers, x86Stack, x86Globals,
        x86Inputs, x86Outputs, memory, heapTop, flags) &
      Std.List.lookupo
        (ProtoStd.matchesBinding Std.eqo basePointerRegister)
        registers foundBase &
      {foundBase == None & result == None |
       foundBase == Some (Std.pair basePointerRegister frameBase) &
       Std.List.filtero keepNonempty locals activeLocals &
       collectPairs (localValuePair frameBase x86State) activeLocals
         collected &
       {collected == None & result == None |
        collected == Some pairs &
        equalValues functionNames entryNames smState x86State pairs
          addressMapping result}}
  }

let checkArgs functionNames entryNames smState x86State addressMapping result =
  let rec insertArgument binding sorted ordered =
    ocanren {
      sorted == [] & ordered == [binding] |
      fresh index, value, firstIndex, firstValue, rest, before,
            insertedRest in
        binding == Std.pair index value &
        sorted == (firstIndex, firstValue) :: rest &
        Word32.signed_lto index firstIndex before &
        {before == true & ordered == binding :: sorted |
         before == false &
         ordered == (firstIndex, firstValue) :: insertedRest &
         insertArgument binding rest insertedRest}
    }
  in
  let rec sortArguments bindings ordered =
    ocanren {
      bindings == [] & ordered == [] |
      fresh binding, remaining, orderedTail in
        bindings == binding :: remaining &
        sortArguments remaining orderedTail &
        insertArgument binding orderedTail ordered
    }
  in
  let rec argumentPairs keyEqual arguments locations bindings collected =
    ocanren {
      arguments == [] & locations == [] & collected == Some [] |
      fresh index, smValue, remainingArguments, location, remainingLocations,
            found, x86Value, tailResult, tailPairs in
        arguments == (index, smValue) :: remainingArguments &
        locations == location :: remainingLocations &
        Std.List.lookupo (ProtoStd.matchesBinding keyEqual location)
          bindings found &
        {found == None & collected == None |
         found == Some (Std.pair location x86Value) &
         argumentPairs keyEqual remainingArguments remainingLocations bindings
           tailResult &
         {tailResult == None & collected == None |
          tailResult == Some tailPairs &
          collected == Some ((smValue, x86Value) :: tailPairs)}}
    }
  in
  let basePointerRegister = X86.Register.rBP () in
  ocanren {
    fresh frames, stack, globals, arguments, locals, closure, inputs,
          outputs, store, nextId, registers, cells, x86Globals, x86Inputs,
          x86Outputs, memory, heapTop, flags, stackCount, stackCountNat,
          ordered, registerArguments, stackArguments,
          availableRegisters,
          usedRegisters, unusedRegisters, registerCount, foundBase, frameBase,
          stackAddresses, registerPairsResult, stackPairsResult,
          registerPairs, stackPairs, allPairs in
      smState == SM.Config.Config (frames, stack, globals,
        SM.Loc.Loc (arguments, locals, closure), inputs, outputs, store,
        nextId) &
      {frames == [] & result == Some addressMapping |
       fresh currentFrame, olderFrames in
         frames == currentFrame :: olderFrames &
         x86State == X86.State.State (registers, X86.Stack.Stack cells,
           x86Globals, x86Inputs, x86Outputs, memory, heapTop, flags) &
         callStackArgumentCount smState stackCount &
         Word32.to_nato stackCount stackCountNat &
         sortArguments arguments ordered &
         Std.List.appendo registerArguments stackArguments ordered &
         Std.List.lengtho stackArguments stackCountNat &
         argumentRegisters availableRegisters &
         Std.List.appendo usedRegisters unusedRegisters availableRegisters &
         Std.List.lengtho registerArguments registerCount &
         Std.List.lengtho usedRegisters registerCount &
         argumentPairs Std.eqo registerArguments usedRegisters registers
           registerPairsResult &
         {stackArguments == [] & stackAddresses == [] |
          fresh stackHead, stackTail in
            stackArguments == stackHead :: stackTail &
            Std.List.lookupo
              (ProtoStd.matchesBinding Std.eqo basePointerRegister)
              registers foundBase &
            {foundBase == None & result == None |
             foundBase == Some (Std.pair basePointerRegister frameBase) &
             Std.List.lengtho stackAddresses stackCountNat &
             stackArgumentAddresses frameBase stackAddresses}} &
         {stackArguments == [] & stackPairsResult == Some [] |
          fresh stackHead, stackTail in
            stackArguments == stackHead :: stackTail &
            {foundBase == None & stackPairsResult == None |
             foundBase == Some (Std.pair basePointerRegister frameBase) &
             argumentPairs Word32.eqo stackArguments stackAddresses cells
               stackPairsResult}} &
         {registerPairsResult == None & result == None |
          registerPairsResult == Some registerPairs &
          {stackPairsResult == None & result == None |
           stackPairsResult == Some stackPairs &
           Std.List.appendo registerPairs stackPairs allPairs &
           equalValues functionNames entryNames smState x86State allPairs
             addressMapping result}}}
  }

let checkClosure functionNames entryNames smState x86State addressMapping result =
  let rec zipCaptures smValues x86Values pairs =
    ocanren {
      smValues == [] & x86Values == [] & pairs == [] |
      fresh smValue, smTail, x86Value, x86Tail, pairTail in
        smValues == smValue :: smTail &
        x86Values == x86Value :: x86Tail &
        pairs == (smValue, x86Value) :: pairTail &
        zipCaptures smTail x86Tail pairTail
    }
  in
  let mappingForClosure closureId x86Address mapping mapped =
    ocanren {
      fresh smToX86, x86ToSM, foundForward, foundBackward, mappedX86,
            mappedSM, sameX86, sameSM, samePair in
        mapping == Std.pair smToX86 x86ToSM &
        Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo closureId)
          smToX86 foundForward &
        Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo x86Address)
          x86ToSM foundBackward &
        {foundForward == None & foundBackward == None &
         mapped == Some (Std.pair
           ((closureId, x86Address) :: smToX86)
           ((x86Address, closureId) :: x86ToSM)) |
         foundForward == Some (Std.pair closureId mappedX86) &
         foundBackward == Some (Std.pair x86Address mappedSM) &
         Word32.eqo mappedX86 x86Address sameX86 &
         Word32.eqo mappedSM closureId sameSM &
         Std.Bool.ando sameX86 sameSM samePair &
         {samePair == true & mapped == Some mapping |
          samePair == false & mapped == None} |
         foundForward == None &
         foundBackward == Some (Std.pair x86Address mappedSM) &
         mapped == None |
         foundForward == Some (Std.pair closureId mappedX86) &
         foundBackward == None & mapped == None}
    }
  in
  let closureRegister = X86.Register.r15 () in
  ocanren {
    fresh frames, stack, globals, arguments, locals, closure, inputs,
          outputs, bindings, nextId, closureId, foundCaptures, captures,
          registers, x86Stack, x86Globals, x86Inputs, x86Outputs, memory,
          heapTop, flags, foundAddress, x86Address, foundObject, object_,
          x86Entry, x86Captures, smLength, x86Length, sameLength,
          mapped, nextMapping, pairs in
      smState == SM.Config.Config (frames, stack, globals,
        SM.Loc.Loc (arguments, locals, closure), inputs, outputs,
        SM.Store.Store bindings, nextId) &
      {closure == None & result == Some addressMapping |
       closure == Some closureId &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo closureId)
         bindings foundCaptures &
       {foundCaptures == None & result == None |
        foundCaptures == Some (Std.pair closureId captures) &
        {captures == [] & result == Some addressMapping |
         fresh firstCapture, remainingCaptures in
           captures == firstCapture :: remainingCaptures &
           x86State == X86.State.State (registers, x86Stack, x86Globals,
             x86Inputs, x86Outputs, memory, heapTop, flags) &
           Std.List.lookupo
             (ProtoStd.matchesBinding Std.eqo closureRegister)
             registers foundAddress &
           {foundAddress == None & result == None |
            foundAddress == Some (Std.pair closureRegister x86Address) &
            Std.List.lookupo
              (ProtoStd.matchesBinding Word32.eqo x86Address)
              memory foundObject &
            {foundObject == None & result == None |
             foundObject == Some (Std.pair x86Address object_) &
             {object_ == X86.MemObject.MemArray x86Captures &
              result == None |
              fresh text in
                object_ == X86.MemObject.MemString text &
                result == None |
              fresh tag in
                object_ == X86.MemObject.MemSexp (tag, x86Captures) &
                result == None |
              object_ == X86.MemObject.MemClosure (x86Entry, x86Captures) &
              Std.List.lengtho captures smLength &
              Std.List.lengtho x86Captures x86Length &
              Std.eqo smLength x86Length sameLength &
              {sameLength == false & result == None |
               sameLength == true &
               mappingForClosure closureId x86Address addressMapping mapped &
               {mapped == None & result == None |
                mapped == Some nextMapping &
                zipCaptures captures x86Captures pairs &
                equalValues functionNames entryNames smState x86State pairs
                  nextMapping result}}}}}}}}
  }

let checkStack functionNames entryNames smState x86State addressMapping result =
  let rec reverseInto remaining reversed result =
    ocanren {
      remaining == [] & reversed == result |
      fresh value, tail in
        remaining == value :: tail &
        reverseInto tail (value :: reversed) result
    }
  in
  let rec pairsAtLocations keyEqual smValues locations bindings collected =
    ocanren {
      smValues == [] & locations == [] & collected == Some [] |
      fresh smValue, remainingValues, location, remainingLocations, found,
            x86Value, tailResult, tailPairs in
        smValues == smValue :: remainingValues &
        locations == location :: remainingLocations &
        Std.List.lookupo (ProtoStd.matchesBinding keyEqual location)
          bindings found &
        {found == None & collected == None |
         found == Some (Std.pair location x86Value) &
         pairsAtLocations keyEqual remainingValues remainingLocations bindings
           tailResult &
         {tailResult == None & collected == None |
          tailResult == Some tailPairs &
          collected == Some ((smValue, x86Value) :: tailPairs)}}
    }
  in
  let basePointerRegister = X86.Register.rBP () in
  ocanren {
    fresh frames, stack, globals, arguments, locals, closure, inputs,
          outputs, store, nextId, registers, cells, x86Globals, x86Inputs,
          x86Outputs, memory, heapTop, flags, callerStackSize,
          currentPrefix, ignoredSuffix, operands, registerOperands,
          spillOperands, availableRegisters, usedRegisters, unusedRegisters,
          registerCount, spillCount, foundBase, frameBase, localCountNat,
          localCount, spillAddresses, registerPairsResult, spillPairsResult,
          registerPairs, spillPairs, allPairs in
      smState == SM.Config.Config (frames, stack, globals,
        SM.Loc.Loc (arguments, locals, closure), inputs, outputs, store,
        nextId) &
      x86State == X86.State.State (registers, X86.Stack.Stack cells,
        x86Globals, x86Inputs, x86Outputs, memory, heapTop, flags) &
      {frames == [] & callerStackSize == !(Std.nat 0) |
       fresh returnAddress, callerLocals, callerStack, olderFrames in
         frames == (SM.Frame.Frame (returnAddress, callerLocals, callerStack))
           :: olderFrames &
         Std.List.lengtho callerStack callerStackSize} &
      Std.List.appendo currentPrefix ignoredSuffix stack &
      Std.List.lengtho ignoredSuffix callerStackSize &
      reverseInto currentPrefix [] operands &
      Std.List.appendo registerOperands spillOperands operands &
      operandRegisters availableRegisters &
      Std.List.appendo usedRegisters unusedRegisters availableRegisters &
      Std.List.lengtho registerOperands registerCount &
      Std.List.lengtho usedRegisters registerCount &
      {spillOperands == [] |
       fresh firstSpill, remainingSpills in
         spillOperands == firstSpill :: remainingSpills &
         unusedRegisters == []} &
      pairsAtLocations Std.eqo registerOperands usedRegisters registers
        registerPairsResult &
      {spillOperands == [] & spillAddresses == [] &
       spillPairsResult == Some [] |
       fresh firstSpill, remainingSpills in
         spillOperands == firstSpill :: remainingSpills &
         Std.List.lookupo
           (ProtoStd.matchesBinding Std.eqo basePointerRegister)
           registers foundBase &
         {foundBase == None & spillPairsResult == None |
          foundBase == Some (Std.pair basePointerRegister frameBase) &
          Std.List.lengtho locals localCountNat &
          Word32.from_nato localCountNat localCount &
          Std.List.lengtho spillOperands spillCount &
          Std.List.lengtho spillAddresses spillCount &
          operandSpillAddresses frameBase localCount spillAddresses &
          pairsAtLocations Word32.eqo spillOperands spillAddresses cells
            spillPairsResult}} &
      {registerPairsResult == None & result == None |
       registerPairsResult == Some registerPairs &
       {spillPairsResult == None & result == None |
        spillPairsResult == Some spillPairs &
        Std.List.appendo registerPairs spillPairs allPairs &
        equalValues functionNames entryNames smState x86State allPairs
          addressMapping result}}
  }

let checkStackFrame functionNames entryNames smState x86State addressMapping
    result =
  let basePointerRegister = X86.Register.rBP () in
  ocanren {
    fresh registers, cells, globals, inputs, outputs, memory, heapTop,
          flags, foundBase, frameBase, foundCallerBase, callerFrameBase,
          callerIsAbove, afterLocals, localsMapping, afterArgs, argsMapping,
          afterClosure, closureMapping in
      x86State == X86.State.State (registers, X86.Stack.Stack cells,
        globals, inputs, outputs, memory, heapTop, flags) &
      Std.List.lookupo
        (ProtoStd.matchesBinding Std.eqo basePointerRegister)
        registers foundBase &
      {foundBase == None & result == None |
       foundBase == Some (Std.pair basePointerRegister frameBase) &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo frameBase)
         cells foundCallerBase &
       {foundCallerBase == None & result == None |
        foundCallerBase == Some (Std.pair frameBase callerFrameBase) &
        Word32.signed_gto callerFrameBase frameBase callerIsAbove &
        {callerIsAbove == false & result == None |
         callerIsAbove == true &
         checkLocals functionNames entryNames smState x86State addressMapping
           afterLocals &
         {afterLocals == None & result == None |
          afterLocals == Some localsMapping &
          checkArgs functionNames entryNames smState x86State localsMapping
            afterArgs &
          {afterArgs == None & result == None |
           afterArgs == Some argsMapping &
           checkClosure functionNames entryNames smState x86State argsMapping
             afterClosure &
           {afterClosure == None & result == None |
            afterClosure == Some closureMapping &
            checkStack functionNames entryNames smState x86State
              closureMapping result}}}}}}
  }

let restoreSavedRegister currentState savedRegister updatedState =
  let stackPointerRegister = X86.Register.rSP () in
  ocanren {
    fresh registers, cells, globals, inputs, outputs, memory, heapTop, flags,
          foundPointer, stackPointer, savedValue, nextStackPointer,
          restoredRegisters, updatedRegisters, beforeCell, afterCell,
          updatedCells in
      currentState == X86.State.State (registers, X86.Stack.Stack cells,
        globals, inputs, outputs, memory, heapTop, flags) &
      Std.List.lookupo
        (ProtoStd.matchesBinding Std.eqo stackPointerRegister)
        registers foundPointer &
      foundPointer == Some (Std.pair stackPointerRegister stackPointer) &
      Std.List.appendo beforeCell ((stackPointer, savedValue) :: afterCell)
        cells &
      Std.List.appendo beforeCell afterCell updatedCells &
      advanceStackPointer stackPointer !(Word32.word 1) nextStackPointer &
      ProtoStd.insertBinding Std.eqo savedRegister savedValue
        registers restoredRegisters &
      ProtoStd.insertBinding Std.eqo stackPointerRegister nextStackPointer
        restoredRegisters updatedRegisters &
      updatedState == X86.State.State (updatedRegisters,
        X86.Stack.Stack updatedCells, globals, inputs, outputs,
        memory, heapTop, flags)
  }

let restoreX86CallerRegistersAndStack program smState stateWithRestoredRBP
    updatedState =
  let rec restoreInReverseOrder registers currentState result =
    ocanren {
      registers == [] & result == currentState |
      fresh savedRegister, remaining, afterRemaining in
        registers == savedRegister :: remaining &
        restoreInReverseOrder remaining currentState afterRemaining &
        restoreSavedRegister afterRemaining savedRegister result
    }
  in
  let stackPointerRegister = X86.Register.rSP () in
  ocanren {
    fresh savedRegisters, savedRegisterCountNat, savedRegisterCount,
          stackArgumentCount, paddingWords, skippedWords, registers,
          cells, globals, inputs, outputs, memory, heapTop, flags,
          foundPointer, stackPointer, nextStackPointer, updatedRegisters,
          stateAfterArguments in
      savedCallerRegisters program smState savedRegisters &
      Std.List.lengtho savedRegisters savedRegisterCountNat &
      Word32.from_nato savedRegisterCountNat savedRegisterCount &
      callStackArgumentCount smState stackArgumentCount &
      callPaddingWords savedRegisterCount stackArgumentCount paddingWords &
      Word32.addo stackArgumentCount paddingWords skippedWords &
      stateWithRestoredRBP == X86.State.State (registers, X86.Stack.Stack cells,
        globals, inputs, outputs, memory, heapTop, flags) &
      Std.List.lookupo
        (ProtoStd.matchesBinding Std.eqo stackPointerRegister)
        registers foundPointer &
      foundPointer == Some (Std.pair stackPointerRegister stackPointer) &
      advanceStackPointer stackPointer skippedWords nextStackPointer &
      ProtoStd.insertBinding Std.eqo stackPointerRegister nextStackPointer
        registers updatedRegisters &
      stateAfterArguments == X86.State.State (updatedRegisters,
        X86.Stack.Stack cells, globals, inputs, outputs, memory, heapTop,
        flags) &
      restoreInReverseOrder savedRegisters stateAfterArguments updatedState
  }

let returnX86BeforePrologue program smState x86State result =
  let stackPointerRegister = X86.Register.rSP () in
  let basePointerRegister = X86.Register.rBP () in
  ocanren {
    fresh registers, stack, globals, inputs, outputs, memory, heapTop,
          flags, foundStackPointer, foundFrameBase, stackPointer, frameBase,
          stackIsBelowFrame, popped, popError, poppedValue, callerState,
          restoredState in
      x86State == X86.State.State (registers, stack, globals, inputs,
        outputs, memory, heapTop, flags) &
      Std.List.lookupo
        (ProtoStd.matchesBinding Std.eqo stackPointerRegister)
        registers foundStackPointer &
      {foundStackPointer == None & result == None |
       foundStackPointer == Some
         (Std.pair stackPointerRegister stackPointer) &
       Std.List.lookupo
         (ProtoStd.matchesBinding Std.eqo basePointerRegister)
         registers foundFrameBase &
       {foundFrameBase == None & result == None |
        foundFrameBase == Some (Std.pair basePointerRegister frameBase) &
        Word32.signed_lto stackPointer frameBase stackIsBelowFrame &
        {stackIsBelowFrame == false & result == None |
         stackIsBelowFrame == true &
         X86.stackPop x86State popped &
         {popped == X86.InterpResult.Left popError & result == None |
          popped == X86.InterpResult.Right
            (Std.pair poppedValue callerState) &
          restoreX86CallerRegistersAndStack program smState callerState
            restoredState &
          result == Some restoredState}}}}
  }

let returnX86ToCaller program smState x86State result =
  let stackPointerRegister = X86.Register.rSP () in
  let basePointerRegister = X86.Register.rBP () in
  ocanren {
    fresh registers, cells, globals, inputs, outputs, memory, heapTop,
          flags, foundFrameBase, frameBase, foundCallerBase,
          callerFrameBase, callerIsMain, restoredStackPointer,
          registersWithStackPointer, restoredRegisters, stateWithRestoredRBP,
          callerState in
      x86State == X86.State.State (registers, X86.Stack.Stack cells,
        globals, inputs, outputs, memory, heapTop, flags) &
      Std.List.lookupo
        (ProtoStd.matchesBinding Std.eqo basePointerRegister)
        registers foundFrameBase &
      {foundFrameBase == None & result == None |
       foundFrameBase == Some (Std.pair basePointerRegister frameBase) &
       Std.List.lookupo (ProtoStd.matchesBinding Word32.eqo frameBase)
         cells foundCallerBase &
       {foundCallerBase == None & result == None |
        foundCallerBase == Some (Std.pair frameBase callerFrameBase) &
        Word32.eqo callerFrameBase !(Word32.word 0) callerIsMain &
        {callerIsMain == true & result == None |
         callerIsMain == false &
         savedSP frameBase restoredStackPointer &
         ProtoStd.insertBinding Std.eqo stackPointerRegister
           restoredStackPointer registers registersWithStackPointer &
         ProtoStd.insertBinding Std.eqo basePointerRegister callerFrameBase
           registersWithStackPointer restoredRegisters &
         stateWithRestoredRBP == X86.State.State (restoredRegisters,
           X86.Stack.Stack cells, globals, inputs, outputs, memory,
           heapTop, flags) &
         restoreX86CallerRegistersAndStack program smState
           stateWithRestoredRBP callerState &
         result == Some callerState}}}
  }

let rec equalFrames program entryNames smState x86State addressMapping result =
  ocanren {
    fresh instructions, entry, functionNames, checkedFrame,
          mappingAfterFrame, callerSM, callerX86, callerSMState,
          callerX86State in
      program == SM.Prog.MkProg (instructions, entry, functionNames) &
      checkStackFrame functionNames entryNames smState x86State addressMapping
        checkedFrame &
      {checkedFrame == None & result == None |
       checkedFrame == Some mappingAfterFrame &
       returnSMToCaller smState callerSM &
       returnX86ToCaller program smState x86State callerX86 &
       {callerSM == None & callerX86 == None &
        result == Some mappingAfterFrame |
        callerSM == Some callerSMState &
        callerX86 == Some callerX86State &
        equalFrames program entryNames callerSMState callerX86State
          mappingAfterFrame result |
        callerSM == None & callerX86 == Some callerX86State &
        result == None |
        callerSM == Some callerSMState & callerX86 == None &
        result == None}}
  }

let equalsStates program entryNames globalNameToAddress hasFrames
    lastInstructionWasCall smState x86State result =
  let framesMatch smFrame x86Frame mapping matches =
    ocanren {
      fresh checked, finalMapping in
        equalFrames program entryNames smFrame x86Frame mapping checked &
        {checked == None & matches == false |
         checked == Some finalMapping & matches == true}
    }
  in
  let afterCall frameBase mapping matches =
    ocanren {
      fresh frames, stack, globals, arguments, locals, closure, inputs,
            outputs, store, nextId, localCount, localsEmpty, callerSM,
            callerSMState, callerX86, callerX86State, currentStackSize,
            callerStackSize, sameStackSize in
        smState == SM.Config.Config (frames, stack, globals,
          SM.Loc.Loc (arguments, locals, closure), inputs, outputs, store,
          nextId) &
        Std.List.lengtho locals localCount &
        Std.eqo localCount !(Std.nat 0) localsEmpty &
        {localsEmpty == false & matches == false |
         localsEmpty == true &
         returnSMToCaller smState callerSM &
         Std.List.lengtho stack currentStackSize &
         {callerSM == None & callerStackSize == !(Std.nat 0) |
          callerSM == Some callerSMState &
          fresh callerFrames, callerStack, callerGlobals, callerEnvironment,
                callerInputs, callerOutputs, callerStore, callerNextId in
            callerSMState == SM.Config.Config (callerFrames, callerStack,
              callerGlobals, callerEnvironment, callerInputs, callerOutputs,
              callerStore, callerNextId) &
            Std.List.lengtho callerStack callerStackSize} &
         Std.eqo currentStackSize callerStackSize sameStackSize &
         {sameStackSize == false & matches == false |
          sameStackSize == true &
          returnX86BeforePrologue program smState x86State callerX86 &
          {callerX86 == None & matches == false |
           callerX86 == Some callerX86State &
           {callerSM == None &
            Word32.eqo frameBase !(Word32.word 0) matches |
            callerSM == Some callerSMState &
            framesMatch callerSMState callerX86State mapping matches}}}}
    }
  in
  let basePointerRegister = X86.Register.rBP () in
  ocanren {
    fresh instructions, entry, functionNames, frames, stack, globals,
          environment, smInputs, smOutputs, store, nextId, registers,
          x86Stack, x86Globals, x86Inputs, x86Outputs, memory, heapTop,
          flags, inputsMatch, outputsMatch, ioMatches, globalsResult,
          mappingAfterGlobals, foundFrameBase, frameBase, frameIsZero in
      program == SM.Prog.MkProg (instructions, entry, functionNames) &
      smState == SM.Config.Config (frames, stack, globals, environment,
        smInputs, smOutputs, store, nextId) &
      x86State == X86.State.State (registers, x86Stack, x86Globals,
        x86Inputs, x86Outputs, memory, heapTop, flags) &
      Std.eqo smInputs x86Inputs inputsMatch &
      Std.eqo smOutputs x86Outputs outputsMatch &
      Std.Bool.ando inputsMatch outputsMatch ioMatches &
      {ioMatches == false & result == false |
       ioMatches == true &
       equalGlobals functionNames entryNames globalNameToAddress smState
         x86State (Std.pair [] []) globalsResult &
       {globalsResult == None & result == false |
        globalsResult == Some mappingAfterGlobals &
        Std.List.lookupo
          (ProtoStd.matchesBinding Std.eqo basePointerRegister)
          registers foundFrameBase &
        {foundFrameBase == None & result == false |
         foundFrameBase == Some (Std.pair basePointerRegister frameBase) &
         {hasFrames == false &
          {lastInstructionWasCall == true & result == false |
           lastInstructionWasCall == false &
           Word32.eqo frameBase !(Word32.word 0) result} |
          hasFrames == true &
          {lastInstructionWasCall == true &
           afterCall frameBase mappingAfterGlobals result |
           lastInstructionWasCall == false &
           Word32.eqo frameBase !(Word32.word 0) frameIsZero &
           {frameIsZero == true & result == false |
            frameIsZero == false &
            framesMatch smState x86State mappingAfterGlobals result}}}}}}
  }
