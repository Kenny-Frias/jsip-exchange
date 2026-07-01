(** Per-participant, per-symbol profit-and-loss tracking.

    Drive the tracker with the fills a participant is part of ({!apply_fill})
    and the public trade prints that set the mark ({!apply_trade_report}),
    then ask {!summary} how a participant is doing. This is useful later in
    the program for answering "how is this strategy doing?" once bots are
    trading.

    For each [(participant, symbol)] pair we track:

    - {b inventory}: signed share count (positive is long, negative is
      short);
    - {b cost basis}: the total cost in cents of the currently-open
      inventory, so the average entry price is [cost_basis / abs inventory];
    - {b realized P&L}: cash locked in when a position is reduced, closed, or
      flipped.

    Unrealized P&L for a holding is
    [inventory * (reference_price - average_entry_price)], where the
    reference price is the last public trade print seen for that symbol.

    All cash amounts are integer cents internally, matching the
    {!Jsip_types.Price} representation used elsewhere in the exchange.

    {[
      let t =
        Pnl.empty
        |> Fn.flip Pnl.apply_fill fill
        |> Fn.flip Pnl.apply_trade_report trade_report
      in
      print_endline (Pnl.summary_to_string (Pnl.summary t Alice))
    ]} *)

open! Core
open Jsip_types

type t

(** No positions and no reference prices. *)
val empty : t

(** A public trade print, used only to refresh the reference (mark) price
    that drives unrealized P&L. Mirrors the [Trade_report] variant of
    {!Jsip_types.Exchange_event.t}: it carries no participant information,
    because it is what the broader market sees. *)
module Trade_report : sig
  type t =
    { symbol : Symbol.t
    ; price : Price.t
    ; size : Size.t
    }
end

(** Apply one fill, updating {e both} the aggressor and the resting
    participant on opposite sides at the fill price and size. *)
val apply_fill : t -> Fill.t -> t

(** Refresh the reference (mark) price for a symbol from a public trade
    print. This changes unrealized P&L for anyone holding that symbol, but
    never touches realized P&L or inventory. *)
val apply_trade_report : t -> Trade_report.t -> t

module Summary : sig
  (** One symbol's worth of P&L for a single participant. All money is a
      {!Jsip_types.Price.t} (P&L may be negative); use {!summary_to_string}
      to render it as dollars. *)
  type row =
    { symbol : Symbol.t
    ; inventory : int (** Signed: positive is long, negative is short. *)
    ; average_entry_price : Price.t option
    (** Average price paid for the open inventory, or [None] when flat
        ([inventory = 0]). *)
    ; reference_price : Price.t option
    (** Last public trade print for this symbol, if any. *)
    ; realized_pnl : Price.t
    ; unrealized_pnl : Price.t
    }
  [@@deriving sexp_of]

  type t =
    { participant : Participant.t
    ; rows : row list (** One row per symbol the participant has touched. *)
    ; total_realized_pnl : Price.t
    ; total_unrealized_pnl : Price.t
    }
  [@@deriving sexp_of]
end

(** Summarize one participant's positions: a {!Summary.row} per symbol they
    have touched (sorted by symbol), plus totals across all symbols.

    A symbol with no trade print yet contributes zero unrealized P&L. *)
val summary : t -> Participant.t -> Summary.t

(** Render a summary as a human-readable, dollar-denominated block (one line
    per symbol plus a total), matching the project's convention of showing
    [$150.00] rather than raw cents. Handy for expect tests and debugging. *)
val summary_to_string : Summary.t -> string
