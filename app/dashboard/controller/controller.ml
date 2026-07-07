open! Core
open Jsip_types

let latest snapshots = List.last snapshots

let memory_series snapshots =
  List.map snapshots ~f:(fun s -> s.Stats_snapshot.live_words)
;;

(* One label per histogram bar, aligned with
   {!Stats_snapshot.Latency_histogram.bucket_upper_bounds}: the six log-scale
   bounds name the bar of samples below them, and the final label is the
   overflow bucket for samples at or above the last bound. *)
let latency_bucket_labels =
  [ "<1us"
  ; "1-10us"
  ; "10-100us"
  ; "100us-1ms"
  ; "1-10ms"
  ; "10-100ms"
  ; ">=100ms"
  ]
;;

let participant_rows snapshots =
  match latest snapshots with
  | None -> []
  | Some s ->
    List.sort s.Stats_snapshot.per_participant ~compare:(fun a b ->
      Participant.compare
        a.Stats_snapshot.Participant_activity.participant
        b.Stats_snapshot.Participant_activity.participant)
;;

let num_latency_buckets =
  Array.length Stats_snapshot.Latency_histogram.bucket_upper_bounds + 1
;;

(* Sum a window's histograms element-wise, so a pane can show the rolling
   distribution over the whole window (~60s) rather than only the last
   one-second snapshot. *)
let sum_histograms histograms =
  let counts = Array.create ~len:num_latency_buckets 0 in
  let sample_count =
    List.fold
      histograms
      ~init:0
      ~f:(fun total (h : Stats_snapshot.Latency_histogram.t) ->
        Array.iteri h.counts ~f:(fun i c -> counts.(i) <- counts.(i) + c);
        total + h.sample_count)
  in
  { Stats_snapshot.Latency_histogram.sample_count; counts }
;;

let rolling_submit_latency snapshots =
  sum_histograms
    (List.map snapshots ~f:(fun (s : Stats_snapshot.t) -> s.submit_latency))
;;

let rolling_cancel_latency snapshots =
  sum_histograms
    (List.map snapshots ~f:(fun (s : Stats_snapshot.t) -> s.cancel_latency))
;;
