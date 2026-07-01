open! Core

(** A client-supplied identifier for an order, unique within the orders a
    single participant submits. The participant (or a bot on its behalf)
    mints these — see e.g. the market maker's per-order counter — so the id
    type itself is just a plain integer with no generator attached. *)
type t = int [@@deriving sexp, bin_io, compare, equal, hash, string]
