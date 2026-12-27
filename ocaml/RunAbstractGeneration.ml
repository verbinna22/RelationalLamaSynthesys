module SM = SM_ocanren_abstract
module X86 = X86_ocanren_abstract

let run path =
  match AbstractGeneration.generate path with
  | Error message -> Error message
  | Ok generation ->
      print_endline "SM before:";
      print_endline (GT.show(SM.Config.t) generation.sm_before);
      print_endline "SM after (computed):";
      print_endline (GT.show(SM.Config.t) generation.sm_after);
      flush stdout;
      let exception Search_timeout in
      let previous_signal = Sys.signal Sys.sigalrm
        (Sys.Signal_handle (fun _ -> raise Search_timeout)) in
      ignore (Unix.alarm 12);
      let code = Fun.protect
        ~finally:(fun () ->
          ignore (Unix.alarm 0);
          Sys.set_signal Sys.sigalrm previous_signal)
        (fun () ->
          try Ok (AbstractGeneration.recover_up_to_length
            generation.sm_before generation.sm_after
            generation.global_addresses 10)
          with Search_timeout -> Error "X86 code search timed out") in
      let x86_before, x86_after = match code with
        | Ok (Some (before, after, _)) -> before, after
        | _ -> generation.x86_before, generation.x86_after in
      print_endline "X86 before (relational, free fields remain):";
      print_endline (GT.show(X86.State.logic) x86_before);
      print_endline "X86 after (relational, free fields remain):";
      print_endline (GT.show(X86.State.logic) x86_after);
      print_endline "X86 code:";
      (match code with
       | Error message -> print_endline message
       | Ok None -> print_endline "No code with up to 10 supported instructions"
       | Ok (Some (_, _, instructions)) ->
           List.iter (fun instruction ->
             print_endline (GT.show(X86.Instr.t) instruction)) instructions);
      Ok ()

let () =
  match Array.to_list Sys.argv with
  | [_; path] ->
      (match run path with
       | Ok () -> ()
       | Error message -> prerr_endline message; exit 1)
  | _ -> prerr_endline "Usage: RunAbstractGeneration FILE"; exit 1
