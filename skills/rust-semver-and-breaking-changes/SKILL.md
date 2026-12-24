---
name: rust-semver-and-breaking-changes
description: "Use when deciding whether a Rust library change is breaking and which version to bump — applying Cargo's SemVer rules for 0.0.x, 0.x.y and 1.x.y, spotting hidden breaks (new public fields or enum variants without #[non_exhaustive], trait bound changes, new required trait methods, Send/Sync auto-trait changes, public re-exports of dependency types, MSRV bumps, inherent-vs-trait method ambiguity), running cargo-semver-checks, deprecating before removal, and planning major releases including dual-version compatibility."
---

# Rust SemVer and Breaking Changes

## Overview

Cargo treats versions as compatibility promises, and it treats `0.x` differently from `1.x`. Many breaking changes are invisible in a diff of public signatures: adding a field to a public struct, tightening a bound, adding a defaulted trait method that creates ambiguity, or losing `Send`. This skill classifies changes, checks them with tooling where possible, and plans releases so downstream users are not surprised.

For carrying out deprecations and shims, see `rust-deprecation-migration`. For designing evolvable APIs up front, see `rust-public-api-design`. For MSRV policy details, see `rust-msrv-management`.

## When to Use (and When Not To)

**Use when:**

- Preparing a release and choosing the next version number.
- Reviewing a PR that touches public items, trait bounds, features, dependencies visible in the API, or `rust-version`.
- Users report breakage after a "minor" or "patch" upgrade.
- Planning a major release or a compatibility strategy across majors.

**When NOT to use:**

- Implementing the deprecation attributes and migration shims themselves (use `rust-deprecation-migration`).
- Upgrading your dependencies (use `rust-dependency-upgrade`), unless the upgrade changes types in your public API.
- Purely internal refactors with no public surface change.

## Core Rules

1. **Know Cargo's compatibility bands.**
   - `>=1.0.0`: breaking changes require a major bump (`1.x -> 2.0`).
   - `0.y.z` with `y >= 1`: breaking changes require a minor bump (`0.3.x -> 0.4.0`); patch is compatible.
   - `0.0.z`: every bump is treated as potentially breaking (`0.0.3` is compatible only with `0.0.3`).
2. **Classify by what downstream code can observe,** not by diff size: compilation of downstream crates, type inference, trait resolution, auto traits, public types from dependencies, and (by policy) MSRV.
3. **When in doubt, treat it as breaking** or ask. A wrong "non-breaking" call ships breakage to every user.
4. **Run `cargo-semver-checks`** before release when available, and read its findings; it does not catch everything.
5. **Deprecate before removing.** Removal happens in the next breaking release, after at least one release with `#[deprecated(since = "...", note = "...")]`.
6. **Document every breaking change** in the changelog with migration guidance.
7. **Do not hide unrelated breaking changes** inside a release; list each one.

## Workflow

### Phase 1: Establish the baseline

1. Identify the last published version (`cargo search <crate> --limit 1` needs network; otherwise read the changelog or git tags).
2. Identify the current version and the crate's stability band (`0.0.z`, `0.y.z`, `>=1`).
3. List public API changes since that version: `git diff <tag>..HEAD -- src` plus manifests (`Cargo.toml` features, dependencies, `rust-version`).

### Phase 2: Classify each public change

Summary (full catalogue: `references/breaking-change-catalogue.md`):

