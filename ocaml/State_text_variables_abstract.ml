module SM = SM_ocanren_abstract

let deserialize_sm_from (first_symbol : int) (text : string)
    : ((SM.Config.t * int), string) result =
  if first_symbol < 0 then Error "Symbol index must be nonnegative"
  else
    match State_text_abstract.deserialize_sm text with
    | Error message -> Error message
    | Ok (SM.Config.Config (frames, stack, globals, environment, inputs,
        outputs, store, next_id)) ->
        let ( let* ) = Result.bind in
        let fresh_number next_symbol =
          if next_symbol = max_int then Error "Symbol index overflow"
          else Ok ([([next_symbol], 1)], next_symbol + 1)
        in
        let map_state transform next_symbol values =
          let rec collect next_symbol reversed remaining =
            match remaining with
            | [] -> Ok (List.rev reversed, next_symbol)
            | value :: rest ->
                let* transformed, next_symbol =
                  transform next_symbol value in
                collect next_symbol (transformed :: reversed) rest
          in
          collect next_symbol [] values
        in
        let transform_value next_symbol (value : SM.Value.t) =
          match value with
          | SM.Value.Int _ ->
              let* number, next_symbol = fresh_number next_symbol in
              Ok (SM.Value.Int number, next_symbol)
          | _ -> Ok (value, next_symbol)
        in
        let transform_bindings next_symbol bindings =
          map_state (fun next_symbol (key, value) ->
            let* value, next_symbol = transform_value next_symbol value in
            Ok ((key, value), next_symbol)) next_symbol bindings
        in
        let transform_environment next_symbol
            (SM.Loc.Loc (arguments, locals, closure)) =
          let* arguments, next_symbol =
            transform_bindings next_symbol arguments in
          let* locals, next_symbol = transform_bindings next_symbol locals in
          Ok (SM.Loc.Loc (arguments, locals, closure), next_symbol)
        in
        let transform_frame next_symbol
            (SM.Frame.Frame (return_address, saved_environment, saved_stack)) =
          let* saved_environment, next_symbol =
            transform_environment next_symbol saved_environment in
          let* saved_stack, next_symbol =
            map_state transform_value next_symbol saved_stack in
          Ok (SM.Frame.Frame (return_address, saved_environment, saved_stack),
            next_symbol)
        in
        let transform_store next_symbol (SM.Store.Store objects) =
          let* objects, next_symbol =
            map_state (fun next_symbol (object_id, fields) ->
              let* fields, next_symbol =
                map_state transform_value next_symbol fields in
              Ok ((object_id, fields), next_symbol)) next_symbol objects in
          Ok (SM.Store.Store objects, next_symbol)
        in
        let* frames, next_symbol =
          map_state transform_frame first_symbol frames in
        let* stack, next_symbol = map_state transform_value next_symbol stack in
        let* globals, next_symbol =
          transform_bindings next_symbol globals in
        let* environment, next_symbol =
          transform_environment next_symbol environment in
        let* inputs, next_symbol =
          map_state (fun next_symbol _ -> fresh_number next_symbol)
            next_symbol inputs in
        let* outputs, next_symbol =
          map_state (fun next_symbol _ -> fresh_number next_symbol)
            next_symbol outputs in
        let* store, next_symbol = transform_store next_symbol store in
        Ok (SM.Config.Config (frames, stack, globals, environment,
          inputs, outputs, store, next_id), next_symbol)
