open! Core
open Async_rpc_kernel
open Jsip_types

module Recent_samples = struct
  module Query = struct
    type t = unit [@@deriving bin_io, sexp]
  end

  module Response = struct
    type t = Stats_snapshot.t list [@@deriving bin_io, sexp]
  end
end

let recent_samples_rpc =
  Rpc.Rpc.create
    ~name:"recent-samples"
    ~version:1
    ~bin_query:Recent_samples.Query.bin_t
    ~bin_response:Recent_samples.Response.bin_t
    ~include_in_error_count:Only_on_exn
;;
