open! Core

(** A one-second snapshot of exchange-internal diagnostics, streamed to the
    dashboard via [Jsip_gateway.Rpc_protocol.stats_feed_rpc].

    Everything here is measured {e inside} the exchange process — the OCaml
    heap and the latency of order handling — so it cannot be observed from the
    outside. The dashboard folds a rolling window of these to draw its panes. *)

(** A latency distribution as per-bucket counts.

    The buckets are fixed, log-scale spans shared by client and server (see
    {!bucket_upper_bounds}) — latencies range over orders of magnitude, so
    log-scale bins keep every bar meaningful instead of dumping everything
    into one. Because the bounds are a shared constant, the wire carries only
    [counts]. *)
module Latency_histogram : sig
  type t =
    { sample_count : int
    ; counts : int array
      (** [Array.length bucket_upper_bounds + 1] entries. [counts.(i)] is the
          number of samples that fall in bucket [i] — i.e. below
          [bucket_upper_bounds.(i)] but at or above the previous bound. The
          final entry is the overflow bucket: samples at or above the last
          bound. *)
    }
  [@@deriving sexp, bin_io]

  (** Bucket upper bounds, ascending and log-scale (1us .. 100ms). The
      dashboard labels its bars from these. *)
  val bucket_upper_bounds : Time_ns.Span.t array

  (** A window with no samples: [sample_count = 0] and all-zero counts. *)
  val empty : t

  (** Bucket the samples from one window. Order-independent; [[]] yields
      {!empty}. *)
  val of_samples : Time_ns.Span.t list -> t
end

(** One participant's activity over the window: how fast they submitted, and
    how many orders they currently have resting. Together these separate a bot
    that churns orders (high rate, few resting) from one that piles them up
    (resting count climbs) — the signature of a few pathological bots. *)
module Participant_activity : sig
  type t =
    { participant : Participant.t
    ; orders_per_second : float
    ; active_resting_orders : int
    }
  [@@deriving sexp, bin_io]
end

type t =
  { captured_at : Time_ns.t
  ; live_words : int (** [Gc.stat ()] live words — OCaml heap in use now. *)
  ; submit_latency : Latency_histogram.t
  ; cancel_latency : Latency_histogram.t
  ; per_participant : Participant_activity.t list
  }
[@@deriving sexp, bin_io]
