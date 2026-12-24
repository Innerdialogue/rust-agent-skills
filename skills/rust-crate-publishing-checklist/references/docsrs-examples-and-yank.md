# docs.rs, Examples, and Yank Policy

## 1. docs.rs configuration

```toml
[package.metadata.docs.rs]
all-features = true
rustdoc-args = ["--cfg", "docsrs"]
```

| Key | Use |
|-----|-----|
| `all-features = true` | Document items behind optional features |
| `features = [...]` | Document a chosen subset instead of all |
| `no-default-features = true` | Combine with `features` for exact control |
| `rustdoc-args` | Pass `--cfg docsrs` so docs-only attributes activate |
| `default-target`, `targets` | Cross-platform crates that document platform items |

If the crate cannot build on docs.rs default targets (for example needs a C library), document a narrower target list rather than letting the build fail.

## 2. Feature labels in docs

```rust
// src/lib.rs
#![cfg_attr(docsrs, feature(doc_cfg))]

#[cfg(feature = "serde")]
#[cfg_attr(docsrs, doc(cfg(feature = "serde")))]
pub mod serde_support;
```

- The `docsrs` cfg is only set when docs.rs (or you) passes `--cfg docsrs`, so stable builds are unaffected.
- `doc_auto_cfg` was the older nightly name that labelled `#[cfg]` automatically; it has been merged into `doc_cfg`. Prefer `feature(doc_cfg)`.
- Local preview on nightly:

```sh
RUSTDOCFLAGS="--cfg docsrs" cargo +nightly doc --all-features --no-deps
```

If nightly is not installed, report this preview as `Not run`.

## 3. README and doc examples

Include the README in crate docs so its examples are tested:

```rust
#![doc = include_str!("../README.md")]
```

Rules for examples:

- Examples compile as doctests under `cargo test --doc`. Use `ignore` only for non-Rust blocks, `no_run` for code that compiles but should not execute (network, files), `compile_fail` for deliberately invalid code.
- Examples that need optional features must be gated or the README must say which features they need; otherwise `--no-default-features` doctests fail.
- Hide setup lines with `# ` prefixes rather than omitting necessary imports.
- Use absolute URLs for links and images in README.

Before (README example silently rots):

````markdown
```rust,ignore
let cfg = acme_core::Config::from_str("a=1");
```
````

After (compiled by `cargo test --doc`):

````markdown
```rust
let cfg = acme_core::Config::parse("a=1").unwrap();
assert_eq!(cfg.get("a"), Some("1"));
```
````

## 4. Workspace release order

Example graph: `acme-cli` -> `acme-config` -> `acme-core`; `acme-macros` is independent.

Order: `acme-core`, `acme-macros` (any order relative to core), then `acme-config`, then `acme-cli`.

- Wait for each publish to appear in the index before publishing dependents; dry-runs of dependents fail until then.
- Keep internal dependency versions in sync (`[workspace.dependencies]` with `path` + `version`).
- Tag the release commit after all crates in the release are published.

## 5. Yank vs patch

Facts:

- `cargo yank` marks a version as yanked in the index. It does not delete the crate file.
- Existing lockfiles that already pin the yanked version keep using it.
- New resolutions avoid yanked versions unless the requirement names that exact version.
- `cargo yank --undo` reverses a yank.
- A published version number can never be republished, even after a yank.

Decision table:

| Problem | Patch release | Yank | Notes |
|---------|---------------|------|-------|
| Functional bug | Yes | Optional | Patch is the fix; yank nudges fresh resolutions |
| Regression in a minor | Yes | Often | Yank if many users would resolve into it |
| Unsoundness / security | Yes | Yes, affected versions | Announce; yanked versions remain downloadable |
| Accidental secret in tarball | Not sufficient | Not sufficient | Rotate/revoke the secret; the file remains available |
| Metadata typo only | Optional | No | Fix in next release |
| Docs build broken on docs.rs | Optional | No | docs.rs can rebuild; fix metadata next release |

Commands (require explicit approval; externally visible):

```sh
cargo yank --version <ver> <crate>
cargo yank --version <ver> <crate> --undo
```
