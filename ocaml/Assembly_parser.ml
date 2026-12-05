module X86 = X86_ocanren

module StringMap = Map.Make (String)
module IntMap = Map.Make (Int)

let ( >>= ) = Result.bind

type parsed_assembly =
  X86.ExtInst.t list * (int * string) list * (int * string) list * (int * int) list

type labels = {
  addresses : int StringMap.t;
  names : string IntMap.t;
  constants : int StringMap.t;
  strings : string IntMap.t;
  globals : int IntMap.t;
  next_data_address : int;
  next_instruction_offset : int;
  instructions : (instruction * (int * string) option) list;
  last_comment : (int * string) option;
}
and instruction = labels -> (X86.Instr.t, string) result

let initial_labels = {
  addresses = StringMap.singleton "filler" (-2);
  names = IntMap.singleton (-2) "filler";
  constants = StringMap.empty;
  strings = IntMap.empty;
  globals = IntMap.singleton (-2) 1;
  next_data_address = -4;
  next_instruction_offset = 0;
  instructions = [];
  last_comment = None;
}

let trim = String.trim

let ltrim text =
  let rec first index =
    if index < String.length text && Char.code text.[index] <= 32 then
      first (index + 1)
    else index
  in
  let index = first 0 in
  String.sub text index (String.length text - index)

let starts_with prefix text =
  let length = String.length prefix in
  String.length text >= length && String.sub text 0 length = prefix

let strip_prefix prefix text =
  if starts_with prefix text then
    Some (String.sub text (String.length prefix)
      (String.length text - String.length prefix))
  else None

let strip_suffix suffix text =
  let length = String.length suffix in
  let start = String.length text - length in
  if start >= 0 && String.sub text start length = suffix then
    Some (String.sub text 0 start)
  else None

let split_first_space text =
  let rec search index =
    if index = String.length text then text, ""
    else if Char.code text.[index] <= 32 then
      String.sub text 0 index,
      String.sub text index (String.length text - index)
    else search (index + 1)
  in
  search 0

let before_comment text =
  match String.index_opt text '#' with
  | None -> text
  | Some index -> String.sub text 0 index

let comment_after text =
  match String.index_opt text '#' with
  | None -> None
  | Some index ->
      Some (ltrim (String.sub text (index + 1) (String.length text - index - 1)))

let split_operands text =
  if text = "" then [] else List.map trim (String.split_on_char ',' text)

let read_machine_int text =
  match Int64.of_string_opt text with
  | Some value when
      (value < 0L && not (starts_with "-" text)) ||
      (value > 0L && starts_with "-" text) -> None
  | Some value -> Some (Int64.to_int value)
  | None -> None

let is_letter character =
  ('a' <= character && character <= 'z') ||
  ('A' <= character && character <= 'Z')

let is_digit character = '0' <= character && character <= '9'

let is_symbol_character character =
  is_letter character || is_digit character ||
  character = '_' || character = '.' || character = '$'

let valid_symbol text =
  String.length text > 0 &&
  (is_letter text.[0] || text.[0] = '_' || text.[0] = '.' || text.[0] = '$') &&
  String.for_all is_symbol_character text

let parse_address line_number text =
  match read_machine_int text with
  | Some value -> Some (fun _ -> Ok value)
  | None when valid_symbol text -> Some (fun labels ->
      match StringMap.find_opt text labels.constants with
      | Some value -> Ok value
      | None -> match StringMap.find_opt text labels.addresses with
          | Some value -> Ok value
          | None -> Error (Printf.sprintf "Line %d: unknown symbol %s" line_number text))
  | None -> None

let registers = [
  "%rax", X86.Register.RAX; "%rdi", X86.Register.RDI;
  "%rsi", X86.Register.RSI; "%rdx", X86.Register.RDX;
  "%rcx", X86.Register.RCX; "%rbp", X86.Register.RBP;
  "%rsp", X86.Register.RSP; "%r8", X86.Register.R8;
  "%r9", X86.Register.R9; "%r10", X86.Register.R10;
  "%r11", X86.Register.R11; "%r12", X86.Register.R12;
  "%r13", X86.Register.R13; "%r14", X86.Register.R14;
  "%r15", X86.Register.R15;
]

