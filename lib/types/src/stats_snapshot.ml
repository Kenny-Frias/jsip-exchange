open! Core

module Latency_histogram = struct
  type t =
    { sample_count : int
    ; counts : int array
    }
  [@@deriving sexp, bin_io]

  let bucket_upper_bounds =
    [| Time_ns.Span.of_us 1.
     ; Time_ns.Span.of_us 10.
     ; Time_ns.Span.of_us 100.
     ; Time_ns.Span.of_ms 1.
     ; Time_ns.Span.of_ms 10.
     ; Time_ns.Span.of_ms 100.
    |]
  ;;

  (* One bucket per bound, plus a final overflow bucket for samples at or
     above the last bound. *)
  let num_buckets = Array.length bucket_upper_bounds + 1
  let empty = { sample_count = 0; counts = Array.create ~len:num_buckets 0 }

  (* The bucket a sample falls in: the first bound it is strictly below, or the
     overflow bucket if it is at or above every bound. Bounds are ascending, so
     the first match is the tightest. *)
  let bucket_of sample =
    match
      Array.findi bucket_upper_bounds ~f:(fun _ bound ->
        Time_ns.Span.( < ) sample bound)
    with
    | Some (i, _) -> i
    | None -> num_buckets - 1
  ;;

  let of_samples samples =
    let counts = Array.create ~len:num_buckets 0 in
    List.iter samples ~f:(fun sample ->
      let i = bucket_of sample in
      counts.(i) <- counts.(i) + 1);
    { sample_count = List.length samples; counts }
  ;;
end

module Participant_activity = struct
  type t =
    { participant : Participant.t
    ; orders_per_second : float
    ; active_resting_orders : int
    }
  [@@deriving sexp, bin_io]
end

type t =
  { captured_at : Time_ns.t
  ; live_words : int
  ; submit_latency : Latency_histogram.t
  ; cancel_latency : Latency_histogram.t
  ; per_participant : Participant_activity.t list
  }
[@@deriving sexp, bin_io]
