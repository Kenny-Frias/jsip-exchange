open! Core
open Jsip_types

type verb =
  | Buy
  | Sell
  | Book
  | Subscribe
  | Cancel
[@@deriving string]

type t =
  | Submit of Order.Request.t
  | Book of Symbol.t
  | Subscribe of Symbol.t
  | Cancel of Client_order_id.t
  (** [CANCEL <client_order_id>] — cancel one of your own orders by the id
      you submitted it with. *)

val parse : ?default_participant:Participant.t -> string -> t Or_error.t
