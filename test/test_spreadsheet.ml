open Spreadsheet.Cell

(* Example of propagating changes. *)
let test_propagation () =
  (* Example of a graph of cells. *)
  let three_cells : (int cell * int cell * int cell) exp =
    (* a = 1 *)
    let* a = cell (return 1) in
    (* b = 2 *)
    let* b = cell (return 2) in
    (* c = a + b *)
    let+ c =
      cell
        (let* a_value = get a in
         let+ b_value = get b in
         a_value + b_value)
    in
    (a, b, c)
  in

  let a, b, c = run three_cells in

  (* c = a + b = 1 + 2 = 3 *)
  let c3 = run (get c) in

  (* a = 100
         So c = a + b = 100 + 2 = 102
       *)
  set a (return 100);
  let c102 = run (get c) in

  (* a = b*b
         b = 4
         So c = a + b = 4*4 + 4 = 20
       *)
  set a
    (let+ b_value = get b in
     b_value * b_value);

  set b (return 4);
  let c20 = run (get c) in

  Alcotest.(check (triple int int int)) "equal" (3, 102, 20) (c3, c102, c20)

(* Example of propagating changes when cells are different types. *)
let test_heterogeneous_cells () =
  (* Example of a graph of cells. *)
  let three_cells : (string cell * int cell * int cell) exp =
    (* a = "hello" *)
    let* a = cell (return "hello") in
    (* b = 2 *)
    let* b = cell (return 2) in
    (* c = String.length a + b *)
    let+ c =
      cell
        (let* a_value = get a in
         let+ b_value = get b in
         String.length a_value + b_value)
    in
    (a, b, c)
  in

  let a, b, c = run three_cells in

  (* c = String.length a + b = 5 + 2 = 7 *)
  let c7 = run (get c) in

  (* b = 3 *)
  set b (return 3);

  (* a = "no"
         So c = String.length a + b = 2 + 3 = 5
       *)
  set a (return "no");
  let c5 = run (get c) in

  Alcotest.(check (pair int int)) "equal" (7, 5) (c7, c5)

let () =
  let open Alcotest in
  run "spreadsheet"
    [
      ( "tests",
        [
          test_case "propagate" `Quick test_propagation;
          test_case "propagate when cells are different types" `Quick
            test_heterogeneous_cells;
        ] );
    ]
