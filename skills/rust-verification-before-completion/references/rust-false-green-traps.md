# Rust False-Green Traps

Commands that exit `0` while real breakage remains. Watch for every one of these before claiming a Rust change is done.

## Trap 1: `cargo check` passes, `--all-targets` fails
- **Why it happens:** Plain `cargo check` compiles only the library and default binaries. It skips `#[cfg(test)]` unit tests, `tests/*.rs` integration tests, `examples/`, and `benches/`.
- **How to catch it:** Run `cargo check --all-targets` (and `cargo test`).

## Trap 2: `cargo test --lib` passes, doctests fail
- **Why it happens:** Passing `--lib` (or `--test <name>`) skips doc examples in `///` and `//!` comments. After renaming a function, changing a return type, or adjusting an example, unit tests stay green while doctests break.
- **How to catch it:** Run full `cargo test` (or explicitly `cargo test --doc` alongside unit/integration tests).

## Trap 3: Default `cargo test` passes, optional features or `--no-default-features` fail
- **Why it happens:** Code gated behind `#[cfg(feature = "...")]` or `#[cfg(not(feature = "std"))]` is never compiled or tested under default features. Likewise, enabling a non-additive feature can break callers via Cargo feature unification.
- **How to catch it:** Inspect `[features]` in `Cargo.toml` and run `cargo test --no-default-features`, targeted `--features <f>`, and `--all-features` (unless features are explicitly documented as mutually exclusive).

## Trap 4: `cargo test` passes, rustdoc warnings fail CI
- **Why it happens:** Broken intra-doc links (e.g. ``[`OldName`]`` after a rename), unescaped HTML tags, or missing-doc lints are only checked by `rustdoc`, not `rustc` during `cargo test`.
- **How to catch it:** Run `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps`.

## Trap 5: Filtered test run hides regressions or matches 0 tests
- **Why it happens:** `cargo test my_typo` exits `0` with `0 passed; 0 failed`! Similarly, running a single test name proves only that one test, not the crate or workspace.
- **How to catch it:** Always read the `running N tests` and `X passed; Y failed` lines, and run the full crate/workspace suite before claiming everything passes.

## Trap 6: Stale output after a "tiny final edit"
- **Why it happens:** Removing an unused import, tweaking a doc comment, or reformatting can break a doctest, feature-gated import, or unused-variable warning.
- **How to catch it:** Re-run the relevant gates **after** the final edit—never cite output from before the last file change.
