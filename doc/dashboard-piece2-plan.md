# Piece 2 — Dashboard (bonsai_web) — plan

## Context

Piece 1 streams `Stats_snapshot.t` once per second over `stats_feed_rpc`. Piece
2 is the `bonsai_web` dashboard that renders it. Required panes: process memory
(`live_words`, rolling ~60s), submit-latency histogram, cancel-latency
histogram. Chosen extra: **per-participant order rate + active-resting-order
count**. Verification is "run each pathological scenario with the dashboard
open and watch the panes move" — the exercise's whole point.

## Step 0 — finish the data (small Piece-1 addition)

The snapshot has order rate but not active-resting-order count. Add it now so
the dashboard is built once against the final shape:

- `Matching_engine.active_resting_orders_by_participant : t -> (Participant.t * int) list`
  — fold over every book's `orders_on_side` (both sides), tally by
  `Order.participant`.
- Fold the two per-participant metrics into one record so the pane has a
  single source: replace `order_rate_per_participant` with
  `per_participant : Participant_activity.t list`, where
  `Participant_activity.t = { participant; orders_per_second; active_resting_orders }`.
- `Stats_collector.create` gains `~resting_orders:(unit -> (Participant.t * int) list)`
  (a thunk the server closes over the engine); `snapshot_and_reset` calls it.
- Re-promote the collector + shape tests (the `stats-feed` digest moves — fine,
  it's a new, local RPC).

## Architecture — a relay server (browser can't reach the exchange's TCP RPC)

The browser speaks websocket, the exchange speaks Async-RPC-over-TCP, so a
native relay sits between them (this is the bonsai-web skill's worked example
layout). Three units under `app/dashboard/`:

- **`protocol/`** — `recent_samples_rpc` (plain `Rpc.Rpc`: query `unit` →
  response `Stats_snapshot.t list`, the rolling window). Reuses
  `jsip_types.Stats_snapshot`.
- **`server/`** (native binary) — (a) RPC *client* of the exchange: subscribe
  `stats_feed_rpc`, fold each snapshot into a bounded ~60-element ring buffer;
  (b) web server: `cohttp-async` serves `index.html` + the js_of_ocaml bundle,
  `async_rpc_websocket` serves `recent_samples_rpc` from the ring buffer.
- **`client/`** (js_of_ocaml) — the Bonsai app. Polls `recent_samples_rpc`,
  renders the panes.

Data flow: `exchange --stats_feed(pipe)--> dashboard server (ring buffer)
--recent_samples(poll/websocket)--> browser`.

## Client structure — steal app/monitor's split

- **`controller.ml` (pure, no Bonsai)** — folds the polled sample list into a
  rolling-window model and derives each pane's view-model (memory series,
  submit/cancel bucket totals, per-participant rows). Unit-tested without
  Bonsai. This is the part worth writing by hand.
- **Bonsai layer (`app.ml` / panes)** — `Rpc_effect.Rpc.poll recent_samples_rpc
  ~every:1s`, fold with `~on_response_received` into a `Bonsai.state_machine`,
  render panes with `ppx_html`. Rendering differs from the terminal monitor
  (HTML/CSS via `Vdom`), the state-machine split does not.

Bonsai rules I'll hold to (from app/monitor + the skill): cont / `local_ graph`
API; `Rpc_effect.Rpc.poll` **not** a pushed pipe; `let%arr` with destructuring;
`ppx_html` with `Vdom.Attr.create "style"` (no `ppx_css`); components exported
as `Module.view`/`Module.component`. I'll flag anything I'm unsure of against
app/monitor rather than invent it.

## Panes

| Pane | Source | Render |
|---|---|---|
| Process memory | `live_words` over the window | sparkline / line (last ~60s) |
| Submit latency | `submit_latency.counts` | bar chart over `bucket_upper_bounds` labels |
| Cancel latency | `cancel_latency.counts` | bar chart, same buckets |
| Per-participant | `per_participant` | table: name, orders/sec, resting count |

## Build harness (net-new for this repo)

- `client/dune`: `(modes js)` + `js_of_ocaml`, libs `bonsai bonsai.extra
  bonsai_web virtual_dom`, preprocess `ppx_jane bonsai.ppx_bonsai ppx_html
  js_of_ocaml-ppx`. Produces `main.bc.js`.
- `server/dune`: native executable, `cohttp-async async_rpc_websocket
  jsip_gateway jsip_dashboard_protocol`.
- Follow the bonsai-web skill's quick-start for the serving harness + index.html
  shell.

## Verification

- `dune build` (client compiles to JS, server + protocol build); `dune runtest`.
- Unit-test the pure `Controller` fold (rolling window + view-models).
- **Live:** run the exchange + a scenario (e.g. `Slow_consumer`, `Book_fill`) +
  the dashboard server, open the browser, and watch: memory line grows/flattens,
  latency histograms shift right under load, per-participant rows update.

## Human contribution

The pure `Controller` fold (rolling-window state + deriving the pane
view-models) is the testable heart and mirrors app/monitor's `controller.ml` —
a good piece for you to write.
