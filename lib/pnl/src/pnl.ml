open! Core
open Jsip_types

module Trade_report = struct
  type t =
    { symbol : Symbol.t
    ; price : Price.t
    ; size : Size.t
    }
end

(* Positions are keyed by the [(participant, symbol)] pair. *)
module Key = struct
  module T = struct
    type t =
      { participant : Participant.t
      ; symbol : Symbol.t
      }
    [@@deriving compare, sexp]
  end

  include T
  include Comparable.Make (T)
end

(* Open state for one [(participant, symbol)].

   [cost_basis_cents] is the total cost of the currently-open [inventory],
   kept non-negative: it grows as shares are added and shrinks as they are
   removed, so the average entry price is [cost_basis_cents / abs inventory]. *)
type position =
  { inventory : int
  ; cost_basis_cents : int
  ; realized_pnl_cents : int
  }

let empty_position =
  { inventory = 0; cost_basis_cents = 0; realized_pnl_cents = 0 }
;;

type t =
  { positions : position Key.Map.t
  ; reference_prices : Price.t Symbol.Map.t
  }

let empty =
  { positions = Key.Map.empty; reference_prices = Symbol.Map.empty }
;;

(* Apply one participant's side of an execution to their position. [side] is
   that participant's side: [Buy] adds inventory, [Sell] removes it. *)
let apply_exec position ~side ~price ~size =
  let price_cents = Price.to_int_cents price in
  let qty = Size.to_int size in
  let signed = Side.sign side * qty in
  let before = position.inventory in
  if before = 0 || Sign.equal (Int.sign before) (Int.sign signed)
  then
    (* Opening or growing on the same side: the shares fold into the cost
       basis and nothing is realized yet. *)
    { position with
      inventory = before + signed
    ; cost_basis_cents = position.cost_basis_cents + (price_cents * qty)
    }
  else (
    (* [side] opposes the open position, so this execution reduces, fully
       closes, or flips it. [closing] shares offset the position at its
       running average; any remainder ([qty - closing]) opens a fresh
       position at [price_cents]. *)
    let average_entry_cents = position.cost_basis_cents / Int.abs before in
    let closing = Int.min qty (Int.abs before) in
    (* Selling a long above its average, or buying a short back below its
       average, is a gain; [Int.sign before] unifies both directions. *)
    let realized =
      Sign.to_int (Int.sign before)
      * closing
      * (price_cents - average_entry_cents)
    in
    let cost_basis_cents =
      if qty <= Int.abs before
      then
        (* Pure reduction or exact close: drop the closed shares from the
           basis at their average (an exact close leaves this at 0). *)
        position.cost_basis_cents - (closing * average_entry_cents)
      else
        (* Flip: the old basis is fully closed out; the leftover shares open
           a fresh position at this fill price. *)
        (qty - closing) * price_cents
    in
    { inventory = before + signed
    ; cost_basis_cents
    ; realized_pnl_cents = position.realized_pnl_cents + realized
    })
;;

let apply_fill t (fill : Fill.t) =
  let apply_one t ~participant ~side =
    let key = { Key.participant; symbol = fill.symbol } in
    let position =
      Map.find t.positions key |> Option.value ~default:empty_position
    in
    let position =
      apply_exec position ~side ~price:fill.price ~size:fill.size
    in
    { t with positions = Map.set t.positions ~key ~data:position }
  in
  (* A fill touches two participants on opposite sides. *)
  let t =
    apply_one
      t
      ~participant:fill.aggressor_participant
      ~side:fill.aggressor_side
  in
  apply_one
    t
    ~participant:fill.resting_participant
    ~side:(Side.flip fill.aggressor_side)
;;

let apply_trade_report t (trade_report : Trade_report.t) =
  { t with
    reference_prices =
      Map.set
        t.reference_prices
        ~key:trade_report.symbol
        ~data:trade_report.price
  }
;;

module Summary = struct
  (* P&L is surfaced as {!Price.t} (which represents negative amounts fine)
     and rendered as dollars by {!summary_to_string}. The derived [sexp_of]
     still shows raw cents; it is the machine-readable form. *)
  type row =
    { symbol : Symbol.t
    ; inventory : int
    ; average_entry_price : Price.t option
    ; reference_price : Price.t option
    ; realized_pnl : Price.t
    ; unrealized_pnl : Price.t
    }
  [@@deriving sexp_of]

  type t =
    { participant : Participant.t
    ; rows : row list
    ; total_realized_pnl : Price.t
    ; total_unrealized_pnl : Price.t
    }
  [@@deriving sexp_of]
end

let summary t participant =
  let rows =
    (* [Map.to_alist] yields keys in sorted order, so filtering to one
       participant leaves the rows sorted by symbol. *)
    Map.to_alist t.positions
    |> List.filter_map ~f:(fun ({ Key.participant = p; symbol }, position) ->
      if not (Participant.equal p participant)
      then None
      else (
        let reference_price = Map.find t.reference_prices symbol in
        let average_entry_price =
          if position.inventory = 0
          then None
          else
            Some
              (Price.of_int_cents
                 (position.cost_basis_cents / Int.abs position.inventory))
        in
        let unrealized_pnl_cents =
          match reference_price, average_entry_price with
          | Some reference_price, Some average_entry_price ->
            position.inventory
            * (Price.to_int_cents reference_price
               - Price.to_int_cents average_entry_price)
          | None, _ | _, None -> 0
        in
        Some
          { Summary.symbol
          ; inventory = position.inventory
          ; average_entry_price
          ; reference_price
          ; realized_pnl = Price.of_int_cents position.realized_pnl_cents
          ; unrealized_pnl = Price.of_int_cents unrealized_pnl_cents
          }))
  in
  (* Totals sum in cents, then wrap back into {!Price.t}. *)
  let total ~f =
    List.sum (module Int) rows ~f:(fun row -> Price.to_int_cents (f row))
    |> Price.of_int_cents
  in
  { Summary.participant
  ; rows
  ; total_realized_pnl = total ~f:(fun row -> row.Summary.realized_pnl)
  ; total_unrealized_pnl = total ~f:(fun row -> row.Summary.unrealized_pnl)
  }
;;

(* Render a summary as a human-readable, dollar-denominated block — matching
   the rest of the project's test output, which shows [$150.00] rather than
   raw cents. *)
let summary_to_string (summary : Summary.t) =
  let price = Option.value_map ~default:"-" ~f:Price.to_string_dollar in
  let row_to_string (row : Summary.row) =
    [%string
      "  %{Symbol.to_string row.symbol}: inventory=%{row.inventory#Int} \
       average_entry=%{price row.average_entry_price} reference=%{price \
       row.reference_price} realized=%{Price.to_string_dollar \
       row.realized_pnl} unrealized=%{Price.to_string_dollar \
       row.unrealized_pnl}"]
  in
  let header = [%string "%{Participant.to_string summary.participant}:"] in
  let total =
    [%string
      "  TOTAL: realized=%{Price.to_string_dollar \
       summary.total_realized_pnl} unrealized=%{Price.to_string_dollar \
       summary.total_unrealized_pnl}"]
  in
  String.concat
    ~sep:"\n"
    ((header :: List.map summary.rows ~f:row_to_string) @ [ total ])
;;
