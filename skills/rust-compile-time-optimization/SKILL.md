---
name: rust-compile-time-optimization
description: Diagnose and reduce slow Rust builds and edit-rebuild cycles. Use when cargo build, cargo check, or linking is slow, when cargo build --timings, cargo llvm-lines, or self-profiling shows long crate, codegen, macro, or link times, when a workspace needs crate splitting, faster linkers (mold, lld, wild), dev-profile tuning (debug = "line-tables-only", optimized dependencies), or sccache, or when generic or proc-macro monomorphization dominates compile time.
---

# Rust Compile-Time Optimization

## Overview

Build time has distinct phases: dependency resolution, frontend (parsing, expansion, type and borrow checking), backend codegen (LLVM), and linking. Each phase has different fixes, so measure which phase dominates before changing anything. Optimize the loop developers actually run (usually `cargo check` or an incremental `cargo build` after a one-line edit), not only clean release builds.

**Core principle:** measure the phase, change one thing, re-measure the same command on the same machine state (clean vs incremental), and keep the change only if the time drops without breaking builds or outputs.

## When to Use

- Clean or incremental builds, `cargo check`, tests, or linking take long enough to hurt iteration.
- `cargo build --timings` shows a long critical path, a few very slow crates, or poor parallelism.
- `cargo llvm-lines` shows generic instantiations or inlined functions producing large amounts of LLVM IR.
- Proc-macro crates (`serde_derive`, and similar) dominate the timings chart.
- CI cache misses or feature-unification differences cause repeated rebuilds.

**When NOT to use:**

- The goal is a smaller binary or faster runtime. Size and speed profiles often slow builds.
- Build slowness comes from the environment (slow disk, network fetches, antivirus scanning, low memory causing swapping). Fix or report that first.
- The project is small and builds in a few seconds. Tuning adds configuration for no benefit.

## Workflow

```text
1. DEFINE   -> which command and which state matter: clean build, incremental rebuild, cargo check, link, CI
2. BASELINE -> time it several times; record toolchain, profile, target, and machine
3. DIAGNOSE -> cargo build --timings; cargo llvm-lines for codegen; identify frontend vs codegen vs link
4. CHANGE   -> one lever: dev profile, linker, dependency features, generics outlining, crate split
5. VERIFY   -> same command, same state, several runs; cargo test; check outputs unchanged
6. DECIDE   -> keep if clearly faster and correct; otherwise revert
7. GUARD    -> keep timings in CI or document the expected build time
```

### 1. Define the loop that matters

| Loop | Typical command | Usually dominated by |
|---|---|---|
| Editor feedback | `cargo check` | frontend, proc macros |
| Edit, run, test | `cargo build` / `cargo test` incremental | codegen of changed crate + link |
| Clean build | `cargo clean && cargo build` | dependencies, codegen |
| Release build | `cargo build --release` | optimization, LTO, link |
| CI | clean or cached build | dependency compilation, cache hits |

State which one is being optimized. A change that speeds clean builds can slow incremental ones.

### 2. Baseline

```sh
rustc -V
cargo build --timings                 # writes target/cargo-timings/cargo-timing.html
cargo clean && /usr/bin/time -v cargo build
touch src/lib.rs && /usr/bin/time -v cargo build     # incremental rebuild
/usr/bin/time -v cargo check
```

Run each timing at least three times and compare medians. Close unrelated heavy processes. Record whether the build was clean or incremental.

### 3. Diagnose

- **Timings chart** (`target/cargo-timings/cargo-timing.html`): look at the critical path, crates that start late, long single-crate bars, and gaps where only one crate is building.
- **Codegen vs frontend**: `cargo llvm-lines` (counts LLVM IR lines per function) highlights codegen-heavy generic code. On nightly, `cargo rustc -- -Zself-profile` with `measureme` tools (`crox`, `summarize`) breaks time down by compiler query.
- **Linking**: if the compiler finishes but the process stays busy, or `CARGO_LOG=cargo::core::compiler::fingerprint=info` style logs show long gaps at the end, linking is the suspect. Compare `cargo check` (no link) with `cargo build` (links).
- **Proc macros**: macro crates appear as separate units in the timings chart; a slow expansion shows as a long bar for the crate that uses them or for the macro crate's build.

Details and commands: [references/build-diagnostics-and-linkers.md](references/build-diagnostics-and-linkers.md).

### 4. Change one lever at a time

#### 4a. Dev profile hygiene

```toml
# Before: full debug info for the whole workspace, unoptimized heavy dependencies
[profile.dev]

# After: smaller debug info, faster link, usable dependency speed in debug
[profile.dev]
debug = "line-tables-only"     # keeps file:line in panics and backtraces; loses variable inspection

[profile.dev.package."*"]
opt-level = 2                  # dependencies compiled optimized once, then cached
```

- `debug = "line-tables-only"` reduces object and binary size, which usually speeds linking. Debuggers can still show line numbers but not local variables; use `debug = true` in a custom profile when stepping through variables.
- `[profile.dev.package."*"] opt-level` mainly speeds **runtime** of debug builds and tests that lean on heavy dependencies. It makes the first clean build of those dependencies slower. Apply it when debug-mode execution is the complaint, or restrict it to specific heavy crates (`[profile.dev.package.image]`).

#### 4b. Faster linkers

Linking is often the largest part of incremental rebuilds on Linux.

