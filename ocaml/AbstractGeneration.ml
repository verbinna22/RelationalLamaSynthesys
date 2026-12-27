open OCanren

module SM = SM_ocanren_abstract

let ( let* ) (value : ('a, string) result)
    (continuation : 'a -> ('b, string) result) : ('b, string) result =
  Result.bind value continuation

let read_first_record (path : string) : (PairedSM_abstract.record, string) result =
  let read_lines channel =
    let rec collect started reversed =
      match In_channel.input_line channel with
      | None ->
          if started then Error "Missing X86 state"
          else Error "Missing snapshot header"
      | Some line when not started ->
          if String.starts_with ~prefix:"=== " line then collect true [line]
          else if String.trim line = "" then collect false []
          else Error "Text before the first snapshot header"
      | Some "X86:" -> Ok (List.rev ("X86:" :: reversed))
      | Some line when String.starts_with ~prefix:"=== " line ->
          Error "Missing X86 state"
      | Some line -> collect true (line :: reversed)
    in
    collect false []
  in
  let* lines =
    try In_channel.with_open_text path read_lines
    with Sys_error message -> Error message in
  PairedSM_abstract.parse_record 0 lines

let parse_instruction (text : string) : (SM.Insn.t, string) result =
  match text with
  | "BINOP (\"+\")" -> Ok (SM.Insn.BINOP "+")
  | "BINOP (\"-\")" -> Ok (SM.Insn.BINOP "-")
  | "BINOP (\"*\")" -> Ok (SM.Insn.BINOP "*")
  | _ -> Error ("Unsupported SM instruction: " ^ text)

let step_sm (instruction : SM.Insn.t) (before : SM.Config.t)
    : (SM.Config.t, string) result =
  let SM.Insn.BINOP operator = instruction in
  let program = SM.Prog.make
    (Std.list Fun.id [SM.Insn.bINOP (inj operator)])
    (Word32.word 0) (Std.List.nil ()) in
  let state = PairedExecution_abstract.sm_state before in
  let answers = Stream.take ~n:1 @@ run q
    (SM.SM.step program state (Word32.word 0))
    (fun answer -> answer#reify
      (SM.SM.prj_exn (Std.Pair.prj_exn SM.Config.prj_exn
        (fun env address -> Word32.to_int (Word32.prj_exn env address))))) in
  match answers with
  | [SM.SM.Right (after, _)] -> Ok after
  | [SM.SM.Left message] -> Error message
  | [] -> Error "SM step has no result"
  | _ -> Error "Unexpected SM step result"

let prepare_sm (path : string)
    : ((SM.Insn.t * SM.Config.t * SM.Config.t * (string * int) list), string) result =
  let* before = read_first_record path in
  if before.phase <> "before" then
    Error "Expected a before snapshot"
  else
    let* instruction = parse_instruction before.instruction in
    let SM.Config.Config (_, _, globals, _, _, _, _, _) = before.sm_state in
    let* global_addresses = match before.global_addresses with
      | None when globals = [] -> Ok []
      | Some addresses when List.for_all
          (fun (name, _) -> List.mem_assoc name addresses) globals -> Ok addresses
      | _ -> Error "Missing global addresses" in
    let* after = step_sm instruction before.sm_state in
    Ok (instruction, before.sm_state, after, global_addresses)

module X86 = X86_ocanren_abstract
module Polynomial = Word32_abstract

type generation = {
  instruction : SM.Insn.t;
  sm_before : SM.Config.t;
  sm_after : SM.Config.t;
  global_addresses : (string * int) list;
  x86_before : X86.State.logic;
  x86_after : X86.State.logic;
}

let empty () = Std.List.nil ()

let sm_to_x86_state global_addresses sm_state x86_state =
  let program = SM.Prog.make (empty ()) (Word32.word 0) (empty ()) in
  StateEquivalence_abstract.equalsStates program (empty ())
    (PairedExecution_abstract.pairs inj Polynomial.word global_addresses)
    (inj true) (inj false)
    (PairedExecution_abstract.sm_state sm_state) x86_state (inj true)

let supported_instruction instruction =
  ocanren {
    fresh source, destination, operator in
      {instruction == X86.Instr.Mov (source, destination) |
       instruction == X86.Instr.Lea (source, destination) |
       instruction == X86.Instr.Binop (operator, source, destination) &
       {operator == !(ProtoStd.ByteString.inj "+") |
        operator == !(ProtoStd.ByteString.inj "-") |
        operator == !(ProtoStd.ByteString.inj "*")}}
  }

let rec instructions_up_to_length count instructions =
  if count = 0 then instructions === empty ()
  else (instructions === empty ()) |||
    Fresh.two (fun instruction remaining ->
      instructions === Std.List.cons
        (X86.ExtInst.extInst instruction (Std.Option.none ())) remaining &&&
      supported_instruction instruction &&&
      instructions_up_to_length (count - 1) remaining)

let recover_up_to_length sm_before sm_after global_addresses count =
  let candidates = run q
    (fun result -> Fresh.three (fun before after instructions ->
      let config = X86.ProgConfig.progConfig (empty ())
        (Polynomial.word 0) (empty ()) instructions (empty ()) in
      result === Std.triple before after instructions &&&
      sm_to_x86_state global_addresses sm_before before &&&
      sm_to_x86_state global_addresses sm_after after &&&
      instructions_up_to_length count instructions &&&
      X86.runInterp config
        (X86.Machine.machine instructions before)
        (inj (X86.InterpResult.Right after))))
    (fun answer ->
      try Some (answer#reify
        (Std.Triple.prj_exn X86.State.reify X86.State.reify
          (Std.List.prj_exn X86.ExtInst.prj_exn)))
      with Not_a_value -> None) in
  let complete = Stream.bind candidates (function
    | Some (before, after, instructions) ->
        Stream.of_list [(before, after, List.map fst instructions)]
    | None -> Stream.of_list []) in
  match Stream.take ~n:1 complete with
  | answer :: _ -> Some answer
  | [] -> None

let generate (path : string) : (generation, string) result =
  let* instruction, sm_before, sm_after, global_addresses = prepare_sm path in
  let answers = Stream.take ~n:1 @@ run q
    (fun result -> Fresh.two (fun before after ->
      result === Std.pair before after &&&
      sm_to_x86_state global_addresses sm_before before &&&
      sm_to_x86_state global_addresses sm_after after))
    (fun answer -> answer#reify
      (Std.Pair.prj_exn X86.State.reify X86.State.reify)) in
  match answers with
  | [(x86_before, x86_after)] ->
      Ok {instruction; sm_before; sm_after; global_addresses;
        x86_before; x86_after}
  | [] -> Error "Cannot recover X86 states from the SM states"
  | _ -> Error "Unexpected X86 state result"
