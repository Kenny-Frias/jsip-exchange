open! Core
include Int

type t = int [@@deriving sexp, bin_io, compare, equal, hash, string]

let of_int = Fn.id
let to_int = Fn.id
