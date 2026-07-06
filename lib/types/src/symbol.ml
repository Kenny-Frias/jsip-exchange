open! Core

module T = struct
  type t = string [@@deriving sexp, bin_io, compare, equal, hash, string]
end

include T
include Comparable.Make (T)
include Hashable.Make (T)

let of_string s =
  if String.is_empty s
  then raise_s [%message "Symbol.of_string: symbol must be non-empty"];
  (* TODO(human): symbols are meant to be uppercase alphanumeric only, but
     nothing enforces it — [of_string "aapl"] currently succeeds and
     produces a symbol that will never match the [AAPL] book. Decide:
     normalize (uppercase the input) or validate (reject anything that
     isn't already uppercase alphanumeric), and implement it here. *)
  s
;;
