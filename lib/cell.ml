(* Adapted from Neel Krishnaswami's "How to implement a spreadsheet":
   https://semantic-domain.blogspot.com/2015/07/how-to-implement-spreadsheet.html
   The cell representation and get/set/invalidate machinery follow the post.
   Project changes are marked below; README.md's "Relationship to Neel's
   version" records their rationale and the module-packaging history.

   He and his co-authors prove a library of this design correct in
   https://www.cl.cam.ac.uk/~nk480/ramified-frames-tldi10.pdf *)

(* Project addition: the ways to break the evaluation rules that Neel's proof
   takes for granted. There the type system keeps updates out of formulas, and
   the graph is assumed to be acyclic. OCaml's types can say neither, so the
   checks below are made while the program runs. *)
exception Cycle
exception Set_during_run
exception Nested_run

type 'a cell = {
  mutable code : 'a exp;
  mutable value : 'a option;
  mutable reads : ecell list;
  mutable observers : ecell list;
  id : int;
}

and 'a exp = unit -> 'a * ecell list
and ecell = Pack : 'a cell -> ecell

let id (Pack c) = c.id

(* Project fix (90c10c4, 2015): the post's [] -> [] dropped the remaining
   right-hand read set. Returning ys preserves dependencies from the second
   computation, including when the first computation has no reads.
   Regression: test_semantics.ml, test_bind_read_sets. *)
let rec union xs ys =
  match xs with
  | [] -> ys
  | x :: xs' ->
      if List.exists (fun y -> id x = id y) ys then union xs' ys
      else x :: union xs' ys

let return v () = (v, [])

(* Project API change: Neel's (>>=), renamed to the let* binding operator.
   The sequencing and read-set merge are unchanged, using the fixed union. *)
let ( let* ) cmd f () =
  let a, cs = cmd () in
  let b, ds = f a () in
  (b, union cs ds)

(* Project addition: map a pure function over an expression through bind and
   return, preserving the expression's tracked reads. Not in the blog code. *)
let ( let+ ) exp f =
  let* value = exp in
  return (f value)

(* Neel's fresh-ID counter. Our later reset helper (30c6a74, 2026) was removed:
   reusing IDs while old cells survive makes union/remove_observer confuse
   distinct cells. Independent graphs require fresh cells, not a counter reset. *)
let r = ref 0

let new_id () =
  incr r;
  !r

let cell exp () =
  let n = new_id () in
  let cell = { code = exp; value = None; reads = []; observers = []; id = n } in
  (cell, [])

(* Project addition: the code of a cell while its real code runs. Reading a cell
   that is still being evaluated is exactly what a cycle is, so no separate
   record of the cells in progress is needed. *)
let black_hole () = raise Cycle

(* Project change: the post evaluates c.code in place, so a cycle recurses until
   the stack is full. The real code is put back however evaluation ends. The
   handler is inline, not Fun.protect, because after Stack_overflow there may be
   no room to call a clean-up function.
   Regression: test_laws.ml, "agrees with the paper's model". *)
let get c () =
  match c.value with
  | Some v -> (v, [ Pack c ])
  | None -> (
      let code = c.code in
      c.code <- black_hole;
      match code () with
      | exception e ->
          c.code <- code;
          raise e
      | v, ds ->
          c.code <- code;
          c.value <- Some v;
          c.reads <- ds;
          List.iter (fun (Pack d) -> d.observers <- Pack c :: d.observers) ds;
          (v, [ Pack c ]))

let remove_observer o (Pack c) =
  c.observers <- List.filter (fun o' -> id o != id o') c.observers

(* Project change: the post calls itself for each observer. Here the observers
   still to visit are a list, visited in the same order. The recursive form could
   overflow the stack part of the way, leaving old values in the cells that it
   had not reached. Regression: test_limits.ml, test_set_on_a_deep_chain. *)
let rec invalidate = function
  | [] -> ()
  | Pack c :: rest ->
      let os = c.observers in
      let rs = c.reads in
      c.observers <- [];
      c.value <- None;
      c.reads <- [];
      List.iter (remove_observer (Pack c)) rs;
      invalidate (os @ rest)

(* Project addition: true while [run] evaluates. An expression is abstract
   outside this module, so [run] is the only way to evaluate one, and this one
   flag covers every formula. *)
let running = ref false

(* Project change: refuse to update during evaluation. The post says that set
   "should not be called from within" an expression; doing so could cache a value
   computed from the old input and never invalidate it. *)
let set c exp =
  if !running then raise Set_during_run;
  c.code <- exp;
  invalidate [ Pack c ]

(* Project change: refuse to run inside a run. The inner run would throw away
   its reads, so the outer formula would never hear of a change to them. *)
let run cmd =
  if !running then raise Nested_run;
  running := true;
  Fun.protect ~finally:(fun () -> running := false) (fun () -> fst (cmd ()))
