open! Core

module List_seq = struct
  type t = int list ref

  let create () = ref []

  (* Check boundries, and on update map to new list (immutable ,O(N)). *)
  let set t ~key ~data =
    let len = List.length !t in
    if key < 0 || key > len
    then
      raise_s
        [%message "List_seq.set: index out of range" (key : int) (len : int)]
    else if key = len
    then t := !t @ [ data ]
    else
      t
      := List.mapi !t ~f:(fun index element ->
           if index = key then data else element)
  ;;

  let get t key = List.nth !t key
end

module Dynarray_seq = struct
  type t = int Dynarray.t

  let create () = Dynarray.create ()

  let get t key =
    if key >= 0 && key < Dynarray.length t
    then Some (Dynarray.get t key)
    else None
  ;;

  let set t ~key ~data =
    let len = Dynarray.length t in
    if key < 0 || key > len
    then
      raise_s
        [%message
          "Dynarray_seq.set: index out of range" (key : int) (len : int)]
    else if key = len
    then Dynarray.add_last t data
    else Dynarray.set t key data
  ;;
end
