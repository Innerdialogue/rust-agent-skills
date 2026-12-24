# Testing Legacy and Replacement Paths, and the Removal Checklist

## Two complementary test files

### Legacy parity (`tests/legacy_parity.rs`)

```rust
#![allow(deprecated)]

#[test]
fn legacy_millis_constructor_matches_replacement() {
    for ms in [0, 1, 250, 60_000, u64::MAX] {
        assert_eq!(
            depmig_a_duration::timeout_ms(ms),
            depmig_a_duration::Duration::from_millis(ms)
        );
    }
}
```

- `#![allow(deprecated)]` is scoped to this file only.
- Assert equivalence between old and new, including edge cases (overflow, empty input, error paths).
- Use full paths (`crate_name::old_item`) rather than `use` imports if you want a premature removal to report `cannot find function/type ...` (E0425/E0412) instead of an unresolved-import error (E0432).
- If the shim is deleted too early, this file fails to compile: that is the signal.

### Migrated caller (`tests/migrated_caller.rs`)

```rust
#![deny(deprecated)]

#[test]
fn migrated_caller_uses_duration_constructors() {
    assert_eq!(depmig_a_duration::Duration::from_millis(250).as_millis(), 250);
}
```

- Acts like a downstream crate that has migrated and enforces it.
- Any use of a deprecated item fails compilation with `use of deprecated ...: <note>`.
- Also catches new code that accidentally calls the shim.

### Feature-gated legacy

- Legacy test file: `#![cfg(feature = "compat")]` + `#![allow(deprecated)]`.
- New test file: `#![deny(deprecated)]`, compiled in all feature combinations.
- Run both `cargo test` and `cargo test --no-default-features`. With `--no-default-features`, the legacy file compiles to zero tests and the new tests must still pass.

## Gates

```sh
cargo check --all-targets
cargo test
cargo test --no-default-features                          # with a compat/legacy feature
cargo test --all-features
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
RUSTFLAGS="-D deprecated" cargo check --all-targets --workspace   # leftover internal uses
cargo clippy --all-targets -- -D warnings                 # if clippy is installed
cargo fmt --check                                         # if rustfmt is installed
cargo semver-checks                                       # optional, if installed
```

Rustdoc with `-D warnings` is valuable during migrations because renamed or moved items often leave broken intra-doc links (`[`OldName`]`) in docs.

## Doctests

Doctests are compiled like downstream code, so a doctest that uses a deprecated item prints a `deprecated` warning during `cargo test`. A warning does not fail the run, so read the doctest output. Migrate doctests to the replacement unless they intentionally document the legacy API.

## Major-version removal checklist

1. **Timing:** the item was deprecated in a published minor release before this major release.
2. **Communication:** changelog and migration guide list each removed item and its replacement, with before/after snippets.
3. **Zero internal users:** search the workspace, examples, benches, and docs for old names:
   ```sh
   rg -n '\btimeout_ms\b|\bTimeout\b'
   RUSTFLAGS="-D deprecated" cargo check --all-targets --workspace
   ```
4. **Remove together:** the shim, its legacy parity tests, `#[doc(alias)]` pointing at removed names where no longer useful, and the `compat`/`legacy` feature and its `default` entry.
5. **Separate concerns:** do not bundle an MSRV bump or edition change silently; call them out in the major release notes if included.
6. **Verify:**
   ```sh
   cargo check --all-targets --all-features
   cargo test --all-features
   RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features
   ```
7. **Optional semver check:** if `cargo-semver-checks` is installed, run `cargo semver-checks` against the previous release. Removed public items should appear as major changes; investigate any other reported break. If it is not installed, report `Not run`.

## Interpreting failures

| Symptom | Meaning |
|---------|---------|
| `cannot find function `x` in crate ...` in legacy parity test | Old API removed without a deprecation window |
| `use of deprecated ... : use `Y` instead` under `#![deny(deprecated)]` | Caller not migrated; the note names the replacement |
| `unresolved import ... no `x` in the root` + `the item is gated behind the `compat` feature` with `--no-default-features` | Part of the replacement API is gated behind the legacy feature |
| Legacy parity assertion failure | Shim is not behaviour-equivalent to the replacement |
