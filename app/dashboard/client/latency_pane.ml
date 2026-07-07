open! Core
open Bonsai_web
module Histogram = Jsip_types.Stats_snapshot.Latency_histogram

(** A horizontal bar chart of one latency histogram's per-bucket counts,
    labelled by the shared bucket labels. Reused for both submit and cancel
    latency — the tail buckets filling up is the "slowest requests got
    slower" signal. Bar width is relative to the busiest bucket in this
    snapshot. *)
let view ~title ~labels ~(histogram : Histogram.t) =
  let counts = histogram.counts in
  let max_count = Array.fold counts ~init:1 ~f:Int.max in
  let row_style =
    Vdom.Attr.create
      "style"
      "display: flex; align-items: center; gap: 8px; margin: 3px 0;"
  in
  let label_style =
    Vdom.Attr.create
      "style"
      [%string
        "flex: 0 0 88px; color: %{Styles.text_muted}; font-size: 11px;"]
  in
  let count_style =
    Vdom.Attr.create
      "style"
      [%string
        "flex: 0 0 40px; text-align: right; color: %{Styles.text_primary}; \
         font-variant-numeric: tabular-nums;"]
  in
  let row i label =
    let count = if i < Array.length counts then counts.(i) else 0 in
    let width_pct = count * 100 / max_count in
    let fill =
      Vdom.Attr.create
        "style"
        [%string
          "background: %{Styles.bar_fill}; height: 100%; border-radius: \
           3px; width: %{width_pct#Int}%;"]
    in
    {%html|
      <div %{row_style}>
        <span %{label_style}>#{label}</span>
        <div %{Styles.bar_track}><div %{fill}></div></div>
        <span %{count_style}>%{count#Int}</span>
      </div>
    |}
  in
  let rows = List.mapi labels ~f:row in
  {%html|
    <div %{Styles.panel}>
      <div %{Styles.panel_heading}>#{title}</div>
      <div>*{rows}</div>
      <div %{Styles.muted}>%{histogram.sample_count#Int} measurements</div>
    </div>
  |}
;;
