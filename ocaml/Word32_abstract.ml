open GT
open OCanren

module Symbol = Std.Nat

@type t = (int list * int) list with show
@type logic = (Symbol.logic Std.List.logic, Word32.logic) Std.Pair.logic Std.List.logic
  with show, gmap
type injected = (Symbol.injected Std.List.groundi, Word32.injected)
  Std.Pair.groundi Std.List.groundi

let max_value = Word32.max_value
let of_int value : t =
  let coefficient = value land max_value in
  if coefficient = 0 then [] else [[], coefficient]

let rec to_int = function
  | [] -> 0
  | ([], coefficient) :: _ -> coefficient
  | _ :: rest -> to_int rest

let compare_symbols left right =
  let degree = Int.compare (List.length right) (List.length left) in
  if degree = 0 then List.compare Int.compare left right else degree

let inj (terms : t) : injected =
  let rec inject previous = function
    | [] -> Std.List.nil ()
    | (symbols, coefficient) :: rest ->
        if coefficient <= 0 || coefficient > max_value ||
           List.exists (fun index -> index < 0) symbols ||
           symbols <> List.sort Int.compare symbols ||
           Option.fold ~none:false ~some:(fun prior -> compare_symbols prior symbols >= 0) previous
        then invalid_arg "Word32_abstract.inj: noncanonical polynomial";
        Std.List.cons (Std.pair (Std.list Std.nat symbols) (Word32.word coefficient))
          (inject (Some symbols) rest)
  in
  match terms with
  | [([], 0)] -> Std.List.nil ()
  | _ -> inject None terms

let word value = inj (of_int value)
let symbol index = inj [[index], 1]

let prj_exn =
  Std.List.prj_exn (Std.Pair.prj_exn
    (Std.List.prj_exn (Reifier.fmap Symbol.to_int Symbol.prj_exn))
    (Reifier.fmap Word32.to_int Word32.prj_exn))

let reify = Std.List.reify (Std.Pair.reify (Std.List.reify Symbol.reify) Word32.reify)

let nonzero bits = Std.eqo bits (Word32.word 0) (OCanren.inj false)

let constanto polynomial bits =
  ocanren {
    polynomial == [] & bits == !(Word32.word 0) |
    polynomial == [([], bits)] & nonzero bits & Word32.wordo bits
  }

let rec lex_lto left right =
  ocanren {
    fresh first, second, leftTail, rightTail in
      left == first :: leftTail & right == second :: rightTail &
      {Symbol.lto first second true |
       first == second & lex_lto leftTail rightTail}
  }

let precedeso left right =
  ocanren {
    fresh leftDegree, rightDegree in
      Std.List.lengtho left leftDegree & Std.List.lengtho right rightDegree &
      {Symbol.gto leftDegree rightDegree true |
       leftDegree == rightDegree & lex_lto left right}
  }

let before_heado symbols polynomial =
  ocanren {
    polynomial == [] |
    fresh next, coefficient, rest in
      polynomial == (next, coefficient) :: rest & precedeso symbols next
  }

let rec sorted_symbolso symbols =
  ocanren {
    symbols == [] |
    fresh first in
      symbols == [first] |
    fresh first, second, rest in
      symbols == first :: second :: rest &
      Symbol.leo first second true & sorted_symbolso (second :: rest)
  }

let rec normal_formo (polynomial : injected) =
  ocanren {
    polynomial == [] |
    fresh symbols, coefficient, rest in
      polynomial == (symbols, coefficient) :: rest &
      Word32.wordo coefficient & nonzero coefficient &
      sorted_symbolso symbols & before_heado symbols rest &
      normal_formo rest
  }

let eqo (left : injected) right equal =
  Std.eqo left right equal &&& normal_formo left &&& normal_formo right

let rec add_aftero follows left right sum =
  ocanren {
    left == [] & right == sum & follows right |
    fresh symbols, coefficient, rest in
      left == (symbols, coefficient) :: rest &
      {right == [] & left == sum & follows left |
       fresh other, factor, tail, remaining in
         right == (other, factor) :: tail &
         {sum == (symbols, coefficient) :: remaining & follows left &
          add_aftero !(before_heado symbols) rest right remaining |
          sum == (other, factor) :: remaining & follows right &
          add_aftero !(before_heado other) left tail remaining |
          symbols == other & follows left &
          {fresh total in
             sum == (symbols, total) :: remaining & nonzero total &
             Word32.addo coefficient factor total & nonzero coefficient & nonzero factor |
           sum == remaining & Word32.addo coefficient factor !(Word32.word 0)} &
          add_aftero !(before_heado symbols) rest tail remaining}}
  }

let addo left right sum = add_aftero (fun _ -> success) left right sum
let subo left right difference = addo right difference left

let rec merge_symbolso left right merged =
  ocanren {
    left == [] & right == merged |
    fresh first, leftTail in
      left == first :: leftTail &
      {right == [] & left == merged |
       fresh second, rightTail, rest in
         right == second :: rightTail &
         {merged == first :: rest & Symbol.leo first second true &
          merge_symbolso leftTail right rest |
          merged == second :: rest & Symbol.lto second first true &
          merge_symbolso left rightTail rest}}
  }

let rec scaleo symbols coefficient terms scaled =
  ocanren {
    terms == [] & scaled == [] |
    fresh other, factor, tail, product, merged, rest in
      terms == (other, factor) :: tail &
      {scaled == (merged, product) :: rest & nonzero product &
       merge_symbolso symbols other merged |
       scaled == rest & product == !(Word32.word 0)} &
      Word32.mulo coefficient factor product &
      nonzero coefficient & nonzero factor &
      scaleo symbols coefficient tail rest & before_heado other tail
  }

let rec distributeo left right product =
  ocanren {
    fresh symbols, coefficient, tail in
      left == (symbols, coefficient) :: tail &
      {tail == [] & scaleo symbols coefficient right product |
       fresh next, factor, remaining, scaled, partial in
         tail == (next, factor) :: remaining &
         scaleo symbols coefficient right scaled &
         distributeo tail right partial & precedeso symbols next &
         addo scaled partial product}
  }

let mulo left right product =
  ocanren {
    left == [] & product == [] |
    fresh head, tail in
      left == head :: tail &
      {right == [] & product == [] |
       fresh symbols, coefficient in
         right == [(symbols, coefficient)] & scaleo symbols coefficient left product |
       fresh first, second, rest in
         right == first :: second :: rest & distributeo left right product}
  }
