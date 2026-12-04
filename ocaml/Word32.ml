open GT
open OCanren

@type t = bool list with show
@type logic = Std.Bool.logic Std.List.logic with show, gmap
type injected = bool ilogic Std.List.groundi

let width = 32
let max_value = 0xffff_ffff

let of_int value : t =
  List.init width (fun index -> ((value lsr index) land 1) <> 0)

let to_int (bits : t) =
  if List.length bits <> width then invalid_arg "Word32.to_int: expected 32 bits";
  List.fold_right (fun bit value -> (value lsl 1) lor (if bit then 1 else 0)) bits 0

let inj (bits : t) : injected =
  ignore (to_int bits);
  Std.list OCanren.inj bits

let word value = inj (of_int value)

let prj_exn =
  Reifier.fmap
    (fun bits -> ignore (to_int bits); bits)
    (Std.List.prj_exn Std.Bool.prj_exn)

let reify = Std.List.reify Std.Bool.reify

let of_nat natural =
  let rec collect value = function
    | Std.Nat.O -> of_int value
    | Std.Nat.S rest ->
        if value = max_value then invalid_arg "Word32.of_nat: out of range";
        collect (value + 1) rest
  in
  collect 0 natural

let to_nat bits = Std.Nat.of_int (to_int bits)

let full_addero carry left right sum next_carry =
  ocanren {
    carry == false & left == false & right == false & sum == false & next_carry == false |
    carry == false & left == false & right == true  & sum == true  & next_carry == false |
    carry == false & left == true  & right == false & sum == true  & next_carry == false |
    carry == false & left == true  & right == true  & sum == false & next_carry == true  |
    carry == true  & left == false & right == false & sum == true  & next_carry == false |
    carry == true  & left == false & right == true  & sum == false & next_carry == true  |
    carry == true  & left == true  & right == false & sum == false & next_carry == true  |
    carry == true  & left == true  & right == true  & sum == true  & next_carry == true
  }

let rec add_bitso count carry left right sum =
  if count = 0 then ocanren { left == [] & right == [] & sum == [] }
  else ocanren {
    fresh left_bit, left_tail, right_bit, right_tail, sum_bit, sum_tail, next_carry in
      left == left_bit :: left_tail &
      right == right_bit :: right_tail &
      sum == sum_bit :: sum_tail &
      full_addero carry left_bit right_bit sum_bit next_carry &
      add_bitso !(count - 1) next_carry left_tail right_tail sum_tail
  }

let addo left right sum =
  add_bitso width (OCanren.inj false) left right sum

let subo left right difference = addo right difference left

let rec compare_bitso count left right less equal =
  if count = 0 then ocanren {
    left == [] & right == [] & less == false & equal == true
  }
  else ocanren {
    fresh left_bit, left_tail, right_bit, right_tail, higher_less, higher_equal in
      left == left_bit :: left_tail &
      right == right_bit :: right_tail &
      compare_bitso !(count - 1) left_tail right_tail higher_less higher_equal &
      {higher_equal == false & less == higher_less & equal == false |
       higher_equal == true &
       {left_bit == right_bit & less == false & equal == true |
        left_bit == false & right_bit == true & less == true & equal == false |
        left_bit == true & right_bit == false & less == false & equal == false}}
  }

let rec signed_compare_bitso count left right less equal =
  if count = 1 then ocanren {
    fresh left_sign, right_sign in
      left == [left_sign] & right == [right_sign] &
      {left_sign == right_sign & less == false & equal == true |
       left_sign == true & right_sign == false & less == true & equal == false |
       left_sign == false & right_sign == true & less == false & equal == false}
  }
  else ocanren {
    fresh left_bit, left_tail, right_bit, right_tail, higher_less, higher_equal in
      left == left_bit :: left_tail &
      right == right_bit :: right_tail &
      signed_compare_bitso !(count - 1) left_tail right_tail higher_less higher_equal &
      {higher_equal == false & less == higher_less & equal == false |
       higher_equal == true &
       {left_bit == right_bit & less == false & equal == true |
        left_bit == false & right_bit == true & less == true & equal == false |
        left_bit == true & right_bit == false & less == false & equal == false}}
  }