```toml
# .cargo/config.toml (Linux, x86_64; requires mold installed)
[target.x86_64-unknown-linux-gnu]
rustflags = ["-C", "link-arg=-fuse-ld=mold"]
```

```toml
# Alternative: lld
[target.x86_64-unknown-linux-gnu]
linker = "clang"
rustflags = ["-C", "link-arg=-fuse-ld=lld"]
```

- `mold` and `lld` are Linux-focused; macOS uses a different linker (recent Xcode toolchains ship a faster linker by default). `wild` is a newer Linux linker; check its current usage instructions before adopting.
- Commit `.cargo/config.toml` only if every developer and CI image has the linker, or use per-user `~/.cargo/config.toml` and document the option.
- `rustflags` in config replace `RUSTFLAGS` from the environment rather than merging; check existing flags.

#### 4c. Reduce generic and proc-macro cost

Outline generic functions so the heavy body compiles once:

```rust
// Before: full body instantiated for every T
pub fn parse_all<T: std::str::FromStr>(lines: &[&str]) -> Vec<Result<T, T::Err>> {
    let mut out = Vec::with_capacity(lines.len());
    for line in lines {
        out.push(line.trim().parse::<T>());
    }
    out
}

// After: the loop itself still depends on T; move non-generic preprocessing out
fn trimmed<'a>(lines: &[&'a str]) -> Vec<&'a str> {
    lines.iter().map(|l| l.trim()).collect()
}

pub fn parse_all<T: std::str::FromStr>(lines: &[&str]) -> Vec<Result<T, T::Err>> {
    trimmed(lines).into_iter().map(|l| l.parse::<T>()).collect()
}
```

Outlining helps compile time only when the non-generic part is substantial. Check with `cargo llvm-lines` before and after.

Proc macros:

- Enable only needed features of macro-heavy crates.
- Avoid deriving large traits on types that do not need them; each derive generates code that is then compiled.
- Prefer hand-written implementations for a few small types only when measurement shows derives dominate.

#### 4d. Dependencies and features

```sh
cargo tree -d                 # duplicate versions compiled separately
cargo tree -e features
cargo update -p <dup-crate>   # unify where semver allows
```

- Remove unused dependencies.
- Disable default features you do not use, after checking behaviour.
- Avoid optional features that pull in large dependency trees in the default build.

#### 4e. Workspace structure

Split a monolithic crate when the timings chart shows one long crate on the critical path, or when small edits rebuild a large amount of unrelated code. Split along stable boundaries (for example: core types, parsing, storage, CLI) so that:

- independent crates compile in parallel;
- a change in one leaf does not rebuild unrelated crates;
- crate interfaces change rarely, keeping incremental reuse high.

Do not split into many tiny crates without evidence; each crate adds overhead and can hurt incremental builds through more metadata.

#### 4f. Caching

- `sccache` (`RUSTC_WRAPPER=sccache`) caches compiler outputs across clean builds and branches; it does not help incremental compilation within the same target directory much, and it disables incremental compilation for wrapped invocations. Measure CI clean builds.
- Keep `target/` between builds; avoid `cargo clean` in scripts.
- In CI, cache `~/.cargo/registry` and, where safe, `target/`, keyed on `Cargo.lock`.

Workspace and generics details: [references/workspace-and-generics-hygiene.md](references/workspace-and-generics-hygiene.md).

### 5. Verify

```sh
cargo test --locked
cargo check --all-targets --locked
cargo build --timings
```

Re-run the same timing command in the same state (clean or incremental), several times.

### 6. Decide

| Result | Action |
|---|---|
| Target loop clearly faster beyond run-to-run variance; tests and builds pass | Keep; record medians |
| Within variance | Revert; neutral config is clutter |
| Faster clean build but slower incremental loop that developers use | Revert or scope the change (for example CI only) |
| Faster but breaks debugging, CI images, or other platforms | Revert or make it opt-in per user |

## Anti-patterns

- Timing once and declaring a win.
- Comparing a warm incremental build with a cold clean build.
- Optimizing release build time when the complaint is editor `cargo check` latency.
- Committing a linker config that fails on machines without that linker.
- Splitting crates by file count instead of by dependency boundaries.
- Turning on `opt-level` for dependencies to "speed builds"; it speeds execution, not compilation.
- Enabling nightly-only flags in a stable-pinned project without saying so.

## Stop Rules

- **Stop when the target loop is fast enough** for the stated goal.
- **Stop and report** when the bottleneck is hardware, disk, network, or CI runner limits.
- **Stop and ask** before committing machine-specific configuration (linkers, `target-cpu`) to a shared repository.
- **Stop and ask** before restructuring the workspace into multiple crates if that changes published crate layout.
- **Do not disable incremental compilation, debug info needed by the team, or tests** to make timings look better.
- **Do not require nightly** unless the project already uses it.

## Verification Checklist

- [ ] Target loop and state (clean/incremental) defined
- [ ] Baseline medians recorded with toolchain and machine
- [ ] Timings chart (and `llvm-lines` if codegen suspected) identified the phase
- [ ] One lever changed per measurement
- [ ] Same command and state re-timed, several runs
- [ ] `cargo test` and `cargo check --all-targets` pass
- [ ] Configuration works on all supported developer and CI platforms, or is documented as opt-in
- [ ] Before/after medians reported, including reverted attempts
