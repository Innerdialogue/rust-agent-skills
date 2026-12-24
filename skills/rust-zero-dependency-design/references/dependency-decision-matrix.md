# Dependency Decision Matrix

## 1. Should this dependency be added?

Score each factor; prefer std when most answers favour it.

| Factor | Favours std / own small code | Favours dependency |
|--------|------------------------------|--------------------|
| std covers the need on the MSRV | Yes | No |
| Complexity | Few dozen lines, well understood | Spec-heavy, platform-specific, security-sensitive |
| Transitive cost | Dependency pulls many crates or proc macros | Dependency is small and leaf-like |
| Maintenance | Trivial logic | Needs ongoing updates (security, Unicode tables) |
| Public API impact | Dependency type would leak into API | Dependency stays internal or is intentionally exposed |
| Target constraints | `no_std`, embedded, WASM size limits | Host builds without constraints |
| Correctness risk | Low, easy to test | High (crypto, parsing edge cases) |

Hard "use a dependency" domains: cryptography, TLS, secure randomness, password hashing, regex, Unicode segmentation/normalisation, compression and media codecs, full-spec parsers for widely used formats.

## 2. Required, optional, or dev-only?

| Usage | Placement |
|-------|-----------|
| Needed for the crate's core functionality | `[dependencies]` |
| Integration some users want (serde, tracing, tokio) | `optional = true` + opt-in feature |
| Only tests/benchmarks/examples | `[dev-dependencies]` |
| Code generation at build time | `[build-dependencies]` |

```toml
[dependencies]
tracing = { version = "0.1", optional = true }

[features]
tracing = ["dep:tracing"]
```

```rust
#[cfg(feature = "tracing")]
tracing::debug!("loaded config");
```

Feature rules:

- Features must be additive; enabling one must not disable or change another.
- Do not enable optional integrations through `default` unless most users need them.
- Test `--no-default-features` and `--all-features`.

## 3. Graph inspection

```sh
cargo tree -e normal                  # runtime dependencies
cargo tree -e build                   # build scripts and proc macros
cargo tree -e normal --depth 1        # direct dependencies only
cargo tree -d                         # duplicate versions
cargo tree -i <crate>                 # reverse dependencies
cargo tree -e features -i <crate>     # enabled features and who enables them
```

Interpretation:

- Duplicates matter most when the duplicated crate's types cross crate boundaries, or for binary size.
- Proc-macro dependencies show under build edges; several `*-derive` crates often share `syn`, which Cargo builds once per version.
- A dependency that appears only through `default` features may be removable with `default-features = false`.

Before:

```toml
[dependencies]
helper = "3"
```

After (drops unused default features):

```toml
[dependencies]
helper = { version = "3", default-features = false, features = ["std"] }
```

Verify the reduced feature set still compiles and passes tests.

## 4. Measuring impact

| Question | Command |
|----------|---------|
| How many crates are built? | `cargo tree -e normal,build --prefix none | sort -u | wc -l` |
| Where does compile time go? | `cargo build --timings` |
| Binary size change | compare `target/release/<bin>` before/after (same profile) |
| MSRV impact | `cargo +<msrv> check --all-targets` |

Measure clean builds (`cargo clean` first) and keep profiles identical. Report `Not run` for measurements not performed.

## 5. Removal checklist

- [ ] Characterization tests cover behaviour provided by the dependency.
- [ ] std replacement is stable on the MSRV.
- [ ] Replacement handles platform differences the dependency handled.
- [ ] No public API item exposed the dependency's types, or the change is planned as breaking.
- [ ] `Cargo.lock` diff shows only intended removals.
- [ ] `--no-default-features` and `--all-features` pass.
- [ ] `cargo tree -d` reviewed.
- [ ] Changelog notes the removed dependency if users could observe it (features, MSRV, public types).
