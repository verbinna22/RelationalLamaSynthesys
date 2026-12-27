open GT
open OCanren

module ByteString = ProtoStd.ByteString

module Value =
  struct

    @type ('string, 'int, 'number) value_a =
      Int     of 'number
    | String  of 'int
    | Array   of 'int
    | Sexp    of 'string * 'int
    | Closure of 'int * 'int
    | Builtin of 'string
    | Empty    
    with show, gmap

    @type t     = (string          , int         , Word32_abstract.t    ) value_a               with show
    @type logic = (ByteString.logic, Word32.logic, Word32_abstract.logic) value_a OCanren.logic with show

    let fmapt fs fi fn subj =
      let open Env.Monad in
      return (gmap(value_a)) <*> fs <*> fi <*> fn <*> subj

    let prj_exn =
      let open Env.Monad in
      Reifier.fix
        (fun self -> prj_exn <..>
                       (chain (fmapt ByteString.prj_exn
                                     (fun env x -> Word32.to_int @@ Word32.prj_exn env x)
                                     Word32_abstract.prj_exn
        )))

    let reify =
      let open Env.Monad in
      Reifier.fix
        (fun self ->
          reify <..>
            (chain
               (Reifier.zed
                  (Reifier.rework ~fv:(fmapt ByteString.reify Word32.reify Word32_abstract.reify)))))

    let int     x   = inj @@ Int x
    let string  x   = inj @@ String   x
    let array   x   = inj @@ Array    x
    let sexp    s x = inj @@ Sexp    (s, x)
    let closure x y = inj @@ Closure (x, y)
    let builtin s   = inj @@ Builtin s
    let empty   ()  = inj Empty    

    let kind value result =
      ocanren {
        fresh number, name, entry, integer in
          value == Int integer & result == !(Word32.word 0) |
          value == String number & result == !(Word32.word 1) |
          value == Array number & result == !(Word32.word 2) |
          value == Sexp (name, number) & result == !(Word32.word 3) |
          value == Closure (entry, number) & result == !(Word32.word 4) |
          value == Builtin name & result == !(Word32.word 5) |
          value == Empty & result == !(Word32.word 6)
      }

  end

module Insn =
  struct
    
    @type 'string insn_a =
      BINOP        of 'string
    with show, gmap

    @type t     = string insn_a with show
    @type logic = Std.String.logic insn_a OCanren.logic with show
    
    let fmapt fs subj =
      let open Env.Monad in
      return (gmap(insn_a)) <*> fs <*> subj

    let prj_exn env =
      let open Env.Monad in
      Reifier.fix
        (fun self -> prj_exn <..>
                       (chain (fmapt Std.String.prj_exn
        ))) env 

    let reify env =
      let open Env.Monad in
      Reifier.fix
        (fun self ->
          reify <..>
            (chain
               (Reifier.zed
                  (Reifier.rework ~fv:(fmapt Std.String.reify
        ))))) env
    
    let bINOP        s    = inj @@ BINOP         s
    
  end

module Prog =
  struct

    @type ('insn, 'int, 'pair) prog_a = MkProg of 'insn * 'int * 'pair with show, gmap

    @type t     = (Insn.t list, int, (int * string) list) prog_a               with show
    @type logic = (Insn.logic Std.List.logic, Word32.logic, (Word32.logic, ByteString.logic) Std.Pair.logic Std.List.logic) prog_a OCanren.logic with show

    let fmapt fil fe fifn subj =
      let open Env.Monad in
      return (gmap(prog_a)) <*> fil <*> fe <*> fifn <*> subj

    let prj_exn =
      let open Env.Monad in
      Reifier.fix
        (fun self -> prj_exn <..>
           (chain (fmapt
              (Std.List.prj_exn Insn.prj_exn)
              (fun env x -> Word32.to_int @@ Word32.prj_exn env x)
              (Std.List.prj_exn (Std.Pair.prj_exn
                 (fun env x -> Word32.to_int @@ Word32.prj_exn env x)
                 ByteString.prj_exn)))))

    let reify =
      let open Env.Monad in
      Reifier.fix
        (fun self -> reify <..>
           (chain (Reifier.zed
              (Reifier.rework ~fv:(fmapt
                 (Std.List.reify Insn.reify)
                 Word32.reify
                 (Std.List.reify (Std.Pair.reify Word32.reify ByteString.reify)))))))

    let rec listLengthFrom values position length =
      ocanren {
        values == [] & Word32.eqo length !(Word32.word position) true |
        fresh value, remaining in
          values == value :: remaining &
          Word32.gto length !(Word32.word position) true &
          listLengthFrom remaining !(position + 1) length
      }

    let listLength values length =
      listLengthFrom values 0 length

    let rec lookupInstructionFrom instructions position address found =
      ocanren {
        instructions == [] & found == None |
        fresh instruction, remaining in
          instructions == instruction :: remaining &
          {Word32.eqo address !(Word32.word position) true & found == Some instruction |
           Word32.gto address !(Word32.word position) true &
           lookupInstructionFrom remaining !(position + 1) address found}
      }

    let finished program instructionAddress =
      ocanren {
        fresh instructions, addr, env in
          program == MkProg (instructions, addr, env) &
        listLength instructions instructionAddress
      }

    let make instructions entry functionNames =
      inj @@ MkProg (instructions, entry, functionNames)

    let lookupInstruction instructions address found =
      lookupInstructionFrom instructions 0 address found

  end

module Loc = struct
  @type ('args, 'locals, 'closure) loc_a = 
    | Loc of 'args * 'locals * 'closure
  with show, gmap

  @type t = ((int * Value.t) list, (int * Value.t) list, int Std.Option.t) loc_a with show
  @type logic = ((Word32.logic, Value.logic) Std.Pair.logic Std.List.logic, 
                 (Word32.logic, Value.logic) Std.Pair.logic Std.List.logic, 
                 Word32.logic Std.Option.logic) loc_a OCanren.logic with show

  let fmapt fa fl fc subj =
    let open Env.Monad in
    return (gmap(loc_a)) <*> fa <*> fl <*> fc <*> subj

  let prj_exn env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt (Std.List.prj_exn (Std.Pair.prj_exn 
                                                      (fun env x -> Word32.to_int @@ Word32.prj_exn env x)
                                                      Value.prj_exn))
                                 (Std.List.prj_exn (Std.Pair.prj_exn 
                                                      (fun env x -> Word32.to_int @@ Word32.prj_exn env x)
                                                      Value.prj_exn))
                                 (Std.Option.prj_exn (fun env x -> Word32.to_int @@ Word32.prj_exn env x))
                          ))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt (Std.List.reify (Std.Pair.reify Word32.reify Value.reify))
                                                              (Std.List.reify (Std.Pair.reify Word32.reify Value.reify))
                                                              (Std.Option.reify Word32.reify)))))) env
  let loc args locals closure = inj @@ Loc (args, locals, closure)

  let emptyLoc environment =
    ocanren {
      environment == Loc ([], [], None)
    }
