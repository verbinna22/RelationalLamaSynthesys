module SM = SM_ocanren_abstract
module Sexp = Sexplib.Sexp

type record = {
  phase : string;
  address : int;
  instruction : string;
  sm_state : SM.Config.t;
  next_symbol : int;
  global_addresses : (string * int) list option;
}

let ( let* ) (value : ('a, string) result)
    (continuation : 'a -> ('b, string) result) : ('b, string) result =
  Result.bind value continuation

let parse_global_addresses (text : string)
    : ((string * int) list, string) result =
  let* value = State_text_abstract.parse_text text in
  let rec collect reversed = function
    | [] -> Ok (List.rev reversed)
    | Sexp.List [Sexp.Atom name; Sexp.Atom address] :: rest ->
        (match int_of_string_opt address with
         | Some address -> collect ((name, address) :: reversed) rest
         | None -> Error "Invalid global address")
    | _ -> Error "Invalid global address mapping"
  in
  match value with
  | Sexp.List bindings -> collect [] bindings
  | _ -> Error "Invalid global address mapping"

let parse_record ?(read_global_addresses = true) (first_symbol : int)
    (lines : string list)
    : (record, string) result =
  match lines with
  | header :: "SM:" :: body ->
      let* phase, address, instruction = PairedDump_abstract.parse_header header in
      let rec sm_lines (remaining : string list) (reversed : string list)
          : ((string list * (string * int) list option), string) result =
        match remaining with
        | "X86:" :: _ -> Ok (List.rev reversed, None)
        | [] -> Error "Missing X86 state"
        | line :: rest when not read_global_addresses &&
            String.starts_with ~prefix:"Global addresses:" line ->
            sm_lines rest reversed
        | line :: "X86:" :: _ when String.starts_with ~prefix:"Global addresses:" line ->
            let prefix_length = String.length "Global addresses:" in
            let* addresses = parse_global_addresses
              (String.trim (String.sub line prefix_length
                (String.length line - prefix_length))) in
            Ok (List.rev reversed, Some addresses)
        | line :: _ when String.starts_with ~prefix:"Global addresses:" line ->
            Error "Missing X86 state after global addresses"
        | line :: rest -> sm_lines rest (line :: reversed)
      in
      let* lines, global_addresses = sm_lines body [] in
      let* sm_state, next_symbol =
        State_text_variables_abstract.deserialize_sm_from first_symbol
          (String.concat "\n" lines) in
      Ok {phase; address; instruction; sm_state; next_symbol;
        global_addresses}
  | _ -> Error "Snapshot must contain a header and SM state"

let parse (contents : string)
    : ((string * SM.Config.t * SM.Config.t), string) result =
  let* blocks = PairedDump_abstract.split_records
    (String.split_on_char '\n' contents) in
  match blocks with
  | [before_lines; after_lines] ->
      let* before = parse_record ~read_global_addresses:false 0 before_lines in
      let* after = parse_record ~read_global_addresses:false before.next_symbol after_lines in
      if before.phase <> "before" || after.phase <> "after" then
        Error "Expected before and after snapshots in that order"
      else if before.instruction <> after.instruction ||
              before.address <> after.address then
        Error "Snapshot instructions or addresses differ"
      else Ok (before.instruction, before.sm_state, after.sm_state)
  | _ -> Error "Expected exactly two snapshot records"

let parse_file (path : string)
    : ((string * SM.Config.t * SM.Config.t), string) result =
  try parse (In_channel.with_open_text path In_channel.input_all)
  with Sys_error message -> Error message
