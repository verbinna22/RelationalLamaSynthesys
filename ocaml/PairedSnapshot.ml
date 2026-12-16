open GT

module Paired = PairedExecution
module SM = SM_ocanren
module X86 = X86_ocanren

type phase = Before | After

type snapshot = {
  phase : phase;
  instruction : SM.Insn.t;
  address : int;
  sm_state : SM.Config.t;
  x86_state : X86.State.t;
}

type progress = Captured of snapshot | Continue of SM.Config.t * int

let ( let* ) (value : ('a, string) result)
    (continuation : 'a -> ('b, string) result) : ('b, string) result =
  Result.bind value continuation

let instruction_name (instruction : SM.Insn.t) : string =
  let description = show(SM.Insn.t) instruction in
  let rec end_of_name (index : int) : int =
    if index = String.length description then index
    else if description.[index] = ' ' || description.[index] = '(' then index
    else end_of_name (index + 1)
  in
  String.sub description 0 (end_of_name 0)

let matches (target : string) (instruction : SM.Insn.t) : bool =
  target = instruction_name instruction || target = show(SM.Insn.t) instruction

let make_snapshot (phase : phase) (instruction : SM.Insn.t) (address : int)
    (sm_state : SM.Config.t) (x86_state : X86.State.t) : snapshot =
  {phase; instruction; address; sm_state; x86_state}

let run (parsed : Paired.parsed_programs) (target : string) (phase : phase)
    : (snapshot, string) result =
  let instructions = parsed.x86_program in
  let main_addresses = List.filter_map (fun (address, name) ->
    if name = "main" then Some address else None) parsed.x86_label_names in
  let* main_address = match main_addresses with
    | [address] when address >= 0 && address < List.length instructions -> Ok address
    | _ -> Error "Assembly has no valid main entry" in
  let config = Paired.x86_config instructions parsed.x86_label_names
    parsed.x86_string_constants main_address in
  let* initial_x86 = Paired.initial_x86_state config
    parsed.x86_global_initial_values parsed.input_values
    (List.length instructions) in
  let initial_machine = X86.Machine.Machine
    (List.filteri (fun index _ -> index >= main_address) instructions, initial_x86) in
  let* initial_sm = Paired.initial_sm_state parsed.sm_program parsed.input_values in
  let* entry_names, global_addresses = Paired.comparisonMaps
    parsed.x86_label_names parsed.x86_comments in
  let rec skip_trivia (sm_state : SM.Config.t) (address : int)
      (x86_state : X86.State.t) : (progress, string) result =
    if Paired.finished parsed.sm_program address then Ok (Continue (sm_state, address))
    else
      let* instruction = Paired.current_instruction parsed.sm_program address in
      match instruction with
      | SM.Insn.LINE _ | SM.Insn.DROP ->
          if matches target instruction && phase = Before then
            Ok (Captured (make_snapshot Before instruction address sm_state x86_state))
          else
            let* next_sm, next_address = Paired.step_sm parsed.sm_program sm_state address
              |> Result.map_error (fun message ->
                "SM error at " ^ show(SM.Insn.t) instruction ^ ": " ^ message) in
            if matches target instruction && phase = After then
              Ok (Captured (make_snapshot After instruction address next_sm x86_state))
            else skip_trivia next_sm next_address x86_state
      | _ -> Ok (Continue (sm_state, address))
  in
  let rec run_steps (sm_state : SM.Config.t) (address : int)
      (machine : X86.Machine.t) : (snapshot, string) result =
    if Paired.finished parsed.sm_program address then
      Error ("Instruction not reached: " ^ target)
    else
      let* instruction = Paired.current_instruction parsed.sm_program address in
      let X86.Machine.Machine (remaining, current_x86) = machine in
      if matches target instruction && phase = Before then
        Ok (make_snapshot Before instruction address sm_state current_x86)
      else
        let* next_sm, next_address = Paired.step_sm parsed.sm_program sm_state address
          |> Result.map_error (fun message ->
            "SM error at " ^ show(SM.Insn.t) instruction ^ ": " ^ message) in
        match instruction with
        | SM.Insn.LINE _ | SM.Insn.DROP ->
            if matches target instruction && phase = After then
              Ok (make_snapshot After instruction address next_sm current_x86)
            else run_steps next_sm next_address machine
        | _ when remaining = [] -> Error "X86 finished before SM"
        | _ ->
            let* next_machine, last_instruction = Paired.runX86Batch config machine
              |> Result.map_error (fun message -> "X86 batch error: " ^ message) in
            let X86.Machine.Machine (_, next_x86) = next_machine in
            if matches target instruction && phase = After then
              let* comparison_sm, _ =
                Paired.runSMLineAndDrop parsed.sm_program next_sm next_address in
              Ok (make_snapshot After instruction address comparison_sm next_x86)
            else
              let* skipped = skip_trivia next_sm next_address next_x86 in
              match skipped with
              | Captured snapshot -> Ok snapshot
              | Continue (comparison_sm, comparison_address) ->
                  let* () = Paired.checkStates parsed.sm_program entry_names global_addresses
                    instruction last_instruction
                    (not (Paired.finished parsed.sm_program comparison_address))
                    (Paired.isFunctionCall instruction sm_state)
                    comparison_sm next_x86 in
                  run_steps comparison_sm comparison_address next_machine
  in
  let SM.Prog.MkProg (_, entry, _) = parsed.sm_program in
  run_steps initial_sm entry initial_machine