end

module Frame = struct
  @type ('int, 'loc, 'values) frame_a = Frame of 'int * 'loc * 'values with show, gmap
  
  @type t = (int, Loc.t, Value.t list) frame_a with show
  @type logic = (Word32.logic, Loc.logic, Value.logic Std.List.logic) frame_a OCanren.logic with show

  let fmapt fi fl fv subj =
    let open Env.Monad in
    return (gmap(frame_a)) <*> fi <*> fl <*> fv <*> subj

  let prj_exn env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt (fun env x -> Word32.to_int @@ Word32.prj_exn env x)
                                 Loc.prj_exn
                                 (Std.List.prj_exn Value.prj_exn)))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt Word32.reify
                                                              Loc.reify
                                                              (Std.List.reify Value.reify)))))) env

  let frame i l v = inj @@ Frame (i, l, v)
end

module Store = struct
  @type 'a t_a = Store of 'a with show, gmap
  
  @type t = (int * Value.t list) list t_a with show
  @type logic = (Word32.logic, Value.logic Std.List.logic) Std.Pair.logic Std.List.logic t_a OCanren.logic with show

  let fmapt fs subj =
    let open Env.Monad in
    return (gmap(t_a)) <*> fs <*> subj

  let prj_exn env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt (Std.List.prj_exn (Std.Pair.prj_exn 
                                                      (fun env x -> Word32.to_int @@ Word32.prj_exn env x)
                                                      (Std.List.prj_exn Value.prj_exn)))))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt (Std.List.reify (Std.Pair.reify Word32.reify (Std.List.reify Value.reify)))))))) env

  let store pairs = inj @@ Store pairs
