module SM = SM_ocanren_abstract
module Variables = State_text_variables_abstract
module PairedSM = PairedSM_abstract

let symbol index = [([index], 1)]

let full_state =
  "(sm-state-v1\n\
   (frames ((frame (return-address 17)\n\
     (environment (loc (arguments ((0 (int 42)) (1 (string 7))))\n\
       (locals ((2 (int 42)))) (closure (some 8))))\n\
     (stack ((int 42) (empty))))))\n\
   (stack ((int 42) (array 8)))\n\
   (globals ((g (int 42)) (ref (string 7))))\n\
   (environment (loc (arguments ((3 (int 42))))\n\
     (locals ((4 (int 42)))) (closure none)))\n\
   (inputs (42 42)) (outputs (42))\n\
   (store ((7 ((int 42) (sexp tag 8) (int 42))))) (next-id 9))"

let simple_state =
  "(sm-state-v1 (frames ()) (stack ((int 42))) (globals ())\n\
   (environment (loc (arguments ()) (locals ()) (closure none)))\n\
   (inputs (42)) (outputs ()) (store ()) (next-id 0))"

let snapshot_with_header phase address instruction state =
  Printf.sprintf "=== %s SM instruction %d: %s ===\nSM:\n%s\nX86:\nignored\n"
    phase address instruction state

let snapshot phase state =
  snapshot_with_header phase 0 "BINOP (\"+\")" state

let snapshot_with_map phase state map =
  Printf.sprintf "=== %s SM instruction 0: BINOP (\"+\") ===\nSM:\n%s\nGlobal addresses: %s\nX86:\nignored\n"
    phase state map

let test_all_cells () =
  let expected = SM.Config.Config (
    [SM.Frame.Frame (17,
      SM.Loc.Loc ([(0, SM.Value.Int (symbol 0));
                   (1, SM.Value.String 7)],
                  [(2, SM.Value.Int (symbol 1))], Some 8),
      [SM.Value.Int (symbol 2); SM.Value.Empty])],
    [SM.Value.Int (symbol 3); SM.Value.Array 8],
    [("g", SM.Value.Int (symbol 4)); ("ref", SM.Value.String 7)],
    SM.Loc.Loc ([(3, SM.Value.Int (symbol 5))],
                [(4, SM.Value.Int (symbol 6))], None),
    [symbol 7; symbol 8], [symbol 9],
    SM.Store.Store [(7, [SM.Value.Int (symbol 10);
                         SM.Value.Sexp ("tag", 8);
                         SM.Value.Int (symbol 11)])], 9) in
  assert (Variables.deserialize_sm_from 0 full_state = Ok (expected, 12))

let test_multiple_frames_and_objects () =
  let text =
    "(sm-state-v1 (frames (
     (frame (return-address 1) (environment (loc (arguments ()) (locals ()) (closure none)))
       (stack ((int 4))))
     (frame (return-address 2) (environment (loc (arguments ()) (locals ()) (closure none)))
       (stack ((int 4))))))
     (stack ()) (globals ())
     (environment (loc (arguments ()) (locals ()) (closure none)))
     (inputs ()) (outputs ())
     (store ((7 ((int 4))) (8 ((int 4))))) (next-id 9))" in
  let empty_environment = SM.Loc.Loc ([], [], None) in
  let expected = SM.Config.Config (
    [SM.Frame.Frame (1, empty_environment, [SM.Value.Int (symbol 0)]);
     SM.Frame.Frame (2, empty_environment, [SM.Value.Int (symbol 1)])],
    [], [], empty_environment, [], [],
    SM.Store.Store [(7, [SM.Value.Int (symbol 2)]);
                    (8, [SM.Value.Int (symbol 3)])], 9) in
  assert (Variables.deserialize_sm_from 0 text = Ok (expected, 4))

let test_start_index () =
  let expected = SM.Config.Config ([], [SM.Value.Int (symbol 5)], [],
    SM.Loc.Loc ([], [], None), [symbol 6], [], SM.Store.Store [], 0) in
  assert (Variables.deserialize_sm_from 5 simple_state = Ok (expected, 7))

let test_malformed_sexp () =
  assert (Result.is_error (Variables.deserialize_sm_from 0 "(sm-state-v1 (stack ())"))

let test_negative_start () =
  assert (Variables.deserialize_sm_from (-1) simple_state =
    Error "Symbol index must be nonnegative")

let test_last_successful_index () =
  let expected = SM.Config.Config ([],
    [SM.Value.Int (symbol (max_int - 2))], [],
    SM.Loc.Loc ([], [], None), [symbol (max_int - 1)], [],
    SM.Store.Store [], 0) in
  assert (Variables.deserialize_sm_from (max_int - 2) simple_state =
    Ok (expected, max_int))

let test_max_index_without_cells () =
  let state = SM.Config.Config ([], [], [], SM.Loc.Loc ([], [], None),
    [], [], SM.Store.Store [], 0) in
  let text =
    "(sm-state-v1 (frames ()) (stack ()) (globals ())\n\
     (environment (loc (arguments ()) (locals ()) (closure none)))\n\
     (inputs ()) (outputs ()) (store ()) (next-id 0))" in
  assert (Variables.deserialize_sm_from max_int text = Ok (state, max_int))

let test_symbol_overflow () =
  assert (Variables.deserialize_sm_from max_int simple_state =
    Error "Symbol index overflow")

