# Cargo Size Profiles

Reference for choosing and measuring release profile settings that target binary size. Settings interact; measure each change on the shipped artefact.

## Measurement Commands

```sh
cargo build --release --locked
ls -l target/release/<bin>                 # file size in bytes
size target/release/<bin>                  # text, data, bss (binutils; macOS size differs)
llvm-size target/release/<bin>             # consistent across platforms if llvm tools installed

# Compare two profile variants without editing Cargo.toml
CARGO_PROFILE_RELEASE_OPT_LEVEL=z cargo build --release --locked
```

Environment variables of the form `CARGO_PROFILE_<PROFILE>_<KEY>` override manifest profile keys for one build, which makes A/B comparisons easy and leaves the manifest untouched for the baseline.

For WASM:

```sh
cargo build --release --locked --target wasm32-unknown-unknown
ls -l target/wasm32-unknown-unknown/release/<name>.wasm
gzip -9 -c target/wasm32-unknown-unknown/release/<name>.wasm | wc -c
brotli -c target/wasm32-unknown-unknown/release/<name>.wasm | wc -c   # if brotli is installed
```

Record raw and compressed sizes; CDNs and browsers usually transfer compressed WASM.

## Setting Reference

| Key | Values | Notes |
|---|---|---|
| `opt-level` | `0`, `1`, `2`, `3` (default release), `"s"`, `"z"` | `"s"` optimizes for size while keeping most speed optimizations; `"z"` also turns off some optimizations that grow code, such as loop vectorization in some cases. Which is smaller depends on the code. |
| `lto` | `false` (default), `"thin"`, `true` / `"fat"`, `"off"` | Whole-program optimization across crates. Fat LTO usually gives the best size, at the cost of link time and memory. Not compatible with incremental compilation. |
| `codegen-units` | integer, default 16 for release | `1` allows more cross-function optimization inside a crate. |
| `panic` | `"unwind"` (default), `"abort"` | `"abort"` removes landing pads and unwind tables. Destructors do not run on panic. |
| `strip` | `"none"` (default) / `false`, `"debuginfo"`, `"symbols"` / `true` | `"debuginfo"` drops debug info but keeps the symbol table; `"symbols"` drops both. |
| `debug` | `false` (default release), `true`, `"line-tables-only"`, `1`, `2` | Enabling debug info grows the file; pair with stripping or split debug info if you need it for archived symbols. |
| `incremental` | `false` for release by default | Leave off for release size builds. |

## Recipes

### Balanced: smaller, still fast, backtraces intact

```toml
[profile.release]
opt-level = "s"
lto = "thin"
codegen-units = 1
strip = "debuginfo"
```

### Aggressive: smallest practical, abort on panic, symbols archived

```toml
[profile.release]
opt-level = "z"
lto = true
codegen-units = 1
panic = "abort"
strip = "symbols"
```

Archive the unstripped binary from a build with `strip = "none"` and `debug = true` if crash symbolication is required.

### WASM (`wasm32-unknown-unknown`)

```toml
[profile.release]
opt-level = "z"
lto = true
codegen-units = 1
panic = "abort"
strip = "symbols"
```

Then, if Binaryen is available:

```sh
wasm-opt -Oz -o out.wasm target/wasm32-unknown-unknown/release/<name>.wasm
```

`panic = "abort"` matters more on WASM because unwinding support adds code. Check that no dependency relies on `catch_unwind`.

### Embedded (`no_std`)

```toml
[profile.release]
opt-level = "z"
lto = true
codegen-units = 1
panic = "abort"
```

Inspect sections rather than file size:

```sh
cargo build --release --locked --target <embedded-triple>
llvm-size -A target/<embedded-triple>/release/<name>    # .text, .rodata, .data, .bss
```

Flash usage is roughly `.text + .rodata + .data`; RAM usage is roughly `.data + .bss`. A size win in `.bss` is a RAM win, not a flash win.

## Custom Profiles

If release builds must stay fast, define a separate size profile that inherits release:

```toml
[profile.release-small]
inherits = "release"
opt-level = "z"
lto = true
codegen-units = 1
panic = "abort"
strip = "symbols"
```

```sh
cargo build --profile release-small --locked
# artefact lands in target/release-small/
```

## Nightly-Only Options (do not rely on them for stable toolchains)

- `-Zbuild-std` with `build-std-features = ["panic_immediate_abort"]` rebuilds `std` for size; requires `rust-src` and nightly.
- `-Zfmt-debug=none` removes `Debug` formatting code; it also degrades panic and debug output.

Mark any nightly requirement explicitly in the change description, and do not enable nightly-only flags in a project pinned to stable.

## Pitfalls

- Profile settings in a dependency's own `Cargo.toml` are ignored; only the workspace root (or the top-level package) profile applies.
- `lto` and `codegen-units` mainly affect `release`-like profiles; applying them to `dev` slows the edit loop.
- Fat LTO can fail or run out of memory on constrained CI runners. Fall back to `"thin"` and record it.
- Changing `panic` strategy changes behaviour of `Drop` during panics and of hosts that catch panics.