let byte_registers = [
  "%al", X86.Register.RAX; "%dil", X86.Register.RDI;
  "%sil", X86.Register.RSI; "%dl", X86.Register.RDX;
  "%cl", X86.Register.RCX; "%bpl", X86.Register.RBP;
  "%spl", X86.Register.RSP; "%r8b", X86.Register.R8;
  "%r9b", X86.Register.R9; "%r10b", X86.Register.R10;
  "%r11b", X86.Register.R11; "%r12b", X86.Register.R12;
  "%r13b", X86.Register.R13; "%r14b", X86.Register.R14;
  "%r15b", X86.Register.R15;
]

let builtin_symbols = X86.builtinSymbolEntries

let supported_conditions = ["e"; "z"; "ne"; "nz"; "l"; "le"; "g"; "ge"]

let stack_operand text =
  match strip_suffix "(%rbp)" text with
  | None -> None
  | Some displacement_text -> match read_machine_int displacement_text with
      | Some displacement when displacement mod 8 = 0 && displacement < 0 ->
          Some (X86.Opnd.S (- (displacement / 8) - 1))
      | Some displacement when displacement mod 8 = 0 && displacement >= 16 ->
          Some (X86.Opnd.S (1 - displacement / 8))
      | _ -> None

let parse_operand line_number text =
  match List.assoc_opt text registers with
  | Some register -> Some (fun _ -> Ok (X86.Opnd.R register))
  | None -> match strip_prefix "$" text with
      | Some number_or_label ->
          Option.map (fun resolve labels -> Result.map (fun number -> X86.Opnd.L number)
            (resolve labels)) (parse_address line_number number_or_label)
      | None -> match strip_suffix "(%rip)" text with
          | Some label ->
              Option.map (fun resolve labels -> Result.map (fun number -> X86.Opnd.IRIP number)
                (resolve labels)) (parse_address line_number label)
          | None -> match stack_operand text with
              | Some operand -> Some (fun _ -> Ok operand)
              | None -> match strip_suffix "(%r15)" text with
                  | Some displacement_text ->
                      (match read_machine_int displacement_text with
                      | Some displacement when displacement >= 8 && displacement mod 8 = 0 ->
                          Some (fun _ -> Ok (X86.Opnd.IR15 displacement))
                      | _ -> None)
                  | None -> None

let writable_operand text =
  not (starts_with "$" text) && Option.is_some (parse_operand 0 text)

let invalid_operands line_number text =
  Error (Printf.sprintf "Line %d: invalid instruction operands: %s" line_number text)