end

module Config = struct
  @type ('frames, 'stk, 'glob, 'loc, 'inp, 'out, 'store, 'nextId) config_a = 
    | Config of 'frames * 'stk * 'glob * 'loc * 'inp * 'out * 'store * 'nextId
  with show, gmap

  @type t = (Frame.t list, Value.t list, (string * Value.t) list, Loc.t, Word32_abstract.t list, Word32_abstract.t list, Store.t, int) config_a with show
  @type logic = (Frame.logic Std.List.logic, 
                 Value.logic Std.List.logic, 
                 (Std.String.logic, Value.logic) Std.Pair.logic Std.List.logic, 
                 Loc.logic, 
                 Word32_abstract.logic Std.List.logic, 
                 Word32_abstract.logic Std.List.logic, 
                 Store.logic, 
                 Word32.logic) config_a OCanren.logic with show

  let fmapt ff fs fg fl fi fo fst fn subj =
    let open Env.Monad in
    return (gmap(config_a)) <*> ff <*> fs <*> fg <*> fl <*> fi <*> fo <*> fst <*> fn <*> subj

  let prj_exn env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      prj_exn <..> (chain (fmapt (Std.List.prj_exn Frame.prj_exn)
                                 (Std.List.prj_exn Value.prj_exn)
                                 (Std.List.prj_exn (Std.Pair.prj_exn Std.String.prj_exn Value.prj_exn))
                                 Loc.prj_exn
                                 (Std.List.prj_exn Word32_abstract.prj_exn)
                                 (Std.List.prj_exn Word32_abstract.prj_exn)
                                 Store.prj_exn
                                 (fun env x -> Word32.to_int @@ Word32.prj_exn env x)))) env

  let reify env =
    let open Env.Monad in
    Reifier.fix (fun self ->
      reify <..> (chain (Reifier.zed (Reifier.rework ~fv:(fmapt (Std.List.reify Frame.reify)
                                                              (Std.List.reify Value.reify)
                                                              (Std.List.reify (Std.Pair.reify Std.String.reify Value.reify))
                                                              Loc.reify
                                                              (Std.List.reify Word32_abstract.reify)
                                                              (Std.List.reify Word32_abstract.reify)
                                                              Store.reify
                                                              Word32.reify))))) env

  let config cstack stk glob loc inp out store nextId = 
    inj @@ Config (cstack, stk, glob, loc, inp, out, store, nextId)

  let initialConfig inputs state =
    ocanren {
      fresh environment in
        Loc.emptyLoc environment &
        state == Config ([], [], [], environment, inputs, [], Store.Store [], !(Word32.word 0))
    }
end

