---
name: rust-receiving-code-review
description: Evaluate and act on code-review feedback for Rust pull requests with technical rigour — read and classify every comment before editing, verify each claim with rustc, cargo test, cargo check --all-targets, rustdoc and clippy, check Rust-specific regression traps (Send/Sync auto-trait leaks, semver/API breaks, Drop and panic changes, clone vs lifetime churn, unsafe invariants), push back with evidence when a suggestion is wrong, and apply valid fixes one at a time with fresh Cargo gates.
---

# Rust Receiving Code Review

## Overview

Review feedback on a Rust PR is a set of **claims to verify**, not instructions to execute. Rust makes this especially important: many review suggestions compile, pass the tests the reviewer had in mind, and still break something the compiler only reports elsewhere — a lost `Send`/`Sync` auto-trait in a downstream crate, a tightened public signature that downstream callers relied on, a changed panic or `Drop` order, or an eroded `unsafe` invariant.

**Core principle:** classify first, verify with the toolchain, then either apply the fix in a small verified step or push back with evidence. No performative agreement ("You're absolutely right!"), no blind edits.

## When to Use

- You receive review comments on a Rust PR (inline comments, a review summary, or a reviewer's patch suggestion) and need to decide what to do with each.
- A reviewer suggests a "simpler" or "cleaner" change (`Arc` → `Rc`, `impl AsRef<str>` → `&str`, remove a `.clone()`, add `unwrap`, drop `#[non_exhaustive]`).
- A reviewer reports a bug, panic, or edge case and you must confirm it before and after fixing.
- Review feedback conflicts with an existing contract, public API guarantee, MSRV, or feature matrix.

**When NOT to use:**

- Writing a review of someone else's diff (use a review skill instead).
- Behaviour-preserving restructuring you initiated yourself (`rust-safe-refactor`).
- Investigating a bug with no review feedback involved (`rust-systematic-debugging`).

## Workflow

### 1. Read and classify every comment before touching code

Read the whole review first, including replies. Record each comment in a short table before editing anything, because comments are often related and one fix can invalidate another.

| Class | Typical Rust examples | Default action |
|-------|----------------------|----------------|
| **Soundness / correctness bug** | panic on a UTF-8 char boundary, overflow in debug, wrong error mapping, unsound `unsafe` | Reproduce with a failing test, then fix |
| **Semver / public API break** | signature or trait-bound change, removed re-export, removed `#[non_exhaustive]`, changed error type | Check public surface and MSRV/semver policy before accepting |
| **Borrow / lifetime / ownership trade-off** | "remove this `.clone()`", "return `&str` instead of `String`", "take `&self`" | Weigh allocation cost against signature/lifetime churn visible to callers |
| **Clippy / style suggestion** | naming, `needless_*`, formatting, idiom | Low risk; still run the gates, watch for hidden behaviour changes |
| **False positive / out of scope** | reviewer misread the code, suggestion belongs to another PR, conflicts with a stated decision | Push back with evidence, or defer explicitly |

If any comment is unclear, ask about it before implementing any related item. Partial understanding leads to wrong edits. See `references/classifying-review-comments.md`.

### 2. Verify each claim against the real toolchain

Do not trust reviewer prose, and do not trust your own memory of the code. Establish a baseline, then reproduce the claim:

```sh
cargo check --all-targets                 # lib, bins, tests, examples, benches compile
cargo test                                # behaviour, including doctests
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
cargo clippy --all-targets -- -D warnings # only if clippy is installed
cargo fmt --check                         # only if rustfmt is installed
```

- **Claimed bug:** write (or reuse) a test that demonstrates it. If it fails on the current code with the described symptom, the claim is confirmed. If it passes, the claim is unconfirmed — investigate before changing code.
- **Claimed compile/lint issue:** run the exact command and read the exact diagnostic; confirm the line and the lint name.
- **Claimed API concern:** check the public surface (`pub`, re-exports, trait impls, auto-traits) and any downstream/contract tests.
- Respect project features, targets and MSRV: run the relevant feature legs (`--no-default-features`, `--all-features`) when the comment touches feature-gated code.

A green `cargo check` proves compilation, not correct behaviour. A passing test suite proves only what it asserts — check whether the contract in question is asserted at all (for example `Send + Sync` is only checked if a test or caller requires it).

### 3. Check Rust-specific regression traps before applying a suggestion

Before applying any suggestion, even one that looks obviously right, check whether it triggers one of these traps (details in `references/rust-regression-traps.md`):

1. **Silent `Send`/`Sync` auto-trait loss.** Replacing `Arc`/`Mutex`/`RwLock` with `Rc`/`RefCell`, or storing `dyn Trait` without `+ Send + Sync`, compiles locally but breaks callers that move or share the type across threads. Check with a compile-time assertion such as `fn assert_send_sync<T: Send + Sync>() {}`.
2. **Public API / semver breaks.** Tightening a parameter (`impl AsRef<str>`/`impl Into<String>` → `&str`), changing a return or error type, adding a trait bound, removing `#[non_exhaustive]`, narrowing visibility, or removing a re-export can break downstream callers even when the crate's own unit tests pass.
3. **`Drop` order and side effects.** Reordering fields, replacing a guard with a manual unlock, or moving a value into a temporary changes when destructors run (lock release, flush, file close, metrics).
4. **Panic and error-type changes.** Swapping `Result` for `unwrap`/`expect`, changing which error variant is returned, or changing overflow behaviour (debug panic vs release wrap) alters the contract.
5. **`.clone()` removal vs lifetime-signature churn.** Removing a clone may require adding lifetime parameters or changing a public signature from owned to borrowed; that can be a breaking change or spread lifetimes through callers.
6. **`unsafe` invariant erosion.** A "simplification" around `unsafe` code can remove the check that upheld its safety invariant, or make a safe public API unsound.
7. **Feature, macro and MSRV impact.** A suggestion may use an API newer than the crate's `rust-version`, or only compile under some feature combination.

### 4. Decide: apply, adapt, or push back

- **Valid:** the claim reproduces and the fix does not break any contract → apply it stepwise (below).
- **Valid concern, flawed fix:** the reviewer found a real issue but the proposed fix breaks a contract → fix the issue a different way and explain why, citing the evidence.
- **False positive / contract-breaking:** push back with evidence (below).
- **Out of scope:** acknowledge, defer to a follow-up, and do not mix it into the current change.

### 5. Evidence-based pushback protocol

Push back technically, without defensiveness:

1. **State the suggestion** in one sentence, restated accurately.
2. **State the check you ran**, exactly (command and result).
3. **Cite the evidence:** the exact compiler error (code and message), the failing contract test and its assertion output, or the documented constraint (MSRV, semver policy, feature matrix).
4. **Offer the alternative** if one exists (keep the current design, or a fix that preserves the contract).

Example:

> Suggestion: replace `Arc<Mutex<_>>` with `Rc<RefCell<_>>` to avoid atomic overhead. Checked: after applying it locally, `cargo test --no-run` fails with `error[E0277]: `Rc<RefCell<...>>` cannot be sent between threads safely`, because the contract test `registry_can_be_shared_across_threads` requires `Registry: Send + Sync`. Keeping `Arc<Mutex<_>>`; happy to revisit if the type is meant to become thread-local.

If you cannot verify a claim, say so and name what would be needed, rather than applying it on faith. If you pushed back and later find you were wrong, state the correction factually and apply the fix.

### 6. Apply valid fixes stepwise with fresh gates

1. Order fixes: correctness/soundness first, then API/contract issues, then simple and style fixes.
2. Apply **one** review item at a time.
3. For a confirmed bug, add or keep a regression test that fails before the fix and passes after.
4. After each item, run fresh gates:
   ```sh
   cargo check --all-targets
   cargo test
   RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
   cargo clippy --all-targets -- -D warnings   # if installed
   ```
5. Compare against the baseline. If a gate that passed before now fails, revert that item and re-evaluate it (it may be a trap from step 3).
6. Never weaken a test, delete an assertion, add `#[allow(...)]`, or relax a bound just to make a reviewer's suggestion compile.

## Stop / Escalation Triggers

Stop and ask the PR owner (or report back) when:

- A suggestion would change the public API or semver guarantees and the project's policy is unclear.
- A suggestion conflicts with an earlier decision by the owner.
- Verification needs a tool, target, or environment that is not available.
- Applying a fix causes cascading failures beyond the reviewed change.
- Review comments contradict each other.

## Reporting

For each review comment, report: its class, the verification command and result, the decision (applied / adapted / pushed back / deferred), and the evidence. Report checks as Passed, Expected Fail, Failed, SKIP, or Not run. Never claim a check ran if it did not.

## Fixtures

`fixtures/` contains three review-response pairs with shared contract tests: a valid bug-fix suggestion, a rejected suggestion that silently drops `Send + Sync`, and a rejected suggestion that breaks the public API. Run `sh fixtures/verify.sh`. See `fixtures/README.md`.

## Attribution

Inspired by `skills/receiving-code-review/SKILL.md` in [obra/superpowers](https://github.com/obra/superpowers) (MIT License): the "verify before implementing" pattern, classifying and clarifying feedback before acting, avoiding performative agreement, and reasoned technical pushback. The Rust-specific workflow, regression traps, and fixtures here are original.