let parse_instruction (line_number, source_text) =
  let text = trim (before_comment source_text) in
  let mnemonic, operand_text = split_first_space text in
  let operands = split_operands (trim operand_text) in
  let constant instruction = Ok (Some (fun _ -> Ok instruction)) in
  let without_operands instruction = function
    | [] -> constant instruction
    | _ -> invalid_operands line_number source_text
  in
  let unary make needs_writable = function
    | [text] when needs_writable && not (writable_operand text) -> Ok None
    | [text] -> (match parse_operand line_number text with
        | None -> Ok None
        | Some resolve -> Ok (Some (fun labels -> Result.map make (resolve labels))))
    | _ -> invalid_operands line_number source_text
  in
  let binary make needs_writable = function
    | [source; destination] when needs_writable && not (writable_operand destination) -> Ok None
    | [source; destination] ->
        (match parse_operand line_number source, parse_operand line_number destination with
        | Some resolve_source, Some resolve_destination ->
            Ok (Some (fun labels ->
              let open Result in
              resolve_source labels >>= fun first ->
              resolve_destination labels >>= fun second ->
              Ok (make first second)))
        | _ -> Ok None)
    | _ -> invalid_operands line_number source_text
  in
  let direct_branch make = function
    | [target] -> (match parse_address line_number target with
        | Some resolve -> Ok (Some (fun labels -> Result.map make (resolve labels)))
        | None -> Ok None)
    | _ -> invalid_operands line_number source_text
  in
  let address_instruction = function
    | [source; destination] when not (writable_operand destination) -> Ok None
    | [source; destination] -> (match strip_suffix "(%rip)" source with
        | Some label -> (match parse_address line_number label,
            parse_operand line_number destination with
            | Some address, Some operand ->
                Ok (Some (fun labels ->
                  let open Result in
                  address labels >>= fun value ->
                  operand labels >>= fun target ->
                  Ok (X86.Instr.Lea (X86.Opnd.IRIP value, target))))
            | _ -> Ok None)
        | None -> if Option.is_some (stack_operand source) then
            binary (fun first second -> X86.Instr.Lea (first, second)) true
              [source; destination]
          else Ok None)
    | _ -> invalid_operands line_number source_text
  in
  let shift make = function
    | [operand] -> unary make true [operand]
    | [count; operand] -> (match strip_prefix "$" count with
        | Some number when read_machine_int number = Some 1 -> unary make true [operand]
        | _ -> Ok None)
    | _ -> invalid_operands line_number source_text
  in
  let set condition = function
    | [register] -> (match List.assoc_opt register byte_registers with
        | None -> Ok None
        | Some value -> constant (X86.Instr.Set (condition, value)))
    | _ -> invalid_operands line_number source_text
  in
  let indirect make = function
    | [operand] when operand = "(%r15)" || operand = "0(%r15)" ->
        constant (make (X86.Opnd.R X86.Register.R15))
    | [operand] -> unary make false [operand]
    | _ -> invalid_operands line_number source_text
  in
  let jump = function
    | [target] when starts_with "*" target ->
        indirect (fun operand -> X86.Instr.JmpI operand)
          [String.sub target 1 (String.length target - 1)]
    | operands -> direct_branch (fun address -> X86.Instr.Jmp address) operands
  in
  let call = function
    | [target] when starts_with "*" target ->
        indirect (fun operand -> X86.Instr.CallI operand)
          [String.sub target 1 (String.length target - 1)]
    | [target] -> (match List.assoc_opt target builtin_symbols with
        | Some name -> constant (X86.Instr.Builtin name)
        | None -> direct_branch (fun address -> X86.Instr.Call address) [target])
    | _ -> invalid_operands line_number source_text
  in
  match mnemonic with
  | "" -> Ok None
  | "movq" | "mov" -> binary (fun source destination -> X86.Instr.Mov (source, destination)) true operands
  | "leaq" | "lea" -> address_instruction operands
  | "addq" -> binary (fun first second -> X86.Instr.Binop ("+", first, second)) true operands
  | "subq" -> binary (fun first second -> X86.Instr.Binop ("-", first, second)) true operands
  | "imulq" -> binary (fun first second -> X86.Instr.Binop ("*", first, second)) true operands
  | "andq" -> binary (fun first second -> X86.Instr.Binop ("&&", first, second)) true operands
  | "orq" -> (match operands with
      | [immediate; destination] -> (match strip_prefix "$" immediate with
          | Some number when read_machine_int number = Some 1 ->
              unary (fun operand -> X86.Instr.Or1 operand) true [destination]
          | _ -> binary (fun first second -> X86.Instr.Binop ("!!", first, second)) true operands)
      | _ -> binary (fun first second -> X86.Instr.Binop ("!!", first, second)) true operands)
  | "xorq" -> binary (fun first second -> X86.Instr.Binop ("^", first, second)) true operands
  | "cmpq" -> binary (fun first second -> X86.Instr.Binop ("cmp", first, second)) false operands
  | "testq" | "test" -> binary (fun first second -> X86.Instr.Binop ("test", first, second)) false operands
  | "idivq" -> unary (fun operand -> X86.Instr.IDiv operand) false operands
  | "decq" -> unary (fun operand -> X86.Instr.Dec operand) true operands
  | "pushq" -> unary (fun operand -> X86.Instr.Push operand) false operands
  | "popq" -> unary (fun operand -> X86.Instr.Pop operand) true operands
  | "sarq" -> shift (fun operand -> X86.Instr.Sar1 operand) operands
  | "salq" | "shlq" -> shift (fun operand -> X86.Instr.Sal1 operand) operands
  | "cqo" | "cqto" -> without_operands X86.Instr.Cltd operands
  | "ret" | "retq" -> without_operands X86.Instr.Ret operands
  | "rep" when operands = ["movsq"] -> constant X86.Instr.Repmovsl
  | "rep" -> Ok None
  | "call" | "callq" -> call operands
  | "jmp" -> jump operands
  | _ -> (match strip_prefix "set" mnemonic with
      | Some condition when List.mem condition supported_conditions -> set condition operands
      | _ -> match strip_prefix "j" mnemonic with
          | Some condition when List.mem condition supported_conditions ->
              direct_branch (fun target -> X86.Instr.CJmp (condition, target)) operands
          | _ -> Ok None)

