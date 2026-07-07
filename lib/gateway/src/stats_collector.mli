open! Core
open! Async
open Jsip_types

(** Accumulates exchange-internal metrics over a one-second window and
    streams a {!Stats_snapshot.t} to subscribers once per second.

    The matching loop calls {!record_submit} / {!record_cancel} as it
    finishes handling each command; a background timer (see
    {!start_publishing}) folds the window into a snapshot, broadcasts it to
    every subscriber, and resets the window. The monitoring dashboard
    subscribes via {!subscribe}. This is the server half of
    [Jsip_gateway.Rpc_protocol.stats_feed_rpc]. *)

type t

(** Both thunks are called at each snapshot to read live exchange state:
    [resting_orders] gives how many orders each participant has resting (see
    {!Jsip_order_book.Matching_engine.active_resting_orders_by_participant});
    [all_participants] gives every logged-in participant, so the snapshot
    lists connected bots even when they hold no orders (see
    {!Jsip_gateway.Dispatcher.participants}). *)
val create
  :  resting_orders:(unit -> (Participant.t * int) list)
  -> all_participants:(unit -> Participant.t list)
  -> t

(** Record the end-to-end latency of one handled submit, attributed to
    [participant] (for the per-participant order-rate pane). *)
val record_submit
  :  t
  -> participant:Participant.t
  -> latency:Time_ns.Span.t
  -> unit

(** Record the latency of one handled cancel. *)
val record_cancel : t -> latency:Time_ns.Span.t -> unit

(** A fresh reader that receives one {!Stats_snapshot.t} per publish tick.
    Unsubscribes automatically when the reader is closed. *)
val subscribe : t -> Stats_snapshot.t Pipe.Reader.t

(** Start the background publisher: every [interval], snapshot the window,
    broadcast it to all subscribers, and reset. Call once. *)
val start_publishing : t -> interval:Time_ns.Span.t -> unit

module For_testing : sig
  (** Snapshot the current window and reset it, exactly as each publish tick
      does. [window] converts per-participant counts into a per-second rate. *)
  val snapshot_and_reset : t -> window:Time_ns.Span.t -> Stats_snapshot.t
end
