# Workspace and Generics Hygiene

How crate layout, features, generics, and macros affect build time, and how to change them without breaking the project.

## Incremental Build Model

Cargo recompiles a crate when its sources, dependencies' outputs, features, flags, or relevant environment change. Within a crate, incremental compilation reuses work for unchanged parts, but a change to widely used items can still invalidate much of the crate, and the final binary is relinked every time.

Consequences:

- Editing a crate that many others depend on rebuilds all dependents.
- Editing a leaf crate (binary, CLI) rebuilds only that leaf and relinks.
- Large crates make every edit inside them pay more fixed cost.

## When to Split a Crate

Split when evidence shows it helps:

- The timings chart shows one crate dominating the critical path.
- Small edits in one area rebuild large unrelated areas.
- Independent parts could compile in parallel but currently sit in one crate.

Do not split when:

- The crate is already small.
- The parts are tightly cyclic; splitting would require moving shared types into a third crate and frequent interface changes.
- The split would change published package structure without approval.

## How to Split

1. Map modules and their dependencies (imports between modules).
2. Find boundaries with few, stable interfaces: core types and errors; pure logic; I/O and storage; front ends (CLI, HTTP, bindings).
3. Create a workspace:

```toml
# Cargo.toml (workspace root)
[workspace]
members = ["crates/core", "crates/parse", "crates/store", "crates/cli"]
resolver = "2"

[workspace.dependencies]
serde = { version = "1", features = ["derive"] }
```

```toml
# crates/parse/Cargo.toml
[package]
name = "app-parse"
version = "0.1.0"
edition = "2021"

[dependencies]
app-core = { path = "../core" }
serde = { workspace = true }
```

4. Move shared dependencies to `[workspace.dependencies]` so versions and features stay consistent.
5. Keep public APIs at crate boundaries small; every public item change can rebuild dependents.
6. Re-time clean and incremental builds. Keep the split only if the target loop improved.

## Feature Unification

In a workspace, Cargo unifies features of a shared dependency across the crates being built together. Consequences:

- `cargo build -p a` can enable different features than `cargo build --workspace`, producing different artefacts and rebuilds when switching commands.
- A dev-dependency or test-only feature in one crate can enable features for all crates in a workspace build.

Hygiene:

- Use consistent feature sets for shared dependencies across workspace members.
- In CI, prefer one canonical command (`cargo build --workspace --locked`) rather than mixing per-package builds.
- resolver = "2" (default for edition 2021 and later) avoids unifying features of dev-dependencies, build-dependencies, and target-specific dependencies with normal dependencies in some cases; keep it enabled.

## Generics and Compile Time

Generic functions and types are instantiated per concrete type argument. Costs grow with:

- the size of the generic body;
- the number of distinct instantiations;
- deep nesting of generic types.

### Outline non-generic work

```rust
use std::path::Path;

// Before: reading, validation, and parsing logic duplicated per P
pub fn read_lines<P: AsRef<Path>>(path: P) -> std::io::Result<Vec<String>> {
    let text = std::fs::read_to_string(path.as_ref())?;
    Ok(text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
        .map(str::to_owned)
        .collect())
}

// After: thin generic wrapper, one compiled body
pub fn read_lines<P: AsRef<Path>>(path: P) -> std::io::Result<Vec<String>> {
    read_lines_inner(path.as_ref())
}

fn read_lines_inner(path: &Path) -> std::io::Result<Vec<String>> {
    let text = std::fs::read_to_string(path)?;
    Ok(text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
        .map(str::to_owned)
        .collect())
}
```

### Use dynamic dispatch at cold boundaries

```rust
// Before: instantiated for each closure/type passed in
pub fn run_steps<F: FnMut(&str)>(items: &[String], mut f: F) {
    for item in items {
        let normalized = item.trim().to_lowercase();
        f(&normalized);
    }
}

// After: one copy; fine when the callback is not a hot inner loop
pub fn run_steps(items: &[String], f: &mut dyn FnMut(&str)) {
    for item in items {
        let normalized = item.trim().to_lowercase();
        f(normalized.as_str());
    }
}
```

Changing a public generic signature to `dyn` is an API change; keep it internal unless approved.

### Check the effect

```sh
cargo llvm-lines | head -40
```

If the outlined function's total lines and copies do not drop meaningfully, revert.

## Proc Macros

- Proc-macro crates are compiled for the host and run during builds of their dependents; heavy expansion shows up in dependent compile times.
- Derive macros generate code proportional to the type. Many derives on many types add frontend and codegen work.
- Reduce by enabling fewer features that bring derives, or by removing unused derives.
- Avoid build scripts that generate large amounts of code unless necessary; generated code is recompiled when regenerated.

## Dependency Hygiene

```sh
cargo tree -d                        # duplicates
cargo tree --duplicates --edges features
cargo update --dry-run               # preview updates (Cargo 1.x; flag availability varies)
```

- Duplicate major versions compile twice. Unify when semver allows.
- Large optional dependencies should stay optional and off by default if unused by most builds.

## Hygiene Checklist

- [ ] Target loop and state recorded
- [ ] Timings chart reviewed before restructuring
- [ ] Crate splits follow stable boundaries and keep small public interfaces
- [ ] Workspace dependencies centralized
- [ ] Feature sets consistent across workspace members
- [ ] Generic outlining confirmed by `cargo llvm-lines`
- [ ] Public API unchanged unless approved
- [ ] Clean and incremental medians re-measured
- [ ] `cargo test --workspace` passes
