open! Core
open Jsip_types

(** Pure, view-agnostic reductions over a rolling window of
    {!Jsip_types.Stats_snapshot.t}.

    This is the model layer for the dashboard: given the window of snapshots
    the client last polled (oldest first), it answers the questions each pane
    needs to render — nothing more. It is deliberately Bonsai-free and
    depends only on [core] and [jsip_types], so it is trivially testable and
    the client can render {e only} what these functions return. The panes in
    [app/dashboard/client] call into here and turn the results into
    {!Virtual_dom} nodes.

    A "window" is the [Stats_snapshot.t list] produced by
    [Jsip_gateway.Rpc_protocol.stats_feed_rpc], ordered oldest-first. *)

(** The most recent snapshot in the window, or [None] if the window is empty.
    This is the snapshot every "current value" pane reads from. *)
val latest : Stats_snapshot.t list -> Stats_snapshot.t option

(** Live OCaml heap size ([live_words]) for each snapshot, oldest first — the
    y-values of the memory-over-time sparkline. The result has one entry per
    snapshot, so its length matches the window and [[]] yields [[]]. *)
val memory_series : Stats_snapshot.t list -> int list

(** Human-readable labels for the latency-histogram bars, aligned one-to-one
    with {!Stats_snapshot.Latency_histogram.bucket_upper_bounds}: there are
    seven of them (six log-scale bounds plus the overflow bucket), so
    [label.(i)] names the bar drawn from [counts.(i)]. Ordered ascending,
    from ["<1us"] to [">=100ms"]. *)
val latency_bucket_labels : string list

(** The latest snapshot's {!Stats_snapshot.Participant_activity.t} rows,
    sorted by {!Jsip_types.Participant.compare} on the [participant] field so
    the table is stable across renders. Empty when the window is empty. *)
val participant_rows
  :  Stats_snapshot.t list
  -> Stats_snapshot.Participant_activity.t list

(** Submit-latency histograms across the {e whole} window summed together
    (per-bucket counts and total [sample_count]), so the pane shows a rolling
    ~60s distribution that keeps growing as snapshots arrive, rather than
    only the most recent one-second bucket. *)
val rolling_submit_latency
  :  Stats_snapshot.t list
  -> Stats_snapshot.Latency_histogram.t

(** As {!rolling_submit_latency}, for cancels. *)
val rolling_cancel_latency
  :  Stats_snapshot.t list
  -> Stats_snapshot.Latency_histogram.t
