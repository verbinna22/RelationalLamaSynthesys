module X86 = X86_ocanren_abstract

type record = {
  phase : string;
  address : int;
  instruction : string;
  x86_state : X86.State.t;
}

let ( let* ) (result : ('a, string) result)
    (continuation : 'a -> ('b, string) result) : ('b, string) result =
  Result.bind result continuation

let starts_with (prefix : string) (text : string) : bool =
  String.starts_with ~prefix text

let parse_header (line : string) : ((string * int * string), string) result =
  let suffix = " ===" in
  if not (starts_with "=== " line && String.ends_with ~suffix line) then
    Error "Expected a snapshot header"
  else
    let body = String.sub line 4 (String.length line - 4 - String.length suffix) in
    let phase, remainder =
      if starts_with "before SM instruction " body then
        Some "before", String.sub body 22 (String.length body - 22)
      else if starts_with "after SM instruction " body then
        Some "after", String.sub body 21 (String.length body - 21)
      else None, "" in
    match phase, String.index_opt remainder ':' with
    | Some phase, Some colon when colon > 0 && colon + 2 < String.length remainder ->
        let address = String.sub remainder 0 colon in
        let instruction = String.sub remainder (colon + 2)
          (String.length remainder - colon - 2) in
        (match int_of_string_opt address with
         | Some address when address >= 0 && instruction <> "" ->
             Ok (phase, address, instruction)
         | _ -> Error "Invalid snapshot instruction address or text")
    | _ -> Error "Invalid snapshot header"

let split_records (lines : string list) : (string list list, string) result =
  let rec collect (remaining : string list) (current : string list)
      (records : string list list) : (string list list, string) result =
    match remaining with
    | [] ->
        let records = if current = [] then records else List.rev current :: records in
        Ok (List.rev records)
    | line :: rest when starts_with "=== " line ->
        let records = if current = [] then records else List.rev current :: records in
        collect rest [line] records
    | line :: rest ->
        if current = [] then
          if String.trim line = "" then collect rest current records
          else Error "Text before the first snapshot header"
        else collect rest (line :: current) records
  in
  collect lines [] []

let parse_record (lines : string list) : (record, string) result =
  match lines with
  | header :: "SM:" :: body ->
      let* phase, address, instruction = parse_header header in
      let rec find_x86 (remaining : string list)
          : (string list, string) result =
        match remaining with
        | [] -> Error "Missing X86 state"
        | "X86:" :: x86_lines -> Ok x86_lines
        | _ :: rest -> find_x86 rest
      in
      let* x86_lines = find_x86 body in
      let* x86_state = State_text_abstract.deserialize_x86 (String.concat "\n" x86_lines) in
      Ok {phase; address; instruction; x86_state}
  | _ -> Error "Snapshot must contain a header and SM state"

let parse (contents : string) : ((string * X86.State.t * X86.State.t), string) result =
  let* blocks = split_records (String.split_on_char '\n' contents) in
  match blocks with
  | [before_lines; after_lines] ->
      let* before = parse_record before_lines in
      let* after = parse_record after_lines in
      if before.phase <> "before" || after.phase <> "after" then
        Error "Expected before and after snapshots in that order"
      else if before.instruction <> after.instruction ||
              before.address <> after.address then
        Error "Snapshot instructions or addresses differ"
      else Ok (before.instruction, before.x86_state, after.x86_state)
  | _ -> Error "Expected exactly two snapshot records"
