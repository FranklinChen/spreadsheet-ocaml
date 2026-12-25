# Contributing

Keep the dataflow engine small enough to read alongside
[Neel Krishnaswami's article](https://semantic-domain.blogspot.com/2015/07/how-to-implement-spreadsheet.html).
Prefer improvements to examples, evidence, documentation, and tooling. Changes to
the core should solve a demonstrated problem without obscuring the model.

Document every departure from the blog code: add a comment beside the affected
implementation explaining the change and why it is needed, then update the
[README comparison](README.md#relationship-to-neels-version), relevant API docs,
`doc/index.mld`, and `CHANGELOG.md`. Identify whether it fixes the original code,
changes the API, or corrects one of our own additions. Cite historical commits
where available, and link behavioral fixes to their regression coverage.

## Setup and verification

Follow the [README setup](README.md#get-started). Development requires OCaml 5.5+,
Dune 3.24+, OCamlFormat 0.30.0, Alcotest, QCheck, MDX, and odoc. Dependencies and their
version constraints live in `dune-project`; `spreadsheet.opam` is generated.

Run all four checks before pushing:

```sh
opam exec -- dune build
opam exec -- dune runtest
opam exec -- dune build @fmt
opam exec -- dune build @doc
```

Also check package metadata when changing dependencies:

```sh
opam lint --strict spreadsheet.opam
git diff --check
```

CI runs `dune build @opam` to check that the generated metadata matches
the committed `spreadsheet.opam`.
Regenerate with `opam exec -- dune build @opam --auto-promote`, then stage
`spreadsheet.opam` alongside `dune-project`.
Local checks validate the active compiler and platform; the full CI matrix checks
the other supported environments.

## Focused commands

```sh
opam exec -- dune exec test/test_spreadsheet.exe
opam exec -- dune exec test/test_semantics.exe
opam exec -- dune exec test/laws/test_laws.exe
opam exec -- dune exec test/laws/test_limits.exe
opam exec -- dune runtest examples
opam exec -- dune runtest doc
opam exec -- dune build @fmt --auto-promote
```

`test/laws` compiles its own copy of `lib/cell.ml` without the interface, so that it
can check reads and observers without adding anything to the public module. A
failure prints the shortest program that it found, and a seed: repeat it with
`QCHECK_SEED=<seed>`. Before trusting a new law, break the engine on purpose and
see the law fail.

To rerun even cached checks, use `opam exec -- dune runtest --force`.
Review MDX or example-output diffs before accepting them with `dune promote`.
Counter effects in tests measure evaluation only; application formulas should be
pure. Test cached graphs before updating inputs, otherwise a passing assertion
may never exercise invalidation. Independent graphs need no global reset.

## Documentation and versions

- Keep the README quick start runnable. Its OCaml blocks are checked with MDX.
  The generated API landing page is `doc/index.mld`, also checked with MDX.
- Use odoc references in `lib/cell.mli`. Disambiguate values and types sharing a
  name with `{!val-cell}` and `{!type-cell}`. `dune build @doc` treats documentation
  warnings as errors in the development profile, explicitly configured by the
  root `dune` file's `(odoc (warnings fatal))` setting.
- Change package constraints in `dune-project`, then run `dune build @opam --auto-promote` to regenerate
  `spreadsheet.opam`. Keep runtime dependencies limited to the standard library.
- When updating OCamlFormat, change its exact version in `.ocamlformat` and
  `dune-project`, and update the README and `AGENTS.md`. Run formatting and all
  four checks. An installed formatter with a different version will fail.
- Keep compiler support in `dune-project`, the CI matrix, and documentation aligned.
  CI tracks patch releases within the listed compiler series. Dependabot proposes
  monthly updates to GitHub Actions.
