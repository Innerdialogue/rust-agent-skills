---
name: rust-feature-flags-and-additive-features
description: "Use when adding, renaming, or reviewing Cargo features in a crate or workspace — keeping features strictly additive, avoiding mutually exclusive feature combinations, using the dep: syntax for optional dependencies and weak crate?/feat forwarding, diagnosing feature unification across workspace members and dev-dependencies, keeping default features minimal, and testing the feature matrix with --no-default-features, --all-features, and cargo-hack."
---

# Rust Feature Flags and Additive Features

## Overview

Cargo features are **additive and unified**: a crate is built once per unique set of enabled features in the resolved graph, and if *any* dependent enables a feature, *every* dependent of that crate version sees it enabled. That single fact causes most feature bugs: a feature that removes or replaces behaviour breaks when another crate in the graph turns it on; tests pass because a dev-dependency enabled something; a consumer building with `--no-default-features` finds code that assumed defaults.

This skill designs features that stay correct under unification and verifies them across the feature matrix.

## When to Use (and When Not To)

**Use when:**

- Adding, renaming, splitting, or removing features in `[features]`.
- Introducing optional dependencies, or migrating from implicit optional-dependency features to `dep:`.
- Two features conflict (`compile_error!` on a combination, duplicate symbol/impl errors, or "works alone, fails together").
- A build behaves differently when built alone vs as a workspace member or as a dependency of another crate.
- Setting up CI for feature coverage.

**When NOT to use:**

- Upgrading dependencies that renamed features (use `rust-dependency-upgrade`, which covers feature migration).
- Deciding whether a dependency should exist at all (use `rust-zero-dependency-design`).
- Workspace manifest inheritance unrelated to features (use `rust-workspace-layout`).

## Core Rules

1. **Features only add.** Enabling a feature may add items, impls, or capabilities. It must never remove public items, change the meaning of existing items, or change public types.
2. **Assume every combination is possible.** Any set of features may be enabled together by unification. Design so all combinations compile and behave sensibly.
3. **Never rely on mutual exclusion.** If two options truly cannot coexist, select at runtime, use types/generics, or split into separate crates. `compile_error!` is a last resort (see below).
4. **Hide optional dependencies behind `dep:`.** Use `dep:foo` so the dependency name does not become an implicit public feature unless you intend it.
5. **Use weak forwarding (`foo?/bar`) when enabling a feature on an optional dependency should not enable that dependency.**
6. **Keep `default` minimal.** Defaults should be what most users need and cheap to compile; heavy or platform-specific capabilities are opt-in.
7. **Features are part of the public API.** Removing or renaming a feature is breaking; document each feature.
8. **Test the matrix,** not just the default build: at minimum default, `--no-default-features`, `--all-features`, and each feature alone.

## Workflow

### Phase 1: Inventory the feature surface

1. Read `[features]`, optional dependencies, and every `dep/feat` / `dep?/feat` entry in all members.
2. List who enables what:
   ```sh
   cargo metadata --no-deps --format-version 1     # features per package
   cargo tree -e features                          # which features are enabled and why
   cargo tree -e features -i <dependency>          # inverse: who enables a dependency's features
   ```
3. Record the baseline feature matrix results (Phase 6 commands).

### Phase 2: Make features additive

```rust
// Before: a feature changes existing behaviour and removes an item
#[cfg(feature = "fast")]
pub fn checksum(data: &[u8]) -> u64 { fast_hash(data) }

#[cfg(not(feature = "fast"))]
pub fn checksum(data: &[u8]) -> u64 { simple_hash(data) }

#[cfg(not(feature = "fast"))]
pub fn legacy_checksum(data: &[u8]) -> u64 { simple_hash(data) }
```

```rust
// After: existing items keep their meaning; the feature adds a choice
pub fn checksum(data: &[u8]) -> u64 { simple_hash(data) }

pub fn legacy_checksum(data: &[u8]) -> u64 { simple_hash(data) }

/// Faster checksum with the same output contract as `checksum`.
#[cfg(feature = "fast")]
pub fn fast_checksum(data: &[u8]) -> u64 { fast_hash(data) }
```

