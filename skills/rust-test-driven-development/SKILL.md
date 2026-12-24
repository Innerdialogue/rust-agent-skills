---
name: rust-test-driven-development
description: Drive Rust feature work and bug fixes with strict Red-Green-Refactor in Cargo — write the test first (unit test, integration test, doc-test, or compile-time type contract), run it and confirm it fails for the right reason (assertion failure or the intended compile error, not a typo or missing import), write the smallest idiomatic implementation that passes, then refactor while the unmodified suite stays green under cargo test, cargo check --all-targets, and RUSTDOCFLAGS="-D warnings" cargo doc --no-deps. Use before writing implementation code for any new Rust behaviour, and for every bug fix before touching the fix.
---

# Rust Test-Driven Development

## Overview

Write the test first. Watch it fail. Write the minimal Rust that makes it pass. Refactor while it stays green.

**Core principle:** if you did not watch the test fail, you do not know that it tests the right thing. In Rust this matters twice: a test that "fails" because of a missing import, a typo, or a wrong crate path proves nothing about behaviour, and code that merely compiles proves nothing about correctness.

**Violating the letter of the rules is violating the spirit of the rules.**

## When to Use

**Always:**

- New functions, methods, types, modules, and public API behaviour.
- Bug fixes (the regression test is the red step).
- Behaviour changes to existing code.
- Refactoring that must preserve behaviour (lock behaviour with tests first if none exist).

**Exceptions (confirm with your human partner):**

- Throwaway spikes used only to learn an API; discard the spike, then start with TDD.
- Generated code (for example `bindgen` output) — test the hand-written wrapper instead.
- Pure configuration (`Cargo.toml`, feature lists) — verify with the Cargo gates instead.

Thinking "skip TDD just this once"? Stop. That is rationalisation.

## The Iron Law for Rust

```text
NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST
```

Wrote production code before the test? Delete it. Do not keep it "as reference", do not "adapt" it while writing tests, do not look at it. Implement fresh from the tests.

### Watch it fail for the *right* reason

A red step is valid only when the failure is the behaviour you specified:

| Observed red | Valid? | What to do |
|---|---|---|
| assertion `left == right` failed: `<your message>` | Yes | Proceed to green. |
| `panicked at ...: <your message>` from `assert!` / `panic!` in the test | Yes | Proceed to green. |
| Intended compile error from a type contract (for example E0277 `... cannot be sent between threads safely`, or a `compile_fail` doc-test that fails to compile) | Yes, for compile-time contracts | Proceed to green. |
| `error[E0433]` / `error[E0425]` unresolved import or name because the item does not exist yet | Only as the very first red of a brand-new item | Add the smallest signature stub that compiles (for example a function returning `Default::default()`, an empty `Vec`, or `None`), then re-run until the failure is an assertion. |
| `error[E0432]`, `error[E0425]` from a typo, wrong path, or missing `use` in the test | No | Fix the test, re-run. |
| Syntax error, mismatched delimiters | No | Fix the test, re-run. |
| Test passes immediately | No | You are testing existing behaviour, or the test is wrong. Fix the test. |

Record the red output (test name, assertion message, `left`/`right`) before writing implementation code. You will compare it with the green run.

## Rust TDD Surfaces

Pick the surface that matches the contract you are specifying. Prefer the outermost surface that can express the behaviour.

### 1. Unit tests — `#[cfg(test)] mod tests`

For logic inside a module, including `pub(crate)` helpers.

```rust
#[cfg(test)]
mod tests {
    use super::parse_port;

    #[test]
    fn rejects_port_above_u16_range() {
        assert_eq!(
            parse_port("70000"),
            Err(ParsePortError::OutOfRange),
            "ports above 65535 must be rejected"
        );
    }
}
```

Run one test while iterating: `cargo test rejects_port_above_u16_range`.

### 2. Integration tests — `tests/*.rs`

For public behaviour as an external caller sees it. Integration tests can only use the crate's public API, which keeps tests honest.

```rust
use my_crate::sliding_windows;

#[test]
fn windows_cover_every_full_slice() {
    let items = [1, 2, 3, 4, 5];
    let windows: Vec<&[i32]> = sliding_windows(&items, 3).collect();
    assert_eq!(windows, vec![&[1, 2, 3][..], &[2, 3, 4][..], &[3, 4, 5][..]]);
}
```

Run a single target: `cargo test --test spec`.

### 3. Doc-tests — `cargo test --doc`

For public API ergonomics and documented examples. A doc-test is compiled as a separate crate, so it proves the example a user would copy actually works. Write the example with assertions first; `cargo test --doc` is the red/green run. Keep `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` green so examples and links stay valid.

A `compile_fail` doc-test specifies what must *not* compile:

````rust
/// ```compile_fail
/// let token = my_crate::Token::new_unchecked("x"); // private constructor
/// ```
````

### 4. Compile-time type contracts

Some requirements are "this must (not) compile": `Send`/`Sync` guarantees, sealed traits, typestate transitions, `#[must_use]`. Express them as tests that fail to compile in red and compile in green, or use small helper functions checked by the compiler:

