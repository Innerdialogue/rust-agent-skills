---
name: rust-compile-fail-tests
description: Verify negative type-system guarantees in Rust with trybuild UI tests and compile_fail doc-tests — ensure invalid API usage (Send/Sync violations, lifetime escapes, sealed traits, typestate misuse, proc-macro diagnostics) stays a compile error across refactors. Use when designing type-safe libraries, proc macros, lifetimes, or safety-critical APIs.
---

# Rust Compile-Fail Tests

Normal tests prove valid code compiles and behaves correctly. Compile-fail tests prove *invalid* usage is rejected by `rustc` — locking in typestate transitions, lifetime bounds, `!Send`/`!Sync` invariants, sealed traits, and proc-macro error diagnostics across refactors.

## When to Use (and When Not To)

**Use when:**
- Your API relies on the Rust type system to prevent misuse (typestate machines, branded indices, lifetime-scoped guards, `!Send` handles, sealed traits).
- You author procedural or declarative macros and want to guarantee helpful, span-accurate compiler error messages.
- A refactor could accidentally relax a trait bound or lifetime constraint and silently allow unsound or invalid caller code.

**Do not use when:**
- A runtime invariant is what you actually want to verify (use regular unit/property tests).
- You just want to assert that a type *implements* a trait (`Send`, `Sync`, `Unpin`, `Clone`) — use a zero-cost positive static assertion (`fn assert_send<T: Send>() {}`) instead of `trybuild`.

## Core Rules

1. **Always verify the *exact* reason compilation failed.** A compile-fail test that fails due to a missing import, syntax error, or wrong crate name is a false green. With `trybuild`, inspect the generated `.stderr` snapshot; with doc-tests, pin the error code (`compile_fail,E0277`) where stable.
2. **Use `trybuild` for serious negative contracts and proc-macro diagnostics.** `trybuild` compares full compiler `.stderr` output, supports sibling `.pass` tests to prove the test setup itself compiles, and keeps test files clean under `tests/ui/`.
3. **Pair every `.compile_fail` case with a minimal valid baseline (or `.pass` case).** Proving that changing *only* the forbidden line makes the file compile eliminates false-green compile-fail tests caused by broken imports or setup.
4. **Keep UI test files tiny and single-purpose.** Test one forbidden pattern per file (`tests/ui/cannot_send_guard.rs`, `tests/ui/use_after_close.rs`) so compiler diagnostics stay short and readable.
5. **Handle `rustc` diagnostic drift deliberately.** Compiler wording changes across Rust releases. Pin UI test verification to a specific toolchain in CI (e.g., MSRV or a pinned stable version) or gate `trybuild` behind an environment variable / CI job so routine compiler upgrades do not break unrelated contributors.
6. **Do not commit `TRYBUILD=overwrite` blindly.** Review every `.stderr` diff carefully to confirm the error still flags the intended constraint on the right span.

## Before / After

### Bad: unverified `compile_fail` doc-test passing because of a typo

```rust
/// ```compile_fail
/// // FALSE GREEN: `MyGuard` wasn't even imported (E0433),
/// // so this never actually tested the !Send bound!
/// fn assert_send<T: Send>() {}
/// assert_send::<MyGuard>();
/// ```
```

### Good: `trybuild` UI test with checked `.stderr` + positive sanity check

```rust
// tests/compile_fail.rs
#[test]
fn ui_contracts() {
    let t = trybuild::TestCases::new();
    t.pass("tests/ui/valid_transition.rs");
    t.compile_fail("tests/ui/invalid_transition.rs");
    t.compile_fail("tests/ui/guard_not_send.rs");
}
```

```rust
// tests/ui/guard_not_send.rs
use my_crate::LocalGuard;

fn require_send<T: Send>() {}

fn main() {
    require_send::<LocalGuard<'_>>();
}
```

### Cargo Setup & Commands

```toml
[dev-dependencies]
trybuild = "1"
```

```bash
# Run UI tests against committed .stderr snapshots
cargo test --test compile_fail

# Generate or update .stderr files after verifying the failure reason
TRYBUILD=overwrite cargo test --test compile_fail
```

## Common Anti-Patterns

- **False-green `compile_fail` tests.** Failing due to an unresolved path (`E0433`), wrong argument count, or missing feature instead of the target type-system error.
- **Stuffing 10 unrelated errors into one `trybuild` file.** Earlier errors can suppress later type-check errors in `rustc`, leaving half the cases untested.
- **Running `trybuild` on beta/nightly without gating.** Nightly diagnostic phrasing churns frequently; run `trybuild` on a pinned stable toolchain in CI.
- **Using `trybuild` for positive trait checks.** Checking that `Foo: Send + Sync` needs zero external crates — write `const _: fn() = || { fn check<T: Send + Sync>() {} check::<Foo>(); };` in a regular test.

## Stop Rules

- **Stop and inspect `.stderr`** whenever a `trybuild` test fails after a `rustc` upgrade — distinguish harmless diagnostic formatting changes from a real regression where invalid code started compiling.
- **Stop and use a regular positive compile test** if you only need to assert that a type *does* implement a trait or that a lifetime *does* compile.
- **Stop and split the file** if a single `.compile_fail` test produces more than one unrelated compiler error.

## References

- [references/trybuild-workflow.md](references/trybuild-workflow.md) — Setting up `trybuild`, managing `.stderr` files across `rustc` versions, and CI gating patterns.
- [references/negative-type-contracts.md](references/negative-type-contracts.md) — Templates for testing `!Send`/`!Sync`, lifetime escape prevention, sealed traits, typestate misuse, and `compile_fail` doc-tests vs `trybuild`.