| Change | Usually | Notes |
|--------|---------|-------|
| Add public item (fn, type, module) | Minor | Can cause ambiguity if the name collides in glob imports or trait methods |
| Add field to public struct with public fields | **Major** | Unless the struct is `#[non_exhaustive]` |
| Add variant to public enum | **Major** | Unless the enum is `#[non_exhaustive]` |
| Add `#[non_exhaustive]` to an existing item | **Major** | Removes literal construction / exhaustive matching |
| Remove `#[non_exhaustive]` | Minor | Relaxes restrictions |
| Tighten bounds on public function/impl | **Major** | Fewer types accepted |
| Loosen bounds on public function/impl | Minor | More types accepted; watch inference changes |
| Tighten bounds on a public trait definition | Check | Fewer implementors required; can still break some uses — evaluate case by case |
| Loosen bounds on a public trait definition | **Major** | More types may implement it; existing generic code and impl assumptions can break |
| Add required trait method without default | **Major** | Breaks downstream impls |
| Add trait method with default | Minor, with hazard | Can cause ambiguity with inherent methods or other traits |
| Add item to a sealed trait | Minor | Only the crate implements it |
| Remove/rename public item | **Major** | Unless the old name stays as a deprecated alias |
| Change public function signature or type | **Major** | |
| Type loses `Send`/`Sync`/`Unpin` | **Major** | e.g. adding an `Rc` field |
| Add auto trait impl (`unsafe impl Send`) | Minor | |
| Remove `Copy` impl | **Major** | Implicit copies become moves |
| Add trait impl for existing type | Minor, with hazard | Can cause inference ambiguity or overlap |
| Change feature behaviour non-additively / remove feature | **Major** | Features are public API |
| Add feature | Minor | If additive |
| Raise MSRV | Policy | Often minor; document it; some projects treat it as major |
| Bump dependency major whose type is in your public API | **Major** | Public re-exports/types tie SemVer |
| Change `repr` of an FFI type | **Major** for FFI users | |

### Phase 3: Inspect hidden breaks with examples

**Adding a public field:**

```rust
// v1.2
pub struct Config {
    pub retries: u32,
}

// v1.3 — BREAKING: a downstream "Config { retries: 3 }" literal no longer compiles
// (error: missing field timeout_ms in initializer of Config)
pub struct Config {
    pub retries: u32,
    pub timeout_ms: u64,
}
```

```rust
// Fix: be non_exhaustive from the first release, or ship the new field in a major release
#[non_exhaustive]
pub struct Config {
    pub retries: u32,
    pub timeout_ms: u64,
}

impl Config {
    pub fn new(retries: u32) -> Self {
        Self { retries, timeout_ms: 30_000 }
    }
}
```

Note: adding `#[non_exhaustive]` is itself breaking, so it must be present from the start or introduced in a major release.

**New trait method causing ambiguity:**

```rust
pub trait Report {
    fn summary(&self) -> String;

    // Added in a minor release with a default: usually fine...
    fn title(&self) -> String {
        "report".to_string()
    }
}

pub struct Daily;

impl Daily {
    // ...but if a downstream type already has an inherent method with the same name,
    // "daily.title()" was unambiguous before and is ambiguous now (E0034).
    pub fn title(&self) -> String {
        "daily".to_string()
    }
}
```

Mitigations: choose method names unlikely to collide, seal the trait, or reserve such additions for major releases when the trait is widely implemented downstream.

**Auto-trait loss:**

```rust
use std::rc::Rc;

// Before: Session: Send + Sync
pub struct Session {
    id: u64,
}

// After: Session is !Send + !Sync — BREAKING for users who move it across threads
pub struct Session {
    id: u64,
    cache: Rc<Vec<u8>>,
}
```

Guard with a compile-time assertion:

```rust
const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<Session>();
};
```

**Public dependency types:**

```rust
// If http::Request appears in your public API, upgrading http 0.2 -> 1.0
// changes your public signature: breaking for your users.
pub fn handle(req: http::Request<()>) {
    let _ = req;
}
```

Options: wrap the dependency type in your own type, keep the dependency major stable across your minor releases, or bump your own major version together with the dependency.

### Phase 4: Run tooling

```sh
cargo semver-checks --version                 # if missing: report Not run
cargo semver-checks check-release             # compares against the latest published version
cargo semver-checks check-release --baseline-rev <git-tag>
cargo semver-checks check-release -p <member> # workspace member
```

- `cargo-semver-checks` lints many API-level breaks (removed items, changed signatures, added enum variants, struct field changes, auto-trait changes) but not behavioural changes, MSRV, feature semantics, or all inference/ambiguity hazards.
- Complement with: building downstream crates or examples against the new version, running doctests, and reviewing the catalogue manually.
- Optional: `cargo public-api` diff to list surface differences; report `Not run` if unavailable.

