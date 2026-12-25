(* Laws of the engine, tried on random programs.

   The reference is "Verifying Event-Driven Programs using Ramified Frame
   Properties" (Krishnaswami, Birkedal, Aldrich, TLDI 2010), where the authors
   prove a library of this design correct:
   https://www.cl.cam.ac.uk/~nk480/ramified-frames-tldi10.pdf
   The proof is about the paper's own program, not about this OCaml code. These
   tests check its invariant here. They are evidence, not a proof. *)

open Cell
module Gen = QCheck2.Gen

(* {1 Random programs} *)

(* An index into the cells of a program. Any formula may name any cell, itself
   included, so cycles are common. *)
type index = int

type formula =
  | Const of int
  | Add of index * index
  | Choose of index * index * index
  | Fresh of index  (** Allocates a cell that reads another, and reads it. *)
  | Fail
  | Set_inside of index
  | Run_inside of index

type step = Set of index * formula | Read of index

exception Failed

let size = 6
let gen_index = Gen.int_bound (size - 1)

(* Formulas that always have a value, if the cells that they read have one. *)
let gen_pure_formula =
  let open Gen in
  oneof_weighted
    [
      (4, map (fun n -> Const n) (int_range (-9) 9));
      (6, map2 (fun a b -> Add (a, b)) gen_index gen_index);
      (5, map3 (fun c a b -> Choose (c, a, b)) gen_index gen_index gen_index);
    ]

let gen_formula =
  let open Gen in
  oneof_weighted
    [
      (15, gen_pure_formula);
      (3, map (fun a -> Fresh a) gen_index);
      (1, pure Fail);
      (1, map (fun a -> Set_inside a) gen_index);
      (1, map (fun a -> Run_inside a) gen_index);
    ]

let gen_step =
  let open Gen in
  oneof
    [
      map2 (fun i f -> Set (i, f)) gen_index gen_formula;
      map (fun i -> Read i) gen_index;
    ]

let show_formula = function
  | Const n -> string_of_int n
  | Add (a, b) -> Printf.sprintf "c%d + c%d" a b
  | Choose (c, a, b) -> Printf.sprintf "if even c%d then c%d else c%d" c a b
  | Fresh a -> Printf.sprintf "get (cell c%d)" a
  | Fail -> "fail"
  | Set_inside a -> Printf.sprintf "set c%d" a
  | Run_inside a -> Printf.sprintf "run c%d" a

let show_step = function
  | Set (i, f) -> Printf.sprintf "c%d := %s" i (show_formula f)
  | Read i -> Printf.sprintf "read c%d" i

let show_program steps = String.concat "\n" (List.map show_step steps)
let outcome f = match f () with v -> Ok v | exception e -> Error e

let show_outcome = function
  | Ok n -> string_of_int n
  | Error e -> Printexc.to_string e

(* {1 What a program means} *)

(* The value of a formula, given a way to read cells. *)
let eval read = function
  | Const n -> n
  | Add (a, b) ->
      let x = read a in
      x + read b
  | Choose (c, a, b) -> if read c mod 2 = 0 then read a else read b
  | Fresh a -> read a
  | Fail -> raise Failed
  | Set_inside _ -> raise Set_during_run
  | Run_inside _ -> raise Nested_run

(* The model has no observers. As in the paper's abstract heaps, a cell is ready
   (it has a value) only while everything that it read is ready. *)
type model = {
  formulas : formula array;
  ready : index list option array;  (** What each ready cell read. *)
  model_runs : int array;
}

(* A cell means what its formula means now. The value is always worked out from
   the formulas. What is ready decides only whether the engine should have run
   the formula again. [above] holds the cells whose values wait for this one. *)
let rec meaning m above i =
  if List.mem i above then raise Cycle;
  if Option.is_none m.ready.(i) then m.model_runs.(i) <- m.model_runs.(i) + 1;
  let reads = ref [] in
  let read j =
    reads := j :: !reads;
    meaning m (i :: above) j
  in
  let value = eval read m.formulas.(i) in
  m.ready.(i) <- Some !reads;
  value