```rust
#[cfg(test)]
mod contracts {
    fn assert_send<T: Send>() {}
    fn assert_sync<T: Sync>() {}

    #[test]
    fn session_is_send_and_sync() {
        assert_send::<super::Session>();
        assert_sync::<super::Session>();
    }
}
```

If the contract is broken, `cargo test --no-run` fails with a trait-bound error. Check each expected-fail target individually (`cargo test --no-run --test <name>`) so Cargo cannot stop before reporting it.

See [references/test-surfaces.md](references/test-surfaces.md) for details and commands.

## Red-Green-Refactor

### RED — write one failing test

- One behaviour, a name that describes it, real code (no mocks unless unavoidable).
- Assert on observable results with explicit messages you control, for example `assert_eq!(got, want, "truncation counts characters, not bytes")`. Messages you write are stable across toolchain versions and make the red output unambiguous.
- Cover the edge the implementation is most likely to get wrong (empty input, boundaries, overflow, multi-byte UTF-8).

### Verify RED — mandatory

```bash
cargo test --test spec        # or: cargo test <unit_test_name>, cargo test --doc
```

Confirm the test fails (exit code 101 for a failing test run), the message is the one you expected, and the cause is missing behaviour. See the table above.

### GREEN — minimal idiomatic code

Write the smallest code that passes the test and the rest of the suite.

- No speculative generics, trait abstractions, feature flags, or dependencies.
- No `.unwrap()` / `.expect()` shortcuts in production paths to silence errors the API should return; return `Result`/`Option` as the contract requires.
- No `todo!()`, `unimplemented!()`, or `dbg!` left behind.
- Do not change the test to make it pass.

### Verify GREEN — mandatory

```bash
cargo test
cargo check --all-targets
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
```

"All tests" means the whole crate or workspace suite (`cargo test --workspace` where relevant, plus `cargo test --doc`), not only the test you wrote. Report any failure by name, including failures you did not cause.

### REFACTOR — clean up while green

Only after green. Remove duplication, improve names, extract helpers, replace clones with borrows where the signature allows. Do not change the tests and do not add behaviour. After refactoring, re-run the green gates, plus `cargo fmt --check` and `cargo clippy --all-targets -- -D warnings` when those tools are installed.

### Repeat

Write the next failing test for the next behaviour or edge case.

## Bug Fixes

1. Write a regression test that reproduces the reported bug through the public API.
2. Run it and watch it fail with the bug's symptom (the red proof). If it passes, the test does not reproduce the bug; fix the test.
3. Fix the cause, not the symptom.
4. Run the full suite; keep the regression test permanently.

## Anti-patterns and Rationalisations

| Anti-pattern | Why it fails | Do instead |
|---|---|---|
| Testing private internals | Locks the implementation; refactoring breaks tests without behaviour changing | Test public contracts via `tests/` or the public module API |
| Weakening an assertion or adding `#[ignore]` to get green | Hides the defect the test exists to catch | Fix the code; if the spec changed, change the test deliberately and record why |
| Skipping the red proof on bug fixes | The test may not reproduce the bug | Always run the regression test before the fix |
| Mocking where plain data or a small trait suffices | Tests assert on mock behaviour, not real behaviour | Pass real values; introduce a trait only at a real boundary (I/O, clock, network) |
| "It compiles, so it works" | The compiler checks types, not behaviour | Run the tests; keep doc-tests and rustdoc warnings as gates |
| Writing tests after the code | Tests-after are biased by the code and never proved they can fail | Write the test first and watch it fail |
| Deleting a red test because it is "too hard" | Hard-to-test code is usually hard-to-use code | Simplify the design the test is asking for |

More detail: [references/red-green-refactor.md](references/red-green-refactor.md) and [references/anti-patterns.md](references/anti-patterns.md).

## Fixtures

`fixtures/` contains three red/green pairs with shared, unmodified test suites: integration-test TDD (sliding windows), doc-test TDD (Unicode initials), and a bug-fix regression (UTF-8 truncation). Run `sh fixtures/verify.sh`; see [fixtures/README.md](fixtures/README.md).

## Verification Checklist

Before marking work complete:

- [ ] Every new behaviour has a test written before its implementation
- [ ] Each test was watched failing for the expected reason (assertion or intended compile-contract failure, not a typo)
- [ ] Minimal idiomatic code was written to pass each test
- [ ] `cargo test` (whole suite, including `--doc`) passes
- [ ] `cargo check --all-targets` passes without warnings
- [ ] `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` passes
- [ ] `cargo fmt --check` and `cargo clippy --all-targets -- -D warnings` pass when installed
- [ ] No `#[ignore]`, weakened assertions, or leftover `todo!`/`dbg!`
- [ ] Edge cases and error paths are covered

Can't check all boxes? You skipped TDD. Start over.

## Attribution

Inspired by `skills/test-driven-development/SKILL.md` in [obra/superpowers](https://github.com/obra/superpowers) (MIT License, `Copyright (c) 2025 Jesse Vincent`): the Iron Law ("no production code without a failing test first"), the Red-Green-Refactor cycle with mandatory verification of red and green, the guidance on good tests, and the list of common rationalisations. The Rust-specific workflow (Cargo test surfaces, right-reason red diagnosis for compiler errors, type-contract tests, Cargo verification gates) and the fixtures here are original.
