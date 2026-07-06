open! Core

(** A client-supplied identifier for an order, unique within the orders a
    single participant submits. The participant (or a bot on its behalf)
    mints these — see e.g. the market maker's per-order counter — so the id
    type itself is just a plain integer with no generator attached. *)
type t = int [@@deriving sexp, bin_io, compare, equal, hash, string]

(** Wrap/unwrap the underlying integer. Clients mint their own ids, so the
    representation is a plain [int]; these conversions let callers (bots,
    tests) build and read ids without depending on that. *)
val of_int : int -> t

val to_int : t -> int
