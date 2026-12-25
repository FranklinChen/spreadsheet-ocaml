# AGENTS.md

This file provides guidance to coding agents working in this repository.

## Project Overview

OCaml implementation of a dataflow-based spreadsheet simulation, based on Neel Krishnaswami's ["How to implement a spreadsheet"](https://semantic-domain.blogspot.com/2015/07/how-to-implement-spreadsheet.html).

**Philosophy**: Preserve Neel's small dataflow design while clearly identifying project adaptations. The original algorithm's `union` base case was corrected in commit 90c10c4. Other changes include module packaging, `let*` syntax, the added `let+` operator, and removal of this project's unsafe `reset` extension. The README's "Relationship to Neel's version" section is the comparison and provenance reference; do not describe the whole project as unchanged except for one fix.

## Build Commands

```bash
dune build                          # Build the library
dune runtest                        # Run all tests
dune exec test/test_spreadsheet.exe # Run a specific test suite
dune build @fmt --auto-promote      # Format code (ocamlformat 0.30.0, conventional profile)
dune build @doc                     # Build documentation (requires odoc)
```

## Pre-push Verification

**Always run all four checks locally before pushing.** These mirror CI checks for the active compiler and platform; CI also verifies the other supported environments.

```bash
dune build && dune runtest && dune build @fmt && dune build @doc
```

If `dune build @fmt` or `dune build @doc` fails with "program not found", install the dev dependencies:

```bash
opam install ocamlformat.0.30.0 odoc
```

Keep the ocamlformat version in sync with `.ocamlformat`; a mismatch will cause `dune build @fmt` to error. When upgrading ocamlformat, update both `.ocamlformat` and this file, run `dune build @fmt --auto-promote` to apply any reformatting, and verify the result.

## Architecture

The library is a single module: `Spreadsheet.Cell` (public name `spreadsheet`, source in `lib/cell.ml` with interface `lib/cell.mli`).

Three key types form the reactive dataflow system:

- **`'a cell`** - Mutable container with cached value, computation (`code`), dependency list (`reads`), and reverse-dependency list (`observers`). Each cell has a unique `id` from a global counter.
- **`'a exp`** - A computation `unit -> 'a * ecell list` that returns a value and the list of cells it read during evaluation.
- **`ecell`** - Existentially wrapped cell (`Pack : 'a cell -> ecell`) enabling heterogeneous cell lists.

The dependency tracking works through two operations:
- **`get`** - If uncached, evaluates the cell's computation, caches the result, records which cells were read, and registers this cell as an observer of each dependency.
- **`set`** / **`invalidate`** - Clears cached values and observer relationships for all transitive dependents, using a list of cells still to visit so that it cannot overflow the stack.

Neel's proof relies on two rules that OCaml's types cannot state, so they are checked at run time. While a cell is evaluated its `code` is `black_hole`, which raises `Cycle`. The `running` flag in `run` makes a nested `run` or a `set` inside a formula raise `Nested_run` or `Set_during_run`. The paper is <https://www.cl.cam.ac.uk/~nk480/ramified-frames-tldi10.pdf>; section 3.1 lists the invariant that `test/laws/test_laws.ml` checks.

The monadic interface (`return`, `let*`, `let+`, `cell`, `get`, `set`, `run`) lets users build dependency graphs declaratively. See test files for usage examples.

## Documentation

The `.mli` uses odoc syntax (`{!val-cell}`, `{!get}`, etc.). When both a type and a value share a name (e.g., `cell`), disambiguate with `{!val-cell}` or `{!type-cell}` to avoid odoc errors.

For every fix or enhancement to the implementation, add a nearby source comment
explaining its origin and purpose. Keep the README comparison, API documentation,
odoc landing page, and changelog aligned. Distinguish fixes to the blog code from
fixes to project-added code, and new behavior from tests or documentation of
existing behavior. Consult historical diffs before attributing a change.

## Known Limitations

- **Evaluation is recursive**: Reading a very deep graph from the top can raise `Stack_overflow`; the graph stays usable (tested in `test/laws/test_limits.ml`).
- **Quadratic lists**: `union` and `remove_observer` are linear per element. The README has measurements.
- **Not thread-safe**: Global mutable state, no synchronization. Single-threaded use only.
- **Observer lists hold strong references**: May prevent GC of unreachable cells.

## CI

GitHub Actions workflow in `.github/workflows/ci.yml`. Uses `ocaml/setup-ocaml@v3` with its default opam/switch caching. Its deprecated `dune-cache` input is intentionally omitted.

Build matrix: `{ubuntu, macos, windows} x {OCaml 5.5}`. A quality job (doc, fmt, opam) runs on ubuntu-latest. Generated opam metadata is checked for drift.

## Dependencies

- **OCaml 5.5+**, **Dune 3.24+**
- **alcotest** - Testing framework
- **qcheck-core**, **qcheck-alcotest** - Property tests
- **mdx** - Executable README and odoc examples
- **ocamlformat** - Code formatting (version 0.30.0, conventional profile, parse-docstrings enabled)
- **odoc** - Documentation generation

## Modern interface and maintenance

Expose monadic bind as `let*`, with `let+` for mapping. The old `>>=` and unsafe
`reset` exports have been removed; create fresh cells for independent tests.
Do not reintroduce ID reuse or compatibility shims. Keep the original cell
representation, read-set union, and invalidation algorithm small and recognizable.

`dune-project` is the source of package metadata. After editing it, run
`dune build @opam --auto-promote` and review the regenerated `spreadsheet.opam`.
Examples live in `examples/`; their output fixtures run under `dune runtest`.
MDX also checks README OCaml blocks and `doc/index.mld`. The
`%{cmi:...}` dependencies in those stanzas are needed: MDX 0.5 runs in a sandbox,
and without them a clean build fails with "Unbound module Spreadsheet".
