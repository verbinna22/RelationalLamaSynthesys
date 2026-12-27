open OCanren

module SM = SM_ocanren_abstract
module X86 = X86_ocanren_abstract

type parsed_programs = {
  sm_program : SM.Prog.t;
  x86_program : X86.ExtInst.t list;
  x86_comments : string list;
  x86_label_names : (int * string) list;
  x86_string_constants : (int * string) list;
  x86_global_initial_values : (int * int) list;
  input_values : int list;
}

let word = Word32_abstract.inj
let words values = Std.list word values
let pairs first second values =
  Std.list (fun (left, right) -> Std.pair (first left) (second right)) values

let sm_value = function
  | SM.Value.Int value -> SM.Value.int (word value)
  | SM.Value.String address -> SM.Value.string (Word32.word address)
  | SM.Value.Array address -> SM.Value.array (Word32.word address)
  | SM.Value.Sexp (name, address) -> SM.Value.sexp (SM.ByteString.inj name) (Word32.word address)
  | SM.Value.Closure (entry, address) -> SM.Value.closure (Word32.word entry) (Word32.word address)
  | SM.Value.Builtin name -> SM.Value.builtin (SM.ByteString.inj name)
  | SM.Value.Empty -> SM.Value.empty ()

let sm_environment (SM.Loc.Loc (arguments, locals, closure)) =
  let closure = match closure with
    | None -> Std.Option.none ()
    | Some address -> Std.Option.some (Word32.word address) in
  SM.Loc.loc (pairs Word32.word sm_value arguments) (pairs Word32.word sm_value locals) closure

let sm_frame (SM.Frame.Frame (return_address, environment, stack)) =
  SM.Frame.frame (Word32.word return_address) (sm_environment environment)
    (Std.list sm_value stack)

let sm_store (SM.Store.Store objects) =
  SM.Store.store (pairs Word32.word (Std.list sm_value) objects)

let sm_state (SM.Config.Config (frames, stack, globals, environment,
    inputs, outputs, store, next_id)) =
  SM.Config.config (Std.list sm_frame frames) (Std.list sm_value stack)
    (pairs inj sm_value globals) (sm_environment environment)
    (words inputs) (words outputs) (sm_store store) (Word32.word next_id)

let x86_object = function
  | X86.MemObject.MemArray elements -> X86.MemObject.memArray (words elements)
  | X86.MemObject.MemString text -> X86.MemObject.memString (ProtoStd.ByteString.inj text)
  | X86.MemObject.MemSexp (tag, fields) -> X86.MemObject.memSexp (word tag) (words fields)
  | X86.MemObject.MemClosure (entry, captures) ->
      X86.MemObject.memClosure (word entry) (words captures)

let x86_state (X86.State.State (registers, X86.Stack.Stack stack,
    globals, inputs, outputs, memory, heap_top,
    X86.Flags.Flags (zero, sign, overflow, carry))) =
  X86.State.state (pairs inj word registers)
    (X86.Stack.stack (pairs word word stack)) (pairs word word globals)
    (words inputs) (words outputs) (pairs word x86_object memory)
    (word heap_top) (X86.Flags.flags (inj zero) (inj sign)
      (inj overflow) (inj carry))
