---
name: rust-workspace-layout
description: "Use when creating, restructuring, or reviewing a multi-crate Cargo workspace — choosing virtual vs root-package manifests, centralising versions with [workspace.dependencies] and workspace = true, inheriting [workspace.package] and [workspace.lints], picking resolver \"2\"/\"3\", breaking circular crate graphs by extracting core/types crates or inverting dependencies, splitting thin binaries from library crates, and keeping target directories and compile times under control."
---

# Rust Workspace Layout

## Overview

A Cargo workspace shares one lockfile, one `target/` directory, and one set of shared manifest tables across member crates. Done well, it keeps dependency versions aligned, builds fast, and makes crate boundaries obvious. Done badly, it drifts into duplicated dependency versions, leaked internal modules, circular dependencies, and binaries that cannot be tested.

This skill covers **layout and manifest structure**: which crates exist, how they depend on each other, and how their manifests inherit shared settings. For what each crate exposes publicly, see `rust-module-visibility-and-reexports`; for feature design, see `rust-feature-flags-and-additive-features`.

## When to Use (and When Not To)

**Use when:**

- Starting a project that will have more than one crate (library + CLI, core + plugins, app + shared types).
- Splitting a growing single crate into several crates, or merging/reorganising members.
- Members declare different versions of the same dependency, or `cargo tree -d` shows duplicates inside the workspace.
- Cargo reports a dependency cycle (`cyclic package dependency`).
- A binary crate holds all the logic in `src/main.rs` and nothing can be unit- or integration-tested.
- Deciding between a virtual workspace and a root package, or choosing/upgrading the resolver.

**When NOT to use:**

- Designing the public surface of one crate (use `rust-public-api-design`).
- Upgrading dependency versions (use `rust-dependency-upgrade`).
- Pure module-level organisation inside a single crate (`mod` layout, visibility) — that is `rust-module-visibility-and-reexports` unless crate boundaries are changing.

## Core Rules

1. **One lockfile, one source of dependency versions.** Put every shared external dependency in `[workspace.dependencies]`; members consume it with `dep.workspace = true`. Never copy version strings into member manifests.
2. **Inherit shared package metadata.** `edition`, `rust-version`, `license`, `repository`, and usually `version` go in `[workspace.package]`; members write `edition.workspace = true` etc.
3. **Inherit lints.** Define `[workspace.lints]` once; each member opts in with a `[lints]` table containing `workspace = true`.
4. **Keep the crate graph acyclic and layered.** Dependencies point "downward" toward smaller, more stable crates (types → core → adapters → apps). If two crates need each other, extract shared types or invert the dependency with a trait.
5. **Binaries are thin shells.** Put logic in a library crate; `main.rs` parses arguments, calls the library, and maps errors to exit codes.
6. **Do not expose internals through layout.** Internal crates are either `publish = false` or clearly named/documented as unstable; workspace-internal path dependencies get explicit `version` requirements if the crate is published.
7. **One change of kind at a time.** Do not mix a layout restructure with an edition, resolver, or MSRV change; each needs its own gate run.
8. **Never commit build output.** `target/` (and any custom target dirs) stay git-ignored.

## Workflow

### Phase 1: Inventory

1. Read the root `Cargo.toml`: is it a **virtual** manifest (`[workspace]` only) or a **root package** (`[package]` + `[workspace]`)?
2. List members and their dependency edges:
   ```sh
   cargo metadata --no-deps --format-version 1   # members, targets, features
   cargo tree --workspace -e normal             # internal edges
   cargo tree -d                                # duplicate versions
   ```
3. Record which members repeat dependency versions, package metadata, or lint tables instead of inheriting them.
4. Record a baseline: `cargo check --workspace --all-targets` and `cargo test --workspace`.

### Phase 2: Choose the root shape

| Shape | Root `Cargo.toml` | Prefer when |
|-------|--------------------|-------------|
| Virtual workspace | `[workspace]` only, no `[package]` | Several peer crates (core, CLI, plugins); no single crate is "the" project |
| Root package | `[package]` + `[workspace]` | One primary crate lives at the root, with helper crates under `crates/` |

- Virtual workspaces avoid implying that one member is primary and keep root-level commands unambiguous: commands like `cargo build` apply to all members (or to `default-members`).
- With a virtual workspace, set `default-members` if the common build should not include every member (e.g. exclude slow examples or benches).

```toml
# Before: root package that also doubles as the CLI, versions copied per member
[package]
name = "acme"
version = "0.3.0"
edition = "2021"

[workspace]
members = ["crates/acme-core"]
```

