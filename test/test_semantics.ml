open Spreadsheet.Cell

let check = Alcotest.(check int)

(* Counters observe evaluation for tests only; application formulas stay pure. *)
let counted calls expression =
  let+ value = expression in
  incr calls;
  value

let test_lazy_cache () =
  let calls = ref 0 in
  let input = run (cell (return 10)) in
  let result = run (cell (counted calls (get input))) in
  check "allocation is lazy" 0 !calls;
  check "first read" 10 (run (get result));
  check "cached read" 10 (run (get result));
  check "evaluated once" 1 !calls;
  set input (return 20);
  set input (return 30);
  check "updates are lazy" 1 !calls;
  check "latest value" 30 (run (get result));
  check "one recomputation" 2 !calls;
  set input (return 30);
  check "equal update" 30 (run (get result));
  check "equal values still invalidate" 3 !calls

let test_branch_detachment () =
  let calls = ref 0 in
  let flag = run (cell (return true)) in
  let left = run (cell (return 10)) in
  let right = run (cell (return 20)) in
  let result =
    run
      (cell
         (counted calls
            (let* choose_left = get flag in
             if choose_left then get left else get right)))
  in
  check "left" 10 (run (get result));
  set right (return 21);
  check "inactive right" 10 (run (get result));
  check "inactive branch does not invalidate" 1 !calls;
  set flag (return false);
  check "switch right" 21 (run (get result));
  set left (return 11);
  check "detached left" 21 (run (get result));
  check "old branch no longer invalidates" 2 !calls;
  set right (return 22);
  check "active branch invalidates" 22 (run (get result));
  check "recomputed" 3 !calls;
  set flag (return true);
  check "switch back" 11 (run (get result));
  set right (return 23);
  check "right detached" 11 (run (get result));
  check "still cached" 4 !calls

let test_formula_replacement () =
  let calls = ref 0 in
  let old_input = run (cell (return 1)) in
  let new_input = run (cell (return 2)) in
  let result = run (cell (counted calls (get old_input))) in
  let downstream = run (cell (get result)) in
  check "initial" 1 (run (get downstream));
  set result (counted calls (get new_input));
  check "replacement invalidates downstream" 2 (run (get downstream));
  set old_input (return 100);
  check "old dependency detached" 2 (run (get downstream));
  check "no extra evaluation" 2 !calls;
  set new_input (return 3);
  check "new dependency tracked" 3 (run (get downstream));
  set result (return 7);
  check "replace with constant" 7 (run (get downstream));
  set new_input (return 4);
  check "constant remains" 7 (run (get downstream))

let test_diamond_cache () =
  let input = run (cell (return 1)) in
  let left_calls, right_calls, total_calls = (ref 0, ref 0, ref 0) in
  let left = run (cell (counted left_calls (get input))) in
  let right = run (cell (counted right_calls (get input))) in
  let total =
    run
      (cell
         (counted total_calls
            (let* x = get left in
             let+ y = get right in
             x + y)))
  in
  check "initial" 2 (run (get total));
  set input (return 3);
  check "lazy invalidation" 1 !total_calls;
  check "updated" 6 (run (get total));
  check "cached" 6 (run (get total));
  List.iter
    (check "each formula runs once per change" 2)
    [ !left_calls; !right_calls; !total_calls ]

let test_bind_read_sets () =
  let left = run (cell (return 2)) in
  let right = run (cell (return 3)) in
  (* A pure prefix exercises union [] reads, the original bug. *)
  let result =
    run
      (cell
         (let* () = return () in
          let* x = get left in
          let+ y = get right in
          x + y))
  in
  check "initial" 5 (run (get result));
  set left (return 10);
  check "left read retained" 13 (run (get result));
  set right (return 20);
  check "right read retained" 30 (run (get result))

let test_exception_retry () =
  let attempts = ref 0 in
  let denominator = run (cell (return 0)) in
  let quotient =
    run
      (cell
         (let+ n = get denominator in
          incr attempts;
          12 / n))
  in
  let downstream = run (cell (get quotient)) in
  let read () = ignore (run (get downstream)) in
  Alcotest.check_raises "first failure" Division_by_zero read;
  Alcotest.check_raises "failed values are not cached" Division_by_zero read;
  check "retried" 2 !attempts;
  set denominator (return 3);
  check "recovers" 4 (run (get downstream));
  check "cached after success" 4 (run (get downstream));
  check "one successful attempt" 3 !attempts;
  set denominator (return 2);
  check "successful dependencies tracked" 6 (run (get downstream))

let test_fresh_allocations () =
  let allocation = cell (return 1) in
  let first = run allocation in
  let second = run allocation in
  let total =
    run
      (cell
         (let* x = get first in
          let+ y = get second in
          x + y))
  in
  check "initial" 2 (run (get total));
  set first (return 10);
  check "second is independent" 1 (run (get second));
  check "first invalidates" 11 (run (get total));
  set second (return 20);
  check "second invalidates" 30 (run (get total))

let () =
  Alcotest.run "spreadsheet-semantics"
    [
      ( "evaluation",
        List.map
          (fun (name, test) -> Alcotest.test_case name `Quick test)
          [
            ("lazy cache and equal updates", test_lazy_cache);
            ("conditional dependency detachment", test_branch_detachment);
            ("formula replacement", test_formula_replacement);
            ("diamond evaluates each formula once", test_diamond_cache);
            ("bind preserves both read sets", test_bind_read_sets);
            ("exceptions retry and recover", test_exception_retry);
            ("allocations are fresh", test_fresh_allocations);
          ] );
    ]
