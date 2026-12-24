# Classifying Review Comments and Verifying Claims

Classify every comment before editing. The class decides what evidence you need and which gates matter.

## Classification table

| Class | Signals in the comment | Evidence to gather | Rust gates that matter |
|-------|------------------------|--------------------|------------------------|
| Soundness / correctness bug | "panics when…", "overflows", "returns wrong…", "unsound" | A test that reproduces the symptom on the current code | `cargo test` (exact panic/assertion text), Miri if installed for `unsafe` |
| Semver / public API break | "rename", "simplify the signature", "this bound is unnecessary", "make this field public" | Public surface: `pub` items, re-exports, trait impls, auto-traits; downstream/contract tests | `cargo check --all-targets`, contract tests in `tests/`, `cargo semver-checks` if installed |
| Borrow / lifetime / ownership trade-off | "unnecessary clone", "return a reference", "take ownership" | Allocation profile or hot-path evidence; effect on public lifetimes | `cargo check`, public signature diff, benchmarks if relevant |
| Clippy / style | lint names, naming, formatting, idiom | Run the lint | `cargo clippy --all-targets` if installed, `cargo fmt --check` if installed |
| False positive / out of scope | contradicts code or tests, belongs to another change, conflicts with a decision | The code path, the contract test, the decision record | Whatever gate proves the current behaviour is intended |

A single comment can belong to two classes (for example a style change that also alters the public signature). Classify by the highest-risk aspect.

## Baseline first

Before applying anything, record the baseline on the unchanged PR branch:

```sh
cargo check --all-targets
cargo test
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
cargo clippy --all-targets -- -D warnings   # if installed
```

Note pre-existing failures and warnings separately, so a review fix is not blamed for them and a pre-existing failure is not hidden by a fix.

## Reproducing a claimed bug

1. Translate the claim into an input and an expected outcome.
2. Write a test (integration test in `tests/` if it concerns public behaviour).
3. Run it on the unchanged code.
   - Fails with the described symptom → confirmed.
   - Passes → not confirmed. Check whether the reviewer meant a different input, feature set, target, or profile (debug vs release overflow behaviour differs).
   - Does not compile → the claim may be about a different revision; clarify.

Example (fixture pair A): "`preview` panics when `max_bytes` falls inside a multi-byte character." The regression test `preview_never_splits_a_multibyte_char` fails on the original code with:

```text
byte index 2 is not a char boundary; it is inside 'é' (bytes 1..3) of `héllo`
```

That exact text confirms the claim.

## Checking a claimed API or lint concern

- Run the exact command the reviewer implies. A lint claim needs clippy; if clippy is not installed, say it was Not run rather than guessing.
- Read the full diagnostic, including notes. The primary span and the "required by" notes tell you which contract is affected.
- For API concerns, look at callers outside the crate: integration tests in `tests/` compile as separate crates and therefore see only the public API, which makes them good stand-ins for downstream users.

## Clarifying unclear comments

If a comment is ambiguous ("fix the lifetime issue"), restate your understanding and ask before editing. If several comments are related, clarify all of them before implementing any, because one answer may change how the others should be handled.