let lto left right less =
  ocanren {
    fresh equal in compare_bitso width left right less equal
  }

let gto left right greater = lto right left greater

let signed_lto left right less =
  ocanren {
    fresh equal in signed_compare_bitso width left right less equal
  }

let signed_gto left right greater = signed_lto right left greater

let eqo left right equal =
  ocanren {
    fresh less in compare_bitso width left right less equal
  }

let rec halveo natural half odd =
  ocanren {
    natural == 0 & half == 0 & odd == false |
    natural == 1 & half == 0 & odd == true |
    fresh rest, half_rest in
      natural == Std.Nat.s (Std.Nat.s rest) &
      half == Std.Nat.s half_rest &
      halveo rest half_rest odd
  }

let wordo (bits : injected) = Std.List.lengtho bits (Std.nat width)

let rec map2_bitso count relation left right result =
  if count = 0 then ocanren {left == [] & right == [] & result == []}
  else ocanren {
    fresh leftBit, leftTail, rightBit, rightTail, resultBit, resultTail in
      left == leftBit :: leftTail &
      right == rightBit :: rightTail &
      result == resultBit :: resultTail &
      relation leftBit rightBit resultBit &
      map2_bitso !(count - 1) relation leftTail rightTail resultTail
  }

let ando left right result =
  map2_bitso width Std.Bool.ando left right result

let oro left right result =
  map2_bitso width Std.Bool.oro left right result

let xoro left right result =
  let xorBit first second bit =
    ocanren {
      fresh same in
        Std.eqo first second same & Std.Bool.noto same bit
    }
  in
  map2_bitso width xorBit left right result

let sal1o original shifted =
  ocanren {
    fresh lowBits, discarded in
      Std.List.lengtho lowBits !(Std.nat (width - 1)) &
      Std.List.appendo lowBits [discarded] original &
      shifted == false :: lowBits
  }

let sar1o original shifted =
  ocanren {
    fresh discarded, remaining, prefix, sign in
      original == discarded :: remaining &
      Std.List.lengtho remaining !(Std.nat (width - 1)) &
      Std.List.appendo prefix [sign] remaining &
      Std.List.appendo remaining [sign] shifted
  }

let set_low_byteo original replacement updated =
  ocanren {
    fresh oldLow, newLow, oldHigh, newHigh in
      Std.List.lengtho oldLow !(Std.nat 8) &
      Std.List.lengtho newLow !(Std.nat 8) &
      Std.List.lengtho oldHigh !(Std.nat (width - 8)) &
      Std.List.lengtho newHigh !(Std.nat (width - 8)) &
      Std.List.appendo oldLow oldHigh original &
      Std.List.appendo newLow newHigh replacement &
      Std.List.appendo newLow oldHigh updated
  }

let rec div_bitso count dividend divisor quotient remainder =
  if count = 0 then ocanren {
    dividend == [] & quotient == [] & remainder == !(word 0)
  }
  else ocanren {
    fresh dividend_bit, dividend_tail, quotient_bit, quotient_tail,
          previous_remainder, shifted_remainder, extended_remainder, less, equal in
      dividend == dividend_bit :: dividend_tail &
      quotient == quotient_bit :: quotient_tail &
      wordo remainder & Std.List.appendo remainder [false] extended_remainder &
      div_bitso !(count - 1) dividend_tail divisor quotient_tail previous_remainder &
      shifted_remainder == dividend_bit :: previous_remainder &
      compare_bitso !(width + 1) shifted_remainder divisor less equal &
      {less == true & quotient_bit == false & extended_remainder == shifted_remainder |
       less == false & quotient_bit == true &
       add_bitso !(width + 1) false divisor extended_remainder shifted_remainder}
  }

