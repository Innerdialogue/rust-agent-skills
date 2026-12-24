---
name: rust-deprecation-migration
description: Deprecate and migrate public APIs in Rust crates and workspaces without silent semver breaks — add the replacement first, mark the old item with a #[deprecated(since, note)] that names the migration path, keep the old signature as a delegating shim (type aliases, From/TryFrom bridges, default-on compat/legacy features), lock shim parity with #[allow(deprecated)] tests and prove migrated callers with #![deny(deprecated)] tests plus rustdoc -D warnings, and remove the old API only in a planned major release after checking for leftover callers.
---

# Rust Deprecation and Migration

## Overview

In Rust, a public item is a contract with every downstream crate. Deprecating it is cheap; **removing or changing it is a breaking change**, and so are several "harmless" migrations (tightened trait bounds, lost `Send`/`Sync`, removed `#[non_exhaustive]`). A semver-safe migration is additive: ship the replacement, keep the old API working as a thin deprecated shim that points to the replacement, give users at least one minor release to migrate, and delete the old API only in the next major release.

**Core principle:** old and new APIs coexist and behave identically during the deprecation window; the compiler tells users where to migrate; tests prove both paths.

## When to Use

- Renaming or replacing a public function, type, trait, field, variant, module, or re-export in a published crate.
- Consolidating duplicate APIs (`timeout_ms` + `timeout_secs` → `Duration::from_*`).
- Moving a free function onto a type, or splitting a module, while keeping existing callers compiling.
- Planning removal of a legacy API in the next major release.
- Migrating internal callers (workspace members, examples, doctests) off a deprecated item.

**When NOT to use:**

- Pure behaviour-preserving restructuring with no API change (use a safe-refactor skill).
- Upgrading third-party dependencies (use a dependency-upgrade skill).
- Private (`pub(crate)` or narrower) items with no external users: migrate and delete directly, but still run the gates.

## Workflow

### 1. Inventory and decide

1. List every public item being replaced and every way users reach it: direct path, `pub use` re-exports, prelude modules, trait impls, macro exports (`#[macro_export]`).
2. Find callers: `rg` for the item name across the workspace, examples, benches, and doctests. For published crates, note that external callers cannot be searched.
3. Confirm the replacement exists, is documented, and covers every use case of the old item (including edge cases such as overflow, error variants, and panics). Do not deprecate without a replacement.
4. Decide the release plan: deprecate in a **minor** release (or a 0.x minor, which is breaking for 0.x anyway but still deserves a shim), remove in the **next major**.

### 2. Add the replacement first (additive change)

Add the new API without touching the old one. Run the gates. This step alone must not break anything.

### 3. Deprecate the old API with a migration pointer

```rust
/// Legacy constructor that takes milliseconds.
#[deprecated(since = "1.4.0", note = "use `Duration::from_millis` instead")]
#[doc(alias = "from_millis")]
pub fn timeout_ms(millis: u64) -> Duration {
    Duration::from_millis(millis)
}
```

- Always give both `since` (the version that introduced the deprecation) and a `note` that names the replacement, ideally as a code span. The note is printed in the compiler warning, so it is the migration guide most users will actually read.
- Add `#[doc(alias = "...")]` on the **replacement** (with the old name) and/or on the old item (with the new name) so rustdoc search finds either.
- Mark the old item's docs with a short "Deprecated: use ..." line and link to the replacement.
- `#[deprecated]` can go on functions, methods, structs, enums, enum variants, fields, traits, associated items, modules, and type aliases. See `references/deprecation-attributes.md` for item-by-item patterns and pitfalls (including `pub use` re-exports, where the attribute did not produce a warning on rustc 1.85.1).

### 4. Keep the old signature as a delegating shim

The old item must keep compiling for existing callers **and behave exactly as before**:

- **Functions/methods:** keep the old signature; make the body call the new implementation. Never make the new implementation call the deprecated item (that triggers `deprecated` inside your own crate and inverts the dependency).
- **Renamed types:** `#[deprecated] pub type OldName = NewName;` keeps annotations, paths, and associated functions working when the type is an alias of the same type.
- **Renamed modules:** `#[deprecated] pub use crate::new_module as old_module;` or move items and re-export.
- **Changed shapes:** provide `From`/`TryFrom` bridges between old and new types so users can convert at boundaries.
- **Feature-gated legacy layer:** put the shims behind a `compat`/`legacy` feature that is **default-on** during the transition. Default builds keep legacy callers working; `--no-default-features` lets early adopters prove they do not depend on deprecated items. Remove the feature in the next major.

