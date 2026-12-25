(* What happens when the stack is too small for the graph. The limit is set here
   and put back, so the outcome does not depend on the machine. *)

open Cell

(* 64k words. OCaml's own default is 128M words. The chain is far too deep for
   the first and well within the second. *)
let small_stack = 65_536
let length = 100_000

let with_small_stack f =
  let settings = Gc.get () in
  Gc.set { settings with stack_limit = small_stack };
  Fun.protect ~finally:(fun () -> Gc.set settings) f

(* Cell 0 is the base. Every other cell is one more than the cell before it. *)
let chain () =
  let cells = Array.make (length + 1) (run (cell (return 0))) in
  for i = 1 to length do
    let before = cells.(i - 1) in
    cells.(i) <-
      run
        (cell
           (let+ x = get before in
            x + 1))
  done;
  cells

(* From the base up, so that no read goes more than one cell down. *)
let check_values what ~base cells =
  let wrong = ref 0 in
  Array.iteri (fun i c -> if run (get c) <> base + i then incr wrong) cells;
  Alcotest.(check int) what 0 !wrong

(* Guards: [set] reaches every dependent, however many there are. The recursive
     form of the blog stopped at Stack_overflow part of the way, and the cells
     that it had not reached kept their old values.
   Kind: measurement.
   Not a type: the size of the stack.
   State: a chain in memory, and the stack limit, which is put back.
   Concurrency: Alcotest runs the cases one after another. *)
let test_set_on_a_deep_chain () =
  let c = chain () in
  with_small_stack (fun () ->
      check_values "before" ~base:0 c;
      set c.(0) (return 10);
      check_values "after" ~base:10 c)

(* Guards: evaluation that runs out of stack puts every formula back.
   Kind, Not a type, State, Concurrency: as above. *)
let test_overflow_leaves_the_graph_usable () =
  let c = chain () in
  with_small_stack (fun () ->
      Alcotest.check_raises "too deep to read from the top" Stack_overflow
        (fun () -> ignore (run (get c.(length))));
      check_values "still usable" ~base:0 c)

let () =
  Alcotest.run "spreadsheet-limits"
    [
      ( "small stack",
        [
          Alcotest.test_case "set on a deep chain" `Quick
            test_set_on_a_deep_chain;
          Alcotest.test_case "overflow leaves the graph usable" `Quick
            test_overflow_leaves_the_graph_usable;
        ] );
    ]