let parse_string_literal line_number text =
  let text = trim text in
  let error message = Error (Printf.sprintf "Line %d: %s" line_number message) in
  let length = String.length text in
  if length = 0 || text.[0] <> '"' then error "expected opening double quote"
  else
    let output = Buffer.create length in
    let hex_value character =
      match character with
      | '0' .. '9' -> Char.code character - Char.code '0'
      | 'a' .. 'f' -> Char.code character - Char.code 'a' + 10
      | 'A' .. 'F' -> Char.code character - Char.code 'A' + 10
      | _ -> -1
    in
    let octal_value character =
      if '0' <= character && character <= '7' then
        Char.code character - Char.code '0'
      else -1
    in
    let rec read index =
      if index >= length then error "unterminated string literal"
      else match text.[index] with
      | '"' ->
          let trailing = trim (String.sub text (index + 1) (length - index - 1)) in
          if trailing = "" || starts_with "#" trailing then Ok (Buffer.contents output)
          else error "unexpected text after string literal"
      | '\\' when index + 1 >= length -> error "unfinished string escape"
      | '\\' ->
          let escaped = text.[index + 1] in
          let simple = [
            'b', '\b'; 'f', '\012'; 'n', '\n'; 'r', '\r';
            't', '\t'; '\\', '\\'; '"', '"'
          ] in
          (match List.assoc_opt escaped simple with
          | Some decoded -> Buffer.add_char output decoded; read (index + 2)
          | None when escaped = 'x' || escaped = 'X' ->
              let rec scan position value =
                if position >= length || hex_value text.[position] < 0 then position, value
                else scan (position + 1) ((value * 16 + hex_value text.[position]) mod 256)
              in
              let after, value = scan (index + 2) 0 in
              if after = index + 2 then error "expected hexadecimal digits after string escape"
              else (Buffer.add_char output (Char.chr value); read after)
          | None when octal_value escaped >= 0 ->
              let rec scan position remaining value =
                if remaining = 0 || position >= length || octal_value text.[position] < 0 then
                  position, value
                else scan (position + 1) (remaining - 1)
                  ((value * 8 + octal_value text.[position]) mod 256)
              in
              let after, value = scan (index + 2) 2 (octal_value escaped) in
              Buffer.add_char output (Char.chr value); read after
          | None -> error (Printf.sprintf "unsupported string escape: \\%c" escaped))
      | character -> Buffer.add_char output character; read (index + 1)
    in
    read 1

let register_data_label labels name value =
  if name = "filler" && value = None then Ok labels
  else if StringMap.mem name labels.addresses then Error ("Duplicate label: " ^ name)
  else
    let address = labels.next_data_address in
    Ok { labels with
      addresses = StringMap.add name address labels.addresses;
      names = IntMap.add address name labels.names;
      strings = (match value with
        | None -> labels.strings
        | Some text -> IntMap.add address text labels.strings);
      next_data_address = address - 2;
    }

let register_code_label labels name =
  let address = labels.next_instruction_offset in
  { labels with
    addresses = StringMap.add name address labels.addresses;
    names = IntMap.add address name labels.names;
  }

