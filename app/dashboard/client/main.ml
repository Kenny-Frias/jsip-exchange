open! Core

(* Entry point: mount the dashboard component. All logic lives in {!App}; the
   panes are in [*_pane.ml] and the pure view-models in the
   [jsip_dashboard_controller] library. *)
let () = Bonsai_web.Start.start ~bind_to_element_with_id:"app" App.app
