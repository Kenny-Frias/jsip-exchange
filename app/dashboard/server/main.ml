open! Core
open! Async
module Rpc_protocol = Jsip_gateway.Rpc_protocol
module Dashboard_rpcs = Jsip_dashboard_protocol.Dashboard_rpcs
module Stats_snapshot = Jsip_types.Stats_snapshot
module Ws = Rpc_websocket.Rpc

(* The dashboard relay. It is an RPC *client* of the exchange — it subscribes
   to the exchange's per-second stats feed and keeps the most recent
   [window_size] snapshots in a ring buffer — and an RPC/HTTP *server* for
   the browser: it serves the compiled Bonsai bundle plus index.html, and
   answers [recent_samples_rpc] (over a websocket) with the ring buffer's
   contents.

   The browser can't speak the exchange's TCP RPC directly, so this relay is
   what bridges TCP-RPC to websocket. *)

let window_size = 60

(* The rolling window, oldest at the front. Never grows past [window_size]. *)
let ring : Stats_snapshot.t Queue.t = Queue.create ()

let add_snapshot snapshot =
  Queue.enqueue ring snapshot;
  while Queue.length ring > window_size do
    ignore (Queue.dequeue ring : Stats_snapshot.t option)
  done
;;

(* Retry the exchange connection so the dashboard can be started before the
   exchange is up instead of crashing. *)
let rec connect_with_retry where =
  match%bind Rpc.Connection.client where with
  | Ok connection -> return connection
  | Error _ ->
    let%bind () = Clock_ns.after (Time_ns.Span.of_sec 1.) in
    connect_with_retry where
;;

(* Keep a live subscription to the exchange's stats feed, folding each
   snapshot into the ring buffer. Reconnects automatically: when the exchange
   stops — e.g. you switch scenarios — the feed pipe closes, so we drop the
   now-stale window and reconnect to whatever exchange is on the port next.
   That's why you do NOT need to restart the dashboard when you restart the
   scenario. *)
let rec run_subscription where =
  let%bind connection = connect_with_retry where in
  match%bind
    Rpc.Pipe_rpc.dispatch Rpc_protocol.stats_feed_rpc connection ()
  with
  | Error err | Ok (Error err) ->
    (* Connected, but the exchange went away before we subscribed. *)
    print_s [%message (Queue.length ring : int) (err : Error.t)];
    Queue.clear ring;
    let%bind () = Clock_ns.after (Time_ns.Span.of_sec 1.) in
    run_subscription where
  | Ok (Ok (pipe, (_ : Rpc.Pipe_rpc.Metadata.t))) ->
    Core.printf "[relay] subscribed to exchange stats feed\n%!";
    let%bind () = Pipe.iter_without_pushback pipe ~f:add_snapshot in
    (* Pipe closed: the exchange stopped or restarted. Start fresh. *)
    Core.printf "[relay] stats feed ended; reconnecting…\n%!";
    Queue.clear ring;
    let%bind () = Clock_ns.after (Time_ns.Span.of_sec 1.) in
    run_subscription where
;;

let subscribe_to_exchange ~exchange_host ~exchange_port =
  let where =
    Tcp.Where_to_connect.of_host_and_port
      { host = exchange_host; port = exchange_port }
  in
  don't_wait_for (run_subscription where);
  return ()
;;

let implementations =
  Rpc.Implementations.create_exn
    ~on_unknown_rpc:`Close_connection
    ~on_exception:Log_on_background_exn
    ~implementations:
      [ Rpc.Rpc.implement' Dashboard_rpcs.recent_samples_rpc (fun () () ->
          Queue.to_list ring)
      ]
;;

let index_html =
  {html|<!DOCTYPE html>
<html>
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>JSIP Exchange Dashboard</title>
  </head>
  <body style="margin: 0">
    <div id="app"></div>
    <script defer src="/main.bc.js"></script>
  </body>
</html>
|html}
;;

let content_type value = Cohttp.Header.init_with "content-type" value

(* Serve the two static assets the page needs; everything else is 404. The
   RPC websocket upgrade is handled by [Ws.serve] before this ever runs. *)
let http_handler ~bundle_path : Ws.http_handler =
  fun ~body:_ (_ : Socket.Address.Inet.t) request ->
  match Uri.path (Cohttp.Request.uri request) with
  | "/" | "/index.html" ->
    Cohttp_async.Server.respond_string
      ~headers:(content_type "text/html; charset=utf-8")
      index_html
  | "/main.bc.js" ->
    (match%bind
       Monitor.try_with (fun () -> Reader.file_contents bundle_path)
     with
     | Ok contents ->
       Cohttp_async.Server.respond_string
         ~headers:(content_type "application/javascript")
         contents
     | Error _ ->
       Cohttp_async.Server.respond_string
         ~status:`Not_found
         [%string "client bundle not found at %{bundle_path}"])
  | path ->
    Cohttp_async.Server.respond_string
      ~status:`Not_found
      [%string "not found: %{path}"]
;;

(* Tear the server down cleanly, releasing the listen socket and all open
   browser connections, then stop the process. This is what lets a restart
   rebind the port immediately instead of waiting on an orphaned process or
   lingering connections. *)
let graceful_shutdown (server : (_, _) Cohttp_async.Server.t) =
  (* TODO(human): close [server], then shut the process down. See
     {!Cohttp_async.Server.close} (returns [unit Deferred.t]) and
     {!Async.Shutdown.shutdown} / {!Async.Shutdown.exit}. Decide the exit
     code and whether to log on the way out. *)
  Core.printf "[relay] shutting down; closing connections…\n%!";
  let%bind () = Cohttp_async.Server.close server in
  Shutdown.exit 0
;;

(* Run [graceful_shutdown] on SIGINT (Ctrl-C) and SIGTERM instead of letting
   the OS hard-kill us with connections still open. *)
let shutdown_on_signal server =
  Signal.handle Signal.terminating ~f:(fun (_ : Signal.t) ->
    don't_wait_for (graceful_shutdown server))
;;

let main ~exchange_host ~exchange_port ~port ~bundle_path =
  let%bind () = subscribe_to_exchange ~exchange_host ~exchange_port in
  let%bind server =
    Ws.serve
      ~where_to_listen:(Tcp.Where_to_listen.of_port port)
      ~implementations
      ~initial_connection_state:(fun () _ _ _ -> ())
      ~http_handler:(fun () -> http_handler ~bundle_path)
      ()
  in
  shutdown_on_signal server;
  Core.printf
    "Dashboard on http://localhost:%d (exchange %s:%d)\n%!"
    port
    exchange_host
    exchange_port;
  Deferred.never ()
;;

let command =
  Command.async
    ~summary:"JSIP dashboard relay: exchange stats feed -> browser"
    (let%map_open.Command exchange_host =
       flag
         "-exchange-host"
         (optional_with_default "localhost" string)
         ~doc:"HOST exchange hostname (default localhost)"
     and exchange_port =
       flag
         "-exchange-port"
         (optional_with_default 12345 int)
         ~doc:"PORT exchange port (default 12345)"
     and port =
       flag
         "-port"
         (optional_with_default 8080 int)
         ~doc:"PORT dashboard http port (default 8080)"
     and bundle_path =
       flag
         "-bundle"
         (optional_with_default
            "_build/default/app/dashboard/client/main.bc.js"
            string)
         ~doc:"PATH compiled client bundle"
     in
     fun () -> main ~exchange_host ~exchange_port ~port ~bundle_path)
;;

let () = Command_unix.run command
