open! Core
open Bonsai_web
module Activity = Jsip_types.Stats_snapshot.Participant_activity
module Participant = Jsip_types.Participant

(** Per-participant pane: a dense table of order rate and resting-order
    count. A row with a high rate but few resting orders is a churner; one
    whose resting count keeps climbing is piling orders on the book — the two
    shapes the encouraged-extra pane exists to tell apart. *)
let view ~(rows : Activity.t list) =
  let body =
    List.map rows ~f:(fun (r : Activity.t) ->
      let rate =
        Float.to_string_hum ~decimals:1 ~strip_zero:false r.orders_per_second
      in
      {%html|
        <tr>
          <td %{Styles.table_cell}>%{r.participant#Participant}</td>
          <td %{Styles.table_cell}>#{rate}</td>
          <td %{Styles.table_cell}>%{r.active_resting_orders#Int}</td>
        </tr>
      |})
  in
  {%html|
    <div %{Styles.panel}>
      <div %{Styles.panel_heading}>Participants</div>
      <table %{Styles.table}>
        <thead>
          <tr>
            <th %{Styles.table_header_cell}>Participant</th>
            <th %{Styles.table_header_cell}>Orders/s</th>
            <th %{Styles.table_header_cell}>Resting</th>
          </tr>
        </thead>
        <tbody>*{body}</tbody>
      </table>
    </div>
  |}
;;
