module Sexp = Sexplib.Sexp
module SM = SM_ocanren_abstract
module X86 = X86_ocanren_abstract

let ( let* ) (value : ('a, string) result)
    (continuation : 'a -> ('b, string) result) : ('b, string) result =
  Result.bind value continuation

let atom (value : string) : Sexp.t = Sexp.Atom value
let number (value : int) : Sexp.t = atom (string_of_int value)
let named (name : string) (value : Sexp.t) : Sexp.t =
  Sexp.List [atom name; value]

let sequence (encode : 'a -> Sexp.t) (values : 'a list) : Sexp.t =
  Sexp.List (List.map encode values)

let pair (encode_left : 'a -> Sexp.t) (encode_right : 'b -> Sexp.t)
    ((left, right) : 'a * 'b) : Sexp.t =
  Sexp.List [encode_left left; encode_right right]

let decode_atom (description : string) (value : Sexp.t) : (string, string) result =
  match value with
  | Sexp.Atom text -> Ok text
  | _ -> Error (description ^ " must be an atom")

let decode_number (value : Sexp.t) : (int, string) result =
  let* text = decode_atom "number" value in
  match int_of_string_opt text with
  | Some number -> Ok number
  | None -> Error ("Invalid integer: " ^ text)

let decode_boolean (value : Sexp.t) : (bool, string) result =
  match value with
  | Sexp.Atom "true" -> Ok true
  | Sexp.Atom "false" -> Ok false
  | _ -> Error "Boolean must be true or false"

let decode_sequence (decode : Sexp.t -> ('a, string) result)
    (value : Sexp.t) : ('a list, string) result =
  match value with
  | Sexp.List values ->
      let rec collect (remaining : Sexp.t list) (reversed : 'a list)
          : ('a list, string) result =
        match remaining with
        | [] -> Ok (List.rev reversed)
        | next :: rest ->
            let* decoded = decode next in
            collect rest (decoded :: reversed)
      in
      collect values []
  | _ -> Error "Expected a list"

let decode_pair (decode_left : Sexp.t -> ('a, string) result)
    (decode_right : Sexp.t -> ('b, string) result)
    (value : Sexp.t) : ('a * 'b, string) result =
  match value with
  | Sexp.List [left; right] ->
      let* decoded_left = decode_left left in
      let* decoded_right = decode_right right in
      Ok (decoded_left, decoded_right)
  | _ -> Error "Expected a pair"

let decode_fields (tag : string) (expected : string list) (value : Sexp.t)
    : ((string * Sexp.t) list, string) result =
  match value with
  | Sexp.List (Sexp.Atom actual_tag :: entries) when actual_tag = tag ->
      let rec collect (remaining : Sexp.t list)
          (reversed : (string * Sexp.t) list)
          : ((string * Sexp.t) list, string) result =
        match remaining with
        | [] ->
            (match List.find_opt (fun name -> not (List.mem_assoc name reversed))
                expected with
             | Some name -> Error ("Missing " ^ tag ^ " field: " ^ name)
             | None -> Ok reversed)
        | Sexp.List [Sexp.Atom name; field_value] :: rest ->
            if not (List.mem name expected) then
              Error ("Unknown " ^ tag ^ " field: " ^ name)
            else if List.mem_assoc name reversed then
              Error ("Duplicate " ^ tag ^ " field: " ^ name)
            else collect rest ((name, field_value) :: reversed)
        | (Sexp.List (Sexp.Atom "flags" :: _) as flags) :: rest
          when tag = "x86-state-v1" ->
            if List.mem_assoc "flags" reversed then
              Error "Duplicate x86-state-v1 field: flags"
            else collect rest (("flags", flags) :: reversed)
        | _ -> Error ("Invalid " ^ tag ^ " field")
      in
      collect entries []
  | _ -> Error ("Expected " ^ tag)

let field (name : string) (fields : (string * Sexp.t) list)
    : (Sexp.t, string) result =
  match List.assoc_opt name fields with
  | Some value -> Ok value
  | None -> Error ("Missing field: " ^ name)

module Polynomial = struct
  let number terms = number (Word32_abstract.to_int terms)

  let decode_number value =
    let* constant = decode_number value in
    Ok [([], constant land Word32.max_value)]
end

let encode_sm_value (value : SM.Value.t) : Sexp.t =
  match value with
  | SM.Value.Int number_value -> Sexp.List [atom "int"; Polynomial.number number_value]
  | SM.Value.String object_id -> Sexp.List [atom "string"; number object_id]
  | SM.Value.Array object_id -> Sexp.List [atom "array"; number object_id]
  | SM.Value.Sexp (tag, object_id) ->
      Sexp.List [atom "sexp"; atom tag; number object_id]
  | SM.Value.Closure (entry, object_id) ->
      Sexp.List [atom "closure"; number entry; number object_id]
  | SM.Value.Builtin name -> Sexp.List [atom "builtin"; atom name]
  | SM.Value.Empty -> Sexp.List [atom "empty"]

let decode_sm_value (value : Sexp.t) : (SM.Value.t, string) result =
  match value with
  | Sexp.List [Sexp.Atom "int"; encoded] ->
      let* decoded = Polynomial.decode_number encoded in Ok (SM.Value.Int decoded)
  | Sexp.List [Sexp.Atom "string"; encoded] ->
      let* decoded = decode_number encoded in Ok (SM.Value.String decoded)
  | Sexp.List [Sexp.Atom "array"; encoded] ->
      let* decoded = decode_number encoded in Ok (SM.Value.Array decoded)
  | Sexp.List [Sexp.Atom "sexp"; tag; encoded] ->
      let* decoded_tag = decode_atom "S-expression tag" tag in
      let* decoded_id = decode_number encoded in
      Ok (SM.Value.Sexp (decoded_tag, decoded_id))
  | Sexp.List [Sexp.Atom "closure"; entry; object_id] ->
      let* decoded_entry = decode_number entry in
      let* decoded_id = decode_number object_id in
      Ok (SM.Value.Closure (decoded_entry, decoded_id))
  | Sexp.List [Sexp.Atom "builtin"; name] ->
      let* decoded_name = decode_atom "builtin name" name in
      Ok (SM.Value.Builtin decoded_name)
  | Sexp.List [Sexp.Atom "empty"] -> Ok SM.Value.Empty
  | _ -> Error "Invalid SM value"

let encode_closure_id (value : int option) : Sexp.t =
  match value with
  | None -> atom "none"
  | Some object_id -> Sexp.List [atom "some"; number object_id]

let decode_closure_id (value : Sexp.t) : (int option, string) result =
  match value with
  | Sexp.Atom "none" -> Ok None
  | Sexp.List [Sexp.Atom "some"; object_id] ->
      let* decoded = decode_number object_id in Ok (Some decoded)
  | _ -> Error "Invalid closure ID"

let encode_sm_loc (SM.Loc.Loc (arguments, locals, closure) : SM.Loc.t)
    : Sexp.t =
  Sexp.List [atom "loc";
    named "arguments" (sequence (pair number encode_sm_value) arguments);
    named "locals" (sequence (pair number encode_sm_value) locals);
    named "closure" (encode_closure_id closure)]

let decode_sm_loc (value : Sexp.t) : (SM.Loc.t, string) result =
  let* fields = decode_fields "loc" ["arguments"; "locals"; "closure"] value in
  let* arguments = field "arguments" fields in
  let* locals = field "locals" fields in
  let* closure = field "closure" fields in
  let* decoded_arguments =
    decode_sequence (decode_pair decode_number decode_sm_value) arguments in
  let* decoded_locals =
    decode_sequence (decode_pair decode_number decode_sm_value) locals in
  let* decoded_closure = decode_closure_id closure in
  Ok (SM.Loc.Loc (decoded_arguments, decoded_locals, decoded_closure))

let encode_sm_frame (SM.Frame.Frame (return_address, environment, stack)
    : SM.Frame.t) : Sexp.t =
  Sexp.List [atom "frame";
    named "return-address" (number return_address);
    named "environment" (encode_sm_loc environment);
    named "stack" (sequence encode_sm_value stack)]

let decode_sm_frame (value : Sexp.t) : (SM.Frame.t, string) result =
  let* fields = decode_fields "frame"
    ["return-address"; "environment"; "stack"] value in
  let* return_address = field "return-address" fields in
  let* environment = field "environment" fields in
  let* stack = field "stack" fields in
  let* decoded_address = decode_number return_address in
  let* decoded_environment = decode_sm_loc environment in
  let* decoded_stack = decode_sequence decode_sm_value stack in
  Ok (SM.Frame.Frame (decoded_address, decoded_environment, decoded_stack))

let encode_sm_store (SM.Store.Store objects : SM.Store.t) : Sexp.t =
  sequence (pair number (sequence encode_sm_value)) objects

let decode_sm_store (value : Sexp.t) : (SM.Store.t, string) result =
  let* objects = decode_sequence
    (decode_pair decode_number (decode_sequence decode_sm_value)) value in
  Ok (SM.Store.Store objects)

let encode_sm (SM.Config.Config (frames, stack, globals, environment,
    inputs, outputs, store, next_id) : SM.Config.t) : Sexp.t =
  Sexp.List [atom "sm-state-v1";
    named "frames" (sequence encode_sm_frame frames);
    named "stack" (sequence encode_sm_value stack);
    named "globals" (sequence (pair atom encode_sm_value) globals);
    named "environment" (encode_sm_loc environment);
    named "inputs" (sequence Polynomial.number inputs);
    named "outputs" (sequence Polynomial.number outputs);
    named "store" (encode_sm_store store);
    named "next-id" (number next_id)]

let decode_sm (value : Sexp.t) : (SM.Config.t, string) result =
  let names = ["frames"; "stack"; "globals"; "environment";
    "inputs"; "outputs"; "store"; "next-id"] in
  let* fields = decode_fields "sm-state-v1" names value in
  let* frames = field "frames" fields in
  let* stack = field "stack" fields in
  let* globals = field "globals" fields in
  let* environment = field "environment" fields in
  let* inputs = field "inputs" fields in
  let* outputs = field "outputs" fields in
  let* store = field "store" fields in
  let* next_id = field "next-id" fields in
  let* decoded_frames = decode_sequence decode_sm_frame frames in
  let* decoded_stack = decode_sequence decode_sm_value stack in
  let* decoded_globals =
    decode_sequence (decode_pair (decode_atom "global name") decode_sm_value)
      globals in
  let* decoded_environment = decode_sm_loc environment in
  let* decoded_inputs = decode_sequence Polynomial.decode_number inputs in
  let* decoded_outputs = decode_sequence Polynomial.decode_number outputs in
  let* decoded_store = decode_sm_store store in
  let* decoded_next_id = decode_number next_id in
  Ok (SM.Config.Config (decoded_frames, decoded_stack, decoded_globals,
    decoded_environment, decoded_inputs, decoded_outputs, decoded_store,
    decoded_next_id))

let register_name (register : X86.Register.t) : string =
  match register with
  | X86.Register.RAX -> "rax" | X86.Register.RDI -> "rdi"
  | X86.Register.RSI -> "rsi" | X86.Register.RDX -> "rdx"
  | X86.Register.RCX -> "rcx" | X86.Register.RBP -> "rbp"
  | X86.Register.RSP -> "rsp" | X86.Register.R8 -> "r8"
  | X86.Register.R9 -> "r9" | X86.Register.R10 -> "r10"
  | X86.Register.R11 -> "r11" | X86.Register.R12 -> "r12"
  | X86.Register.R13 -> "r13" | X86.Register.R14 -> "r14"
  | X86.Register.R15 -> "r15"

let decode_register (value : Sexp.t) : (X86.Register.t, string) result =
  let* name = decode_atom "register" value in
  match name with
  | "rax" -> Ok X86.Register.RAX | "rdi" -> Ok X86.Register.RDI
  | "rsi" -> Ok X86.Register.RSI | "rdx" -> Ok X86.Register.RDX
  | "rcx" -> Ok X86.Register.RCX | "rbp" -> Ok X86.Register.RBP
  | "rsp" -> Ok X86.Register.RSP | "r8" -> Ok X86.Register.R8
  | "r9" -> Ok X86.Register.R9 | "r10" -> Ok X86.Register.R10
  | "r11" -> Ok X86.Register.R11 | "r12" -> Ok X86.Register.R12
  | "r13" -> Ok X86.Register.R13 | "r14" -> Ok X86.Register.R14
  | "r15" -> Ok X86.Register.R15
  | _ -> Error ("Unknown register: " ^ name)

open Polynomial

let encode_x86_object (value : X86.MemObject.t) : Sexp.t =
  match value with
  | X86.MemObject.MemArray elements ->
      Sexp.List [atom "mem-array"; sequence number elements]
  | X86.MemObject.MemString text ->
      Sexp.List [atom "mem-string"; atom text]
  | X86.MemObject.MemSexp (tag, fields) ->
      Sexp.List [atom "mem-sexp"; number tag; sequence number fields]
  | X86.MemObject.MemClosure (entry, captures) ->
      Sexp.List [atom "mem-closure"; number entry; sequence number captures]

let decode_x86_object (value : Sexp.t) : (X86.MemObject.t, string) result =
  match value with
  | Sexp.List [Sexp.Atom "mem-array"; elements] ->
      let* decoded = decode_sequence decode_number elements in
      Ok (X86.MemObject.MemArray decoded)
  | Sexp.List [Sexp.Atom "mem-string"; text] ->
      let* decoded = decode_atom "memory string" text in
      Ok (X86.MemObject.MemString decoded)
  | Sexp.List [Sexp.Atom "mem-sexp"; tag; fields] ->
      let* decoded_tag = decode_number tag in
      let* decoded_fields = decode_sequence decode_number fields in
      Ok (X86.MemObject.MemSexp (decoded_tag, decoded_fields))
  | Sexp.List [Sexp.Atom "mem-closure"; entry; captures] ->
      let* decoded_entry = decode_number entry in
      let* decoded_captures = decode_sequence decode_number captures in
      Ok (X86.MemObject.MemClosure (decoded_entry, decoded_captures))
  | _ -> Error "Invalid X86 memory object"

let encode_flags (X86.Flags.Flags (zero, sign, overflow, carry) : X86.Flags.t)
    : Sexp.t =
  Sexp.List [atom "flags";
    named "zf" (atom (string_of_bool zero));
    named "sf" (atom (string_of_bool sign));
    named "of" (atom (string_of_bool overflow));
    named "cf" (atom (string_of_bool carry))]

let decode_flags (value : Sexp.t) : (X86.Flags.t, string) result =
  let* fields = decode_fields "flags" ["zf"; "sf"; "of"; "cf"] value in
  let* zero = field "zf" fields in
  let* sign = field "sf" fields in
  let* overflow = field "of" fields in
  let* carry = field "cf" fields in
  let* decoded_zero = decode_boolean zero in
  let* decoded_sign = decode_boolean sign in
  let* decoded_overflow = decode_boolean overflow in
  let* decoded_carry = decode_boolean carry in
  Ok (X86.Flags.Flags (decoded_zero, decoded_sign, decoded_overflow,
    decoded_carry))

let encode_x86 (X86.State.State (registers, X86.Stack.Stack stack,
    globals, inputs, outputs, memory, heap_top, flags) : X86.State.t)
    : Sexp.t =
  Sexp.List [atom "x86-state-v1";
    named "registers" (sequence (pair (fun register ->
      atom (register_name register)) number) registers);
    named "stack" (sequence (pair number number) stack);
    named "globals" (sequence (pair number number) globals);
    named "inputs" (sequence number inputs);
    named "outputs" (sequence number outputs);
    named "memory" (sequence (pair number encode_x86_object) memory);
    named "heap-top" (number heap_top);
    encode_flags flags]

let decode_x86 (value : Sexp.t) : (X86.State.t, string) result =
  let names = ["registers"; "stack"; "globals"; "inputs";
    "outputs"; "memory"; "heap-top"; "flags"] in
  let* fields = decode_fields "x86-state-v1" names value in
  let* registers = field "registers" fields in
  let* stack = field "stack" fields in
  let* globals = field "globals" fields in
  let* inputs = field "inputs" fields in
  let* outputs = field "outputs" fields in
  let* memory = field "memory" fields in
  let* heap_top = field "heap-top" fields in
  let* flags = field "flags" fields in
  let* decoded_registers =
    decode_sequence (decode_pair decode_register decode_number) registers in
  let* decoded_stack =
    decode_sequence (decode_pair decode_number decode_number) stack in
  let* decoded_globals =
    decode_sequence (decode_pair decode_number decode_number) globals in
  let* decoded_inputs = decode_sequence decode_number inputs in
  let* decoded_outputs = decode_sequence decode_number outputs in
  let* decoded_memory =
    decode_sequence (decode_pair decode_number decode_x86_object) memory in
  let* decoded_heap_top = decode_number heap_top in
  let* decoded_flags = decode_flags flags in
  Ok (X86.State.State (decoded_registers, X86.Stack.Stack decoded_stack,
    decoded_globals, decoded_inputs, decoded_outputs, decoded_memory,
    decoded_heap_top, decoded_flags))

let serialize_sm (state : SM.Config.t) : string =
  Sexp.to_string_hum (encode_sm state) ^ "\n"

let serialize_x86 (state : X86.State.t) : string =
  Sexp.to_string_hum (encode_x86 state) ^ "\n"

let parse_text (text : string) : (Sexp.t, string) result =
  try Ok (Sexp.of_string text)
  with
  | Sexp.Parse_error error ->
      Error ("Invalid S-expression: " ^
        Printexc.to_string (Sexp.Parse_error error))
  | Failure message -> Error ("Invalid S-expression: " ^ message)

let deserialize_sm (text : string) : (SM.Config.t, string) result =
  let* parsed = parse_text text in
  decode_sm parsed

let deserialize_x86 (text : string) : (X86.State.t, string) result =
  let* parsed = parse_text text in
  decode_x86 parsed
