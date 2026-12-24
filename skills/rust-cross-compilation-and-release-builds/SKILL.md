---
name: rust-cross-compilation-and-release-builds
description: "Cross-compile and package Rust binaries reliably: choose cargo-zigbuild, cross, or native runners; build static musl Linux binaries (x86_64/aarch64-unknown-linux-musl) and handle allocator, OpenSSL vs rustls tradeoffs; produce macOS universal binaries with lipo and pick Windows MSVC vs GNU targets; tune [profile.release] or a dist profile (lto, codegen-units, strip, panic); and make builds reproducible with --locked, pinned toolchains, and --remap-path-prefix. Use when adding release targets, fixing cross-link errors, or shrinking release binaries."
---

# Rust Cross-Compilation and Release Builds

## Overview

Shipping a Rust binary to several platforms means choosing a cross-compilation tool, a target triple per platform, a release profile, and a reproducibility policy. Most failures come from C dependencies and linkers, not from Rust code. Decide the target matrix first, then pick the simplest tool that can link every target.

## When to Use (and When Not To)

Use when:

- Adding Linux (glibc/musl), macOS (Intel/Apple silicon/universal), or Windows builds to a release process.
- Cross-link errors: missing linker, `cannot find -lssl`, glibc version mismatches (`GLIBC_2.xx not found`).
- Producing static binaries for containers or `scratch` images.
- Tuning binary size, startup time, or runtime speed through `[profile.release]`.
- Making release artefacts reproducible and verifiable.

Do not use when:

- Designing CI checks for PRs (see `rust-github-actions-ci`).
- Writing the Dockerfile/runtime image itself (see `rust-docker-minimal-rust-images`).
- Automating changelog, tagging, and publishing (see `rust-changelog-and-release-automation`).

## Core Rules

1. **List targets explicitly.** Write down each target triple, its minimum OS/libc, and whether it must be static.
2. **Prefer native runners when available.** Building macOS on macOS and Windows on Windows avoids most cross-linking problems. Cross-compile when native runners are unavailable or slower.
3. **Pure-Rust dependency trees cross-compile easily.** C/C++ dependencies (`-sys` crates, bundled OpenSSL, SQLite) need a target C toolchain; that is where tool choice matters.
4. **Tool selection:**
   - `cargo-zigbuild`: Zig as cross C compiler/linker; cross-compiles glibc (with pinned glibc version, e.g. `x86_64-unknown-linux-gnu.2.17`), musl, and some other targets from Linux or macOS without Docker.
   - `cross`: runs the build inside target-specific containers with preinstalled cross toolchains; good for C-heavy and less common targets (embedded, BSD), requires Docker/Podman.
   - Native runners: most faithful for macOS/Windows and for running target tests.
5. **Static Linux binaries: use musl** (`x86_64-unknown-linux-musl`, `aarch64-unknown-linux-musl`) and verify with `file` / `ldd`.
6. **Prefer `rustls` over OpenSSL** for portable TLS unless OpenSSL is required; it removes a C dependency from cross builds.
7. **Tune a dedicated profile** (for example `[profile.dist]` inheriting `release`) so developer release builds stay fast.
8. **Reproducibility:** pin the toolchain (`rust-toolchain.toml`), build with `--locked`, and remap absolute paths.
9. **Verify artefacts** on the target (or an emulator) before publishing: run `--version`, a smoke test, and inspect linkage.

## Workflow

### Step 1: Define the target matrix

| Platform | Target triple | Notes |
| --- | --- | --- |
| Linux x86_64 glibc | `x86_64-unknown-linux-gnu` | Dynamic glibc; watch minimum glibc version |
| Linux x86_64 static | `x86_64-unknown-linux-musl` | Portable static binary |
| Linux arm64 static | `aarch64-unknown-linux-musl` | Static for containers/ARM servers |
| macOS Intel | `x86_64-apple-darwin` | Needs Apple SDK for linking when cross-compiling |
| macOS Apple silicon | `aarch64-apple-darwin` | Native on Apple silicon runners |
| Windows x86_64 MSVC | `x86_64-pc-windows-msvc` | Default Windows target; needs MSVC/Windows SDK or `cargo-xwin` |
| Windows x86_64 GNU | `x86_64-pc-windows-gnu` | MinGW toolchain; fewer MSVC-specific integrations |

