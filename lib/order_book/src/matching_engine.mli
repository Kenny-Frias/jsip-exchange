(** The matching engine: receives order requests, manages order books, and
    produces exchange events.

    The engine is the heart of the exchange. It assigns order IDs, determines
    which orders can trade against each other, executes fills, and manages
    the lifecycle of resting orders. *)

open! Core
open Jsip_types

type t [@@deriving sexp_of]

(** Create a matching engine for the given symbols. Each symbol gets its own
    order book. *)
val create : Symbol.t list -> t

(** {2 Order submission} *)

(** Submit a new order request. Returns the list of exchange events produced:
    an acceptance or rejection, followed by any fills, and possibly a
    cancellation of unfilled remainder (for IOC orders).

    The event list is always non-empty (at minimum an acceptance or
    rejection).

    A request whose [(participant, client_order_id)] pair was already used by
    a previous submission is rejected with reason
    ["duplicate client_order_id"]. Ids are never recycled: an id stays used
    even after its order fills or is cancelled. *)
val submit : t -> Order.Request.t -> Exchange_event.t list

(** {2 Cancellation} *)

(** Cancel a resting order, identified by the same
    [(participant, client_order_id)] pair the client used to submit it.

    On success, produces an {!Exchange_event.Order_cancel} with reason
    [Participant_requested], followed by a BBO update if the cancelled order
    was at the best price.

    If no live order matches — the id was never used, or the order already
    filled or was cancelled (both leave the book the same way: the order is
    gone) — produces a single {!Exchange_event.Cancel_reject} instead. *)
val cancel
  :  t
  -> participant:Participant.t
  -> client_order_id:Client_order_id.t
  -> Exchange_event.t list

(** {2 Queries} *)

(** The order book for a given symbol, or [None] if the symbol is not traded
    on this engine. *)
val book : t -> Symbol.t -> Order_book.t option

(** How many orders each participant currently has resting across all books.
    Participants with no resting orders are omitted. Used by the monitoring
    dashboard's per-participant pane. *)
val active_resting_orders_by_participant : t -> (Participant.t * int) list
