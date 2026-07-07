open! Core
open Bonsai_web
open Bonsai.Let_syntax
module Dashboard_rpcs = Jsip_dashboard_protocol.Dashboard_rpcs
module Stats_snapshot = Jsip_types.Stats_snapshot
module Controller = Jsip_dashboard_controller.Controller

let poll_every = Time_ns.Span.of_sec 1.

let title_style =
  Vdom.Attr.create
    "style"
    [%string
      "margin: 0 0 12px 0; font-size: 15px; font-weight: 600; color: \
       %{Styles.text_primary};"]
;;

(* Poll the relay server for the recent window once per second and render the
   panes from it. The server owns the rolling window (a ring buffer fed by
   the exchange's stats feed); the client just renders the latest poll —
   polling, not a pushed pipe, so a backgrounded tab simply stops asking. *)
let app (local_ graph) : Vdom.Node.t Bonsai.t =
  let window =
    Rpc_effect.Rpc.poll
      Dashboard_rpcs.recent_samples_rpc
      ~equal_query:[%equal: unit]
      ~every:(Bonsai.return poll_every)
      ~output_type:Last_ok_response
      (Bonsai.return ())
      graph
  in
  match%arr window with
  | None ->
    {%html|
      <div %{Styles.page}>
        <div %{Styles.muted}>Connecting to dashboard server…</div>
      </div>
    |}
  | Some [] ->
    {%html|
      <div %{Styles.page}>
        <div %{Styles.muted}>Waiting for the first snapshot…</div>
      </div>
    |}
  | Some window ->
    let series = Controller.memory_series window in
    let current =
      Option.value_map
        (Controller.latest window)
        ~default:0
        ~f:(fun (s : Stats_snapshot.t) -> s.live_words)
    in
    (* Rolling over the whole window (one snapshot ≈ one sample per second),
       so the histograms accumulate the last ~60 samples and keep updating. *)
    let submit_histogram = Controller.rolling_submit_latency window in
    let cancel_histogram = Controller.rolling_cancel_latency window in
    let rows = Controller.participant_rows window in
    let labels = Controller.latency_bucket_labels in
    {%html|
      <div %{Styles.page}>
        <div %{title_style}>JSIP Exchange Dashboard</div>
        <div %{Styles.grid}>
          %{Memory_pane.view ~series ~current}
          %{Latency_pane.view ~title:"Submit latency · last ~60 samples"
              ~labels ~histogram:submit_histogram}
          %{Latency_pane.view ~title:"Cancel latency · last ~60 samples"
              ~labels ~histogram:cancel_histogram}
          %{Participant_pane.view ~rows}
        </div>
      </div>
    |}
;;
