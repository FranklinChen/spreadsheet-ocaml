open Spreadsheet.Cell

let a, b, sum =
  run
    (let* a = cell (return 1) in
     let* b = cell (return 2) in
     let+ sum =
       cell
         (let* x = get a in
          let+ y = get b in
          x + y)
     in
     (a, b, sum))

let () =
  Printf.printf "a + b = %d\n" (run (get sum));
  set a (return 100);
  Printf.printf "after a = 100: %d\n" (run (get sum));
  set a
    (let+ y = get b in
     y * y);
  set b (return 4);
  Printf.printf "after a = b * b and b = 4: %d\n" (run (get sum))
