open! Core
open Bonsai_web

(* OCaml heap words are 8 bytes each on a 64-bit machine, so this is how many
   megabytes a [live_words] count represents. *)
let bytes_per_word = 8

let mib_of_words words =
  Float.of_int (words * bytes_per_word) /. 1024. /. 1024.
;;

let mib_string words =
  Float.to_string_hum ~decimals:1 ~strip_zero:false (mib_of_words words)
;;

(** Process-memory pane: the exchange's current OCaml-heap size, plus a bar
    sparkline of [live_words] across the rolling window (one bar per ~1s
    snapshot, oldest → newest). Bars are scaled to the window's own peak, so
    the {e shape} — flat vs. linear vs. exponential growth — is what reads,
    which is what distinguishes a leaking bot from a healthy one. *)
let view ~series ~current =
  let max_words = List.fold series ~init:1 ~f:Int.max in
  let bar words =
    let height_pct = words * 100 / max_words in
    let style =
      Vdom.Attr.create
        "style"
        [%string
          "flex: 1 1 0; min-width: 2px; align-self: flex-end; \
           border-radius: 1px; background: %{Styles.bar_fill}; height: \
           %{height_pct#Int}%;"]
    in
    {%html|<div %{style}></div>|}
  in
  let caption_style =
    Vdom.Attr.create
      "style"
      [%string
        "display: flex; justify-content: space-between; font-size: 10px; \
         color: %{Styles.text_muted}; margin-top: 8px;"]
  in
  let chart_style =
    Vdom.Attr.create
      "style"
      "display: flex; align-items: flex-end; gap: 1px; height: 72px; \
       margin-top: 2px;"
  in
  let bars = List.map series ~f:bar in
  {%html|
    <div %{Styles.panel}>
      <div %{Styles.panel_heading}>Process memory · OCaml heap</div>
      <div %{Styles.metric_value}>#{mib_string current} MiB</div>
      <div %{Styles.muted}>
        #{Int.to_string_hum ~delimiter:',' current} live words × 8 B
      </div>
      <div %{caption_style}>
        <span>live words · one bar / second</span>
        <span>peak #{mib_string max_words} MiB</span>
      </div>
      <div %{chart_style}>*{bars}</div>
      <div %{caption_style}>
        <span>~60s ago</span>
        <span>now</span>
      </div>
    </div>
  |}
;;