```toml
# After: virtual workspace, shared metadata and dependencies
[workspace]
members = ["crates/*"]
resolver = "3"

[workspace.package]
version = "0.3.0"
edition = "2024"
rust-version = "1.85"
license = "MIT"
repository = "https://github.com/innerdialogue/acme"

[workspace.dependencies]
acme-core = { path = "crates/acme-core", version = "0.3.0" }
serde = { version = "1", features = ["derive"] }
thiserror = "2"

[workspace.lints.rust]
unsafe_code = "forbid"
missing_docs = "warn"

[workspace.lints.clippy]
dbg_macro = "deny"
```

### Phase 3: Make members inherit

```toml
# crates/acme-cli/Cargo.toml — Before
[package]
name = "acme-cli"
version = "0.3.0"
edition = "2021"

[dependencies]
acme-core = { path = "../acme-core" }
serde = "1.0.190"
```

```toml
# crates/acme-cli/Cargo.toml — After
[package]
name = "acme-cli"
version.workspace = true
edition.workspace = true
rust-version.workspace = true
license.workspace = true
repository.workspace = true

[dependencies]
acme-core.workspace = true
serde.workspace = true

[lints]
workspace = true
```

Rules for inheritance:

- A member may **add** features to an inherited dependency: `serde = { workspace = true, features = ["rc"] }`. It cannot remove features the workspace entry enables — keep workspace entries minimal and add features per member.
- `default-features` on an inherited dependency: a member-level override is only supported for edition 2024 packages on Rust 1.99+. On older toolchains or earlier editions, a member's `default-features = false` may be ignored or rejected unless the workspace entry also sets it. Portable approach: set `default-features = false` in `[workspace.dependencies]`, and enable defaults per member only where the toolchain supports it (verify with `cargo tree -e features -p <member>`).
- `[lints] workspace = true` cannot be combined with member-local lint entries; Cargo rejects the mix ("cannot override `workspace.lints` in `lints`"). Put shared lints in `[workspace.lints]`.
- Inherited `version` is fine for lockstep releases. If crates are versioned independently, keep `version` per member.
- `[workspace.dependencies]` path entries for publishable crates need a `version` so `cargo publish` can rewrite them to registry requirements.

Deep dive: `references/manifest-inheritance.md`.

### Phase 4: Pick the resolver deliberately

- `resolver = "2"`: default for edition 2021. Feature unification is split across build-dependencies, dev-dependencies, and target-specific dependencies, and avoids some "features leak into the normal build" surprises of resolver 1.
- `resolver = "3"`: default for edition 2024 (Cargo 1.84+). Includes resolver 2 behaviour and additionally prefers dependency versions compatible with the workspace's declared `rust-version` (MSRV-aware resolution) when resolving.
- For a **virtual** workspace, the resolver is not inferred from any package edition; set it explicitly.
- Treat a resolver change as its own step: change it, run the gates, and inspect `Cargo.lock` for version movement.

### Phase 5: Shape the crate graph

Target a layered, acyclic graph:

```
acme-types   (plain data types, errors shared across crates; minimal deps)
    ^
acme-core    (domain logic; depends on acme-types)
    ^
acme-store / acme-http   (adapters implementing core traits)
    ^
acme-cli / acme-server   (thin binaries wiring adapters into core)
```

**Breaking a cycle by extracting shared types:**

```text
Before:  acme-core ──> acme-store
         acme-store ─> acme-core        # cycle: Cargo refuses to build
After:   acme-core ──> acme-types <── acme-store
```

**Breaking a cycle by dependency inversion:** define the trait in the lower crate, implement it in the higher crate, and inject the implementation at the binary.

```rust
// acme-core/src/ports.rs — core owns the abstraction
pub trait RecordStore {
    fn load(&self, id: RecordId) -> Result<Option<Record>, StoreError>;
}

pub struct Service<S: RecordStore> {
    store: S,
}

impl<S: RecordStore> Service<S> {
    pub fn new(store: S) -> Self {
        Self { store }
    }
}
```

```rust
// acme-store/src/lib.rs — adapter depends on core, not the reverse
use acme_core::{Record, RecordId, RecordStore, StoreError};

pub struct SqliteStore { /* ... */ }

impl RecordStore for SqliteStore {
    fn load(&self, id: RecordId) -> Result<Option<Record>, StoreError> {
        // ...
        Ok(None)
    }
}
```

Guidelines:

- Extract a `*-types` crate only for genuinely shared data; do not create a "common" crate that accumulates unrelated helpers.
- Keep core free of adapter dependencies (database drivers, HTTP clients, CLI parsers) so it stays testable and fast to compile.
- Plugins that must be loaded by the core should implement a trait the core defines; the binary registers them.

More patterns: `references/crate-graph-and-splitting.md`.

### Phase 6: Split binaries from libraries

