(lang dune 3.24)

(name spreadsheet)

(generate_opam_files true)

(using mdx 0.5)

(source
 (github FranklinChen/spreadsheet-ocaml))

(authors "Franklin Chen <franklinchen@franklinchen.com>")

(maintainers "Franklin Chen <franklinchen@franklinchen.com>")

(license BSD-3-Clause)

(documentation https://github.com/FranklinChen/spreadsheet-ocaml)

(package
 (name spreadsheet)
 (synopsis "A small, typed spreadsheet engine with dynamic dependency tracking")
 (description
  "An educational implementation of Neel Krishnaswami's dataflow spreadsheet.
Cells cache computations, track their reads, and lazily recompute after updates.
The library has no runtime dependencies outside the OCaml standard library.")
 (depends
  (ocaml (>= 5.5))
  (ocamlformat (and :with-dev-setup (= 0.30.0)))
  (alcotest (and :with-test (>= 1.9.1)))
  (qcheck-core (and :with-test (>= 0.91)))
  (qcheck-alcotest (and :with-test (>= 0.91)))
  (mdx (and :with-test (>= 2.7.0)))
  (odoc (and :with-doc (>= 3.2.1)))))
