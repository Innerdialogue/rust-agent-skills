# Full Review Checklist

Tick each applicable item. Skip items outside the diff's scope.

## Blocker / Critical

### Soundness and unsafe
- [ ] Every `unsafe` block, function, and impl has a `// SAFETY:` comment stating the invariant and why it holds.
- [ ] Every `unsafe fn` documents its `# Safety` requirements for callers.
- [ ] Safe public APIs cannot be used to cause UB (no unchecked indexing, invalid enum discriminants, or invalid UTF-8 construction).
- [ ] Raw pointer use respects provenance, alignment, and aliasing (`&mut` exclusivity).
- [ ] `MaybeUninit` values are initialized before being read, assumed initialized, or dropped.
- [ ] `transmute` is avoided or justified; sizes, niches, and lifetimes match.
- [ ] Manual `unsafe impl Send` / `unsafe impl Sync` is correct for all contained types.
- [ ] FFI boundaries validate pointers, lengths, lifetimes, and ownership; panics cannot unwind across `extern "C"` (use `extern "C-unwind"` only deliberately).

### Concurrency
- [ ] No data races through shared mutable state.
- [ ] No `std` lock guard held across `.await`.
- [ ] Lock acquisition order is consistent across the codebase.
- [ ] Atomic orderings fit the algorithm (for example, `Release`/`Acquire` pairs for publishing data).
- [ ] Spawned tasks own their data (`'static`) or use scoped threads/tasks correctly.

### Panics and robustness
- [ ] No `unwrap`, `expect`, or indexing on untrusted or caller-provided input in libraries or request handlers.
- [ ] String slicing respects UTF-8 character boundaries.
- [ ] Arithmetic on untrusted sizes uses checked or saturating operations where overflow matters.
- [ ] Recursion on untrusted input (parsers, nested data) has depth limits.

### Security
- [ ] SQL uses bound parameters, not string formatting.
- [ ] No shell command built from untrusted strings; arguments are passed as arrays.
- [ ] Paths from input are checked for traversal (`..`, absolute paths, symlinks).
- [ ] Secrets are not logged, serialized, or included in errors; secret-holding types do not leak through derived `Debug`.
- [ ] Secret comparisons are constant-time where timing matters.
- [ ] TLS certificate verification is not disabled.
- [ ] Tokens and keys come from a cryptographically secure RNG.
- [ ] New dependencies are justified and from trusted sources; `build.rs` does not access the network.

### API and SemVer (libraries)
- [ ] No removed or renamed public items without the appropriate bump.
- [ ] No new public fields on exhaustive structs, or new variants on exhaustive enums, without the appropriate bump (unless `#[non_exhaustive]`).
- [ ] No tightened trait bounds or changed generic parameters without the appropriate bump.
- [ ] Trait changes (new required methods, changed signatures) are treated as breaking.
- [ ] MSRV increases follow project policy.
- [ ] Features remain additive; default features are unchanged or the change is intentional and versioned.

### Data integrity
- [ ] Persistent writes are atomic where partial writes would corrupt data (write a temp file, then rename).
- [ ] Cancellation by `select!` or timeouts does not drop partially processed data.

## Major / Should-fix

### Performance and allocation
- [ ] No avoidable `.clone()`, `.to_owned()`, or `.to_string()` on hot paths.
- [ ] Parameters borrow (`&str`, `&[T]`) when ownership is not needed.
- [ ] No intermediate `collect()` where the iterator can stay lazy.
- [ ] Collections use `with_capacity` when the size is known and it matters.
- [ ] No accidental quadratic patterns (`Vec::contains` in a loop, `insert(0, _)` in a loop).

### Error handling
- [ ] Errors keep their source (`#[source]`, `#[from]`, or context wrappers).
- [ ] Libraries expose typed errors; `anyhow`/`eyre` are reserved for applications.
- [ ] No silently ignored `Result` (`let _ =`, `.ok()`) without a comment explaining why.
- [ ] Messages are actionable and free of sensitive data.

### API design
- [ ] `#[must_use]` on types and functions whose results must not be ignored.
- [ ] Visibility is minimal (`pub(crate)`, `pub(super)` for internals).
- [ ] Public signatures do not expose internal modules or private dependency types.
- [ ] Common trait impls are provided where users expect them.

### Async
- [ ] No blocking calls on async executor threads.
- [ ] Channels are bounded unless unbounded is justified.
- [ ] Timeouts and cancellation are handled; spawned tasks are joined or aborted at shutdown.
- [ ] `select!` branches are cancellation-safe.

### Tests
- [ ] Behaviour changes are covered by tests.
- [ ] Edge cases covered: empty input, one element, boundaries, Unicode, extreme values, error paths.
- [ ] Tests are deterministic (no real time, network, or ordering assumptions).
- [ ] Bug fixes include a regression test.

## Minor / Nit

- [ ] Names follow Rust conventions and conversion prefixes (`as_`, `to_`, `into_`).
- [ ] Idiomatic constructs where they improve clarity.
- [ ] Public docs include `# Errors`, `# Panics`, and `# Safety` where applicable.
- [ ] Comments explain why, not what; no stale comments or commented-out code.
- [ ] Formatting matches `cargo fmt`; pedantic clippy notes only if the project opts in.
- [ ] Imports are organized like the rest of the codebase.
