open! Core
open Async_rpc_kernel
open Jsip_types

(** RPCs shared by the dashboard server and its browser client — the
    dashboard's counterpart to [Jsip_gateway.Rpc_protocol].

    The exchange streams {!Jsip_types.Stats_snapshot.t}s to the dashboard
    server over [Jsip_gateway.Rpc_protocol.stats_feed_rpc]; the browser polls
    {!recent_samples_rpc} once per second to fetch the recent window, which
    the client folds into its rolling panes. Polling (rather than a server
    push) keeps a backgrounded browser tab from piling up snapshots. *)

module Recent_samples : sig
  module Query : sig
    type t = unit [@@deriving bin_io, sexp]
  end

  module Response : sig
    (** The most recent snapshots the server holds, oldest first. *)
    type t = Stats_snapshot.t list [@@deriving bin_io, sexp]
  end
end

val recent_samples_rpc
  : (Recent_samples.Query.t, Recent_samples.Response.t) Rpc.Rpc.t
