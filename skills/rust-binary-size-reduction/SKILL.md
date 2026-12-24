---
name: rust-binary-size-reduction
description: Shrink Rust release binaries and WASM modules with measured profile changes, bloat audits, monomorphization outlining, and feature trimming. Use when a binary, cdylib, embedded image, or .wasm exceeds a size budget, when cargo-bloat or twiggy shows large generic or formatting code, when tuning opt-level "s"/"z", LTO, codegen-units, strip, or panic = "abort", or when asked to make a Rust binary smaller without breaking backtraces or runtime performance.
---

# Rust Binary Size Reduction

## Overview

Binary size is a measurable budget, not an aesthetic. Record a baseline, find what actually occupies space with `cargo-bloat` (native) or `twiggy` (WASM), change one lever at a time, and keep a change only if the size drops and the behavioural and runtime gates still pass. Most large wins come from four places: profile settings, symbol stripping, duplicated generic code, and unused dependency features or formatting machinery.

**Core principle:** size, speed, and debuggability trade against each other. State which one the budget protects before changing a profile.

## When to Use

- A release binary, static/dynamic library, embedded firmware image, or WASM bundle is over a stated size limit or has grown in a regression.
- `cargo-bloat --crates` or `twiggy top` attributes large shares to generic instantiations, `core::fmt`, panic/backtrace code, or a dependency that is barely used.
- You are choosing between `opt-level = "s"` and `"z"`, LTO modes, `codegen-units`, `strip`, or `panic = "abort"`.

**When NOT to use:**

- No size budget or regression exists. Leave default release settings alone.
- The real goal is faster runtime. Size settings often slow code; use a performance workflow instead.
- The real goal is faster builds. Size-oriented LTO and single codegen units make builds slower.
- The target is a library crate consumed by others. Downstream profile settings and LTO decide the final size; optimize what you can control (features, generics, dependencies) and say so.

## Workflow

```text
1. BUDGET   -> record the size target, the artefact, target triple, toolchain, and what must be preserved
2. BASELINE -> build with the project's release settings; record stripped and unstripped sizes
3. AUDIT    -> attribute bytes: cargo-bloat (native) or twiggy (WASM); group by crate and by function family
4. CHANGE   -> apply one lever: profile, strip, outlining, feature trim, dependency swap
5. VERIFY   -> re-measure size the same way + cargo test --release + runtime benchmark if speed matters
6. DECIDE   -> keep if size dropped and gates pass; otherwise revert and log the attempt
7. GUARD    -> record the size in CI or a release checklist so the budget cannot silently regress
```

### 1. Lock the budget and the contract

Write down:

- The artefact (`target/release/<bin>`, `target/wasm32-unknown-unknown/release/<name>.wasm`, firmware `.elf`/`.bin`) and the target triple.
- The limit (for example "under 1.5 MiB stripped" or "10% smaller than v1.4").
- What must survive: panic backtraces, symbolicated crash reports, `catch_unwind`, runtime speed, startup time.

### 2. Baseline

```sh
cargo build --release --locked
ls -l target/release/myapp
size target/release/myapp            # text / data / bss split (binutils)
# WASM
cargo build --release --locked --target wasm32-unknown-unknown
ls -l target/wasm32-unknown-unknown/release/myapp.wasm
gzip -c target/wasm32-unknown-unknown/release/myapp.wasm | wc -c   # transfer size often matters more than raw size
```

Measure the artefact as shipped. If releases are stripped or compressed after the build, measure after that step. Record the toolchain (`rustc -V`), because size shifts between compiler versions.

### 3. Audit what is big

```sh
cargo install cargo-bloat          # if missing
cargo bloat --release -n 30        # largest functions
cargo bloat --release --crates     # bytes per crate
cargo bloat --release --filter 'fmt'   # check formatting machinery

cargo install twiggy               # WASM
twiggy top -n 30 target/wasm32-unknown-unknown/release/myapp.wasm
twiggy dominators target/wasm32-unknown-unknown/release/myapp.wasm   # retained size per caller
twiggy monos target/wasm32-unknown-unknown/release/myapp.wasm        # generic instantiations

cargo tree -e features             # which features pull in what
cargo tree -d                      # duplicate dependency versions
```

Read the audit before editing. Rank findings by bytes, then by how easy they are to remove. Details: [references/bloat-audit-and-monomorphization.md](references/bloat-audit-and-monomorphization.md).