let rec div_negative_bitso count dividend divisor quotient remainder =
  if count = 0 then ocanren {
    dividend == [] & quotient == [] & remainder == !(word 0)
  }
  else ocanren {
    fresh dividend_bit, dividend_tail, quotient_bit, quotient_tail,
          previous_remainder, shifted_remainder, shifted_word,
          complement_shifted, can_subtract in
      dividend == dividend_bit :: dividend_tail &
      quotient == quotient_bit :: quotient_tail &
      wordo remainder & wordo shifted_word &
      div_negative_bitso !(count - 1) dividend_tail divisor quotient_tail previous_remainder &
      shifted_remainder == dividend_bit :: previous_remainder &
      Std.List.appendo shifted_word [false] shifted_remainder &
      Std.List.mapo Std.Bool.noto shifted_word complement_shifted &
      gto divisor complement_shifted can_subtract &
      {can_subtract == false & quotient_bit == false & remainder == shifted_word |
       can_subtract == true & quotient_bit == true &
       addo shifted_word divisor remainder}
  }

let divmodo dividend divisor quotient remainder =
  ocanren {
    fresh extended_divisor in
      gto divisor !(word 0) true &
      Std.List.appendo divisor [false] extended_divisor &
      div_bitso width dividend extended_divisor quotient remainder
  }

let signed_divmodo dividend divisor quotient remainder =
  let signo bits negative =
    ocanren {
      fresh prefix in
        Std.List.lengtho prefix !(Std.nat (width - 1)) &
        Std.List.appendo prefix [negative] bits
    }
  in
  let dividend_magnitudeo dividendNegative dividend magnitudeDividend =
    ocanren {
      dividendNegative == false & magnitudeDividend == dividend |
      dividendNegative == true & subo !(word 0) dividend magnitudeDividend
    }
  in
  let divide_by_signo divisorNegative magnitudeDividend divisor
      magnitudeQuotient magnitudeRemainder =
    ocanren {
      divisorNegative == false &
      divmodo magnitudeDividend divisor magnitudeQuotient magnitudeRemainder |
      divisorNegative == true &
      div_negative_bitso !(width) magnitudeDividend divisor
        magnitudeQuotient magnitudeRemainder
    }
  in
  let remainder_signo dividendNegative magnitudeRemainder remainder =
    ocanren {
      dividendNegative == false & remainder == magnitudeRemainder |
      dividendNegative == true & subo !(word 0) magnitudeRemainder remainder
    }
  in
  ocanren {
    fresh dividendNegative, divisorNegative, magnitudeDividend,
          magnitudeQuotient, magnitudeRemainder, sameSigns, quotientNegative in
      signo dividend dividendNegative & signo divisor divisorNegative &
      Std.eqo dividendNegative divisorNegative sameSigns &
      {sameSigns == true & quotient == magnitudeQuotient &
       dividend_magnitudeo dividendNegative dividend magnitudeDividend &
       divide_by_signo divisorNegative magnitudeDividend divisor
         magnitudeQuotient magnitudeRemainder &
       remainder_signo dividendNegative magnitudeRemainder remainder |
       sameSigns == false & signo quotient quotientNegative &
       {quotientNegative == true | quotient == !(word 0)} &
       dividend_magnitudeo dividendNegative dividend magnitudeDividend &
       divide_by_signo divisorNegative magnitudeDividend divisor
         magnitudeQuotient magnitudeRemainder &
       subo !(word 0) magnitudeQuotient quotient &
       remainder_signo dividendNegative magnitudeRemainder remainder}
  }

