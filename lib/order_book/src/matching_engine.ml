open! Core
open Jsip_types

(** The pair a client uses to identify its own order: who they are plus the
    id they supplied at submission. Cancels arrive keyed the same way. *)
module Client_key = struct
  module T = struct
    type t = Participant.t * Client_order_id.t
    [@@deriving sexp_of, compare, hash]
  end

  include T
  include Hashable.Make_plain (T)
end

(* Interns the engine's fixed symbol set to small integer ids so a book
   lookup becomes a hash + O(1) array index, instead of walking a
   string-keyed [Symbol.Map] with O(log n) string comparisons. The symbol set
   is fixed at [create] and never grows, so ids are stable for the engine's
   lifetime and the books live in a plain fixed-size array. *)
module Symbol_registry = struct
  type t =
    { ids : int Symbol.Table.t (** symbol -> its slot in [books] *)
    ; books : Order_book.t array (** [books.(id)] is that symbol's book *)
    }
  [@@deriving sexp_of]

  (* This is called once at start - there is no adding symbols once the
     exchange is running, which is why mapi works well here to avoid
     collisions on symbol : id mapping *)
  let of_symbols (symbols : Symbol.t list) : t =
    let ids = Symbol.Table.create () in
    let books =
      Array.of_list
        (List.mapi symbols ~f:(fun i symbol ->
           Hashtbl.add_exn ids ~key:symbol ~data:i;
           Order_book.create symbol))
    in
    { ids; books }
  ;;

  (* Resolve a symbol to its book, or [None] if this engine doesn't trade it.
     One hash into [ids], then an O(1) array index — this is the whole point
     of the exercise. Mirrors the old [Map.find t.books symbol]. *)
  let find (t : t) (symbol : Symbol.t) : Order_book.t option =
    Option.map (Hashtbl.find t.ids symbol) ~f:(fun id -> t.books.(id))
  ;;

  (* All books, for engine-wide iteration (replaces [Map.iter t.books]). *)
  let all_books (t : t) : Order_book.t array = t.books
end

type t =
  { registry : Symbol_registry.t
  ; order_id_gen : Order_id.Generator.t
  ; mutable next_fill_id : int
  ; client_orders : Order.t Client_key.Table.t
  (** Every order ever accepted, keyed by (participant, client_order_id).
      Entries are never removed, even after a fill or cancel — a used id
      stays used, so ids are never recycled (better for auditing). An entry
      whose order is no longer on the book means "already filled or
      cancelled". *)
  }
[@@deriving sexp_of]

let create symbols =
  { registry = Symbol_registry.of_symbols symbols
  ; order_id_gen = Order_id.Generator.create ()
  ; next_fill_id = 1
  ; client_orders = Client_key.Table.create ()
  }
;;

let book t symbol = Symbol_registry.find t.registry symbol

let active_resting_orders_by_participant t =
  let counts = Participant.Table.create () in
  Array.iter (Symbol_registry.all_books t.registry) ~f:(fun book ->
    List.iter [ Side.Buy; Side.Sell ] ~f:(fun side ->
      List.iter (Order_book.orders_on_side book side) ~f:(fun order ->
        Hashtbl.incr counts (Order.participant order))));
  Hashtbl.to_alist counts
;;

(** Run the matching loop: repeatedly find a compatible resting order and
    fill against it. Returns the list of Fill and Trade_report events
    produced, and the next fill_id to use. *)
let rec match_loop ~book ~order ~fill_id =
  if Size.( <= ) (Order.remaining_size order) Size.zero
  then [], fill_id
  else (
    match Order_book.find_match book order with
    | None -> [], fill_id
    | Some resting ->
      let fill_size =
        Size.min (Order.remaining_size order) (Order.remaining_size resting)
      in
      Order.fill order ~by:fill_size;
      Order.fill resting ~by:fill_size;
      if Order.is_fully_filled resting
      then Order_book.remove book (Order.order_id resting);
      let fill_event =
        Exchange_event.Fill
          { fill_id
          ; symbol = Order.symbol order
          ; price = Order.price resting
          ; size = fill_size
          ; aggressor_order_id = Order.order_id order
          ; aggressor_participant = Order.participant order
          ; aggressor_side = Order.side order
          ; resting_order_id = Order.order_id resting
          ; resting_participant = Order.participant resting
          ; resting_client_order_id = Order.client_order_id resting
          ; aggressor_client_order_id = Order.client_order_id order
          }
      in
      let trade_event =
        Exchange_event.Trade_report
          { symbol = Order.symbol order
          ; price = Order.price resting
          ; size = fill_size
          }
      in
      let remaining_events, next_fill_id =
        match_loop ~book ~order ~fill_id:(fill_id + 1)
      in
      fill_event :: trade_event :: remaining_events, next_fill_id)
;;

let submit t (request : Order.Request.t) =
  let key = request.participant, request.client_order_id in
  if Hashtbl.mem t.client_orders key
  then
    [ Exchange_event.Order_reject
        { request; reason = "duplicate client_order_id" }
    ]
  else (
    match Symbol_registry.find t.registry request.symbol with
    | None ->
      [ Exchange_event.Order_reject { request; reason = "unknown symbol" } ]
    | Some book ->
      let order_id = Order_id.Generator.next t.order_id_gen in
      let order = Order.create request ~order_id in
      Hashtbl.add_exn t.client_orders ~key ~data:order;
      let accepted = Exchange_event.Order_accept { order_id; request } in
      (* Snapshot BBO before matching so we can detect changes. *)
      let bbo_before = Order_book.best_bid_offer book in
      (* Match *)
      let fill_events, next_fill_id =
        match_loop ~book ~order ~fill_id:t.next_fill_id
      in
      t.next_fill_id <- next_fill_id;
      (* Post-match: rest on book or cancel unfilled remainder. *)
      let post_events =
        if Size.( > ) (Order.remaining_size order) Size.zero
        then (
          match Order.time_in_force order with
          | Day ->
            Order_book.add book order;
            []
          | Ioc ->
            [ Exchange_event.Order_cancel
                { order_id
                ; participant = Order.participant order
                ; symbol = Order.symbol order
                ; remaining_size = Order.remaining_size order
                ; reason = Ioc_remainder
                ; client_order_id = Order.client_order_id order
                }
            ])
        else []
      in
      (* Emit BBO update if the best bid or ask changed. *)
      let bbo_after = Order_book.best_bid_offer book in
      let bbo_events =
        if Bbo.equal bbo_before bbo_after
        then []
        else
          [ Exchange_event.Best_bid_offer_update
              { symbol = Order.symbol order; bbo = bbo_after }
          ]
      in
      List.concat [ [ accepted ]; fill_events; post_events; bbo_events ])
;;

let cancel t ~participant ~client_order_id =
  let reject reason =
    [ Exchange_event.Cancel_reject { participant; client_order_id; reason } ]
  in
  match Hashtbl.find t.client_orders (participant, client_order_id) with
  | None -> reject "unknown client_order_id"
  | Some order ->
    (* The order was accepted at some point, so its symbol has a book. *)
    let book =
      Option.value_exn (Symbol_registry.find t.registry (Order.symbol order))
    in
    (match Order_book.find book (Order.order_id order) with
     | None ->
       (* Fully-filled and cancelled orders are both removed from the book;
          either way there is nothing left to cancel. *)
       reject "order already filled or cancelled"
     | Some resting ->
       let bbo_before = Order_book.best_bid_offer book in
       Order_book.remove book (Order.order_id resting);
       let cancel_event =
         Exchange_event.Order_cancel
           { order_id = Order.order_id resting
           ; participant
           ; symbol = Order.symbol resting
           ; remaining_size = Order.remaining_size resting
           ; reason = Participant_requested
           ; client_order_id
           }
       in
       (* Removing an order at the best price changes the BBO. *)
       let bbo_after = Order_book.best_bid_offer book in
       let bbo_events =
         if Bbo.equal bbo_before bbo_after
         then []
         else
           [ Exchange_event.Best_bid_offer_update
               { symbol = Order.symbol resting; bbo = bbo_after }
           ]
       in
       cancel_event :: bbo_events)
;;