### 4. Change one lever at a time

#### 4a. Release profile

```toml
# Before: defaults (opt-level 3, 16 codegen units, no LTO, unwind, symbols kept)
[profile.release]

# After: size-oriented, starting point; measure each line's effect separately
[profile.release]
opt-level = "z"        # "s" if "z" costs too much runtime speed
lto = true             # fat LTO; "thin" is faster to build and often close in size
codegen-units = 1      # lets LLVM optimize across the whole crate
panic = "abort"        # drops unwinding tables and landing pads; see tradeoffs
strip = "symbols"      # "debuginfo" keeps the symbol table for backtraces
```

Rules of thumb (always confirm by measuring; results vary by crate and target):

| Setting | Typical size effect | Cost |
|---|---|---|
| `opt-level = "s"` | smaller than 3 | small speed loss |
| `opt-level = "z"` | often smaller than `"s"`, sometimes larger | disables some loop optimizations; speed loss possible |
| `lto = "thin"` | moderate reduction, cross-crate inlining | longer link |
| `lto = true` | usually the largest LTO reduction | much longer link, more memory |
| `codegen-units = 1` | small to moderate reduction | slower compile |
| `panic = "abort"` | removes unwind tables and cleanup code | no unwinding, no `catch_unwind` |
| `strip = "debuginfo"` | removes debug info only | debuggers lose source lines |
| `strip = "symbols"` | removes debug info and symbol table | backtraces lose function names |

For WASM, run a post-link optimizer when the toolchain allows (`wasm-opt -Oz` from Binaryen) and measure compressed size too.

Profile recipes per target: [references/cargo-size-profiles.md](references/cargo-size-profiles.md).

#### 4b. Keep debug symbols separately instead of losing them

If crash reports need symbols, strip the shipped copy and archive the unstripped one:

```sh
cp target/release/myapp dist/myapp.debug          # archive for symbolication
strip --strip-all dist/myapp                      # Linux; macOS: strip -x
# or keep debug info in a separate file
objcopy --only-keep-debug target/release/myapp dist/myapp.dbg
objcopy --strip-debug target/release/myapp dist/myapp
```

With `panic = "abort"`, panics still print their message and location by default, but stack unwinding and `std::panic::catch_unwind` stop working.

#### 4c. Outline generic code

A generic function is compiled once per distinct type argument. If most of its body does not depend on the type, move that body into a non-generic helper.

```rust
// Before: the whole body is duplicated for every P that reaches it
pub fn load_config<P: AsRef<std::path::Path>>(path: P) -> std::io::Result<String> {
    let path = path.as_ref();
    let text = std::fs::read_to_string(path)?;
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Err(std::io::Error::other("empty config"));
    }
    Ok(trimmed.to_owned())
}

// After: thin generic wrapper; one shared body over &Path
pub fn load_config<P: AsRef<std::path::Path>>(path: P) -> std::io::Result<String> {
    load_config_inner(path.as_ref())
}

fn load_config_inner(path: &std::path::Path) -> std::io::Result<String> {
    let text = std::fs::read_to_string(path)?;
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Err(std::io::Error::other("empty config"));
    }
    Ok(trimmed.to_owned())
}
```

The same shape works for `AsRef<[u8]>` -> `&[u8]`, `AsRef<str>` -> `&str`, and trait objects when dynamic dispatch is acceptable:

```rust
use std::io::{Read, Result};

// Before: instantiated per reader type
pub fn read_header<R: Read>(r: &mut R) -> Result<[u8; 8]> {
    let mut buf = [0u8; 8];
    r.read_exact(&mut buf)?;
    Ok(buf)
}

// After: one copy taking &mut dyn Read
pub fn read_header<R: Read>(r: &mut R) -> Result<[u8; 8]> {
    read_header_inner(r)
}

fn read_header_inner(r: &mut dyn Read) -> Result<[u8; 8]> {
    let mut buf = [0u8; 8];
    r.read_exact(&mut buf)?;
    Ok(buf)
}
```

Only outline when the audit shows the instantiations are large and the call is not in a hot loop where inlining matters. Outlining trades a little runtime for size; measure both when speed matters.

#### 4d. Trim features and formatting machinery

```toml
# Before
[dependencies]
regex = "1"
serde = { version = "1", features = ["derive"] }

# After: only what the code uses
[dependencies]
regex = { version = "1", default-features = false, features = ["std", "perf"] }
serde = { version = "1", default-features = false, features = ["derive", "std"] }
```

