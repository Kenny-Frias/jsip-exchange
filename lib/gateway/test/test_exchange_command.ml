open! Core
open Jsip_types
open Jsip_gateway

let print_parse line =
  match Exchange_command.parse line with
  | Error msg ->
    let msg_str = Error.to_string_hum msg in
    print_endline [%string "Error: %{msg_str}"]
  | Ok result ->
    (match result with
     | Subscribe sym -> print_endline [%string "SUBSCRIBE %{sym#Symbol}"]
     | Book sym -> print_endline [%string "BOOK %{sym#Symbol}"]
     | Submit order_req ->
       print_endline [%string "%{order_req#Order.Request}"]
     | Cancel id -> print_endline [%string "CANCEL %{id#Client_order_id}"])
;;

(* --- Successful parsing --- *)

let%expect_test "parse: basic buy" =
  print_parse "BUY 1 AAPL 100 150.25";
  [%expect
    {| BUY 1 AAPL 100@$150.25 DAY as anonymous |}]
;;

let%expect_test "parse: basic book" =
  print_parse "BOOK AAPL";
  [%expect {| BOOK AAPL |}]
;;

let%expect_test "parse: basic subscribe" =
  print_parse "SUBSCRIBE AAPL";
  [%expect {| SUBSCRIBE AAPL |}]
;;

let%expect_test "parse: basic sell" =
  print_parse "SELL 2 TSLA 50 200.00";
  [%expect
    {| SELL 2 TSLA 50@$200.00 DAY as anonymous |}]
;;

let%expect_test "parse: case insensitive side" =
  print_parse "buy 1 AAPL 100 150.00";
  print_parse "Buy 2 AAPL 100 150.00";
  [%expect
    {|
    BUY 1 AAPL 100@$150.00 DAY as anonymous
    BUY 2 AAPL 100@$150.00 DAY as anonymous
    |}]
;;

let%expect_test "parse: with IOC time-in-force" =
  print_parse "BUY 1 AAPL 100 150.00 IOC";
  [%expect {| BUY 1 AAPL 100@$150.00 IOC as anonymous |}]
;;

let%expect_test "parse: with explicit DAY" =
  print_parse "SELL 1 AAPL 200 151.00 DAY";
  [%expect {| SELL 1 AAPL 200@$151.00 DAY as anonymous |}]
;;

let%expect_test "parse: with participant" =
  print_parse "BUY 1 AAPL 100 150.00 as Alice";
  [%expect {| BUY 1 AAPL 100@$150.00 DAY as Alice |}]
;;

let%expect_test "parse: with TIF and participant" =
  print_parse "SELL 1 GOOG 75 2800.50 IOC as Bob";
  [%expect {| SELL 1 GOOG 75@$2800.50 IOC as Bob |}]
;;

let%expect_test "parse: symbol is uppercased" =
  print_parse "BUY 1 aapl 100 150.00";
  [%expect
    {| BUY 1 aapl 100@$150.00 DAY as anonymous |}]
;;

let%expect_test "parse: extra whitespace is ignored" =
  print_parse "  BUY   1   AAPL   100   150.00  ";
  [%expect
    {| BUY 1 AAPL 100@$150.00 DAY as anonymous |}]
;;

let%expect_test "parse: price with dollar sign" =
  print_parse "BUY 1 AAPL 100 $150.25";
  [%expect
    {| BUY 1 AAPL 100@$150.25 DAY as anonymous |}]
;;

(* --- Parse errors --- *)

let%expect_test "parse error: empty string" =
  print_parse "";
  print_parse "   ";
  [%expect {|
    Error: empty command
    Error: empty command
    |}]
;;

let%expect_test "parse error: unknown command" =
  print_parse "HOLD AAPL 100 150.00";
  [%expect
    {| Error: unknown command: HOLD (expected BUY or SELL or BOOK or SUBSCRIBE or CANCEL) |}]
;;

let%expect_test "parse error: missing fields" =
  print_parse "BUY AAPL";
  print_parse "BUY";
  [%expect
    {|
    Error: expected: BUY|SELL <client_order_id> <symbol> <size> <price> [DAY|IOC] [as <name>]
    Error: expected: BUY|SELL <client_order_id> <symbol> <size> <price> [DAY|IOC] [as <name>]
    |}]
;;

let%expect_test "parse error: invalid size" =
  print_parse "BUY 1 AAPL abc 150.00";
  print_parse "BUY 1 AAPL 0 150.00";
  print_parse "BUY 1 AAPL -5 150.00";
  [%expect
    {|
    Error: invalid size: abc
    Error: size must be positive
    Error: size must be positive
    |}]
;;

let%expect_test "parse error: invalid price" =
  print_parse "BUY 1 AAPL 100 xyz";
  [%expect
    {| Error: (Invalid_argument "Float.of_string xyz") |}]
;;

let%expect_test "parse error: unknown time-in-force" =
  print_parse "BUY 1 AAPL 100 150.00 QQQ";
  [%expect {| Error: ("Time_in_force.of_string: invalid string" (value QQQ)) |}]
;;

(* --- parse_command_with_default_participant --- *)
let print_participant ~default_participant line =
  match Exchange_command.parse line ~default_participant with
  | Error msg ->
    let msg_str = Error.to_string_hum msg in
    print_endline [%string "Error: %{msg_str}"]
  | Ok (Submit req) ->
    print_endline [%string "participant=%{req.participant#Participant}"]
  | Ok (Book _ | Subscribe _ | Cancel _) ->
    print_endline "Error: Expected a Submit command"
;;

let%expect_test "default participant: used when none specified" =
  let default = Participant.of_string "DefaultTrader" in
  print_participant ~default_participant:default "BUY 1 AAPL 100 150.00";
  [%expect
    {| participant=DefaultTrader |}]
;;

let%expect_test "default participant: overridden by explicit 'as'" =
  let default = Participant.of_string "DefaultTrader" in
  print_participant
    ~default_participant:default
    "BUY 1 AAPL 100 150.00 as Alice";
  [%expect {| participant=Alice |}]
;;

(* --- CANCEL parsing --- *)

let%expect_test "parse: cancel with valid id" =
  print_parse "CANCEL 42";
  [%expect {| CANCEL 42 |}]
;;

let%expect_test "parse: cancel rejects bad or missing arguments" =
  print_parse "CANCEL";
  print_parse "CANCEL not-a-number";
  print_parse "CANCEL 42 extra";
  [%expect
    {|
    Error: expected: CANCEL <client_order_id>
    Error: (Failure int_of_string)
    Error: expected: CANCEL <client_order_id>
    |}]
;;
