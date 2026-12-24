---
name: rust-code-simplification
description: Use this when simplifying working Rust code for clarity without changing behaviour—flattening nested control flow, replacing noisy manual loops with readable iterators, and removing redundant clones, allocations, boolean verbosity, or pass-through helpers while keeping existing tests unmodified.
---

# Rust Code Simplification

Make **already-working** Rust code easier to read, understand, and maintain while preserving exact observable behaviour. The goal is faster comprehension—not fewer lines, cleverer one-liners, or architectural redesign.

## When to Use (and When Not To)

- **Use this skill** when working, tested Rust code feels heavier than necessary: deep `if`/`match`/`if let` nesting, verbose index/accumulator loops, redundant `.clone()`/`.to_string()` or intermediate allocations, boolean verbosity, or dead/pass-through local helpers—including on a recent diff, a single module, or a pasted function.
- **Do not use this skill** for:
  - Fixing failing tests, panics, or logic bugs (use `rust-systematic-debugging` first; never bundle bug fixes into a simplification pass).
  - Redesigning module/crate boundaries, narrowing `pub` surfaces across a workspace, or replacing leaky seams (use `rust-codebase-architecture` instead).
  - Read-only pull-request or diff review without editing code (use a code-review skill instead).
  - Code that is already clear, hot-path code without benchmark proof, or `unsafe` blocks whose invariants are not fully verified.

## Core Principles

1. **Preserve behaviour strictly.** Every input, output, public signature, trait/semver bound, error variant and message, panic condition, side effect, and evaluation order must stay identical.
2. **Clarity over cleverness.** Only simplify when a reader understands the new code faster than the original. Fewer lines with denser types or chained combinators is a regression, not a win.
3. **Match project conventions.** Follow the crate's existing edition, MSRV (`rust-version`), `rustfmt.toml`, `clippy.toml`, naming, and error-handling idioms instead of imposing outside style preferences.
4. **Stay strictly in scope.** Simplify only the requested files, functions, or recent diff. Avoid drive-by refactors in unrelated modules.
5. **Never edit tests to force a pass.** Existing tests define the behavioural contract. If a simplification breaks an unmodified test, revert the simplification.

## Workflow

### Phase 1: Scope & Baseline Gate

Do not edit any code until the baseline is confirmed green.

