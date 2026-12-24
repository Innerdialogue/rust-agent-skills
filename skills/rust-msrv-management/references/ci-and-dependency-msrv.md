# CI, Resolver, and Dependency MSRV Playbook

## 1. Resolver facts

| Setting | Effect |
|---------|--------|
| `resolver = "1"` | Legacy feature resolver |
| `resolver = "2"` | Edition 2021 default; not MSRV-aware by default |
| `resolver = "3"` | Edition 2024 default (Cargo 1.84+); MSRV-aware selection |
| `[resolver] incompatible-rust-versions = "fallback"` in `.cargo/config.toml` | Prefer dependency versions compatible with the Rust version in use; fall back if none |
| `incompatible-rust-versions = "allow"` | Ignore dependency `rust-version` during selection |

- `resolver` belongs at the workspace root.
- Only dependencies that publish `rust-version` can be filtered; many crates do not declare it.
- `CARGO_RESOLVER_INCOMPATIBLE_RUST_VERSIONS` overrides the config for one invocation.
- Cargo 1.85 made `cargo update` respect MSRV-aware resolution (1.84 did not).

Inspect the resolution:

```sh
cargo tree -e normal
cargo metadata --locked --format-version 1 >/dev/null   # fails if Cargo.lock is stale
```

## 2. CI job design

| Job | Toolchain | Lock mode | Purpose |
|-----|-----------|-----------|---------|
| stable | `stable` | locked | Everyday gate |
| msrv-locked | exact MSRV | `--locked` | Reproducible proof for the committed resolution |
| msrv-unlocked (libraries) | exact MSRV | lockfile refreshed by current Cargo, then built by MSRV Cargo | Approximates downstream resolution |
| msrv-features | exact MSRV | locked | `--no-default-features` and `--all-features` |
| minimal-versions (optional) | current toolchain | generated | Validates dependency lower bounds; **not** an MSRV test |

Tips:

- Keep one source for the MSRV pin (manifest or a single CI variable) to avoid drift.
- Unlocked MSRV run: generate/refresh `Cargo.lock` with a current Cargo first, because an old Cargo may not understand newer lockfile formats or manifest fields.
- If some tests need newer dev-dependencies, run `cargo check --all-targets` on the MSRV and document any excluded test target.

## 3. Diagnosing an MSRV failure

1. Reproduce: `cargo +<msrv> check --workspace --all-targets --locked`.
2. Classify the first error:
   - `package ... requires rustc X.Y`: a dependency declares a higher `rust-version`.
   - `feature \`...\` is unstable` or syntax errors inside a dependency: dependency uses newer language features.
   - Missing `std` item or method in your code: API stabilised after the MSRV, often from a Clippy suggestion.
3. Attribute: `cargo tree -i <crate>`; compare `Cargo.lock` against the last green revision.
4. Pick a response with the matrix below.

## 4. Dependency MSRV bump decision matrix

| Question | If yes | If no |
|----------|--------|-------|
| Is the newer dependency version needed (fix or feature)? | Prefer raising MSRV if policy allows | Roll back to the last compatible version |
| Does policy allow an MSRV bump in the next minor? | Plan the bump as its own change | Pin, replace, or make optional |
| Is there a stdlib equivalent or small replacement? | Replace it | Continue |
| Is only an optional feature affected? | Keep it behind the feature; document that feature's floor | Continue |
| Is the older version hit by an advisory? | Do not pin it; raise MSRV or replace | Short-term pin acceptable |
| Is the crate a library? | Also verify unlocked on the MSRV | Committed lockfile protects shipped builds |

## 5. Pinning syntax

```toml
small-dep = ">=1.2, <1.4"   # range with upper bound
small-dep = "=1.3.2"        # exact; avoid in libraries unless unavoidable
```

Local diagnosis without editing the manifest:

```sh
cargo update -p small-dep --precise 1.3.2
```

`[patch]` entries in a library are not applied to downstream builds.

## 6. Reporting

Report: declared MSRV, toolchain per gate, lock mode (locked/unlocked), each command with `Passed` / `Failed` / `Not run`, the dependency or code that sets the floor, the chosen response, and SemVer/policy impact.