let collect_set_constant labels line_number arguments =
  match split_operands arguments with
  | [name; value_text] when valid_symbol name ->
      (match read_machine_int value_text with
      | Some value -> Ok { labels with
          constants = StringMap.add name value labels.constants }
      | None -> Error (Printf.sprintf "Line %d: expected .set name, integer" line_number))
  | _ -> Error (Printf.sprintf "Line %d: expected .set name, integer" line_number)

let count_instruction labels (line_number, source_text) =
  let text = ltrim source_text in
  if text = "" then Ok labels
  else if text.[0] = '#' then
    Ok { labels with last_comment = Some (line_number,
      ltrim (String.sub text 1 (String.length text - 1))) }
  else if text.[0] = '.' then
    let directive, arguments = split_first_space (before_comment text) in
    if directive = ".set" then collect_set_constant labels line_number arguments
    else Ok labels
  else
    let commented = match comment_after text with
      | None -> labels
      | Some comment -> { labels with last_comment = Some (line_number, comment) }
    in
    parse_instruction (line_number, text) >>= function
    | None -> Ok commented
    | Some parsed -> Ok { commented with
        next_instruction_offset = labels.next_instruction_offset + 1;
        instructions = (parsed, commented.last_comment) :: labels.instructions;
      }

let collect_line labels (line_number, source_text) =
  let text = ltrim source_text in
  let rec label_end index =
    if index < String.length text && is_symbol_character text.[index] then
      label_end (index + 1)
    else index
  in
  let end_index = label_end 0 in
  if end_index = 0 || end_index >= String.length text || text.[end_index] <> ':' then
    count_instruction labels (line_number, source_text)
  else
    let name = String.sub text 0 end_index in
    let contents = ltrim (String.sub text (end_index + 1)
      (String.length text - end_index - 1)) in
    if contents = "" then Ok (register_code_label labels name)
    else if contents.[0] = '#' then
      let updated = register_code_label labels name in
      Ok { updated with last_comment = Some (line_number,
        ltrim (String.sub contents 1 (String.length contents - 1))) }
    else
      let directive, arguments = split_first_space contents in
      match directive with
      | ".quad" ->
          (match read_machine_int (trim (before_comment arguments)) with
          | None -> Error (Printf.sprintf "Line %d: expected .quad integer" line_number)
          | Some value ->
              register_data_label labels name None >>= fun updated ->
              (match StringMap.find_opt name updated.addresses with
              | None -> Error ("Missing global label: " ^ name)
              | Some address -> Ok { updated with
                  globals = IntMap.add address value updated.globals }))
      | ".string" ->
          parse_string_literal line_number arguments >>= fun value ->
          register_data_label labels name (Some value)
      | _ when starts_with "." directive -> Ok labels
      | _ -> count_instruction (register_code_label labels name)
          (line_number, contents)

let register_builtin_addresses labels =
  let missing = List.filter (fun (name, _) ->
    not (StringMap.mem name labels.addresses)) builtin_symbols in
  List.fold_left (fun (labels, address) (name, _) ->
    { labels with
      addresses = StringMap.add name address labels.addresses;
      names = IntMap.add address name labels.names;
    }, address + 1)
    (labels, labels.next_instruction_offset + 1) missing
  |> fst

let parse source =
  let lines = String.split_on_char '\n' source in
  let rec collect index labels = function
    | [] -> Ok labels
    | line :: remaining ->
        collect_line labels (index, line) >>= fun updated ->
        collect (index + 1) updated remaining
  in
  collect 1 initial_labels lines >>= fun collected ->
  let labels = register_builtin_addresses collected in
  let rec decode reversed = function
    | [] -> Ok (List.rev reversed)
    | (resolve, comment) :: remaining ->
        resolve labels >>= fun instruction ->
        decode ((instruction, comment) :: reversed) remaining
  in
  decode [] (List.rev labels.instructions) >>= fun instructions ->
  Ok (instructions, IntMap.bindings labels.names,
    IntMap.bindings labels.strings, IntMap.bindings labels.globals)
