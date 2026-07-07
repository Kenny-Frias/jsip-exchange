# Piece 1 — Exchange-side instrumentation (plan)

## Context

The dashboard (Piece 2) needs per-second diagnostics from a *running*
exchange. Some of that data can only be measured *inside* the exchange
process — the OCaml heap (`Gc.stat`) and the time each order spends between
"client submitted it" and "the matching engine handled it". So Piece 1 adds
the measurement plus a **new streaming RPC** that emits one snapshot per
second. Piece 2 then consumes it.

Required panes (from exercise 2a): process memory (`live_words`), submit
latency, cancel latency. Chosen extra: **per-participant order rate**.

Constraint (from 2b): this is a *new* RPC. Do **not** piggyback metrics onto
`Exchange_event`/the audit log — that log records exchange events, not
infrastructure metrics.

## Design decisions

- **Server computes the percentiles.** The snapshot carries pre-computed
  `p50/p90/p99` (+ count) per 1s window, not raw samples. Keeps the wire
  small and the client dumb. (Alternative — stream raw samples, client
  computes — rejected: larger payloads, and it pushes stats work into
  `js_of_ocaml`.)
- **Latency = enqueue → handled.** Both submit and cancel already flow
  through the single `Engine_command` pipe, so we timestamp a command when
  it's enqueued and measure elapsed right after `Matching_engine.submit`/
  `cancel` returns. This naturally captures queueing delay (the
  "matching-engine busyness" signal) as well as match time.
- **Transport = `Pipe_rpc`.** Exchange → dashboard-*server* is server-to-
  server, so a push pipe is fine here (the browser-polling concern from the
  bonsai-web skill applies only to the dashboard-server → browser hop, which
  is Piece 2).

## Files

**New**
- `lib/types/src/stats_snapshot.ml` / `.mli` — the wire record
  `Stats_snapshot.t` and a `Latency_summary.t` (pure data + a percentile
  smart-constructor). Register in `lib/types/src/jsip_types.ml`.
- `lib/gateway/src/stats_collector.ml` / `.mli` — a mutable per-window
  accumulator: records latency samples (submit/cancel) and per-participant
  submit counts; builds a `Stats_snapshot.t` and resets the window.

**Modified**
- `lib/gateway/src/rpc_protocol.ml` / `.mli` — add `stats_feed_rpc`
  (`Pipe_rpc`, `bin_query:Unit`, `bin_response:Stats_snapshot.bin_t`).
- `lib/gateway/src/exchange_server.ml`:
  - command pipe carries `Time_ns.t * Engine_command.t` (timestamp at
    `handle_command`; **server-internal, no wire/shape impact**).
  - `start_matching_loop` records elapsed into the collector, bucketed by
    `Submit` vs `Cancel`, and bumps the participant counter on `Submit`.
  - `Clock_ns.every (Time_ns.Span.of_sec 1.)` builds a snapshot from the
    collector, publishes it to subscribers, and resets the window.
  - implement `stats_feed_rpc` (hand each subscriber a reader fed by the
    per-second publish; mirror `Dispatcher.subscribe_audit`).
- `lib/gateway/test/test_rpc_shapes.ml` — add a `stats-feed` shape block
  (`dune promote`).

## Data shapes

```ocaml
(* lib/types/src/stats_snapshot.ml *)
module Latency_summary : sig
  type t =
    { sample_count : int
    ; p50 : Time_ns.Span.t
    ; p90 : Time_ns.Span.t
    ; p99 : Time_ns.Span.t
    }
  [@@deriving sexp, bin_io]

  val empty : t                              (* zero-sample window *)
  val of_samples : Time_ns.Span.t list -> t  (* percentile computation *)
end

type t =
  { captured_at : Time_ns.t
  ; live_words : int                                  (* Gc.stat live_words *)
  ; submit_latency : Latency_summary.t
  ; cancel_latency : Latency_summary.t
  ; order_rate_per_participant : (Participant.t * float) list  (* orders/sec *)
  }
[@@deriving sexp, bin_io]
```

## Measurement points (concrete)

| Metric | Where |
|---|---|
| submit / cancel latency | timestamp in `handle_command`; elapsed after `Matching_engine.submit`/`cancel` in `start_matching_loop` |
| per-participant rate | count `Submit` commands per participant in the window; rate = count / window_seconds |
| `live_words` | `Gc.stat ()` inside the 1 Hz publish |

## Verification

- `dune build` + `dune runtest`; promote the new `stats-feed` shape block.
- Unit-test the collector: feed known spans → assert `p50/p90/p99` and rates.
- Manual: run the exchange, subscribe to `stats_feed` from a throwaway client
  (or extend the monitor), run a bot, and watch `live_words` and latency move.

## Human contribution

The percentile computation (`Latency_summary.of_samples`) is the one real
algorithm here — nearest-rank vs interpolation, and how to treat an empty
window. That's yours to write; the rest is plumbing.