let signed_divmod64o highHalf lowHalf divisor quotient remainder overflow =
  let one64 = Std.list OCanren.inj (true :: List.init 63 (fun _ -> false)) in
  let negate64 bits negated =
    ocanren {
      fresh inverted in
        Std.List.mapo Std.Bool.noto bits inverted &
        add_bitso !(64) false inverted !(one64) negated
    }
  in
  ocanren {
    fresh dividendNegative, divisorNegative, dividend, magnitudeDividend,
          magnitudeDivisor, extendedDivisor, magnitudeQuotient, magnitudeRemainder,
          quotientMagnitudeLow, quotientMagnitudeHigh, highIsZero, sameSigns,
          quotientTooLarge in
      wordo highHalf & wordo lowHalf &
      signed_lto highHalf !(word 0) dividendNegative &
      signed_lto divisor !(word 0) divisorNegative &
      Std.List.appendo lowHalf highHalf dividend &
      {dividendNegative == false & magnitudeDividend == dividend |
       dividendNegative == true & negate64 dividend magnitudeDividend} &
      {divisorNegative == false & magnitudeDivisor == divisor |
       divisorNegative == true & subo !(word 0) divisor magnitudeDivisor} &
      gto magnitudeDivisor !(word 0) true &
      Std.List.appendo magnitudeDivisor [false] extendedDivisor &
      div_bitso !(64) magnitudeDividend extendedDivisor
        magnitudeQuotient magnitudeRemainder &
      wordo quotientMagnitudeLow & wordo quotientMagnitudeHigh &
      Std.List.appendo quotientMagnitudeLow quotientMagnitudeHigh magnitudeQuotient &
      eqo quotientMagnitudeHigh !(word 0) highIsZero &
      Std.eqo dividendNegative divisorNegative sameSigns &
      {sameSigns == true &
       gto quotientMagnitudeLow !(word 0x7fff_ffff) quotientTooLarge |
       sameSigns == false &
       gto quotientMagnitudeLow !(word 0x8000_0000) quotientTooLarge} &
      {highIsZero == false & overflow == true |
       highIsZero == true & quotientTooLarge == true & overflow == true |
       highIsZero == true & quotientTooLarge == false & overflow == false &
       {sameSigns == true & quotient == quotientMagnitudeLow |
        sameSigns == false & subo !(word 0) quotientMagnitudeLow quotient} &
       {dividendNegative == false & remainder == magnitudeRemainder |
        dividendNegative == true & subo !(word 0) magnitudeRemainder remainder}}
  }

let rec sum_productso left right total sum =
  ocanren {
    left == [] & right == [] & sum == total |
    fresh left_bit, left_tail, right_bit, right_tail, next_total in
      left == left_bit :: left_tail &
      right == right_bit :: right_tail &
      {left_bit == false & next_total == total |
       left_bit == true & right_bit == false & next_total == total |
       left_bit == true & right_bit == true & next_total == Std.Nat.s total} &
      sum_productso left_tail right_tail next_total sum
  }

let rec mul_bitso left right left_prefix right_prefix carry product =
  ocanren {
    left == [] & right == [] & product == [] |
    fresh left_bit, left_tail, right_bit, right_tail, product_bit, product_tail,
          next_left_prefix, next_right_prefix, total, next_carry in
      left == left_bit :: left_tail &
      right == right_bit :: right_tail &
      product == product_bit :: product_tail &
      {left_bit == false | left_bit == true} &
      {right_bit == false | right_bit == true} &
      next_left_prefix == left_bit :: left_prefix &
      Std.List.appendo right_prefix [right_bit] next_right_prefix &
      sum_productso next_left_prefix next_right_prefix carry total &
      halveo total next_carry product_bit &
      mul_bitso left_tail right_tail next_left_prefix next_right_prefix next_carry product_tail
  }

let mulo left right product =
  ocanren {
    wordo left & wordo right & wordo product &
    mul_bitso left right [] [] 0 product
  }

let rec nat_bitso from_nat count natural bits =
  if count = 0 then ocanren { natural == 0 & bits == [] }
  else Fresh.three (fun bit tail half ->
    (bits === Std.List.cons bit tail) &&&
    (if from_nat then
       halveo natural half bit &&& nat_bitso from_nat (count - 1) half tail
     else
       nat_bitso from_nat (count - 1) half tail &&& halveo natural half bit))

let from_nato natural bits = nat_bitso true width natural bits

let to_nato bits natural = nat_bitso false width natural bits
