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

let x86WordSize size = size === Word32.word 4

let advanceStackPointer stackPointer wordCount nextStackPointer =
  ocanren {
    fresh wordSize, byteCount in
      x86WordSize wordSize &
      Word32.mulo wordCount wordSize byteCount &
      Word32.addo stackPointer byteCount nextStackPointer
  }

let savedSP frameBase savedPointer =
  advanceStackPointer frameBase (Word32.word 2) savedPointer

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
