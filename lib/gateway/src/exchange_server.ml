open! Core
open! Async
open Jsip_types
open Jsip_order_book

module Connection_state = struct
  type t = { mutable session : Session.t option }

  (* let participant t = Option.map t.session ~f:Session.participant *)
end

(** A unit of work for the matching engine. Submits and cancels flow through
    the same queue so they reach the engine in the order clients sent them —
    a cancel routed around the queue could overtake the very submission it is
    trying to cancel. *)
module Engine_command = struct
  type t =
    | Submit of Order.Request.t
    | Cancel of
        { participant : Participant.t
        ; client_order_id : Client_order_id.t
        }
end

type t =
  { engine : Matching_engine.t
  ; dispatcher : Dispatcher.t
  ; command_writer : (Time_ns.t * Engine_command.t) Pipe.Writer.t
  ; tcp_server : (Socket.Address.Inet.t, int) Tcp.Server.t
  ; port : int
  }

(* Bound how many client requests can sit in the queue waiting for the
   matching engine. Once the queue is full, [Pipe.write] returns a pending
   deferred and the [submit_order_rpc] handler blocks until the engine has
   processed enough requests to free up space — clients get backpressure
   without the server's memory growing unboundedly. *)
let request_queue_size_budget = 1024

let handle_command ~command_writer (command : Engine_command.t) =
  (* Stamp enqueue time so the matching loop can measure how long the command
     waited in the queue plus how long the engine took to handle it. *)
  let%map () = Pipe.write_if_open command_writer (Time_ns.now (), command) in
  Ok ()
;;

let start_matching_loop ~engine ~dispatcher ~collector command_reader =
  don't_wait_for
    (Pipe.iter_without_pushback
       command_reader
       ~f:(fun (enqueued_at, (command : Engine_command.t)) ->
         (* Latency = from the RPC handler enqueuing the command to the
            engine finishing it: queueing delay + match time. Measured right
            after the engine call returns. *)
         let events =
           match command with
           | Submit request ->
             let events = Matching_engine.submit engine request in
             let latency = Time_ns.diff (Time_ns.now ()) enqueued_at in
             Stats_collector.record_submit
               collector
               ~participant:request.participant
               ~latency;
             events
           | Cancel { participant; client_order_id } ->
             let events =
               Matching_engine.cancel engine ~participant ~client_order_id
             in
             let latency = Time_ns.diff (Time_ns.now ()) enqueued_at in
             Stats_collector.record_cancel collector ~latency;
             events
         in
         Dispatcher.dispatch dispatcher events))
;;

(* Currently, each connection state is just unit. TODO: need the state to
   hold something mutable (the connections Session.t) *)

let start ~symbols ~port () =
  let engine = Matching_engine.create symbols in
  let dispatcher = Dispatcher.create () in
  let collector =
    Stats_collector.create
      ~resting_orders:(fun () ->
        Matching_engine.active_resting_orders_by_participant engine)
      ~all_participants:(fun () -> Dispatcher.participants dispatcher)
  in
  let command_reader, command_writer = Pipe.create () in
  Pipe.set_size_budget command_writer request_queue_size_budget;
  start_matching_loop ~engine ~dispatcher ~collector command_reader;
  Stats_collector.start_publishing
    collector
    ~interval:(Time_ns.Span.of_sec 1.);
  let implementations =
    Rpc.Implementations.create_exn
      ~implementations:
        [ Rpc.Rpc.implement
            Rpc_protocol.submit_order_rpc
            (* we need to check that the connection state participant matches
               the participant in the request. If they don't match, we create
               a new request with the actual sessions participant name *)
            (fun (state : Connection_state.t) request ->
               if Option.is_some state.session
               then (
                 let session_participant =
                   Session.participant (Option.value_exn state.session)
                 in
                 let corrected_request =
                   { request with participant = session_participant }
                 in
                 handle_command ~command_writer (Submit corrected_request))
               else
                 return
                   (Or_error.error_string
                      "Participant not logged in. Please login before \
                       submitting orders."))
        ; Rpc.Rpc.implement
            Rpc_protocol.cancel_order_rpc
            (fun (state : Connection_state.t) client_order_id ->
               (* Like submit, the participant comes from the session — a
                  client can only cancel orders it submitted itself. *)
               match state.session with
               | None ->
                 return
                   (Or_error.error_string
                      "Participant not logged in. Please login before \
                       cancelling orders.")
               | Some session ->
                 let participant = Session.participant session in
                 handle_command
                   ~command_writer
                   (Cancel { participant; client_order_id }))
        ; Rpc.Rpc.implement'
            Rpc_protocol.book_query_rpc
            (fun (state : Connection_state.t) symbol ->
               ignore state;
               Matching_engine.book engine symbol
               |> Option.map ~f:Order_book.snapshot)
        ; Rpc.Pipe_rpc.implement
            Rpc_protocol.market_data_rpc
            (fun state symbols ->
               ignore state;
               let reader =
                 Dispatcher.subscribe_market_data dispatcher symbols
               in
               return (Ok reader))
        ; Rpc.Pipe_rpc.implement Rpc_protocol.audit_log_rpc (fun state () ->
            ignore state;
            let reader = Dispatcher.subscribe_audit dispatcher in
            return (Ok reader))
        ; Rpc.Pipe_rpc.implement Rpc_protocol.stats_feed_rpc (fun state () ->
            ignore state;
            let reader = Stats_collector.subscribe collector in
            return (Ok reader))
        ; Rpc.Rpc.implement
            Rpc_protocol.login_rpc
            (fun (state : Connection_state.t) participant_name ->
               let trimmed = String.strip participant_name in
               if String.length trimmed > 0
               then (
                 let participant = Participant.of_string trimmed in
                 let%bind () =
                   Dispatcher.set_up_session dispatcher participant
                 in
                 let session =
                   Dispatcher.get_session dispatcher participant
                 in
                 state.session <- Some session;
                 Deferred.return (Ok participant))
               else
                 return
                   (Or_error.error_string
                      [%string
                        "Invalid participant name: %{participant_name}"]))
          (* reads the connection state, fails with not logged in if no
             session exists, and otherwise returns the sessions
             pipe.reader.t. It subscribes once after login and drains the
             pipe forever after. *)
        ; Rpc.Pipe_rpc.implement
            Rpc_protocol.session_feed_rpc
            (fun (state : Connection_state.t) () ->
               match state.session with
               | None ->
                 return (Or_error.error_string "Participant not logged in.")
               | Some session ->
                 let reader = Session.reader session in
                 return (Ok reader))
        ]
      ~on_unknown_rpc:`Close_connection
      ~on_exception:Log_on_background_exn
  in
  let%map tcp_server =
    Rpc.Connection.serve
      ~implementations
        (* Allocate a fresh state per connection — a single record shared by
           every connection would let each login overwrite every other
           connection's session. *)
      ~initial_connection_state:(fun _addr _conn ->
        { Connection_state.session = None })
      ~where_to_listen:(Tcp.Where_to_listen.of_port port)
      ()
  in
  let actual_port = Tcp.Server.listening_on tcp_server in
  { engine; dispatcher; command_writer; tcp_server; port = actual_port }
;;

let port t = t.port

let close t =
  Pipe.close t.command_writer;
  Tcp.Server.close t.tcp_server
;;

let close_finished t = Tcp.Server.close_finished t.tcp_server
