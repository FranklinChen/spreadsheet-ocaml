(* An invoice that recomputes only what an edit touches.

   Each formula prints its name when it runs, so the output shows the engine at
   work. That is for the demonstration: a real formula should have no effects. *)

open Spreadsheet.Cell

let formula name body =
  cell
    (let+ value = body in
     Printf.printf "    computed %s\n" name;
     value)

(* Money is in whole cents. *)
type line = {
  item : string;
  quantity : int cell;
  price : int cell;
  total : int cell;
}

(* An expression that allocates cells. *)
let line item ~quantity ~price =
  let* quantity = cell (return quantity) in
  let* price = cell (return price) in
  let+ total =
    formula (item ^ " total")
      (let* q = get quantity in
       let+ p = get price in
       q * p)
  in
  { item; quantity; price; total }

(* The spreadsheet's SUM over a range: read every cell, add the values. *)
let sum cells =
  List.fold_left
    (fun acc c ->
      let* total = acc in
      let+ x = get c in
      total + x)
    (return 0) cells

let tea = run (line "tea" ~quantity:2 ~price:450)
let cake = run (line "cake" ~quantity:1 ~price:600)

(* The rows are a cell too, so adding a row is an edit like any other. *)
let lines = run (cell (return [ tea; cake ]))

let subtotal =
  run
    (formula "subtotal"
       (let* lines = get lines in
        sum (List.map (fun line -> line.total) lines)))

let tax_percent = run (cell (return 10))

let total =
  run
    (formula "total"
       (let* amount = get subtotal in
        let+ percent = get tax_percent in
        amount + (amount * percent / 100)))

let money cents = Printf.sprintf "%d.%02d" (cents / 100) (cents mod 100)

let show title =
  Printf.printf "%s\n" title;
  let rows = run (get lines) in
  let total = run (get total) in
  List.iter
    (fun { item; quantity; price; total } ->
      Printf.printf "  %-8s %2d x %6s = %6s\n" item
        (run (get quantity))
        (money (run (get price)))
        (money (run (get total))))
    rows;
  Printf.printf "  %-14s %14s\n\n" "total with tax" (money total)

let () =
  show "First view: every formula runs once";
  show "Second view: everything is cached";
  set tea.quantity (return 3);
  show "Three teas: the cake line is untouched";
  set tax_percent (return 20);
  show "Tax at 20%: only the total depends on it";
  let jam = run (line "jam" ~quantity:4 ~price:325) in
  set lines (return [ tea; cake; jam ]);
  show "A new row: only its own line is new"