Add targets with `rustup target add <triple>`.

### Step 2: Pick the tool

Before (ad hoc, fails on missing cross linker):

```bash
cargo build --release --target aarch64-unknown-linux-gnu
# error: linker `aarch64-linux-gnu-gcc` not found
```

After (zigbuild with pinned glibc):

```bash
cargo install cargo-zigbuild --locked
rustup target add aarch64-unknown-linux-gnu
cargo zigbuild --release --locked --target aarch64-unknown-linux-gnu.2.28
```

Containerised alternative:

```bash
cargo install cross --locked
cross build --release --locked --target aarch64-unknown-linux-gnu
```

Decision guide: see [Tool and target selection](references/tool-and-target-selection.md).

### Step 3: Static musl builds

```bash
rustup target add x86_64-unknown-linux-musl
sudo apt-get install -y musl-tools   # provides musl-gcc on Debian/Ubuntu
cargo build --release --locked --target x86_64-unknown-linux-musl
file target/x86_64-unknown-linux-musl/release/my-app
ldd target/x86_64-unknown-linux-musl/release/my-app   # expect "statically linked" or "not a dynamic executable"
```

Considerations:

- **Allocator:** musl's default allocator is slower than glibc's for allocation-heavy multithreaded workloads. If profiling shows allocator cost, consider `mimalloc` or `jemalloc` (jemalloc adds a C build).
- **TLS:** `rustls` is pure Rust (plus a crypto provider that may include assembly/C); `openssl` needs a musl-compatible OpenSSL build or vendoring (`openssl` crate `vendored` feature).
- **DNS/NSS:** fully static musl binaries do not use glibc NSS modules; name resolution behaviour can differ.
- **C dependencies** must be compiled for musl; zigbuild or cross handle this more easily than a bare host toolchain.

Allocator swap example:

```rust
#[global_allocator]
static GLOBAL: mimalloc::MiMalloc = mimalloc::MiMalloc;
```

```toml
[target.'cfg(target_env = "musl")'.dependencies]
mimalloc = "0.1"
```

### Step 4: macOS universal binaries

Build both architectures (on macOS), then merge with `lipo`:

```bash
rustup target add x86_64-apple-darwin aarch64-apple-darwin
cargo build --release --locked --target x86_64-apple-darwin
cargo build --release --locked --target aarch64-apple-darwin
lipo -create -output my-app-universal \
  target/x86_64-apple-darwin/release/my-app \
  target/aarch64-apple-darwin/release/my-app
lipo -info my-app-universal   # expect: Architectures in the fat file: ... x86_64 arm64
```

- Code signing and notarisation happen after `lipo`, on the universal binary.
- Universal binaries are roughly the sum of both slices; ship per-arch builds if size matters.

### Step 5: Windows targets

- `x86_64-pc-windows-msvc`: preferred for most Windows users; best compatibility with Windows tooling and crates expecting MSVC.
- `x86_64-pc-windows-gnu`: useful when cross-compiling from Linux with MinGW (`mingw-w64`), but may differ in CRT linkage and some crates.
- Cross-compiling MSVC from Linux/macOS: `cargo-xwin` downloads the MSVC CRT and Windows SDK; or build on `windows-latest` runners.

```bash
# From Linux, GNU target
sudo apt-get install -y gcc-mingw-w64-x86-64
rustup target add x86_64-pc-windows-gnu
cargo build --release --locked --target x86_64-pc-windows-gnu
```

### Step 6: Release profile

Before (default release: fast to build, not tuned for distribution):

```toml
[profile.release]
# defaults: opt-level = 3, lto = false, codegen-units = 16, panic = "unwind"
```

After (separate distribution profile):

```toml
[profile.dist]
inherits = "release"
lto = "fat"          # or "thin" for faster builds with most of the benefit
codegen-units = 1    # better optimisation, slower compile
strip = "symbols"    # or true; removes symbol tables
panic = "abort"      # smaller binary; no unwinding, so no catch_unwind
# opt-level = "z"    # only when size matters more than speed
```

```bash
cargo build --profile dist --locked --target x86_64-unknown-linux-musl
```