module SM = struct
  @type ('message, 'value) sm_a =
    ('message, 'value) ProtoStd.Result.result_a =
    | Left of 'message
    | Right of 'value
  with show, gmap

  @type 'value t = (string, 'value) sm_a with show
  @type 'value logic = (Std.String.logic, 'value) sm_a OCanren.logic with show

  let fmapt fm fv subj =
    let open Env.Monad in
    return (gmap(sm_a)) <*> fm <*> fv <*> subj

  let prj_exn value_prj env =
    let open Env.Monad in
    (prj_exn <..> (chain (fmapt Std.String.prj_exn value_prj))) env

  let reify value_reify env =
    let open Env.Monad in
    (reify <..> (chain (Reifier.zed (Reifier.rework
      ~fv:(fmapt Std.String.reify value_reify))))) env

  let throwSM message = Left message

  let throwSM_inj message = inj (throwSM message)

  let currentInstruction program instructionAddress result =
    ocanren {
      fresh instructions, entry, functionNames, found, instruction in
        program == Prog.MkProg (instructions, entry, functionNames) &
        Prog.lookupInstruction instructions instructionAddress found &
        {found == Some instruction & result == Right instruction |
         found == None & result == throwSM_inj !(inj "Invalid instruction address")}
    }

  let toInt value result =
    ocanren {
      fresh number, objectId, entry, name in
        value == Value.Int number & result == Right number |
        result == throwSM_inj !(inj "expected int") &
        {value == Value.String objectId |
         value == Value.Array objectId |
         value == Value.Sexp (name, objectId) |
         value == Value.Closure (entry, objectId) |
         value == Value.Builtin name |
         value == Value.Empty}
    }

  let splitStack count stack result =
    ocanren {
      fresh taken, rest, size in
        result == Right (Std.pair taken rest) &
        Std.List.appendo taken rest stack &
        Prog.listLength taken count |
        result == throwSM_inj !(inj "stack underflow") &
        Word32.gto count size true &
        Prog.listLength stack size
    }

  let binopFunc operator left right result =
    let supportedOperators = ["+"; "-"; "*"] in
    let unknownOperator = List.fold_right (fun name rest ->
      Std.eqo operator (inj name) (inj false) &&& rest
    ) supportedOperators success in
    ocanren {
      fresh number in
        result == Right number &
        {operator == !(inj "+") & Word32_abstract.addo left right number |
         operator == !(inj "-") & Word32_abstract.subo left right number |
         operator == !(inj "*") & Word32_abstract.mulo left right number} |
        result == throwSM_inj !(inj "unknown binary operator") & unknownOperator
    }

  let executeInstruction program state instruction nextAddress result =
    let finishInstruction updatedState address =
      ocanren { result == Right (Std.pair updatedState address) }
    in
    let stackOf source stack =
      ocanren {
        fresh frames, globals, environment, inputs, outputs, store, nextId in
          source == Config.Config (frames, stack, globals, environment, inputs, outputs, store, nextId)
      }
    in
    let setStack source stack updatedState =
      ocanren {
        fresh frames, oldStack, globals, environment, inputs, outputs, store, nextId in
          source == Config.Config (frames, oldStack, globals, environment, inputs, outputs, store, nextId) &
          updatedState == Config.Config (frames, stack, globals, environment, inputs, outputs, store, nextId)
      }
    in
    let withStack stack =
      Fresh.one (fun updatedState ->
        finishInstruction updatedState nextAddress &&& setStack state stack updatedState)
    in
    let pop count message action =
      Fresh.two (fun stack split ->
        stackOf state stack &&& splitStack count stack split &&&
        ocanren {
          fresh taken, remaining, reason in
            split == Left reason & result == Left !(inj message) |
            split == Right (Std.pair taken remaining) & action taken remaining
        })
    in
    let binop operator =
      let arithmetic taken remaining =
        Fresh.three (fun right left leftResult ->
          (ocanren { taken == [right; left] }) &&& toInt left leftResult &&&
          ProtoStd.bind result leftResult (fun leftNumber ->
            Fresh.one (fun rightResult ->
              toInt right rightResult &&& ProtoStd.bind result rightResult (fun rightNumber ->
                Fresh.one (fun computed ->
                  binopFunc operator leftNumber rightNumber computed &&&
                  ProtoStd.bind result computed (fun number -> withStack (Std.List.cons (Value.int number) remaining)))))))
      in
      pop (Word32.word 2) "BINOP: stack underflow" arithmetic
    in

    ocanren {
      fresh text in
        instruction == Insn.BINOP text & binop text
    }

  let step program state instructionAddress result =
    ocanren {
      fresh haltAddress, atEnd, instructionResult, instruction, message, nextAddress in
        Prog.finished program haltAddress &
        Word32.eqo instructionAddress haltAddress atEnd &
        {atEnd == true & result == Right (Std.pair state instructionAddress) |
         atEnd == false &
         currentInstruction program instructionAddress instructionResult &
         {instructionResult == Left message & result == Left message |
          instructionResult == Right instruction &
          Word32.addo instructionAddress !(Word32.word 1) nextAddress &
          executeInstruction program state instruction nextAddress result}}
    }

  let rec eval program state instructionAddress result =
    ocanren {
      fresh haltAddress, atEnd, stepResult, nextState, nextAddress, message in
        Prog.finished program haltAddress &
        Word32.eqo instructionAddress haltAddress atEnd &
        {atEnd == true & result == Right state |
         atEnd == false & step program state instructionAddress stepResult &
         {stepResult == Left message & result == Left message |
          stepResult == Right (Std.pair nextState nextAddress) &
          eval program nextState nextAddress result}}
    }
end
