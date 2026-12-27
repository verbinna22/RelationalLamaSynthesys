open OCanren

module X86 = X86_ocanren_abstract

let rec instructions_of_length (count : int) instructions =
  if count = 0 then instructions === Std.List.nil ()
  else
    Fresh.two (fun instruction remaining ->
      instructions === Std.List.cons
        (X86.ExtInst.extInst instruction (Std.Option.none ())) remaining
      &&& instructions_of_length (count - 1) remaining)

let recover_at_length (before : X86.State.t) (after : X86.State.t)
    (count : int) : X86.Instr.t list option =
  let candidates = run q
    (fun instructions ->
      let config = X86.ProgConfig.progConfig (Std.List.nil ())
        (Word32_abstract.word 0) (Std.List.nil ()) instructions (Std.List.nil ()) in
      instructions_of_length count instructions &&& X86.runInterp config
        (X86.Machine.machine instructions (PairedExecution_abstract.x86_state before))
        (inj (X86.InterpResult.Right (PairedExecution_abstract.x86_state after))))
    (fun answer ->
      try Some (answer#reify (Std.List.prj_exn X86.ExtInst.prj_exn))
      with Not_a_value -> None) in
  let complete = Stream.bind candidates (function
    | Some instructions -> Stream.of_list [List.map fst instructions]
    | None -> Stream.of_list []) in
  match Stream.take ~n:1 complete with
  | instructions :: _ -> Some instructions
  | [] -> None

let recover (before : X86.State.t) (after : X86.State.t)
    : (X86.Instr.t list, string) result =
  let rec search (count : int) : (X86.Instr.t list, string) result =
    match recover_at_length before after count with
    | Some instructions -> Ok instructions
    | None -> search (count + 1)
  in
  search 0