Check `cargo tree -e features` after disabling defaults; disabling `std` or `unicode-*` features can change behaviour (for example Unicode character classes in `regex`) or break the build. Run the tests.

Formatting and panic paths pull in `core::fmt`, which is often a visible share in small or WASM binaries:

- Replace `format!("{x}")` in error paths with typed error variants or fixed messages where acceptable.
- Avoid `#[derive(Debug)]` on large types that are never printed, if the audit shows their `fmt` implementations are retained.
- Avoid `{:?}`/`{}` in `assert!` messages inside `no_std` or WASM code when panics are rare and size is critical.
- Prefer `panic = "abort"` plus a panic handler that does not format, only for `no_std` targets where losing messages is acceptable.

Each of these is a tradeoff against diagnostics. Do not remove error context that operators rely on without approval.

#### 4e. Dependencies

- Replace a heavy crate with a smaller one only when the feature set used is genuinely small and tests cover the behaviour.
- Deduplicate versions shown by `cargo tree -d` with `cargo update -p <crate>` where semver allows.
- Remove unused dependencies (`cargo machete` or `cargo udeps` if installed, otherwise check by hand).

### 5. Verify

```sh
cargo build --release --locked
ls -l target/release/myapp
cargo test --release --locked
cargo clippy --all-targets -- -D warnings     # optional, when installed
```

If runtime speed or startup matters, run the project's benchmark before and after with the same inputs.

### 6. Decide

| Result | Action |
|---|---|
| Size dropped beyond measurement noise, tests pass, speed within budget | Keep; record before/after bytes |
| Size unchanged or larger | Revert; some settings (`"z"`, LTO) can grow some binaries |
| Size dropped but speed, backtraces, or behaviour broke a stated requirement | Revert or choose a milder setting |
| Size dropped only in the unstripped file | Re-measure the shipped artefact |

### 7. Guard

Record the shipped size per release (CI artifact listing, release checklist). If a hard limit exists, add a CI step that fails when the stripped artefact exceeds it.

## Tradeoffs to State Explicitly

| Lever | Loses |
|---|---|
| `strip = "symbols"` | Named backtraces in crash reports, unless symbols are archived separately |
| `panic = "abort"` | Unwinding, `catch_unwind`, panic recovery in some FFI/plugin hosts |
| `opt-level = "z"` | Some loop optimizations; possible runtime slowdown |
| Fat LTO, `codegen-units = 1` | Build time and link memory |
| Outlining generics / `dyn` | Inlining and monomorphized specialization; small runtime cost |
| Removing `Debug`/format strings | Diagnostic detail |

## Anti-patterns

- Applying every size flag at once, then being unable to say which one helped or hurt.
- Comparing an unstripped baseline with a stripped result.
- Reporting raw `.wasm` size when the deployment serves compressed files, or the reverse.
- Outlining generics or adding `dyn` in a hot loop without benchmarking.
- Disabling default features without checking which behaviour they enabled.
- Shipping `-C target-cpu=native` builds as a "size" fix; it is not portable and does not target size.
- Deleting tests or panic messages to claim a size win.

## Stop Rules

- **Stop when the budget is met.** Further shrinking is speculative and costs debuggability or speed.
- **Stop and ask** before enabling `panic = "abort"` in code that uses `catch_unwind`, hosts plugins, or crosses FFI boundaries that expect unwinding.
- **Stop and ask** before stripping symbols from binaries whose crash reports must be symbolicated and for which no symbol archive exists.
- **Stop and report** when the bulk of the size is in a dependency or toolchain component you may not change.
- **Never add `unsafe`** to save bytes.
- **Do not change the public API** or observable behaviour to reduce size without approval.

## Verification Checklist

- [ ] Size budget, artefact, target, and toolchain recorded
- [ ] Baseline measured on the shipped (stripped/compressed) artefact
- [ ] `cargo-bloat` or `twiggy` audit identified the largest contributors
- [ ] One lever changed per measurement
- [ ] Size re-measured the same way after each change
- [ ] `cargo test --release` passes
- [ ] Runtime benchmark checked when speed matters
- [ ] Backtrace/unwind requirements preserved or separately archived symbols provided
- [ ] Before/after bytes reported, including reverted attempts