Tradeoffs:

| Setting | Benefit | Cost |
| --- | --- | --- |
| `lto = "thin"` | Cross-crate optimisation, moderate build time | Longer link |
| `lto = "fat"` | Best optimisation/size | Slowest link; higher memory |
| `codegen-units = 1` | Better optimisation | No parallel codegen |
| `strip = "symbols"` | Smaller binary | Harder post-mortem debugging; keep separate debug info if needed |
| `panic = "abort"` | Smaller, slightly faster | Destructors/unwinding skipped on panic; breaks `catch_unwind` users |
| `opt-level = "s"/"z"` | Smaller binary | Often slower runtime |

Measure size and performance before and after; do not assume.

### Step 7: Reproducible builds

```toml
# rust-toolchain.toml
[toolchain]
channel = "1.85.1"
targets = ["x86_64-unknown-linux-musl", "aarch64-unknown-linux-musl"]
```

```bash
export SOURCE_DATE_EPOCH=$(git log -1 --format=%ct)   # if build scripts embed timestamps
export RUSTFLAGS="--remap-path-prefix=$PWD=/build --remap-path-prefix=$HOME/.cargo=/cargo"
cargo build --profile dist --locked --target x86_64-unknown-linux-musl
sha256sum target/x86_64-unknown-linux-musl/dist/my-app
```

- `--locked` fails if `Cargo.lock` would change.
- `--remap-path-prefix` removes local absolute paths embedded in panic messages and debug info.
- Pin toolchain versions; different `rustc` versions produce different output.
- `trim-paths` in Cargo profiles is an alternative path-trimming mechanism on newer Cargo; check your MSRV/Cargo version before relying on it.
- Verify by building twice in clean directories and comparing hashes.

Details: [Profiles and reproducibility](references/profiles-and-reproducibility.md).

### Step 8: Verify artefacts

```bash
file dist/*
# Linux static check
ldd dist/my-app-x86_64-unknown-linux-musl || true
# Run smoke test on target or emulator (e.g. qemu-user for foreign arch)
./dist/my-app --version
sha256sum dist/* > dist/SHA256SUMS
```

## Common Anti-Patterns

| Anti-pattern | Consequence | Fix |
| --- | --- | --- |
| Building glibc binaries on newest distro for old servers | `GLIBC_2.xx not found` at runtime | Build on older glibc, use zigbuild with `.<glibc>` suffix, or musl |
| Assuming musl build is static with C deps | Dynamic linkage or link failures | Check with `file`/`ldd`; use zigbuild/cross |
| Using OpenSSL without vendoring in cross builds | Missing target OpenSSL libs | `rustls`, or `vendored` OpenSSL with target C compiler |
| Setting `panic = "abort"` without checking dependants | Unwinding-based behaviour (`catch_unwind`, panic isolation in tests/FFI) stops working; profiles in dependencies are ignored, only the final artefact's profile applies | Set the panic strategy only in the final binary's profile, and only if nothing relies on unwinding |
| Fat LTO in dev `release` profile | Slow local iteration | Separate `dist` profile |
| Building without `--locked` | Different dependency versions per build | Commit lockfile, use `--locked` |
| Cross-compiling macOS without SDK licensing awareness | Cannot legally/technically link Apple frameworks in some setups | Build on macOS runners |
| Publishing without running the binary | Broken artefacts shipped | Smoke test per target |

## Stop Rules

- Stop and report the exact linker/toolchain error if a target cannot link; do not switch targets silently.
- Stop and ask before changing `panic` strategy, allocator, or TLS backend in a project that did not request it; these change runtime behaviour.
- Stop and confirm licensing/runner constraints before proposing macOS cross-compilation from non-Apple hosts.
- Do not upload, publish, or create releases; produce and verify artefacts only.
- Do not claim reproducibility unless two clean builds were compared.

## References

- [references/tool-and-target-selection.md](references/tool-and-target-selection.md) — cargo-zigbuild vs cross vs native runners, target triples, musl/macOS/Windows notes and troubleshooting.
- [references/profiles-and-reproducibility.md](references/profiles-and-reproducibility.md) — profile settings, size/speed tradeoffs, reproducible build checklist, artefact verification.