If callers must be able to pick an implementation, expose the choice as a parameter, trait, or generic — not as a global `cfg` switch.

Additive checklist:

- [ ] No `#[cfg(not(feature = "..."))]` removes or alters a public item.
- [ ] Public types do not change shape based on features (e.g. a field's type differs). If unavoidable, it is documented as a unification hazard and kept out of public signatures where possible.
- [ ] Trait impls added by a feature do not conflict with impls added by another feature (overlapping impls fail to compile when both are enabled).

### Phase 3: Handle exclusive options without exclusion

| Approach | Use when | Tradeoff |
|----------|----------|----------|
| Runtime selection (enum/config) | Both implementations can be compiled in | Slightly larger binary; both deps compiled |
| Type/generic selection | Caller chooses the backend in code | More types in the API; very explicit |
| Separate crates (e.g. `acme-tls-rustls`, `acme-tls-native`) | Backends pull heavy, conflicting dependencies | More crates to publish and version |
| `compile_error!` on the combination | Nothing else is viable (e.g. mutually exclusive `#[global_allocator]`-style constraints) | Downstream graphs that unify both features fail to build; document loudly |

```toml
# Before: mutually exclusive features
[features]
default = ["backend-a"]
backend-a = []
backend-b = []
```

```rust
#[cfg(all(feature = "backend-a", feature = "backend-b"))]
compile_error!("enable only one of backend-a or backend-b");
```

```rust
// After: runtime selection; both features are additive
#[non_exhaustive]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Backend {
    #[default]
    A,
    B,
}

pub fn compress(backend: Backend, input: &[u8]) -> Vec<u8> {
    match backend {
        Backend::A => compress_a(input),
        Backend::B => {
            #[cfg(feature = "backend-b")]
            {
                compress_b(input)
            }
            #[cfg(not(feature = "backend-b"))]
            {
                let _ = input;
                compress_a(input) // documented fallback, or return an error type
            }
        }
    }
}
```

If a fallback is unacceptable, make the selection return `Result` and report "backend not compiled in". Never silently change results without documenting it.

`compile_error!` last-resort rules:

- Only when the combination is genuinely impossible, not merely untested.
- The message names both features and tells users how to resolve it.
- The README documents that the features must not be combined anywhere in the dependency graph.
- Prefer this only for internal/application crates or where ecosystem convention already accepts it.

Details: `references/additive-feature-patterns.md`.

### Phase 4: Optional dependencies with `dep:` and weak `?`

```toml
# Before: optional dependency creates an implicit public feature "serde"
[dependencies]
serde = { version = "1", optional = true }

[features]
json = ["serde"]
```

```toml
# After: the dependency is enabled only through explicit features
[dependencies]
serde = { version = "1", optional = true, default-features = false }
tracing = { version = "0.1", optional = true }

[features]
default = []
serde = ["dep:serde"]          # keep the name public on purpose, if desired
json = ["dep:serde"]           # or expose only your own feature names
logging = ["dep:tracing"]
serde-rc = ["serde?/rc"]       # enable serde's rc feature only if serde is already enabled
```

Rules:

- Once an optional dependency is referenced with `dep:`, its implicit feature is suppressed; list every feature that should enable it explicitly.
- `dep:` requires Cargo 1.60+; weak `?` requires Cargo 1.60+. Check `rust-version` before adopting.
- Use `crate?/feature` when a feature of your crate should extend an optional dependency **only if** something else enabled it. Plain `crate/feature` would enable the optional dependency.
- Forwarding to a dependency's feature (`serde/derive` or `dep:serde` + `serde/derive`) is public API if your feature name is public; keep forwarding stable.

### Phase 5: Diagnose unification pitfalls

Common cases:

1. **Workspace member enabling features for everyone.** Building `--workspace` unifies features across members. A library member may compile in the workspace because a sibling binary enables a feature, but fail when built alone (`cargo check -p lib`) or by a downstream user.
2. **Dev-dependencies enabling features.** A dev-dependency that enables a feature of a normal dependency makes tests pass with that feature, while the library built for consumers lacks it. Resolver 2/3 reduce some cross-kind unification, but features enabled on the *same* normal dependency by a dev-dependency still apply to test builds.
3. **Defaults re-enabled transitively.** Your crate sets `default-features = false` on a dependency, but another crate in the graph depends on it with defaults; defaults are on for everyone.
4. **Target-specific dependencies.** Features enabled only for one target can differ per target.

Detection:

```sh
cargo check -p <library-member> --no-default-features     # member alone
cargo tree -e features -p <library-member>               # features as seen alone
cargo tree -e features --workspace                       # features as seen unified
```

Fixes: make the code compile without the feature (`#[cfg]` guards on every use), or declare the feature as required by depending on it explicitly. Do not "fix" by enabling features in dev-dependencies.

### Phase 6: Test the feature matrix

```sh
cargo check --all-targets
cargo check --all-targets --no-default-features
cargo check --all-targets --all-features
# each public feature on its own, without defaults (repeat per feature)
cargo check --all-targets --no-default-features --features <feature>
cargo test --all-features
```

In a workspace, run per library member (`-p <member>`) as well as `--workspace`, because workspace builds unify features.

With `cargo-hack` installed (optional; report `Not run` if missing):

```sh
cargo hack check --feature-powerset --no-dev-deps
cargo hack check --each-feature --no-default-features
```

`--no-dev-deps` avoids dev-dependency features masking missing guards. The powerset grows exponentially with feature count (2^n); for many features use `--each-feature` plus `--feature-powerset --depth 2`.

Matrix design and CI snippets: `references/feature-matrix-testing.md`.

### Phase 7: Document features

- Document each public feature in the crate docs (`//!` section "Cargo features") and README: what it adds, which dependencies it pulls, MSRV impact.
- Optionally enable docs.rs feature labels with `#[cfg_attr(docsrs, doc(cfg(feature = "...")))]` behind `--cfg docsrs`.

## Common Anti-patterns

| Anti-pattern | Why it hurts | Fix |
|--------------|--------------|-----|
| Feature swaps implementations via `cfg(feature)` / `cfg(not(feature))` | Another crate enabling the feature changes behaviour for everyone | Keep existing behaviour; add new items or runtime/type selection |
| `compile_error!` for "exclusive" features | Downstream unification breaks builds the user cannot control | Runtime/type selection or separate crates |
| Implicit optional-dependency features | Dependency names leak into the public feature namespace; renaming the dependency breaks users | `dep:name` |
| `optional-dep/feature` forwarding that unintentionally enables the dependency | Pulls in unwanted dependencies | `optional-dep?/feature` |
| Heavy defaults (TLS stacks, runtimes) | Slow builds, unwanted deps for minimal users | Minimal `default`; opt-in features |
| Tests only with default features | `--no-default-features` breaks unnoticed | Matrix in CI |
| Dev-dependency enables a feature the library needs | Works in tests, fails for consumers | Guard uses with `cfg`; test with `--no-dev-deps` |
| Removing/renaming a feature in a minor release | Breaks downstream manifests | Keep old name as an alias feature forwarding to the new one |
| Public struct fields whose type depends on a feature | Unification changes public types | Keep public types feature-independent |

## Stop Rules

Stop and ask the user (or report and wait) when:

- A change would remove, rename, or change the meaning of an existing public feature in a published crate.
- The only workable design appears to be mutually exclusive features or `compile_error!`.
- Making features additive requires changing public types or behaviour that existing users may rely on.
- Adopting `dep:` or weak `?` would raise the crate's MSRV.
- Feature unification issues originate in dependencies you do not control and cannot be fixed locally.
- Matrix tooling is unavailable and the matrix cannot be covered manually: report which legs were `Not run`.

## References

- [`references/additive-feature-patterns.md`](references/additive-feature-patterns.md) — additive design patterns, exclusive-option decision matrix, `dep:` / weak `?` reference, unification diagnosis.
- [`references/feature-matrix-testing.md`](references/feature-matrix-testing.md) — matrix legs, cargo-hack usage, CI template, reporting format.
