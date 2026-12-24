# Manifest Inheritance and Root-Shape Reference

Companion to [`../SKILL.md`](../SKILL.md). Checklists for workspace manifests.

## 1. Root-shape decision matrix

| Question | Virtual workspace | Root package |
|----------|-------------------|--------------|
| Is there one crate that *is* the project, with helpers around it? | No | Yes |
| Are there several peer crates (core, CLI, server, plugins)? | Yes | Sometimes |
| Should `cargo build` at the root build everything by default? | Yes (all members, unless `default-members` is set) | No (builds the root package only) |
| Do you want the root directory free of `src/`? | Yes | No |
| Will crates be published separately? | Either works; virtual keeps each crate in its own folder | Either works |

Rules:

- Set `resolver` explicitly in a virtual workspace; no package edition is there to imply it.
- Use globs (`members = ["crates/*"]`) to avoid churn in the member list.
- Use `exclude` for directories under the workspace that must stay independent (e.g. a vendored crate with its own lockfile).
- Use `default-members` to keep the default build focused when some members are slow or optional (examples, benches, fuzz targets).

## 2. `[workspace.package]` inheritance checklist

Inheritable keys include: `version`, `edition`, `rust-version`, `authors`, `license`, `license-file`, `description`, `documentation`, `homepage`, `repository`, `readme`, `keywords`, `categories`, `publish`, `include`, `exclude`.

- [ ] `edition` inherited by every member.
- [ ] `rust-version` inherited (or deliberately per crate if crates support different MSRVs).
- [ ] `license` / `repository` inherited for published crates.
- [ ] `version` inherited only for lockstep releases.
- [ ] `description` stays per crate (each published crate needs its own).
- [ ] `license-file` and `readme` paths in `[workspace.package]` are relative to the workspace root.
- [ ] `include` / `exclude` inherited from the workspace are relative to each package root.

Member syntax:

```toml
[package]
name = "acme-core"
version.workspace = true
edition.workspace = true
rust-version.workspace = true
license.workspace = true
description = "Core domain logic for acme"
```

## 3. `[workspace.dependencies]` rules

| Rule | Detail |
|------|--------|
| No `optional` in the workspace table | Mark `optional = true` in the member that wants the dependency optional |
| Member `features` are additive | Member features merge with workspace features; a member cannot remove workspace features |
| Member keys limited | Besides `workspace = true`, members may set `optional`, `features`, and (edition 2024, Rust 1.99+) `default-features` |
| `default-features` override | Portable approach: disable defaults in the workspace entry and add features explicitly |
| Path deps for publishing | Include `version` next to `path` for crates that are published |
| Dev/build deps | The same workspace entry can be inherited from `[dev-dependencies]` and `[build-dependencies]` |

Example:

```toml
# root
[workspace.dependencies]
serde = { version = "1", default-features = false, features = ["derive"] }
tracing = "0.1"
acme-types = { path = "crates/acme-types", version = "0.3.0" }

# member
[dependencies]
serde.workspace = true
acme-types.workspace = true
tracing = { workspace = true, optional = true }

[features]
logging = ["dep:tracing"]
```

## 4. `[workspace.lints]` checklist

- [ ] Root defines `[workspace.lints.rust]`, `[workspace.lints.clippy]`, and optionally `[workspace.lints.rustdoc]`.
- [ ] Every member has `[lints]` with `workspace = true` and nothing else.
- [ ] Lint levels that would fail on generated code are scoped with `#[allow(...)]` at the generated module, not by dropping inheritance.
- [ ] CI runs `cargo clippy --workspace --all-targets` so inherited lints are actually enforced.

## 5. Resolver matrix

| Resolver | Default for | Behaviour relevant to layout |
|----------|-------------|------------------------------|
| `"1"` | Edition 2015/2018 | Unifies features across all dependency kinds |
| `"2"` | Edition 2021 | Separates feature unification for build-dependencies, dev-dependencies, and inactive target-specific dependencies |
| `"3"` | Edition 2024 | Resolver 2 behaviour plus MSRV-aware version selection based on `rust-version` |

Changing the resolver can change the resolved versions in `Cargo.lock`. Do it as a separate step and review the lockfile diff.

## 6. Verification checklist

- [ ] `cargo metadata --format-version 1 >/dev/null` succeeds (all manifests parse and members resolve).
- [ ] `grep -rn 'workspace = true'` shows members inheriting; no member repeats shared versions.
- [ ] `cargo tree --workspace -d` shows no new duplicates of workspace-shared dependencies.
- [ ] `cargo check --workspace --all-targets` and `cargo test --workspace` match or beat the baseline.
- [ ] `cargo fmt --all --check` passes.
- [ ] For publishable members: `cargo package -p <member> --list` includes the expected files and resolves internal dependencies.
- [ ] `target/` is ignored by version control.