let model_set m i formula =
  m.formulas.(i) <- formula;
  m.ready.(i) <- None;
  let lost = function
    | Some reads -> List.exists (fun j -> Option.is_none m.ready.(j)) reads
    | None -> false
  in
  while Array.exists lost m.ready do
    Array.map_inplace (fun r -> if lost r then None else r) m.ready
  done

(* {1 The invariant of the paper, section 3.1} *)

let ids = List.map id

(* Every cell that can be reached from [cells] by reads or observers, which
   includes the cells that formulas allocated. *)
let reachable cells =
  let rec visit seen (Pack c as e) =
    if List.exists (fun d -> id d = id e) seen then seen
    else List.fold_left visit (e :: seen) (c.reads @ c.observers)
  in
  List.fold_left visit [] cells

let count x xs = List.length (List.filter (Int.equal x) xs)

let rec on_a_cycle above (Pack c as e) =
  List.mem (id e) above || List.exists (on_a_cycle (id e :: above)) c.reads

(* The rules that the graph breaks, by name. Unique identifiers are missing from
   the list: the counter only goes up and is private to the module. *)
let broken_rules cells =
  let check (Pack c as e) =
    let is_ready (Pack d) = Option.is_some d.value in
    [
      ( "an unready cell has no reads and no observers",
        is_ready e || (c.reads = [] && c.observers = []) );
      ("a ready cell read only ready cells", List.for_all is_ready c.reads);
      ( "whatever a cell reads observes it, once",
        List.for_all
          (fun (Pack d) -> count (id e) (ids d.observers) = 1)
          c.reads );
      ( "whatever observes a cell reads it, once",
        List.for_all
          (fun (Pack d) -> count (id e) (ids d.reads) = 1)
          c.observers );
      ("no cell depends on itself", not (on_a_cycle [] e));
      ("every cell has its own formula back", c.code != black_hole);
      ("nothing is running", not !running);
    ]
  in
  List.concat_map check (reachable cells)
  |> List.filter_map (fun (rule, holds) -> if holds then None else Some rule)

(* {1 The law} *)

let expression cells runs i formula =
  let* () = return () in
  runs.(i) <- runs.(i) + 1;
  match formula with
  | Const n -> return n
  | Add (a, b) ->
      let* x = get cells.(a) in
      let+ y = get cells.(b) in
      x + y
  | Choose (c, a, b) ->
      let* x = get cells.(c) in
      get cells.(if x mod 2 = 0 then a else b)
  | Fresh a ->
      let* temporary = cell (get cells.(a)) in
      get temporary
  | Fail -> raise Failed
  | Set_inside a ->
      set cells.(a) (return 0);
      return 0
  | Run_inside a -> return (run (get cells.(a)))

let agrees steps =
  let runs = Array.make size 0 in
  let cells = Array.init size (fun _ -> run (cell (return 0))) in
  let m =
    {
      formulas = Array.make size (Const 0);
      ready = Array.make size None;
      model_runs = Array.make size 0;
    }
  in
  let packed = Array.to_list (Array.map (fun c -> Pack c) cells) in
  let fail step what =
    QCheck2.Test.fail_reportf "after %s: %s" (show_step step) what
  in
  let check step =
    (match step with
    | Set (i, formula) ->
        set cells.(i) (expression cells runs i formula);
        model_set m i formula
    | Read i ->
        let actual = outcome (fun () -> run (get cells.(i))) in
        let expected = outcome (fun () -> meaning m [] i) in
        if actual <> expected then
          fail step
            (Printf.sprintf "got %s, but the formulas mean %s"
               (show_outcome actual) (show_outcome expected)));
    Array.iteri
      (fun i expected ->
        if runs.(i) <> expected then
          fail step
            (Printf.sprintf "c%d ran %d times, the model says %d" i runs.(i)
               expected))
      m.model_runs;
    match broken_rules packed with
    | [] -> ()
    | rule :: _ -> fail step ("broken: " ^ rule)
  in
  (* The first steps give every cell a formula that counts its runs. *)
  List.iter check (List.init size (fun i -> Set (i, Const i)) @ steps);
  true