Avoid silent semver breaks while migrating:

- Do not remove `#[non_exhaustive]` from a struct or enum, and do not add public fields to a previously exhaustive type casually.
- Do not tighten trait bounds, change generic parameters, or change return/error types on items that remain public.
- Do not change auto-traits: swapping a field type (for example `Arc` → `Rc`) can silently drop `Send`/`Sync`. Add a compile-time assertion such as `fn assert_send_sync<T: Send + Sync>() {}` in tests when a type's internals change.
- Keep trait implementations that existed before; removing an impl is breaking even if the type remains.

Details: `references/compatibility-shims.md`.

### 5. Test both paths

```sh
cargo check --all-targets
cargo test                                   # legacy parity tests + migrated caller tests
cargo test --no-default-features             # if a compat/legacy feature exists
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
cargo clippy --all-targets -- -D warnings    # only if clippy is installed
```

- **Legacy parity tests** (`tests/legacy_parity.rs`, crate-level `#![allow(deprecated)]`): call the old API and assert it returns the same results as the replacement, including edge cases. These prove the shim still exists and is behaviour-identical.
- **Migrated caller tests** (`tests/migrated_caller.rs`, crate-level `#![deny(deprecated)]`): use only the replacement. Any leftover use of a deprecated item becomes a compile error carrying the `note` migration pointer.
- Keep `#![allow(deprecated)]` scoped to the legacy test file; never add it crate-wide in the library to silence internal warnings. Fix internal callers instead.
- Doctests on deprecated items warn by default; either migrate the doctest to the replacement or keep it intentionally as legacy documentation.
- Rustdoc with `-D warnings` catches broken intra-doc links, which are common when items are renamed or moved.

Details: `references/testing-and-removal.md`.

### 6. Migrate internal and workspace callers

Migrate one crate/module at a time. After each step, build with `RUSTFLAGS="-D deprecated"` (or `#![deny(deprecated)]` in internal crates) to find leftovers. Keep this separate from functional changes.

### 7. Remove in the next major release

Only in a major (or 0.x breaking) release, and only after the checklist in `references/testing-and-removal.md`:

- [ ] The deprecated API has been available as a shim for at least one published minor release, with release notes naming the replacement.
- [ ] Zero internal references remain (`rg` the old names; build with `-D deprecated`).
- [ ] Legacy parity tests and `compat`/`legacy` features are removed together with the shim.
- [ ] Removal is listed in the changelog / migration guide for the major release.
- [ ] MSRV and edition bumps are **separate** changes, not bundled silently with removals, unless the major release notes say so.
- [ ] Optional: `cargo semver-checks` (only if installed) reports the removal as an intentional major change and finds no unintended breaks elsewhere. Report `Not run` when it is not installed.

## Stop / Rollback Triggers

Stop and re-plan (or revert the step) when:

- The old API cannot be expressed as a shim over the new one without changing behaviour (different error types, ownership, or panics). Keep both implementations until a major release instead.
- A migration step changes a public signature, trait bound, auto-trait, or exhaustiveness of an item that stays public.
- Legacy parity tests fail after deprecating: the shim is not equivalent.
- Migrated caller tests fail with `use of deprecated ...`: migration is incomplete.
- `--no-default-features` fails in a crate with a `compat` feature: part of the new API is gated behind the legacy feature, or the feature split is wrong.
- Removing the item is requested in a minor release.

## Reporting

Report each step, the exact commands run, and results as Passed, Expected Fail, Failed, SKIP, or Not run. State which items were deprecated, their `since` version, the replacement named in each `note`, and the planned removal release. Never claim a check ran if it did not.

## Fixtures

`fixtures/` has three pairs: an additive deprecation shim vs premature removal, a migrated vs unmigrated caller under `#![deny(deprecated)]`, and a feature-gated `compat` layer done correctly vs with the new API accidentally gated. Run `sh fixtures/verify.sh`. See `fixtures/README.md`.

## Attribution

Inspired by `skills/deprecation-and-migration/SKILL.md` in [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT License, `Copyright (c) 2025 Addy Osmani`): the principles that code is a liability, that deprecation needs a working replacement first, that migration happens incrementally behind adapters, and that removal happens only after verifying zero remaining consumers. The Rust-specific workflow (deprecation attributes, shims, feature-gated compat layers, semver hazards, Cargo gates) and the fixtures here are original.
