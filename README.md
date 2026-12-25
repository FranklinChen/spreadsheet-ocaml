# Spreadsheet cells in OCaml

[![CI](https://github.com/FranklinChen/spreadsheet-ocaml/actions/workflows/ci.yml/badge.svg)](https://github.com/FranklinChen/spreadsheet-ocaml/actions/workflows/ci.yml)

A small, typed spreadsheet engine based on Neel Krishnaswami's
[“How to implement a spreadsheet”](https://semantic-domain.blogspot.com/2015/07/how-to-implement-spreadsheet.html).
Cells cache formulas, record their dependencies, and recompute on demand after an
input changes. Different value types can share the same graph.

The implementation is deliberately small: one module, ordinary lists, mutable
cells, and a monadic expression type. There are no runtime dependencies beyond
the OCaml standard library. This is a study of reactive dataflow, not a spreadsheet
file reader or a full spreadsheet application.

## Get started

Use **OCaml 5.5+**, **Dune 3.24+**, and **opam 2.2+**. For a new checkout with
[opam installed and initialized](https://opam.ocaml.org/doc/Install.html):

<!-- $MDX skip -->
```sh
git clone https://github.com/FranklinChen/spreadsheet-ocaml.git
cd spreadsheet-ocaml
opam update
opam switch create . ocaml-base-compiler.5.5.2 --no-install
opam install . --deps-only --with-test --with-doc --with-dev-setup
opam exec -- dune build
opam exec -- dune runtest
opam exec -- dune exec examples/basic.exe
```

If you already have an OCaml 5.5+ switch, skip `opam switch create`.
`opam exec --` ensures every command uses the selected switch's tools.
The formatter is pinned to **OCamlFormat 0.30.0** in both `.ocamlformat` and the
package's development dependencies.

To install just the library from this checkout, run `opam install .`; tests,
formatting, and documentation tools are optional. In a consuming Dune project,
add `(libraries spreadsheet)` to your executable or library stanza and depend on
`spreadsheet` in your package metadata.

## A spreadsheet in a few lines

The OCaml blocks below are executed by MDX as part of `dune runtest`.

```ocaml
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
  assert (run (get sum) = 3);
  set a (return 100);
  assert (run (get sum) = 102);
  set a (let+ y = get b in y * y);
  set b (return 4);
  assert (run (get sum) = 20)
```

`set` replaces a formula and invalidates its dependents immediately. It does not
recompute them: the next `get` does that work, then caches the result. Repeated
reads reuse that cache until another update. Even setting the same value
invalidates dependents; there is no equality check.

Run the full example with `opam exec -- dune exec examples/basic.exe`:

<!-- $MDX skip -->
```text
a + b = 3
after a = 100: 102
after a = b * b and b = 4: 20
```

## Dependencies follow the branch taken

```ocaml
let choose_left = run (cell (return true))
let left = run (cell (return "left"))
let right = run (cell (return "right"))

let selected =
  run
    (cell
       (let* use_left = get choose_left in
        if use_left then get left else get right))

let () =
  assert (run (get selected) = "left");
  set choose_left (return false);
  assert (run (get selected) = "right");
  set left (return "unused");
  assert (run (get selected) = "right");
  set right (return "updated");
  assert (run (get selected) = "updated")
```

After switching to `right`, `selected` no longer observes `left`. Updating `left`
then leaves `selected`'s cache intact. See [the conditional example](examples/conditional.ml)
and [evaluation tests](test/test_semantics.ml), which check recomputation counts
as well as values.

## A larger example

[The invoice](examples/invoice.ml) prints the name of each formula as it runs.
Changing one quantity recomputes that line, the subtotal and the total, and
leaves the other line alone:

<!-- $MDX skip -->
```text
Three teas: the cake line is untouched
    computed tea total
    computed subtotal
    computed total
  tea       3 x   4.50 =  13.50
  cake      1 x   6.00 =   6.00
  total with tax          21.45
```

Its rows are held in a cell as well, a cell containing a list of cells, so adding
a row is an edit like any other. There is no formula language to parse. As in
Neel's post, OCaml is the formula language, and `SUM` is a fold over a list.

## Mistakes it refuses

Neel's post says that `set` "should not be called from within" an expression, and
his proof assumes that the graph has no cycles. The blog code relies on the
programmer for both. Here each mistake raises an exception:

```ocaml
let outcome f = match f () with
  | (_ : int) -> "a value"
  | exception Cycle -> "Cycle"
  | exception Set_during_run -> "Set_during_run"
  | exception Nested_run -> "Nested_run"

let price = run (cell (return 5))
let cost = run (cell (get price))

let () =
  (* A cell that needs its own value. *)
  set price (get cost);
  assert (outcome (fun () -> run (get cost)) = "Cycle");

  (* A formula that changes a cell. *)
  set price (let+ () = return () in set cost (return 1); 5);
  assert (outcome (fun () -> run (get price)) = "Set_during_run");

  (* A formula that hides a read inside its own run. *)
  set cost (let+ () = return () in run (get price));
  assert (outcome (fun () -> run (get cost)) = "Nested_run");

  (* The cells are unharmed: correct the formulas and read again. *)
  set price (return 5);
  set cost (get price);
  assert (run (get cost) = 5)
```

Without the first check, a cycle runs until the stack is full. Without the other
two, such a formula returns an answer, and can go on returning it after its input
has changed.

## The small core

The public module is `Spreadsheet.Cell`:

| Operation | Meaning |
| --- | --- |
| `return value` | Produce a value with no tracked reads. |
| `let* x = expression in ...` | Sequence expressions and merge their reads. |
| `let+ x = expression in ...` | Transform a value, preserving its reads. |
| `cell formula` | An expression that allocates a fresh, unevaluated cell. |
| `get cell` | An expression that reads a cell and records the dependency. |
| `set cell formula` | Replace a formula and invalidate cached dependents. |
| `run expression` | Evaluate an expression and discard its outer read set. |

Internally, an `'a exp` is `unit -> 'a * ecell list`: a value paired with its
reads. Each cell holds its formula, an optional cached value, its reads, its
observers, and a unique ID. The existential `Pack` constructor lets read lists
contain cells of different types.

On an uncached read, the formula runs and the cell registers itself as an observer
of its dependencies. On an update, invalidation clears caches, removes obsolete
observer registrations, and does the same for every dependent. Bind's list union
ensures repeated reads of the same cell do not create duplicate dependencies.

Read [the implementation](lib/cell.ml) alongside [the documented interface](lib/cell.mli).

## Evaluation rules and limits

- **Use `get` inside formulas and `run` at the boundary.** A nested
  `run (get input)` would discard the read set, hiding that dependency from the
  outer formula, so it raises `Nested_run`. Bind with `let*` or `let+` instead.
- **Keep formulas pure.** Calling `set` during evaluation raises
  `Set_during_run`. Nothing detects other effects, so do not rely on them
  happening on every read. `return (f ())` calls `f` immediately; `return` does
  not make arbitrary OCaml expressions lazy. A mutable value changed in place
  bypasses invalidation; publish changes with `set`.
- **Exceptions propagate and are not cached.** A subsequent read retries a failed
  formula. Dependencies evaluated successfully before the failure may keep their
  own caches. There is no transactional rollback.
- **Graphs must be acyclic.** A read that meets a cycle raises `Cycle`. `set` does
  not look for cycles, because it evaluates nothing. Only the branches taken
  count, so a cell may name itself in a branch that is not evaluated.
- **Very deep graphs can exhaust the stack when read from the top.** The graph
  remains usable: reading it from the bottom up works, and `set` needs no stack
  however deep the graph is.
- **Lists suit small graphs.** Merging the reads of a formula takes time
  proportional to the square of their number, and so does updating an input whose
  many observers share another input. See [the measurements](#cost).
- **Use one thread/domain.** Mutable cells and the global ID counter are
  unsynchronized, even across separate graphs.
- **Observers are strong references.** A long-lived input can retain an otherwise
  unreachable dependent. There is no explicit disposal API or weak-reference
  machinery.

### Cost

Measured once on 2026-12-25 on an Apple Silicon Mac, with OCaml 5.5.2, native code
and default runtime settings. Treat these as orders of magnitude.

| Operation | Size | Time |
| --- | --- | --- |
| Read a chain from the top | 1,000,000 cells | 0.2 s |
| `set` the base of that chain | 1,000,000 cells | 0.03 s |
| Evaluate one formula that sums many cells | 1,000 cells | 0.004 s |
| | 10,000 cells | 0.5 s |
| `set` one of two inputs shared by many cells | 10,000 cells | 0.3 s |

The deepest chain that could be read from the top had about 13 million cells. It
was about 17 million before cycles were detected: that is the price of the check.

## Development

<!-- $MDX skip -->
```sh
opam exec -- dune build
opam exec -- dune runtest
opam exec -- dune build @fmt
opam exec -- dune build @doc
```

Run all four checks before pushing. Documentation is generated at
`_build/default/_doc/_html/spreadsheet/index.html`.
To apply formatting, run `opam exec -- dune build @fmt --auto-promote`.

The main test, [`test_laws.ml`](test/laws/test_laws.ml), runs random programs,
including cycles, failures and misuse. After every step it compares values and
the number of times each formula ran with a model that has no observers, and
checks the paper's invariant. [`test_limits.ml`](test/laws/test_limits.ml) repeats the work
with a very small stack. The remaining tests are examples through the public
interface. README and odoc landing-page examples run through MDX; executable
output is checked against fixtures.

CI runs builds and tests on Linux, macOS, and Windows with OCaml 5.5.
A separate job checks formatting, documentation, opam lint, and generated package
metadata. See [CONTRIBUTING.md](CONTRIBUTING.md) for focused test commands and
maintenance notes.

## What Neel proved, and what holds it here

The post mentions a proof. It is in
[Verifying Event-Driven Programs using Ramified Frame Properties](https://www.cl.cam.ac.uk/~nk480/ramified-frames-tldi10.pdf)
(Krishnaswami, Birkedal and Aldrich, TLDI 2010). It concerns the paper's own
program, written in a language called Idealized ML, and **not** this OCaml code.
Section 3.1 lists what must always be true. This is what holds each rule here:

| Rule in the paper | What holds it here |
| --- | --- |
| Every cell has a unique identifier | A private counter that only goes up |
| An unready cell has no value, no reads and no observers | Tested on random programs |
| A ready cell knows what it reads and what observes it | Tested on random programs |
| Reads and observers are the same links in opposite directions | Tested on random programs |
| The graph has no cycles | `Cycle` is raised when one is read |
| A formula cannot update a cell (there, by its type) | `Set_during_run` is raised |

"Ready" is the paper's word for a cell that has a value. A test that passes is
evidence, not a proof: nobody has proved this OCaml code correct.

## Relationship to Neel's version

This project adapts the [blog's code](https://semantic-domain.blogspot.com/2015/07/how-to-implement-spreadsheet.html);
it is not a verbatim copy. The mutable cell representation, existentially packed
read lists, lazy caching, dynamic observer registration, and transitive
invalidation come from Neel. Our changes are distinguished below.

| Area | Original or earlier behavior | Project change and reason |
| --- | --- | --- |
| Dependency union | The blog's empty-left case returned `[]`. | Return `ys`, preserving the second computation's reads. Without this fix, bind can omit dependencies and leave stale cached values. |
| Monadic bind | The blog exposed `>>=`. | Expose the same implementation as `let*` and remove `>>=`. This changes syntax, not sequencing or dependency tracking (apart from the union fix). |
| Mapping | The blog's API had `return` and bind. | Add `let+`, implemented with `let*` and `return`, to transform results without losing tracked reads. |
| Cycles | A cycle recursed until `Stack_overflow`. | Raise `Cycle`. During evaluation, the cell's `code` field holds a formula that raises it; the record is unchanged. |
| Updates and runs inside a formula | The post says not to; the code allowed it, and could then cache a stale value. | Raise `Set_during_run` or `Nested_run`. In the paper's language, types exclude updates. OCaml's cannot, so one flag in `run` does. |
| Invalidation | `invalidate` called itself for each observer. | Keep the observers still to visit in a list, in the same order. The recursive form could overflow part of the way and leave stale values behind. |
| Module packaging | The original repository used `DefaultSpreadsheet.Cell : Spreadsheet.CELL`. | Dune now exposes `Spreadsheet.Cell` through `lib/cell.ml` and `lib/cell.mli`. Abstract types are retained; only the module layout and build integration change. |
| ID reset | Neel's counter had no reset API. This project later added `reset ()`. | Remove our helper: reusing IDs while earlier cells survive can make distinct cells appear equal to dependency union and observer removal. Allocate fresh cells for independent graphs. |
| Verification and documentation | The article explains the engine and its examples. | Add automated behavioral/model tests, checked examples, odoc API documentation, contributor guidance, and explicit evaluation limits. |
| Tooling | Build and release infrastructure are outside the article's implementation. | Maintain Dune/opam packaging, version constraints, formatting, and GitHub Actions independently of the dataflow algorithm. |

The union correction dates to
[90c10c4 (2015)](https://github.com/FranklinChen/spreadsheet-ocaml/commit/90c10c4).
The [initial repository version](https://github.com/FranklinChen/spreadsheet-ocaml/tree/01b6fa6/src)
and [Dune migration in 2025](https://github.com/FranklinChen/spreadsheet-ocaml/commit/332dbcc)
record the module-layout change. The
[2026 change](https://github.com/FranklinChen/spreadsheet-ocaml/commit/30c6a74)
added `reset` and a comment about the already-existing union fix; it did not
introduce that fix a second time. Removing `reset` corrects our own extension,
not a defect in Neel's original ID allocation.

Comments beside each change in [the implementation](lib/cell.ml) mark these
distinctions. The regression `test_bind_read_sets` in
[the evaluation tests](test/test_semantics.ml) checks the union fix through the
public API: a pure prefix followed by two reads must retain both dependencies.

Strong observer references, recursive evaluation, and unsynchronized mutation
remain limitations of this approach. Neel's post discusses the first: the links
in both directions keep the whole graph reachable, and weak references have a
cost of their own. See [CHANGELOG.md](CHANGELOG.md)
for migration notes and the chronology of project enhancements.

Related implementations: [Scala](https://github.com/FranklinChen/spreadsheet-scala),
[Haskell](https://github.com/FranklinChen/spreadsheet-haskell), and
[Ruby](https://github.com/FranklinChen/spreadsheet-ruby).
