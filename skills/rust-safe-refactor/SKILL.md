---
name: rust-safe-refactor
description: Use this when restructuring working Rust crates or workspaces—extracting modules, consolidating code, or moving ownership boundaries—while preserving exact public APIs, auto-traits, drop order, error contracts, and behaviour through characterization tests and small, reversible Cargo-verified steps.
---

# Rust Safe Refactor

Restructure working Rust code (module extraction, consolidation, ownership moves, internal type reorganisation) while **preserving observable behaviour and public compatibility**. Every structural edit is bracketed by characterization/contract tests and fresh Cargo verification.

## When to Use (and When Not To)

- **Use this skill** when you need to safely move code across modules/crates, extract cohesive submodules, consolidate duplicated logic, or reshape internal ownership/types without changing behaviour or breaking callers.
- **Do not use this skill** for:
  - Fixing bugs, panics, or failing tests (use `rust-systematic-debugging` first; keep bug fixes out of refactors).
  - Purely local readability cleanups inside a single function/file with no structural moves (use `rust-code-simplification`).
  - Discovering high-churn architectural friction across a whole repo and generating an HTML deepening report (use `rust-codebase-architecture`).
  - Final pre-merge verification alone (use `rust-verification-before-completion`).

## Core Invariants

1. **Keep feature changes and bug fixes outside the refactor.** A structural refactor changes *how* code is organised, never *what* it does.
2. **Bracket edits with characterization & contract tests.** Lock down observable behaviour, public re-export paths, `Send`/`Sync` auto-traits, and side-effect/drop ordering *before* moving code.
3. **Move one ownership or module boundary at a time.** Every intermediate step must compile and pass Cargo gates.
4. **Preserve compatibility unless explicitly scoped.** Keep public paths (`pub use`), signatures, lifetimes, trait impls, `#[non_exhaustive]`, error variants/messages, panic behaviour, and Cargo features intact unless the user explicitly approves a breaking change.
5. **Avoid dependency or config growth.** Do not add Cargo dependencies, bump MSRV (`rust-version`), or alter feature flags unless required for correctness and approved by the user.

## Workflow

### Phase 1: Define the Preservation Boundary & Characterization Tests

Before editing production code:

1. **State the exact refactor goal and preservation boundary.** List:
   - What structure is changing (e.g. extracting private submodules, moving a helper across workspace crates, consolidating state into an owned struct).
   - What must stay identical: public paths and `pub use` re-exports, public method/lifetime/trait signatures, `Send`/`Sync` auto-traits, `#[non_exhaustive]`, error variants/messages, panic/overflow semantics, `Drop` order, macros (`$crate::` paths), and Cargo feature combinations.
2. **Add characterization / contract tests first** if existing tests do not cover the seam. Use [references/characterization-and-contracts.md](references/characterization-and-contracts.md) to lock down:
   - Observable input/output and error cases.
   - Compile-time trait contracts (`Send`, `Sync`, `Unpin` where relied upon).
   - Public re-export paths and macro expansions.
   - Cleanup / `Drop` order when guards, locks, or resources are involved.
3. **Record a fresh green baseline** on the authorised crate/workspace:
   - `cargo check --all-targets`
   - `cargo test` (plus `--no-default-features` / `--features <f>` / `--workspace` where relevant)
   - Optional: `cargo clippy --all-targets -- -D warnings`, `cargo fmt --check`, `cargo semver-checks` (mark `Not run` if unavailable).

### Phase 2: Plan Small, Reversible Steps & Audit Rust Hazards

Decompose the refactor into atomic, reversible steps (each leaving the crate green). Before each step, check [references/rust-refactor-hazards.md](references/rust-refactor-hazards.md):

