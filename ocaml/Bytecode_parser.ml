module SM = SM_ocanren

exception Parse_error of string

let fail message = raise (Parse_error message)

let require bytes position count section =
  if count < 0 || position < 0 || count > String.length bytes - position then
    fail ("UnexpectedEndOfFile " ^ section)

let word bytes position =
  require bytes position 4 "uint32";
  let byte index = Char.code bytes.[position + index] in
  (byte 0 lor (byte 1 lsl 8) lor (byte 2 lsl 16) lor (byte 3 lsl 24), position + 4)

let string_at table offset description kind =
  if offset >= String.length table then
    fail (description ^ " offset out of bounds: " ^ string_of_int offset);
  match String.index_from_opt table offset '\000' with
  | None -> fail ("Unterminated " ^ kind)
  | Some stop -> String.sub table offset (stop - offset)

let parse_exn bytes =
  let string_size, position = word bytes 0 in
  let global_count, position = word bytes position in
  let symbol_count, position = word bytes position in
  let symbol_size = Int64.mul (Int64.of_int symbol_count) 8L in
  if symbol_size > Int64.of_int (String.length bytes - position) then
    fail "UnexpectedEndOfFile public symbols";
  let symbol_size = Int64.to_int symbol_size in
  let symbols_start = position in
  let table_start = position + symbol_size in
  require bytes table_start string_size "string table";
  let table = String.sub bytes table_start string_size in
  let code_start = table_start + string_size in
  let code = String.sub bytes code_start (String.length bytes - code_start) in
  if code = "" then fail "Missing instruction section";
  if table <> "" && table.[String.length table - 1] <> '\000' then
    fail "String table is not NUL-terminated";
  let symbols = List.init symbol_count (fun index ->
    let position = symbols_start + index * 8 in
    let name_offset, _ = word bytes position in
    let code_offset, _ = word bytes (position + 4) in
    let name = string_at table name_offset "Public symbol name" "public symbol name" in
    if code_offset >= String.length code then
      fail ("Public symbol code offset out of bounds: " ^ string_of_int code_offset);
    (name, code_offset)) in
  let main_offset = match List.find_opt (fun (name, _) -> name = "main") symbols with
    | None -> fail "MissingMain"
    | Some (_, offset) -> offset in
  let string operand = string_at table operand "String" "bytecode string" in
  let designation kind index = match kind with
    | 0 when index < global_count -> SM.Designation.Global ("global_" ^ string_of_int index)
    | 0 -> fail "Global variable index out of bounds"
    | 1 -> SM.Designation.Local index
    | 2 -> SM.Designation.Arg index
    | 3 -> SM.Designation.Access index
    | _ -> fail ("Unknown designation kind: " ^ string_of_int kind) in
  let rec decode offset parsed =
    if offset >= String.length code then fail "UnexpectedEndOfFile bytecode terminator";
    let opcode = Char.code code.[offset] in
    if opcode = 0xff then
      if offset + 1 = String.length code then List.rev parsed
      else fail "Bytes after bytecode terminator"
    else
      let cursor = ref (offset + 1) in
      let next () = let value, after = word code !cursor in cursor := after; value in
      let named_fields make = let name = string (next ()) in make name (next ()) in
      let with_designation make kind = make (designation kind (next ())) in
      let captures () =
        let entry = next () in
        let count = next () in
        let rec read remaining acc =
          if remaining = 0 then List.rev acc else (
            if !cursor >= String.length code then fail "UnexpectedEndOfFile closure capture";
            let kind = Char.code code.[!cursor] in
            incr cursor;
            let value = designation kind (next ()) in
            read (remaining - 1) (value :: acc)) in
        SM.Insn.CLOSURE (entry, read count []) in
      let instruction =
        if opcode >= 0x20 && opcode <= 0x23 then with_designation (fun d -> SM.Insn.LD d) (opcode - 0x20)
        else if opcode >= 0x40 && opcode <= 0x43 then with_designation (fun d -> SM.Insn.ST d) (opcode - 0x40)
        else if opcode >= 0x30 && opcode <= 0x33 then fail "LDA is not supported by StackMachine"
        else match opcode with
        | 0x01 -> SM.Insn.BINOP "+" | 0x02 -> SM.Insn.BINOP "-"
        | 0x03 -> SM.Insn.BINOP "*" | 0x04 -> SM.Insn.BINOP "/"
        | 0x05 -> SM.Insn.BINOP "%" | 0x06 -> SM.Insn.BINOP "<"
        | 0x07 -> SM.Insn.BINOP "<=" | 0x08 -> SM.Insn.BINOP ">"
        | 0x09 -> SM.Insn.BINOP ">=" | 0x0a -> SM.Insn.BINOP "=="
        | 0x0b -> SM.Insn.BINOP "!=" | 0x0c -> SM.Insn.BINOP "&&"
        | 0x0d -> SM.Insn.BINOP "!!"
        | 0x10 -> SM.Insn.CONST (next ())
        | 0x11 -> SM.Insn.STRING (string (next ()))
        | 0x12 -> named_fields (fun name count -> SM.Insn.SEXP (name, count))
        | 0x13 -> fail "STI is not supported by StackMachine"
        | 0x14 -> SM.Insn.STA | 0x15 -> SM.Insn.JMP (next ())
        | 0x16 -> SM.Insn.END | 0x17 -> SM.Insn.RET
        | 0x18 -> SM.Insn.DROP | 0x19 -> SM.Insn.DUP
        | 0x1a -> SM.Insn.SWAP | 0x1b -> SM.Insn.ELEM
        | 0x50 -> SM.Insn.CJMP ("z", next ())
        | 0x51 -> SM.Insn.CJMP ("nz", next ())
        | 0x52 | 0x53 -> let first = next () in SM.Insn.BEGIN (first, next ())
        | 0x54 -> captures () | 0x55 -> SM.Insn.CALLC (next ())
        | 0x56 -> let target = next () in SM.Insn.CALL (target, next ())
        | 0x57 -> named_fields (fun name count -> SM.Insn.TAG (name, count))
        | 0x58 -> SM.Insn.ARRAY (next ())
        | 0x59 -> let line = next () in SM.Insn.FAIL (line, next ())
        | 0x5a -> SM.Insn.LINE (next ())
        | 0x60 -> SM.Insn.PATT SM.Patt.StrCmp
        | 0x61 -> SM.Insn.PATT SM.Patt.String
        | 0x62 -> SM.Insn.PATT SM.Patt.Array
        | 0x63 -> SM.Insn.PATT SM.Patt.Sexp
        | 0x64 -> SM.Insn.PATT SM.Patt.Boxed
        | 0x65 -> SM.Insn.PATT SM.Patt.UnBoxed
        | 0x66 -> SM.Insn.PATT SM.Patt.Closure
        | 0x70 -> SM.Insn.BUILTIN ("read", 0)
        | 0x71 -> SM.Insn.BUILTIN ("write", 1)
        | 0x72 -> SM.Insn.BUILTIN ("length", 1)
        | 0x73 -> SM.Insn.BUILTIN ("string", 1)
        | 0x74 -> SM.Insn.BUILTIN (".array", next ())
        | _ -> fail (Printf.sprintf "Unknown opcode %d at offset %d" opcode offset) in
      decode !cursor ((offset, instruction) :: parsed) in
  let decoded = decode 0 [] in
  let offsets = Hashtbl.create (List.length decoded) in
  List.iteri (fun index (offset, _) -> Hashtbl.add offsets offset index) decoded;
  let resolve offset = match Hashtbl.find_opt offsets offset with
    | Some index -> index
    | None -> fail ("Target is not at an instruction boundary: " ^ string_of_int offset) in
  (match List.assoc_opt main_offset decoded with
    | Some (SM.Insn.BEGIN _) -> ()
    | _ -> fail "main does not point to BEGIN/CBEGIN");
  let entry = resolve main_offset in
  let named_addresses = Hashtbl.create (List.length symbols) in
  List.iter (fun (name, offset) -> Hashtbl.replace named_addresses (resolve offset) name) symbols;
  let names = Hashtbl.fold (fun address name entries -> (address, name) :: entries)
    named_addresses [] |> List.sort (fun (left, _) (right, _) -> Int.compare left right) in
  let resolve_instruction = function
    | SM.Insn.JMP target -> SM.Insn.JMP (resolve target)
    | SM.Insn.CJMP (condition, target) -> SM.Insn.CJMP (condition, resolve target)
    | SM.Insn.CLOSURE (target, captures) -> SM.Insn.CLOSURE (resolve target, captures)
    | SM.Insn.CALL (target, count) -> SM.Insn.CALL (resolve target, count)
    | instruction -> instruction in
  let instructions = Array.of_list (List.map (fun (_, instruction) -> resolve_instruction instruction) decoded) in
  let argument_count = ref 0 in
  let returns_immediately start =
    let rec check address =
      if address < 0 || address >= Array.length instructions then false
      else match instructions.(address) with
        | SM.Insn.LINE _ -> check (address + 1)
        | SM.Insn.JMP target -> check target
        | SM.Insn.END | SM.Insn.RET -> true
        | _ -> false in
    check start in
  Array.iteri (fun index instruction ->
    match instruction with
    | SM.Insn.BEGIN (count, _) -> argument_count := count
    | SM.Insn.CALL (target, count) when count = !argument_count && returns_immediately (index + 1) ->
        instructions.(index) <- SM.Insn.CALL_TAIL (target, count)
    | SM.Insn.CALLC count when count = !argument_count && returns_immediately (index + 1) ->
        instructions.(index) <- SM.Insn.CALLC_TAIL count
    | SM.Insn.BUILTIN (name, count) when List.mem name ["read"; "write"; "length"] &&
                                      count = !argument_count && returns_immediately (index + 1) ->
        instructions.(index) <- SM.Insn.BUILTIN_TAIL (name, count)
    | _ -> ()) instructions;
  SM.Prog.MkProg (Array.to_list instructions, entry, names)

let parse bytes = try Ok (parse_exn bytes) with Parse_error message -> Error message