let test_invalid_number () =
  let malformed =
    "(sm-state-v1 (frames ()) (stack ((int bad))) (globals ())\n\
     (environment (loc (arguments ()) (locals ()) (closure none)))\n\
     (inputs ()) (outputs ()) (store ()) (next-id 0))" in
  assert (Result.is_error (Variables.deserialize_sm_from 0 malformed))

let test_paired_states () =
  let expected_before = SM.Config.Config ([], [SM.Value.Int (symbol 0)], [],
    SM.Loc.Loc ([], [], None), [symbol 1], [], SM.Store.Store [], 0) in
  let expected_after = SM.Config.Config ([], [SM.Value.Int (symbol 2)], [],
    SM.Loc.Loc ([], [], None), [symbol 3], [], SM.Store.Store [], 0) in
  let text = snapshot "before" simple_state ^ snapshot "after" simple_state in
  assert (PairedSM.parse text =
    Ok ("BINOP (\"+\")", expected_before, expected_after))

let test_record_global_addresses () =
  let lines = String.split_on_char '\n'
    (snapshot_with_map "before" simple_state "((global_0 -6) (global_1 -8))") in
  match PairedSM.parse_record 3 lines with
  | Ok record ->
      assert (record.global_addresses = Some [("global_0", -6); ("global_1", -8)]);
      assert (record.next_symbol = 5)
  | Error message -> failwith message

let test_legacy_record_without_global_addresses () =
  let lines = String.split_on_char '\n' (snapshot "before" simple_state) in
  match PairedSM.parse_record 0 lines with
  | Ok record -> assert (record.global_addresses = None)
  | Error message -> failwith message

let test_malformed_global_addresses () =
  let lines = String.split_on_char '\n'
    (snapshot_with_map "before" simple_state "((global_0 wrong))") in
  assert (Result.is_error (PairedSM.parse_record 0 lines))

let test_parse_file () =
  let path = Filename.temp_file "paired-sm-abstract-" ".txt" in
  Fun.protect ~finally:(fun () -> Sys.remove path) (fun () ->
    let text = snapshot "before" simple_state ^
      snapshot "after" simple_state in
    Out_channel.with_open_text path (fun channel -> output_string channel text);
    assert (PairedSM.parse_file path = PairedSM.parse text))

let test_parse_file_ignores_global_addresses () =
  let path = Filename.temp_file "paired-sm-map-" ".txt" in
  Fun.protect ~finally:(fun () -> Sys.remove path) (fun () ->
    let text = snapshot_with_map "before" simple_state "((global_0 -6))" ^
      snapshot_with_map "after" simple_state "((global_0 -6))" in
    Out_channel.with_open_text path (fun channel -> output_string channel text);
    assert (PairedSM.parse_file path =
      PairedSM.parse (snapshot "before" simple_state ^ snapshot "after" simple_state)))

let test_parse_file_ignores_malformed_global_addresses () =
  let path = Filename.temp_file "paired-sm-bad-map-" ".txt" in
  Fun.protect ~finally:(fun () -> Sys.remove path) (fun () ->
    let text = snapshot_with_map "before" simple_state "((global_0 wrong))" ^
      snapshot_with_map "after" simple_state "((global_0 wrong))" in
    Out_channel.with_open_text path (fun channel -> output_string channel text);
    assert (PairedSM.parse_file path =
      PairedSM.parse (snapshot "before" simple_state ^ snapshot "after" simple_state)))

let test_missing_file () =
  let path = Filename.temp_file "missing-paired-sm-abstract-" ".txt" in
  Sys.remove path;
  assert (Result.is_error (PairedSM.parse_file path))

let test_missing_x86 () =
  let missing_x86 =
    "=== before SM instruction 0: BINOP (\"+\") ===\nSM:\n" ^
    simple_state ^ "\n" ^ snapshot "after" simple_state in
  assert (PairedSM.parse missing_x86 = Error "Missing X86 state")

let test_reversed_phases () =
  let reversed = snapshot "after" simple_state ^
    snapshot "before" simple_state in
  assert (PairedSM.parse reversed =
    Error "Expected before and after snapshots in that order")

let test_mismatched_headers () =
  let before = snapshot "before" simple_state in
  let address = before ^
    snapshot_with_header "after" 1 "BINOP (\"+\")" simple_state in
  let instruction = before ^
    snapshot_with_header "after" 0 "BINOP (\"-\")" simple_state in
  assert (PairedSM.parse address = Error "Snapshot instructions or addresses differ");
  assert (PairedSM.parse instruction = Error "Snapshot instructions or addresses differ")

let () =
  test_all_cells ();
  test_multiple_frames_and_objects ();
  test_start_index ();
  test_malformed_sexp ();
  test_negative_start ();
  test_last_successful_index ();
  test_max_index_without_cells ();
  test_symbol_overflow ();
  test_invalid_number ();
  test_paired_states ();
  test_record_global_addresses ();
  test_legacy_record_without_global_addresses ();
  test_malformed_global_addresses ();
  test_parse_file ();
  test_parse_file_ignores_global_addresses ();
  test_parse_file_ignores_malformed_global_addresses ();
  test_missing_file ();
  test_missing_x86 ();
  test_reversed_phases ();
  test_mismatched_headers ();
  print_endline "State_text_variables_abstract_tests: OK"
