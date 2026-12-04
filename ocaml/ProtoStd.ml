open GT
open OCanren

module Result = struct
  @type ('error, 'value) result_a = Left of 'error | Right of 'value
  with show, gmap
end

module ByteString = struct
  @type t = string with show
  @type logic = Word32.logic Std.List.logic with show

  let inj (text : string) : Word32.injected Std.List.groundi =
    Std.list (fun character -> Word32.word (Char.code character))
      (List.of_seq (String.to_seq text))

  let prj_exn =
    Reifier.fmap
      (fun words -> String.of_seq (List.to_seq
        (List.map (fun word -> Char.chr (Word32.to_int word)) words)))
      (Std.List.prj_exn Word32.prj_exn)

  let reify = Std.List.reify Word32.reify
end

let matchesBinding keyEqual key binding same =
  ocanren {
    fresh boundKey, value in
      binding == Std.pair boundKey value &
      keyEqual key boundKey same
  }

let bind target source continuation =
  ocanren {
    fresh error, value in
      {source == Result.Left error & target == Result.Left error |
       source == Result.Right value & continuation value}
  }

let rec insertBinding keyEqual key value bindings updatedBindings =
  ocanren {
    bindings == [] & updatedBindings == [(key, value)] |
    fresh boundKey, previousValue, rest, updatedRest in
      bindings == (boundKey, previousValue) :: rest &
      {keyEqual key boundKey true & updatedBindings == (boundKey, value) :: rest |
       keyEqual key boundKey false & updatedBindings == (boundKey, previousValue) :: updatedRest &
       insertBinding keyEqual key value rest updatedRest}
  }
