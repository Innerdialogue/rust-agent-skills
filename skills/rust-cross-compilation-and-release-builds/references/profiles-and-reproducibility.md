# Profiles and Reproducibility

## Profile settings reference

| Key | Default (release) | Options | Effect |
| --- | --- | --- | --- |
| `opt-level` | `3` | `0`, `1`, `2`, `3`, `"s"`, `"z"` | Speed vs size |
| `lto` | `false` | `false`, `"thin"`, `"fat"` (`true`) | Cross-crate optimisation at link time |
| `codegen-units` | `16` | integer | Fewer units = better optimisation, less parallelism |
| `panic` | `"unwind"` | `"unwind"`, `"abort"` | Abort skips unwinding; smaller binaries |
| `strip` | `none` | `none`, `"debuginfo"`, `"symbols"` (`true`) | Remove debug info/symbols |
| `debug` | `false` | bool or level | Include debug info |
| `incremental` | `false` | bool | Usually off for release |
| `overflow-checks` | `false` | bool | Keep on only for diagnostics |

Inheritance: a custom profile can `inherits = "release"` and override specific keys. Custom profiles place output under `target/<triple>/<profile-name>/`.

## Suggested profiles

Balanced distribution (speed-focused):

```toml
[profile.dist]
inherits = "release"
lto = "thin"
codegen-units = 1
strip = "symbols"
```

Size-focused (CLI tools, embedded-ish):

```toml
[profile.dist-small]
inherits = "release"
opt-level = "z"
lto = "fat"
codegen-units = 1
panic = "abort"
strip = true
```

Keep `[profile.release]` unchanged for local `cargo build --release` iteration and benchmarks unless the project wants otherwise.

## Measuring

```bash
cargo build --release --locked
ls -l target/release/my-app
cargo build --profile dist --locked
ls -l target/dist/my-app
```

- Compare sizes with `ls -l` or `size`.
- Compare runtime with a representative benchmark, not a single run.
- Record toolchain, profile, and target alongside numbers.

## Reproducibility checklist

- [ ] `rust-toolchain.toml` pins an exact toolchain version (not `stable`).
- [ ] `Cargo.lock` committed and `--locked` used.
- [ ] Same target triple and profile for every build.
- [ ] Absolute paths remapped:

```bash
RUSTFLAGS="--remap-path-prefix=$PWD=/build --remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo"
```

- [ ] Timestamps controlled: set `SOURCE_DATE_EPOCH` if `build.rs` or dependencies embed build times.
- [ ] Environment variables read by build scripts (`VERGEN`-style metadata, git describe) are stable or disabled.
- [ ] No network fetches during build other than locked dependency downloads (`--offline` after `cargo fetch --locked` where possible).
- [ ] Two clean builds produce identical hashes:

```bash
cargo fetch --locked
cargo build --profile dist --locked --offline --target x86_64-unknown-linux-musl
sha256sum target/x86_64-unknown-linux-musl/dist/my-app > /tmp/a.sha
cargo clean
cargo build --profile dist --locked --offline --target x86_64-unknown-linux-musl
sha256sum target/x86_64-unknown-linux-musl/dist/my-app > /tmp/b.sha
diff /tmp/a.sha /tmp/b.sha && echo reproducible
```

Caveats:

- Different host OS or linker versions can change output even with identical Rust inputs.
- Debug info and archive metadata are common sources of nondeterminism; strip release artefacts where acceptable.
- Code signing on macOS/Windows changes bytes; compare unsigned artefacts for reproducibility checks.

## Artefact verification checklist

- [ ] `file` reports expected OS/arch/linkage.
- [ ] Static Linux binaries show no dynamic interpreter dependency.
- [ ] `--version` and a smoke test pass on the target or an emulator.
- [ ] macOS universal binary lists both `x86_64` and `arm64` in `lipo -info`.
- [ ] Checksums (`SHA256SUMS`) generated for all artefacts.
