open! Core
open Jsip_types
module Snapshot = Stats_snapshot
module Activity = Stats_snapshot.Participant_activity

let activity name ~orders_per_second ~active_resting_orders =
  { Activity.participant = Participant.of_string name
  ; orders_per_second
  ; active_resting_orders
  }
;;

let snapshot ~live_words ~per_participant =
  { Snapshot.captured_at = Time_ns.epoch
  ; live_words
  ; submit_latency = Snapshot.Latency_histogram.empty
  ; cancel_latency = Snapshot.Latency_histogram.empty
  ; per_participant
  }
;;

let hist counts =
  { Snapshot.Latency_histogram.sample_count =
      Array.fold counts ~init:0 ~f:( + )
  ; counts
  }
;;

(* A three-snapshot window, oldest first. The latest snapshot lists its
   participants out of order so [participant_rows] has something to sort. *)
let window =
  [ snapshot ~live_words:1000 ~per_participant:[]
  ; snapshot
      ~live_words:1500
      ~per_participant:
        [ activity "zoe" ~orders_per_second:3.0 ~active_resting_orders:2
        ; activity "amy" ~orders_per_second:1.5 ~active_resting_orders:9
        ]
  ; snapshot
      ~live_words:1200
      ~per_participant:
        [ activity "bob" ~orders_per_second:2.0 ~active_resting_orders:4
        ; activity "amy" ~orders_per_second:0.5 ~active_resting_orders:1
        ]
  ]
;;

let%expect_test "memory_series is live_words per snapshot, oldest first" =
  print_s [%sexp (Controller.memory_series window : int list)];
  [%expect {| (1000 1500 1200) |}];
  print_s [%sexp (Controller.memory_series [] : int list)];
  [%expect {| () |}]
;;

let%expect_test "participant_rows: latest snapshot, sorted by participant" =
  print_s [%sexp (Controller.participant_rows window : Activity.t list)];
  [%expect
    {|
    (((participant amy) (orders_per_second 0.5) (active_resting_orders 1))
     ((participant bob) (orders_per_second 2) (active_resting_orders 4)))
    |}];
  (* Empty window -> no rows. *)
  print_s [%sexp (Controller.participant_rows [] : Activity.t list)];
  [%expect {| () |}]
;;

let%expect_test "one latency label per histogram bucket" =
  let n_labels = List.length Controller.latency_bucket_labels in
  let n_buckets =
    Array.length Snapshot.Latency_histogram.bucket_upper_bounds + 1
  in
  print_s
    [%message
      (n_labels : int) (n_buckets : int) (n_labels = n_buckets : bool)];
  [%expect {| ((n_labels 7) (n_buckets 7) ("n_labels = n_buckets" true)) |}]
;;

let%expect_test "rolling_submit_latency sums the window's histograms" =
  let w =
    [ { (snapshot ~live_words:1 ~per_participant:[]) with
        submit_latency = hist [| 1; 0; 2; 0; 0; 0; 0 |]
      }
    ; { (snapshot ~live_words:1 ~per_participant:[]) with
        submit_latency = hist [| 0; 3; 1; 0; 0; 0; 5 |]
      }
    ]
  in
  print_s
    [%sexp
      (Controller.rolling_submit_latency w : Snapshot.Latency_histogram.t)];
  [%expect {| ((sample_count 12) (counts (1 3 3 0 0 0 5))) |}];
  (* Empty window -> all-zero counts. *)
  print_s
    [%sexp
      (Controller.rolling_submit_latency [] : Snapshot.Latency_histogram.t)];
  [%expect {| ((sample_count 0) (counts (0 0 0 0 0 0 0))) |}]
;;
