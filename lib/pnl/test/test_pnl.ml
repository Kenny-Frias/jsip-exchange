open! Core
open Jsip_types
open Jsip_pnl
open Jsip_test_harness

(* Build a [Fill.t] by hand (no matching engine) from the aggressor's point
   of view. [aggressor_side] is the aggressor's side; the resting party is
   automatically on the opposite side. We reuse the harness's canonical
   participants and symbol so the expect output reads consistently with the
   rest of the project's tests. *)
let fill
  ?(aggressor = Harness.alice)
  ?(resting = Harness.bob)
  ~id
  ~price_cents
  ~size
  ~aggressor_side
  ()
  =
  { Fill.fill_id = id
  ; symbol = Harness.aapl
  ; price = Price.of_int_cents price_cents
  ; size = Size.of_int size
  ; aggressor_order_id = Order_id.For_testing.of_int id
  ; aggressor_participant = aggressor
  ; aggressor_side
  ; resting_order_id = Order_id.For_testing.of_int (id + 1000)
  ; resting_participant = resting
  ; aggressor_client_order_id = id
  ; resting_client_order_id = id + 1000
  }
;;

let trade_print ~price_cents ~size =
  { Pnl.Trade_report.symbol = Harness.aapl
  ; price = Price.of_int_cents price_cents
  ; size = Size.of_int size
  }
;;

let show t participant =
  print_endline (Pnl.summary_to_string (Pnl.summary t participant))
;;

let%expect_test "single buy: opposite inventories, no realized P&L yet" =
  let t = Pnl.empty in
  (* Alice buys 100 @ $150.00; Bob is the resting seller. No trade print yet,
     so there is no reference price to mark against. *)
  let t =
    Pnl.apply_fill
      t
      (fill ~id:1 ~price_cents:15000 ~size:100 ~aggressor_side:Side.Buy ())
  in
  show t Harness.alice;
  [%expect
    {|
    Alice:
      AAPL: inventory=100 average_entry=$150.00 reference=- realized=$0.00 unrealized=$0.00
      TOTAL: realized=$0.00 unrealized=$0.00
    |}];
  show t Harness.bob;
  [%expect
    {|
    Bob:
      AAPL: inventory=-100 average_entry=$150.00 reference=- realized=$0.00 unrealized=$0.00
      TOTAL: realized=$0.00 unrealized=$0.00
    |}]
;;

let%expect_test "buy then partial sell: realized on the closed portion, \
                 unrealized on the rest"
  =
  let t = Pnl.empty in
  (* Alice buys 100 @ $150.00, then sells 40 @ $155.00 (+$5.00 x 40
     realized), leaving 60 long @ $150.00. A final print at $155.00 marks the
     rest. *)
  let t =
    Pnl.apply_fill
      t
      (fill ~id:1 ~price_cents:15000 ~size:100 ~aggressor_side:Side.Buy ())
  in
  let t =
    Pnl.apply_fill
      t
      (fill ~id:2 ~price_cents:15500 ~size:40 ~aggressor_side:Side.Sell ())
  in
  let t =
    Pnl.apply_trade_report t (trade_print ~price_cents:15500 ~size:10)
  in
  show t Harness.alice;
  [%expect
    {|
    Alice:
      AAPL: inventory=60 average_entry=$150.00 reference=$155.00 realized=$200.00 unrealized=$300.00
      TOTAL: realized=$200.00 unrealized=$300.00
    |}]
;;

let%expect_test "average entry price blends multiple buys" =
  let t = Pnl.empty in
  (* Alice buys 100 @ $150.00 and 100 @ $160.00 -> avg $155.00 on 200 shares.
     A print at $160.00 marks the open position up $5.00/share. *)
  let t =
    Pnl.apply_fill
      t
      (fill ~id:1 ~price_cents:15000 ~size:100 ~aggressor_side:Side.Buy ())
  in
  let t =
    Pnl.apply_fill
      t
      (fill ~id:2 ~price_cents:16000 ~size:100 ~aggressor_side:Side.Buy ())
  in
  let t =
    Pnl.apply_trade_report t (trade_print ~price_cents:16000 ~size:10)
  in
  show t Harness.alice;
  [%expect
    {|
    Alice:
      AAPL: inventory=200 average_entry=$155.00 reference=$160.00 realized=$0.00 unrealized=$1000.00
      TOTAL: realized=$0.00 unrealized=$1000.00
    |}]
;;

let%expect_test "trade print refreshes reference price for unrealized P&L" =
  let t = Pnl.empty in
  let t =
    Pnl.apply_fill
      t
      (fill ~id:1 ~price_cents:15000 ~size:100 ~aggressor_side:Side.Buy ())
  in
  (* A public print at $153.00 marks Alice's long up (+$3.00 x 100) and Bob's
     short down (-$3.00 x 100). *)
  let t =
    Pnl.apply_trade_report t (trade_print ~price_cents:15300 ~size:10)
  in
  show t Harness.alice;
  [%expect
    {|
    Alice:
      AAPL: inventory=100 average_entry=$150.00 reference=$153.00 realized=$0.00 unrealized=$300.00
      TOTAL: realized=$0.00 unrealized=$300.00
    |}];
  show t Harness.bob;
  [%expect
    {|
    Bob:
      AAPL: inventory=-100 average_entry=$150.00 reference=$153.00 realized=$0.00 unrealized=-$300.00
      TOTAL: realized=$0.00 unrealized=-$300.00
    |}]
;;

let%expect_test "sell more than held: position flips from long to short" =
  let t = Pnl.empty in
  (* Alice buys 100 @ $150.00, then sells 150 @ $155.00: closes 100 (+$5.00 x
     100 realized) and opens a 50-share short @ $155.00. *)
  let t =
    Pnl.apply_fill
      t
      (fill ~id:1 ~price_cents:15000 ~size:100 ~aggressor_side:Side.Buy ())
  in
  let t =
    Pnl.apply_fill
      t
      (fill ~id:2 ~price_cents:15500 ~size:150 ~aggressor_side:Side.Sell ())
  in
  let t =
    Pnl.apply_trade_report t (trade_print ~price_cents:15500 ~size:10)
  in
  show t Harness.alice;
  [%expect
    {|
    Alice:
      AAPL: inventory=-50 average_entry=$155.00 reference=$155.00 realized=$500.00 unrealized=$0.00
      TOTAL: realized=$500.00 unrealized=$0.00
    |}]
;;
