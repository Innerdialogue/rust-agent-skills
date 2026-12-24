# Build Diagnostics and Linkers

Commands and interpretation for finding which build phase is slow, and how to configure faster linkers safely.

## Timing Basics

```sh
/usr/bin/time -v cargo build             # wall time, CPU, peak memory (Linux)
cargo clean && /usr/bin/time -v cargo build
touch src/main.rs && /usr/bin/time -v cargo build
/usr/bin/time -v cargo check
```

On macOS use `/usr/bin/time -l`. Take medians of at least three runs. Peak memory matters: swapping makes builds look arbitrarily slow.

## cargo build --timings

```sh
cargo build --timings
cargo build --timings=html,json     # also writes cargo-timing.json (format may change)
# open target/cargo-timings/cargo-timing.html
```

What to look for:

| Chart feature | Meaning | Candidate fix |
|---|---|---|
| One crate occupies most of the critical path | that crate's frontend or codegen is slow | `llvm-lines`, outline generics, split crate |
| Long chain of crates one after another | deep dependency chain limits parallelism | reduce chain depth where possible; accept limit |
| Proc-macro crate builds slowly, or dependents wait on it | proc-macro compilation/expansion | trim features, reduce derives |
| Many crates finish early, one late | poor balance | split the late crate |
| Units marked dirty after unrelated edits | feature unification or build script invalidation | check features, `build.rs` rerun triggers |

Build scripts that rerun often show up as repeated work; check their `cargo::rerun-if-changed` directives.

## cargo llvm-lines

```sh
cargo install cargo-llvm-lines
cargo llvm-lines | head -40
cargo llvm-lines --release | head -40
```

Columns show LLVM IR lines, copy count (instantiations), and lines per copy. A generic function with a high copy count and large total is a compile-time (and binary size) candidate for outlining.

## Nightly Self-Profiling

Only when the project can use nightly:

```sh
cargo +nightly rustc -- -Zself-profile
# produces <crate>-<pid>.mm_profdata in the working directory
# analyze with measureme tools:
#   summarize summarize <file>.mm_profdata
#   crox <file>.mm_profdata    # converts to a Chrome trace
```

The summary separates time by query (macro expansion, type checking, borrow checking, LLVM codegen, linking). Delete the profile files afterwards; do not commit them.

## Separating Link Time

```sh
/usr/bin/time -v cargo check     # no linking of the final binary
/usr/bin/time -v cargo build     # includes linking
```

The difference approximates codegen of the final crate plus linking. If `cargo check` is fast but `cargo build` is slow after small edits, suspect codegen of the changed crate or linking. Incremental rebuilds relink the whole binary, so large binaries with full debug info link slowly.

## Linker Configuration

Check availability first:

```sh
mold --version
ld.lld --version
clang --version
```

### Linux: mold

```toml
# .cargo/config.toml
[target.x86_64-unknown-linux-gnu]
rustflags = ["-C", "link-arg=-fuse-ld=mold"]
```

Recent Rust versions can also select linkers through `[target.<triple>] linker` plus linker flavour flags; prefer the form documented for the project's minimum Rust version.

### Linux: lld

```toml
[target.x86_64-unknown-linux-gnu]
linker = "clang"
rustflags = ["-C", "link-arg=-fuse-ld=lld"]
```

### wild

`wild` is a newer Linux linker focused on link speed. Its invocation differs by version; consult its current documentation and verify the linked binary runs tests before adopting it.

### macOS and Windows

- macOS: recent Apple linkers are already fast; changing linkers is rarely needed. Do not copy Linux `fuse-ld` flags to macOS.
- Windows: the MSVC toolchain can use `lld-link` in some setups; verify with the project's toolchain.

### Safety rules for linker config

- Keep platform-specific config under the matching `[target.<triple>]` table.
- If some contributors lack the linker, keep the setting in user-level `~/.cargo/config.toml` or gate it in CI images, and document it.
- `.cargo/config.toml` `rustflags` are overridden by the `RUSTFLAGS` environment variable and by `target.<triple>.rustflags` precedence rules; confirm the effective flags with `cargo build -v`.
- Run the full test suite after switching linkers; linker differences can expose link errors or change debug-info layout.

## Reducing Debug Info for Faster Links

```toml
[profile.dev]
debug = "line-tables-only"

[profile.test]
debug = "line-tables-only"
```

Line tables keep panic locations and backtrace lines. Full variable inspection in a debugger needs `debug = true`; add a custom profile for that:

```toml
[profile.dev-fulldebug]
inherits = "dev"
debug = true
```

```sh
cargo build --profile dev-fulldebug
```

## sccache

```sh
cargo install sccache     # or use a system package
export RUSTC_WRAPPER=sccache
cargo build
sccache --show-stats
```

- Helps repeated clean builds, branch switching, and CI.
- Wrapped compilations do not use incremental compilation, so local incremental edit loops may get slower.
- Cache keys include compiler version, flags, and inputs; changing flags resets hit rates.

## Diagnostics Report Template

```text
Loop: incremental cargo build after touching src/lib.rs
Machine/toolchain: <cpu>, <os>, rustc <version>
Baseline median (5 runs): <s>

Timings: critical path <s>; slowest units: <crate A> <s>, <crate B> <s>
Phase: <frontend | codegen | link | proc-macro>
llvm-lines top: <fn> <lines> <copies>

Changes:
  debug = "line-tables-only"   <before> -> <after>
  mold linker                  <before> -> <after>

Final median: <s>; cargo test: pass
```