- **Public API / semver:** Keep `pub use new_mod::Item;` shims when moving public items so downstream paths do not break.
- **Trait coherence & orphan rules:** Verify moving a type or trait to another crate won't break `impl Trait for Type` coherence or downstream impls.
- **Lifetimes & borrow signatures:** Avoid tightening lifetime bounds or changing `&self` to `&mut self` on public methods.
- **`Send` / `Sync` auto-trait leaks:** Watch for `Rc`, `RefCell`, `Cell`, raw pointers, or non-`Send` fields accidentally stripping `Send`/`Sync` from public types.
- **`#[non_exhaustive]`:** Do not add or remove `#[non_exhaustive]` on public structs/enums without explicit breaking-change approval.
- **Visibility & re-exports:** Keep newly extracted modules private (`mod`) or `pub(crate) mod` rather than widening `pub mod`.
- **`Drop` order & side effects:** Remember Rust drops struct fields in **declaration order** and local variables in **reverse declaration order**—reordering fields or bindings can break resource/lock cleanup order.
- **`unsafe` invariants:** Never split validation from an `unsafe` block, alter `#[repr(...)]`, or change field layout without re-proving every safety invariant.
- **Feature gates & macros:** Check `$crate::` paths inside `macro_rules!` and test `--no-default-features` / optional features when moving `#[cfg(...)]` items.

### Phase 3: Execute Incrementally with Fresh Cargo Gates

For each planned step, follow [references/rollback-and-step-checklist.md](references/rollback-and-step-checklist.md):

1. Apply **one** small structural change.
2. Run fresh Cargo gates (`cargo check --all-targets`, `cargo test` including doctests and affected feature sets).
3. **Stop & rollback immediately** if:
   - Any unmodified characterization or contract test fails.
   - A public signature, re-export path, or `Send`/`Sync` bound breaks unexpectedly.
   - An orphan-rule/coherence conflict forces moving a public trait or breaking downstream impls.
   - `Drop` order or observable side-effect ordering shifts.
   - An `unsafe` block's safety invariants can no longer be verified locally.
   - The refactor begins pulling in unrequested feature changes, bug fixes, or new dependencies.

### Phase 4: Final Proof & Stop

Once the target structure is reached:

1. Run the full bracketed proof fresh after the final edit:
   - `cargo check --all-targets`
   - `cargo test` (and relevant `--no-default-features` / `--features` / `--workspace`)
   - `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps`
   - Optional: `cargo clippy --all-targets -- -D warnings`, `cargo fmt --check`, `cargo semver-checks` (explicitly report `Not run` if unavailable).
2. Report the structural changes made, confirm all characterization/contract tests pass unmodified, and report exact commands with `Passed`, `Failed`, or `Not run`.
3. **Stop** when behaviour matches and the requested structure is achieved.

## References

- [references/rust-refactor-hazards.md](references/rust-refactor-hazards.md) — Detailed catalogue of Rust-specific refactor hazards (semver, orphan rules, lifetimes, `Send`/`Sync`, `#[non_exhaustive]`, visibility, `Drop` order, `unsafe`, features/macros).
- [references/characterization-and-contracts.md](references/characterization-and-contracts.md) — Zero-dependency patterns for characterization tests, compile-time trait assertions, and drop-order contracts.
- [references/rollback-and-step-checklist.md](references/rollback-and-step-checklist.md) — Atomic step discipline and explicit stop/rollback triggers.

## Portability Note

This skill requires no specific assistant runtime, plugins, or MCP connectors—only access to the authorised Rust crate/workspace and `cargo` (with optional `clippy`, `rustfmt`, and `cargo-semver-checks`). Run `cargo` only on code the user has authorised in an appropriate environment; otherwise inspect statically and report Cargo gates as `Not run`.

## Attribution

Adapted for Rust crates and workspaces from `skills/safe-refactor/SKILL.md` in [`JuliusBrussee/caveman`](https://github.com/JuliusBrussee/caveman) (Apache-2.0 licence). All Rust hazard guidance, characterization test patterns, checklists, and Cargo fixtures in this skill are original.
