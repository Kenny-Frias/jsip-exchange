open! Core
open Jsip_types
module Histogram = Stats_snapshot.Latency_histogram

let show samples =
  print_s [%sexp (Histogram.of_samples samples : Histogram.t)]
;;

let%expect_test "empty window -> all-zero counts" =
  show [];
  [%expect {| ((sample_count 0) (counts (0 0 0 0 0 0 0))) |}]
;;

let%expect_test "one sample per log bucket, including overflow" =
  show
    [ Time_ns.Span.of_ns 500. (* 0.5us -> bucket 0 *)
    ; Time_ns.Span.of_us 5. (* -> bucket 1 *)
    ; Time_ns.Span.of_us 50. (* -> bucket 2 *)
    ; Time_ns.Span.of_us 500. (* -> bucket 3 *)
    ; Time_ns.Span.of_ms 5. (* -> bucket 4 *)
    ; Time_ns.Span.of_ms 50. (* -> bucket 5 *)
    ; Time_ns.Span.of_ms 500. (* -> overflow bucket 6 *)
    ];
  [%expect {| ((sample_count 7) (counts (1 1 1 1 1 1 1))) |}]
;;

let%expect_test "a value exactly on a bound falls in the next bucket" =
  (* [< bound] is strict, so exactly 1us is not in bucket 0. *)
  show [ Time_ns.Span.of_us 1.; Time_ns.Span.of_us 1. ];
  [%expect {| ((sample_count 2) (counts (0 2 0 0 0 0 0))) |}]
;;
