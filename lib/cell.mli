(** Typed, lazy spreadsheet cells with dynamic dependency tracking.

    Based on Neel Krishnaswami's
    {{:https://semantic-domain.blogspot.com/2015/07/how-to-implement-spreadsheet.html}How
     to implement a spreadsheet}. A cell caches its value and records the cells
    read by its formula. {!set} invalidates that cache and its transitive
    dependents; the next {!get} recomputes only what it needs.

    {1 Project adaptations}

    This is an adaptation of the blog code. The project fixes the read-set
    union's empty-left case, exposes Neel's bind as [let*] instead of [>>=], and
    adds [let+] for mapping. The implementation is packaged as
    [Spreadsheet.Cell], with this interface keeping cells and expressions
    abstract. The cell representation and caching/invalidation approach remain
    Neel's.

    Neel's
    {{:https://www.cl.cam.ac.uk/~nk480/ramified-frames-tldi10.pdf}correctness
     proof} relies on two rules that OCaml's types cannot state: formulas do not
    update cells, and the dependency graph has no cycles. This project checks
    them while the program runs and raises {!Set_during_run}, {!Nested_run} or
    {!Cycle}. The blog code gave a stale value or [Stack_overflow] instead.

    A [reset] helper added by this project, not by Neel, has been removed:
    resetting IDs could corrupt dependency tracking for surviving cells. Create
    fresh cells for independent graphs. The README records the changes and their
    history.

    {1 Example}

    {[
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
      assert (run (get sum) = 102)
    ]}

    {1 Evaluation contract}

    Formulas should be pure apart from tracked {!get} operations. {!set} and
    {!run} belong outside formulas, and raise an exception inside one. Nothing
    detects other effects: mutating a reference stored inside a cell bypasses
    invalidation, so publish changes with {!set} instead.

    Dependencies are dynamic: only the cells actually read during a successful
    evaluation are registered. Exceptions propagate and are not cached; a later
    read retries the formula. Dependencies that completed successfully before an
    exception may retain their own caches.

    This is an educational, single-threaded engine. Evaluating a sufficiently
    deep graph can overflow the stack; the graph remains usable afterwards.
    Observer lists hold strong references. There is no disposal,
    synchronization, or transactional rollback. Use neither concurrent threads
    nor domains, even with separate graphs. *)

exception Cycle
(** Raised by {!run} when evaluating a cell requires that same cell's value. The
    cells involved stay unevaluated: break the cycle with {!set} and read again.

    Only the branches taken count. A formula that mentions itself in a branch
    that is not evaluated is not a cycle. *)

exception Set_during_run
(** Raised by {!set} when called while {!run} is evaluating. The cell is left
    unchanged. *)

exception Nested_run
(** Raised by {!run} when called while another {!run} is evaluating. Inside an
    expression, use [let*] or [let+] with {!get}, which record the read. *)

type 'a cell
(** A mutable formula and its cached value of type ['a]. Cells with different
    value types can participate in the same dependency graph. *)

type 'a exp
(** A computation producing ['a] together with its tracked reads. Expressions
    are reusable, not memoized; cells provide memoization. *)

val return : 'a -> 'a exp
(** [return v] produces [v] without reading any cells. OCaml evaluates [v]
    before calling [return]; this does not delay an arbitrary computation. *)

val ( let* ) : 'a exp -> ('a -> 'b exp) -> 'b exp
(** [let* x = e in f x] evaluates [e], passes its value to [f], and evaluates
    the resulting expression. Reads from both expressions are merged without
    duplicates. This is Neel's monadic bind, expressed as a binding operator. *)

val ( let+ ) : 'a exp -> ('a -> 'b) -> 'b exp
(** [let+ x = e in f x] transforms the result of [e] while preserving its reads.
    Equivalent to [let* x = e in return (f x)]. This mapping convenience is a
    project addition, not part of the blog's API. *)

val cell : 'a exp -> 'a cell exp
(** [cell e] allocates a fresh cell each time the resulting expression is run.
    Its formula [e] is not evaluated until the first {!get}. Allocation itself
    records no dependency on the new cell. *)

val get : 'a cell -> 'a exp
(** [get c] records a read of [c]. When evaluated, it returns the cached value
    or evaluates and caches [c]'s formula, registering its dependencies.

    A formula that raises leaves [c] uncached and is retried on the next read. A
    formula that needs its own value raises {!Cycle}. *)

val set : 'a cell -> 'a exp -> unit
(** [set c e] immediately replaces [c]'s formula and invalidates [c] and all
    cached transitive dependents. Old dependency registrations are removed. No
    formula is evaluated until a subsequent {!get}.

    Even setting an equal value invalidates dependents. A cycle is not noticed
    here, because no formula is evaluated, but by the next read that meets it.

    @raise Set_during_run if called while {!run} is evaluating. *)

val run : 'a exp -> 'a
(** [run e] evaluates [e] and discards its read set. Use at the boundary of a
    computation, never to read dependencies inside a formula. It does not
    disable caching or dependency tracking within cells evaluated by [e].

    @raise Nested_run if called while another [run] is evaluating.
    @raise Cycle if a cell's formula needs that cell's own value. *)