```rust
// Before: src/main.rs holds everything
fn main() {
    let args: Vec<String> = std::env::args().collect();
    let text = std::fs::read_to_string(&args[1]).unwrap();
    println!("{}", text.lines().count());
}
```

```rust
// After: src/lib.rs holds testable logic
use std::path::Path;

#[derive(Debug)]
pub enum AppError {
    Io(std::io::Error),
}

impl std::fmt::Display for AppError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            AppError::Io(e) => write!(f, "I/O error: {e}"),
        }
    }
}

impl std::error::Error for AppError {}

pub fn count_lines(path: impl AsRef<Path>) -> Result<usize, AppError> {
    let text = std::fs::read_to_string(path).map_err(AppError::Io)?;
    Ok(text.lines().count())
}
```

```rust
// After: src/main.rs is a thin shell
use std::process::ExitCode;

fn main() -> ExitCode {
    let Some(path) = std::env::args_os().nth(1) else {
        eprintln!("usage: acme-cli <file>");
        return ExitCode::from(2);
    };
    match acme_cli::count_lines(path) {
        Ok(n) => {
            println!("{n}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("error: {e}");
            ExitCode::FAILURE
        }
    }
}
```

- Small projects: one package with `src/lib.rs` + `src/main.rs` is enough; the binary automatically depends on the library.
- Larger projects or multiple binaries: a library crate plus one binary crate per executable under `crates/`, or `src/bin/*.rs` for small extra binaries that share the same dependencies.
- Binaries return exit codes via `ExitCode` or `Termination`; avoid `unwrap`/`expect` for user-facing failures.

### Phase 7: Target and compile-time hygiene

- All members share the root `target/`; do not set per-member `CARGO_TARGET_DIR` without a reason.
- Define profiles only in the workspace root `Cargo.toml`; profiles in member manifests are ignored (Cargo warns).
- Keep heavy optional dependencies behind features so default builds stay lean.
- Avoid proc-macro and `build.rs` churn in crates that many members depend on; a change there rebuilds everything above it.
- Use `cargo tree --workspace -d` to spot duplicate versions; use `cargo build --timings` when compile time is a concern.

### Phase 8: Verify

```sh
cargo metadata --format-version 1 >/dev/null
cargo check --workspace --all-targets
cargo test --workspace
cargo tree --workspace -d
cargo fmt --all --check
cargo clippy --workspace --all-targets
```

For publishable members, also run `cargo package -p <member> --list` to confirm path dependencies and included files are correct.

## Common Anti-patterns

| Anti-pattern | Why it hurts | Fix |
|--------------|--------------|-----|
| Same dependency version repeated in each member | Drift, duplicate versions, painful upgrades | `[workspace.dependencies]` + `dep.workspace = true` |
| Copy-pasted `edition`/`license`/`rust-version` per member | Inconsistent metadata, MSRV drift | `[workspace.package]` inheritance |
| Per-member lint tables | Uneven enforcement | `[workspace.lints]` + `[lints] workspace = true` |
| Virtual workspace without explicit `resolver` | Resolver may fall back to an older default | Set `resolver` explicitly |
| Two crates depending on each other | `cyclic package dependency` | Extract `*-types` crate or invert via trait in the lower crate |
| All logic in `main.rs` | No unit/integration tests of core behaviour | Move logic into a library; thin `main` |
| "common"/"utils" crate with unrelated helpers | Hidden coupling, rebuild storms | Split by domain; keep shared crates small and stable |
| Internal path dependency without `version` in a publishable crate | `cargo publish` fails | Add `version` alongside `path` |
| Profiles in member manifests | Silently ignored | Move to workspace root |
| Committed `target/` | Repo bloat, merge noise | `.gitignore` |

## Stop Rules

Stop and ask the user (or report and wait) when:

- The restructure would change published crate names, public module paths, or crate boundaries that downstream users depend on.
- Breaking a cycle requires introducing a public trait or moving public types across crates in a released library (semver impact — see `rust-semver-and-breaking-changes`).
- The layout change would require an edition, resolver, or MSRV change that is not explicitly approved.
- Members must be versioned independently vs lockstep and the project's release policy is unknown.
- Workspace membership would include vendored or generated crates whose ownership is unclear.
- Gates cannot run (missing toolchain, offline registry): report `Not run`; do not claim success.

## References

- [`references/manifest-inheritance.md`](references/manifest-inheritance.md) — workspace tables, inheritance rules, root-shape and resolver decision matrix, verification checklist.
- [`references/crate-graph-and-splitting.md`](references/crate-graph-and-splitting.md) — layering rules, cycle-breaking patterns, bin/lib split checklist, compile-time hygiene.