(* Guards: the whole engine. Stale values, needless recomputation, reads and
     observers that disagree, and cells spoilt by a failure, a cycle or a
     forbidden [set] or [run].
   Kind: measurement (what is computed, and how often).
   Not a type: OCaml cannot state an invariant over a mutable graph.
   State: six cells in memory. Concurrency: none. *)
let law_model =
  QCheck2.Test.make ~name:"agrees with the paper's model" ~count:5_000
    ~print:show_program
    Gen.(list_size (int_range 1 60) gen_step)
    agrees

(* {1 Expressions} *)

(* What follows an expression: one formula for even numbers, one for odd. *)
type continuation = { even : formula; odd : formula }

let follow { even; odd } n = if n mod 2 = 0 then even else odd

let gen_continuation =
  Gen.map2 (fun even odd -> { even; odd }) gen_pure_formula gen_pure_formula

let show_continuation { even; odd } =
  Printf.sprintf "even -> %s | odd -> %s" (show_formula even) (show_formula odd)

(* The value of a formula and the cells it reads, in order and without repeats,
   as written: the engine takes no part. Cell i holds i in these laws. *)
let written formula =
  let reads = ref [] in
  let read i =
    reads := i :: !reads;
    i
  in
  let value = eval read formula in
  (value, List.sort_uniq Int.compare !reads)

(* What a law may use: [exp] makes an expression from a formula, and [observe]
   gives what the engine makes of one. Its reads keep their repeats. *)
type engine = {
  exp : formula -> int exp;
  observe : int exp -> int * index list;
}

let engine () =
  let cells = Array.init size (fun i -> run (cell (return i))) in
  let index e =
    match Array.find_index (fun c -> id (Pack c) = id e) cells with
    | Some i -> i
    | None -> QCheck2.Test.fail_report "read a cell that nobody named"
  in
  let observe exp =
    let value, reads = exp () in
    (value, List.sort Int.compare (List.map index reads))
  in
  { exp = expression cells (Array.make size 0) 0; observe }

let law_expression name holds =
  QCheck2.Test.make ~name ~count:1_000
    ~print:
      QCheck2.Print.(triple show_formula show_continuation show_continuation)
    Gen.(triple gen_pure_formula gen_continuation gen_continuation)
    (fun (formula, f, g) -> holds (engine ()) formula (follow f) (follow g))

(* Guards: the laws that make let* and let+ safe to rearrange, and the read set
     of a bind. The blog's [union] lost reads when its left side was empty
     (corrected in 90c10c4). The first two laws compare with the formula as
     written; the rest compare the engine with itself, where both sides could
     lose the same reads.
   Kind: measurement.
   Not a type: an equation between two expressions.
   State: six cells in memory. Concurrency: none. *)
let laws_expression =
  [
    law_expression "let* reads what both parts name, once each"
      (fun { exp; observe } e f _ ->
        let value, first = written e in
        let result, second = written (f value) in
        observe
          (let* x = exp e in
           exp (f x))
        = (result, List.sort_uniq Int.compare (first @ second)));
    law_expression "let+ changes the value and keeps the reads"
      (fun { exp; observe } e _ _ ->
        let value, reads = written e in
        observe
          (let+ x = exp e in
           x + 1)
        = (value + 1, reads));
    law_expression "return, then let*, changes nothing"
      (fun { exp; observe } e f _ ->
        let n, _ = written e in
        observe
          (let* x = return n in
           exp (f x))
        = observe (exp (f n)));
    law_expression "let*, then return, changes nothing"
      (fun { exp; observe } e _ _ ->
        observe
          (let* x = exp e in
           return x)
        = observe (exp e));
    law_expression "let* can be regrouped" (fun { exp; observe } e f g ->
        observe
          (let* y =
             let* x = exp e in
             exp (f x)
           in
           exp (g y))
        = observe
            (let* x = exp e in
             let* y = exp (f x) in
             exp (g y)));
  ]

let () =
  Alcotest.run "spreadsheet-laws"
    [
      ("engine", [ QCheck_alcotest.to_alcotest law_model ]);
      ("expressions", List.map QCheck_alcotest.to_alcotest laws_expression);
    ]