### Phase 5: Choose the version bump

| Band | Compatible changes | Breaking changes |
|------|--------------------|------------------|
| `1.x.y` and above | patch: fixes; minor: additions | major |
| `0.y.z` (`y >= 1`) | patch (or minor) for compatible additions and fixes | minor (`0.y -> 0.(y+1)`) |
| `0.0.z` | none assumed | any bump |

Cargo's default caret requirement: `"1.2"` allows `>=1.2.0, <2.0.0`; `"0.3"` allows `>=0.3.0, <0.4.0`; `"0.0.3"` allows `>=0.0.3, <0.0.4`.

### Phase 6: Deprecate before removal

```rust
#[deprecated(since = "1.4.0", note = "use Client::connect_with instead")]
pub fn connect(addr: &str) -> Connection {
    Connection::connect_with(addr, Options::default())
}
```

- Deprecate in a compatible release; remove no earlier than the next breaking release.
- Keep deprecated items working identically.
- Details: `rust-deprecation-migration`.

### Phase 7: Plan major releases

1. Collect all intended breaking changes into one release; avoid serial majors.
2. Write a migration guide: each break, before/after snippet, replacement.
3. Consider releasing the last minor of the old major with deprecations first.
4. **Dual-version compatibility ("semver trick")** when types from your crate cross crate boundaries and the ecosystem may end up with both majors in one graph:
   - The old major depends on the new major and re-exports its types, so the old and new paths name the same type.
   - Works only if the type definition can be shared unchanged; adds maintenance cost; use when warranted (widely shared types such as error or ID types).
5. Coordinate workspace crates: decide lockstep vs independent versions.

Planning templates: `references/release-planning.md`.

### Phase 8: Verify and report

```sh
cargo check --all-targets --all-features
cargo test --all-features
cargo test --doc
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
cargo semver-checks check-release        # optional
```

Report: baseline version, each public change with classification, tooling results (Passed / Failed / Not run), chosen bump, deprecations added, changelog notes.

## Common Anti-patterns

| Anti-pattern | Why it hurts | Fix |
|--------------|--------------|-----|
| "It's just an added field" in a minor release | Breaks struct literals downstream | `#[non_exhaustive]` from the start, or major bump |
| Treating `0.x` minor bumps as compatible | Cargo treats them as breaking | Follow Cargo bands; document breaks |
| Bumping a public dependency major in your minor release | Changes your public types | Wrap types or bump your major |
| Adding defaulted trait methods without considering collisions | Ambiguous method calls downstream | Careful naming, sealing, or major release |
| Silent MSRV bump | Users on older toolchains fail to build | Document; follow MSRV policy |
| Relying only on `cargo-semver-checks` | Misses behaviour, features, MSRV, some inference issues | Combine tool + manual catalogue review |
| Removing without deprecation | No migration window | Deprecate first |
| Breaking change hidden in a "refactor" commit | Missed in review | Classify every public diff before release |

## Stop Rules

Stop and ask the user (or report and wait) when:

- A change is breaking and the release plan (major bump vs postponing) is not decided.
- MSRV policy (minor vs major) is undefined for the project.
- A public dependency type must change major versions.
- Classification is genuinely ambiguous (e.g. trait bound changes on public traits, behavioural changes) and downstream impact cannot be assessed.
- The crate is `0.0.z` and the user expects compatibility guarantees.
- `cargo-semver-checks` is unavailable and the change set is large: report `Not run` and list the manual checks performed.

## References

- [`references/breaking-change-catalogue.md`](references/breaking-change-catalogue.md) — detailed classification tables for items, traits, auto traits, features, dependencies, and MSRV.
- [`references/release-planning.md`](references/release-planning.md) — version-bump decision flow, Cargo requirement bands, deprecation timeline, major-release and dual-version checklist, release report template.