1. **Confirm scope and understand intent (Chesterton's Fence).** Read the target functions, callers, `Cargo.toml` (edition, MSRV `rust-version`, features), and any `rustfmt.toml` / `clippy.toml`. Before touching a quirky pattern, check why it exists (comments, `git blame`, performance constraints, `unsafe` invariants, or MSRV limits such as `let ... else` requiring Rust 1.65+).
2. **Confirm the code already works.** If tests are failing or a bug is present, stop and fix the bug separately first. Do not mix bug fixes, feature additions, or architectural redesigns into a simplification pass.
3. **Record a passing baseline** on the authorised crate/target:
   - `cargo test -p <crate>` (required baseline when Cargo is available)
   - `cargo clippy -p <crate> --all-targets -- -D warnings` (optional; note `Not run` if `clippy` is not installed)
   - `cargo fmt --check` (optional; note `Not run` if `rustfmt` is not installed)
   - *Pasted-snippet fallback:* if no crate/workspace is granted, inspect statically, state assumptions clearly, and mark Cargo checks `Not run`.

### Phase 2: Identify Rust-Specific Simplification Passes

Scan the scoped code using [references/rust-simplification-patterns.md](references/rust-simplification-patterns.md) and [references/readability-vs-cleverness.md](references/readability-vs-cleverness.md):

1. **Flatten nested control flow:** unwind deeply nested `if`/`match`/`if let` pyramids using `?`, `let ... else` (MSRV >= 1.65), guard clauses / early returns, and clear `Option`/`Result` combinators (`map`, `and_then`, `unwrap_or_else`) only where readability improves.
2. **Replace noisy manual loops:** convert index-driven or mutable-accumulator loops into straightforward iterator chains (`filter`, `map`, `filter_map`, `sum`, `collect`, `any`, `all`)—keep a `for` loop whenever the iterator version needs tricky `try_fold`, heavy turbofish, or obscures early exits.
3. **Remove local redundancy:**
   - Redundant `.clone()`, `.to_string()`, `.to_owned()`, or intermediate `Vec`/`String` allocations when borrowing (`&str`, `&[T]`) or streaming works directly.
   - Boolean verbosity (`if cond { true } else { false }`, `x == true`, `match flag { true => ..., false => ... }` where a plain expression or `if` is clearer).
   - Dead variables, unreachable branches, and pass-through local helpers that add indirection without naming a meaningful domain concept.
4. **Preserve contracts:** keep all `pub` signatures, generic bounds, `Send`/`Sync`/lifetime bounds, exact error variants/messages, panic behaviour, and iteration/side-effect ordering unchanged.

### Phase 3: One-Change-at-a-Time Loop

Apply simplifications **one small step at a time**:

1. Make one focused, reviewable edit.
2. Re-run the **unmodified** existing test suite (`cargo test -p <crate>`).
3. If any test fails, or if a public signature, error message, panic path, or edge case changed: **revert immediately** and reconsider.
4. Evaluate the diff with [references/readability-vs-cleverness.md](references/readability-vs-cleverness.md): if the edit is merely shorter rather than clearer, revert it.

Never batch unrelated simplifications into one untested edit.

### Phase 4: Final Verification & Stop Rule

Once the scoped code is clear, **stop**—do not churn style preferences or keep rewriting readable code.

1. Run final checks on the affected crate/targets and report exact commands with `Passed`, `Failed`, or `Not run`:
   - `cargo test -p <crate>` (confirm all existing tests still pass **unmodified**, with zero new compiler warnings)
   - `cargo clippy -p <crate> --all-targets -- -D warnings` (`Not run` if unavailable)
   - `cargo fmt --check` (`Not run` if unavailable)
2. Review the final diff against [references/anti-patterns-checklist.md](references/anti-patterns-checklist.md).
3. Summarise the concrete simplifications applied, confirm no tests or public contracts were altered, and report exact verification results.

## Anti-Patterns & Stop Rules

- **Never modify or weaken existing tests** to make a simplification pass.
- **Never bundle bug fixes, feature changes, or architecture redesigns** into a simplification pass.
- **Never golf** readable multi-line Rust into dense iterator/combinator one-liners.
- **Never "simplify" hot-path or `unsafe` code** without explicit proof (benchmarks or verified safety invariants).
- **Never break MSRV or project style** (e.g. introducing `let ... else` on a crate pinned below Rust 1.65).
- **Stop once clear:** if the remaining code is straightforward and idiomatic, stop editing.

## References

- [references/rust-simplification-patterns.md](references/rust-simplification-patterns.md) — Before/after Rust patterns for control flow, iterators, allocations, and local cleanup.
- [references/readability-vs-cleverness.md](references/readability-vs-cleverness.md) — Decision rubric to tell genuine clarity wins from code golf.
- [references/anti-patterns-checklist.md](references/anti-patterns-checklist.md) — Pre-flight Chesterton's Fence checks, contract preservation, and stop rules.

## Portability Note

This skill requires no specific assistant runtime, plugins, or MCP connectors—only access to the target Rust files (or pasted code) and `cargo` (with optional `clippy` and `rustfmt`) for verification. Run `cargo` only on code the user has authorised in an appropriate environment; otherwise inspect statically and report Cargo checks as `Not run`.

## Attribution

Adapted for Rust from `skills/code-simplification/SKILL.md` in [`addyosmani/agent-skills`](https://github.com/addyosmani/agent-skills) (MIT licence). All Rust guidance, checklists, and Cargo fixtures in this skill are original.
