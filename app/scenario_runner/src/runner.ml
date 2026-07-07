open! Core
open! Async
open Jsip_types
open Jsip_gateway
module Fundamental_oracle = Jsip_fundamental.Fundamental_oracle
module News_injector = Jsip_news_injector.News_injector
module Bot_runtime = Jsip_bot_runtime.Bot_runtime

(* Bring up one bot end-to-end: open its own RPC connection, subscribe to the
   market-data stream for the symbols listed in the spec, and run the bot.
   Once the session feed exists (week 2 exercise 1) this is also where each
   bot will log in and subscribe to its session-feed RPC, so its [on_event]
   handler can react to the matching engine's responses to its own orders and
   to fills against its resting orders. *)
let start_bot ~where_to_connect ~oracle (Bot_spec.T spec) =
  (* Retry rather than crash if the exchange isn't reachable yet — e.g. an
     [-attach]ed scenario was started before its exchange, or a moment before
     the exchange finished binding the port. *)
  let rec connect ~announced =
    match%bind Rpc.Connection.client where_to_connect with
    | Ok connection -> return connection
    | Error _ ->
      if not announced
      then
        print_endline
          [%string
            "[scenario] %{spec.participant#Participant} waiting for \
             exchange…"];
      let%bind () = Clock_ns.after (Time_ns.Span.of_sec 1.) in
      connect ~announced:true
  in
  let%bind connection = connect ~announced:false in
  (* bot must logged in before submtiting a request *)
  let%bind _logged_in =
    Rpc.Rpc.dispatch_exn
      Rpc_protocol.login_rpc
      connection
      (Participant.to_string spec.participant)
  in
  let submit request =
    Rpc.Rpc.dispatch_exn Rpc_protocol.submit_order_rpc connection request
  in
  let cancel client_order_id =
    Rpc.Rpc.dispatch_exn
      Rpc_protocol.cancel_order_rpc
      connection
      client_order_id
  in
  let bot =
    Bot_runtime.create
      spec.bot
      spec.config
      ~participant:spec.participant
      ~oracle
      ~rng:(Splittable_random.of_int spec.rng_seed)
      ~submit
      ~cancel
      ~tick_interval:spec.tick_interval
  in
  let%bind () =
    match spec.is_marketdata_consumer with
    | false -> return ()
    | true ->
      let%bind md_pipe, metadata =
        Rpc.Pipe_rpc.dispatch_exn
          Rpc_protocol.market_data_rpc
          connection
          spec.symbols
      in
      don't_wait_for
        (let%bind () = Pipe.iter md_pipe ~f:(Bot_runtime.feed_event bot) in
         match%map Rpc.Pipe_rpc.close_reason metadata with
         | Rpc.Pipe_close_reason.Closed_locally
         | Rpc.Pipe_close_reason.Closed_remotely ->
           ()
         | Rpc.Pipe_close_reason.Error err ->
           [%log.error "marketdata pipe closed with error" (err : Error.t)]);
      return ()
  in
  print_endline
    [%string "[scenario] starting bot %{spec.participant#Participant}"];
  don't_wait_for (Bot_runtime.start bot);
  return ()
;;

let run (config : Scenario_config.t) ~port ~seed ~attach =
  print_endline
    [%string
      "[scenario] starting %{config.name} on port %{port#Int} \
       (seed=%{seed#Int})"];
  (* Boot our own exchange, unless we're attaching this scenario's bots to
     one that is already running on this port. *)
  let%bind server =
    if attach
    then (
      print_endline
        [%string "[scenario] attaching bots to exchange on port %{port#Int}"];
      return None)
    else (
      let%map server =
        Exchange_server.start ~symbols:config.symbols ~port ()
      in
      Some server)
  in
  let where_to_connect =
    Tcp.Where_to_connect.of_host_and_port
      { Host_and_port.host = "localhost"; port }
  in
  let oracle = Fundamental_oracle.create config.oracle_config ~seed in
  let injector = News_injector.create oracle config.news in
  (* Background tasks. *)
  don't_wait_for (Fundamental_oracle.start oracle);
  don't_wait_for (News_injector.start injector);
  let%bind () =
    Deferred.List.iter
      ~how:`Parallel
      config.bots
      ~f:(start_bot ~where_to_connect ~oracle)
  in
  (* Own the exchange's lifetime if we booted it; otherwise (attached) just
     keep our bots running until the process is killed. *)
  match server with
  | Some server -> Exchange_server.close_finished server
  | None -> Deferred.never ()
;;
