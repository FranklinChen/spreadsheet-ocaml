# Changelog

## Unreleased

### Changed

- Require OCaml 5.5+ and Dune 3.24+; pin OCamlFormat 0.30.0 for development.
- Expose monadic bind as `let*` and add `let+` for mapping results. Neither
  changes how dependencies are tracked.
- Refresh CI for OCaml 5.5 on Linux, macOS, and Windows, with current
  checkout actions, minimal permissions, cancellation of superseded runs, and
  generated-package checks. Add monthly GitHub Actions dependency updates.
- Use setup-ocaml's default opam/switch caching; omit its deprecated `dune-cache`
  input.
- `set` and `run` raise an exception inside a formula, where they could leave a
  stale value in the cache. Code that did this must use `let*` or `let+` with
  `get`, or move the update outside the formula.
- Use Dune's MDX extension 0.5, which sandboxes README and odoc example checks,
  and declare the interface files that the examples need. Without them a clean
  build failed.
- Check example output with Dune's `tests` stanza instead of hand-written rules.
- Rewrite setup, API contracts, limitations, and contributor documentation.
- Record provenance and rationale for departures from the blog in the README,
  generated documentation, and comments at the affected implementation points.

### Removed

- The `>>=` operator. Replace `expression >>= fun x -> body` with
  `let* x = expression in body`; use `let+` when the body returns a plain value.
- The unsafe `reset` helper. Remove calls to `reset ()` and create fresh cells
  for each test or graph. Resetting IDs while old cells were live could silently
  drop dependencies. Cell IDs now remain unique across graphs.

### Added

- `Cycle`, raised when a cell's formula needs that cell's own value, and
  `Set_during_run` and `Nested_run` for the misuse described above.
- Property tests of the invariant in Neel's TLDI 2010 paper, on random programs,
  with cycles, failures and misuse; and tests with a very small stack. They
  replace the seeded model test and the `test_spreadsheet_extra` examples.
- An invoice example, which shows the formulas that each edit recomputes.
- What Neel's proof covers and what holds each of its rules here, and measured
  costs, in the README.
- Runnable basic and conditional examples with checked output.
- MDX checks for README and odoc landing-page examples.
- Behavioral tests for caching, inactive-branch detachment, formula replacement,
  exception retry, and allocation.
- Explicit compiler and development dependency constraints in generated metadata.

### Fixed

- Check files out with LF line endings on every system. With CRLF, as Git writes
  by default on Windows, MDX changed the README and the tests failed.
- An update to a deep graph can no longer stop at `Stack_overflow` part of the
  way, which left old values in the cells that it had not reached. This was in
  the blog code. Invalidation now keeps a list of cells still to visit, in the
  same order, instead of recursing.
- Explicitly make odoc warnings fatal in the development profile, so the local
  and CI documentation checks enforce the policy advertised by the workflow.

## Earlier history

- **2015 (`90c10c4`):** Correct the blog's `union` base case to return `ys`.
  This is the historical dependency-tracking bug fix.
- **2025 (`332dbcc`):** Introduce Dune packaging and GitHub Actions; move from
  `DefaultSpreadsheet.Cell : Spreadsheet.CELL` to `Spreadsheet.Cell` with a
  separate `.mli`, retaining abstract cell and expression types.
- **February 2026 (`30c6a74`):** Expand Alcotest coverage and API documentation;
  add the project-specific `reset` helper and a comment documenting the existing
  union correction. Despite the commit message mentioning the fix, the diff
  confirms that `union` already returned `ys` before this commit. The unsafe
  reset extension is removed in the unreleased changes above.
