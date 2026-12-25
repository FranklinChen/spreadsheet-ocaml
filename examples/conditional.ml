open Spreadsheet.Cell

let choose_left = run (cell (return true))
let left = run (cell (return "left"))
let right = run (cell (return "right"))

let selected =
  run
    (cell
       (let* use_left = get choose_left in
        if use_left then get left else get right))

let show () = Printf.printf "selected: %s\n" (run (get selected))

let () =
  show ();
  set choose_left (return false);
  show ();
  set left (return "unused");
  show ();
  set right (return "updated");
  show ()
