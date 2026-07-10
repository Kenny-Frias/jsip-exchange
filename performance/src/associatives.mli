open! Core

(** Associative (by-key) stores for the map-vs-hashtbl and key-representation
    pre-exercises. Each store maps a key to a value of the same type; the key
    type varies (int vs string vs a fat record) to expose the cost of
    comparing/hashing different key representations. *)

module Map_int : sig
  type t

  val create : unit -> t
  val set : t -> key:int -> data:int -> unit
  val get : t -> int -> int option
end

module Hashtable_int : sig
  type t

  val create : unit -> t
  val set : t -> key:int -> data:int -> unit
  val get : t -> int -> int option
end

module Map_string : sig
  type t

  val create : unit -> t
  val set : t -> key:string -> data:string -> unit
  val get : t -> string -> string option
end

module Hashtable_string : sig
  type t

  val create : unit -> t
  val set : t -> key:string -> data:string -> unit
  val get : t -> string -> string option
end

(** A deliberately fat, mixed-field record key -- to show how a large
    structural key inflates compare/hash cost relative to an int. *)
module Fat_record : sig
  type t

  (** Build a distinct key from an index, so benchmarks can generate keys. *)
  val of_index : int -> t
end

module Map_record : sig
  type t

  val create : unit -> t
  val set : t -> key:Fat_record.t -> data:Fat_record.t -> unit
  val get : t -> Fat_record.t -> Fat_record.t option
end

module Hashtable_record : sig
  type t

  val create : unit -> t
  val set : t -> key:Fat_record.t -> data:Fat_record.t -> unit
  val get : t -> Fat_record.t -> Fat_record.t option
end
