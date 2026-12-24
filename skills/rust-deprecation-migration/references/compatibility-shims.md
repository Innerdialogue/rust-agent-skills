# Compatibility Shims and Additive Transitions

A shim keeps the old API compiling and behaving identically while delegating to the new implementation. Shims make deprecation additive, which is what keeps a minor release semver-compatible.

## Direction of delegation

Old calls new. Never the reverse.

```rust
// Good: shim delegates to the replacement.
#[deprecated(since = "1.4.0", note = "use `Duration::from_millis` instead")]
pub fn timeout_ms(millis: u64) -> Duration {
    Duration::from_millis(millis)
}

// Bad: replacement calls the deprecated shim. The crate warns on its own code,
// and removing the shim later breaks the replacement.
pub fn from_millis_bad(millis: u64) -> Duration {
    timeout_ms(millis)
}
```

If old and new share logic, put it in a private function that both call.

## Shim patterns

| Change | Shim |
|--------|------|
| Renamed function | Old function with same signature, body calls new function |
| Free function moved onto a type | Old free function builds/calls the type's method |
| Renamed type (same representation) | `#[deprecated] pub type Old = New;` |
| Changed type shape | Keep old type, add `From<Old> for New` and `From<New> for Old` (or `TryFrom` when conversion can fail) |
| Renamed module | Old module re-exports the new module's items, or `pub use crate::new as old;` (verify the deprecation warning, see attributes reference) |
| Split module | Old module re-exports items from the new locations |
| Parameter added with a default | Keep old function as shim calling new one with the default |
| Parameter type generalised (`&str` → `impl AsRef<str>`) | Usually additive already; check inference changes at call sites |

## Conversion bridges

```rust
pub struct LegacyTimeout {
    pub millis: u64,
}

impl From<LegacyTimeout> for Duration {
    fn from(old: LegacyTimeout) -> Self {
        Duration::from_millis(old.millis)
    }
}
```

Bridges let users convert at boundaries without rewriting everything at once. Implement both directions only when the conversion is lossless.

## Feature-gated legacy layers

For crates that want early adopters to prove they are migrated, put shims behind a `compat` (or `legacy`) feature that is **default-on** during the transition:

```toml
[features]
default = ["compat"]
compat = []
```

```rust
#[cfg(feature = "compat")]
#[deprecated(since = "0.9.0", note = "use `encode_frame` instead")]
pub fn encode(payload: &[u8]) -> Option<Vec<u8>> {
    encode_frame(payload)
}
```

- Default build: legacy callers keep working (with deprecation warnings).
- `cargo check --no-default-features`: only the replacement API exists, so any remaining dependency on the old names fails to compile.
- Legacy tests use `#![cfg(feature = "compat")]` so they are skipped when `compat` is off.
- Next major release: remove the `compat` feature and the shims.

Pitfalls:

- **`compat` not in `default`:** default builds silently lose the legacy API; this is a breaking change in a minor release.
- **New API accidentally gated behind `compat`:** `--no-default-features` builds lose part of the replacement. Gate only the old names.
- **Features are additive and unified:** if any crate in the dependency graph enables `compat` (or default features), it is enabled for everyone. `--no-default-features` checks are only meaningful per build, not a guarantee for downstream graphs.

## Silent semver breaks to avoid during migration

| Hazard | Why it breaks | Guard |
|--------|---------------|-------|
| Removing `#[non_exhaustive]` | Allows downstream exhaustive matches/literals, but re-adding breaks them; removing is itself not breaking, but signals intent | Keep exhaustiveness stable across the window |
| Adding a field to an exhaustive public struct | Breaks struct literals and patterns | Use `#[non_exhaustive]` + constructors for new types |
| Tightening trait bounds (`T: Clone` added) | Existing callers with non-`Clone` types stop compiling | Keep bounds; add new functions instead |
| Relaxing bounds on a trait definition | Can cause conflicting implementations downstream | Treat as breaking |
| `Send`/`Sync` drift | Changing a field (`Arc` → `Rc`, adding `Rc`/`RefCell`/`*mut`) silently removes auto-traits | Compile-time assertion `fn assert_send_sync<T: Send + Sync>() {}` in tests |
| Removing trait impls | Downstream code relying on `Display`, `Default`, `From`, etc. breaks | Keep impls until major |
| Changing error types or panic behaviour | Behaviour change for callers matching errors | Shim converts new errors back to old error type |
| Changing visibility or removing re-exports | Paths stop resolving | Keep re-exports as deprecated aliases |
| MSRV bump | Downstream toolchains may fail | Separate change, documented |

## Workspaces

- Deprecate in the crate that defines the item; if a facade crate re-exports it, keep the re-export during the window.
- Migrate workspace members first, building with `RUSTFLAGS="-D deprecated"`.
- Release crates in dependency order if the replacement lives in a lower-level crate.
