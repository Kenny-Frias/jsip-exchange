open! Core
open! Async
open Jsip_types

type t =
  { mutable submit_latencies : Time_ns.Span.t list
  ; mutable cancel_latencies : Time_ns.Span.t list
  ; submit_counts : int Participant.Table.t
  ; subscribers : Stats_snapshot.t Pipe.Writer.t Bag.t
  ; resting_orders : unit -> (Participant.t * int) list
  ; all_participants : unit -> Participant.t list
  }

let create ~resting_orders ~all_participants =
  { submit_latencies = []
  ; cancel_latencies = []
  ; submit_counts = Participant.Table.create ()
  ; subscribers = Bag.create ()
  ; resting_orders
  ; all_participants
  }
;;

let record_submit t ~participant ~latency =
  t.submit_latencies <- latency :: t.submit_latencies;
  Hashtbl.update t.submit_counts participant ~f:(function
    | None -> 1
    | Some n -> n + 1)
;;

let record_cancel t ~latency =
  t.cancel_latencies <- latency :: t.cancel_latencies
;;

let snapshot_and_reset t ~window =
  let window_seconds = Time_ns.Span.to_sec window in
  let resting =
    Hashtbl.of_alist_exn (module Participant) (t.resting_orders ())
  in
  (* Every logged-in participant appears, even one that neither submitted
     this window nor holds resting orders (e.g. a pure market-data consumer)
     — so the dashboard lists the whole connected roster, not just active
     traders. *)
  let per_participant =
    Hashtbl.keys t.submit_counts
    @ Hashtbl.keys resting
    @ t.all_participants ()
    |> List.dedup_and_sort ~compare:Participant.compare
    |> List.map ~f:(fun participant ->
      let submits =
        Option.value (Hashtbl.find t.submit_counts participant) ~default:0
      in
      { Stats_snapshot.Participant_activity.participant
      ; orders_per_second = Float.of_int submits /. window_seconds
      ; active_resting_orders =
          Option.value (Hashtbl.find resting participant) ~default:0
      })
  in
  let snapshot =
    { Stats_snapshot.captured_at = Time_ns.now ()
    ; live_words = (Gc.stat ()).live_words
    ; submit_latency =
        Stats_snapshot.Latency_histogram.of_samples t.submit_latencies
    ; cancel_latency =
        Stats_snapshot.Latency_histogram.of_samples t.cancel_latencies
    ; per_participant
    }
  in
  t.submit_latencies <- [];
  t.cancel_latencies <- [];
  Hashtbl.clear t.submit_counts;
  snapshot
;;

let subscribe t =
  let reader, writer = Pipe.create () in
  let elt = Bag.add t.subscribers writer in
  don't_wait_for
    (let%map () = Pipe.closed writer in
     Bag.remove t.subscribers elt);
  reader
;;

let start_publishing t ~interval =
  Clock_ns.every interval (fun () ->
    let snapshot = snapshot_and_reset t ~window:interval in
    Bag.iter t.subscribers ~f:(fun writer ->
      Pipe.write_without_pushback_if_open writer snapshot))
;;

module For_testing = struct
  let snapshot_and_reset = snapshot_and_reset
end
