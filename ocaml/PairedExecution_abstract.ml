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
