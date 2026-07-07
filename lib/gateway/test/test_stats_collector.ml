open! Core
open Jsip_types
open Jsip_gateway
module Histogram = Stats_snapshot.Latency_histogram

let alice = Participant.of_string "Alice"
let bob = Participant.of_string "Bob"
let charlie = Participant.of_string "Charlie"

let%expect_test "collector: latency histograms + per-participant activity, \
                 then reset"
  =
  (* Alice has 2 orders resting, Charlie 5 (and Charlie never submits this
     window), and Dave is logged in but neither submits nor rests —
     exercising the union of submitted, resting, and merely-connected
     participants. *)
  let t =
    Stats_collector.create
      ~resting_orders:(fun () -> [ alice, 2; charlie, 5 ])
      ~all_participants:(fun () -> [ Participant.of_string "Dave" ])
  in
  (* Three Alice submits (buckets 1, 2, 4), one Bob submit (bucket 1). *)
  Stats_collector.record_submit
    t
    ~participant:alice
    ~latency:(Time_ns.Span.of_us 5.);
  Stats_collector.record_submit
    t
    ~participant:alice
    ~latency:(Time_ns.Span.of_us 50.);
  Stats_collector.record_submit
    t
    ~participant:alice
    ~latency:(Time_ns.Span.of_ms 5.);
  Stats_collector.record_submit
    t
    ~participant:bob
    ~latency:(Time_ns.Span.of_us 5.);
  Stats_collector.record_cancel t ~latency:(Time_ns.Span.of_ms 50.);
  let ({ submit_latency; cancel_latency; per_participant; _ }
        : Stats_snapshot.t)
    =
    Stats_collector.For_testing.snapshot_and_reset
      t
      ~window:(Time_ns.Span.of_sec 1.)
  in
  print_s [%sexp (submit_latency : Histogram.t)];
  [%expect {| ((sample_count 4) (counts (0 2 1 0 1 0 0))) |}];
  print_s [%sexp (cancel_latency : Histogram.t)];
  [%expect {| ((sample_count 1) (counts (0 0 0 0 0 1 0))) |}];
  (* Alice: 3 submits/s + 2 resting; Bob: 1/s + 0 resting; Charlie: 0/s + 5
     resting (resting-only participants still appear). *)
  print_s
    [%sexp (per_participant : Stats_snapshot.Participant_activity.t list)];
  [%expect
    {|
    (((participant Alice) (orders_per_second 3) (active_resting_orders 2))
     ((participant Bob) (orders_per_second 1) (active_resting_orders 0))
     ((participant Charlie) (orders_per_second 0) (active_resting_orders 5))
     ((participant Dave) (orders_per_second 0) (active_resting_orders 0)))
    |}];
  (* The window was reset, so a fresh snapshot is empty. *)
  let (snap2 : Stats_snapshot.t) =
    Stats_collector.For_testing.snapshot_and_reset
      t
      ~window:(Time_ns.Span.of_sec 1.)
  in
  print_s [%sexp (snap2.submit_latency : Histogram.t)];
  [%expect {| ((sample_count 0) (counts (0 0 0 0 0 0 0))) |}]
;;
