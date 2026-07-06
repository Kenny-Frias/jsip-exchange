open! Core
open! Async
open Jsip_types
open Jsip_gateway

module Config = struct
  type t =
    { participant : Participant.t
    ; symbol : Symbol.t
    ; fair_value_cents : int
    ; half_spread_cents : int
    ; size_per_level : int
    ; num_levels : int
    }
  [@@deriving sexp_of]
end

let seed_book (config : Config.t) conn =
  (* Every order the market maker submits needs a client_order_id that is
     unique among its own orders. We keep the counter here, as bot state,
     rather than reaching for a shared generator on the id type — [fresh_id]
     hands out 1, 2, 3, ... so ids never collide across price levels. *)
  let next_id = ref 1 in
  let fresh_id () =
    let id = !next_id in
    next_id := !next_id + 1;
    id
  in
  let submit request =
    let%bind _logged_in =
      Rpc.Rpc.dispatch_exn
        Rpc_protocol.login_rpc
        conn
        (Participant.to_string config.participant)
    in
    let%map result =
      Rpc.Rpc.dispatch_exn Rpc_protocol.submit_order_rpc conn request
    in
    match result with
    | Ok () -> ()
    | Error msg ->
      [%log.error
        "market_maker: submit failed"
          (request : Order.Request.t)
          (msg : Error.t)]
  in
  Deferred.List.iter
    ~how:`Parallel
    (List.init config.num_levels ~f:Fn.id)
    ~f:(fun level ->
      let offset = config.half_spread_cents + level in
      let%bind () =
        submit
          ({ symbol = config.symbol
           ; participant = config.participant
           ; side = Buy
           ; price = Price.of_int_cents (config.fair_value_cents - offset)
           ; size = Size.of_int config.size_per_level
           ; time_in_force = Day
           ; client_order_id = fresh_id ()
           }
           : Order.Request.t)
      and () =
        submit
          ({ symbol = config.symbol
           ; participant = config.participant
           ; side = Sell
           ; price = Price.of_int_cents (config.fair_value_cents + offset)
           ; size = Size.of_int config.size_per_level
           ; time_in_force = Day
           ; client_order_id = fresh_id ()
           }
           : Order.Request.t)
      in
      Deferred.unit)
;;
