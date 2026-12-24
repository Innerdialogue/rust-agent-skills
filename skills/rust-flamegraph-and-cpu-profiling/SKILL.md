---
name: rust-flamegraph-and-cpu-profiling
description: Profile Rust programs measure-first with cargo-flamegraph, Linux perf, samply, and dhat-rs heap profiling. Use when Rust code is slow or uses too much memory and the bottleneck is unknown, when asked to generate or read a flamegraph, when a profile shows confusing or missing frames, when deciding between CPU-bound, lock/I/O-bound, and allocator-bound hotspots, or when setting up a profiling build with debug symbols and frame pointers. Covers a dedicated profiling profile, inclusive vs self time, and common profiling pitfalls.
---

# Rust Flamegraph and CPU Profiling

## Overview

Optimize what the profile says is hot, not what looks slow in the source. A profile taken from an optimized build, with symbols, on a workload long enough to be representative, tells you which functions own the time and why. Profiles from debug builds, tiny runs, or builds without symbols mislead.

**Core principle:** profile a release-optimized binary with debug info, on a realistic workload, and classify the hotspot (CPU, waiting, or allocation) before changing code.

## When to Use

- A Rust binary, service, or benchmark is slow and the cause is not yet known.
- Someone asks for a flamegraph or asks what a flamegraph shows.
- Memory growth or allocation churn is suspected.
- A previous optimization did not help, suggesting the wrong code was changed.

**When NOT to use:**

- The bottleneck is already known and isolated. Go straight to a targeted benchmark.
- You need precise timing of one small function. Use a microbenchmark after profiling narrows the search.
- The code is not yet correct. Fix correctness first.

## Workflow

```text
1. REPRODUCE -> a command that runs the slow workload, long enough (seconds, not milliseconds)
2. BUILD     -> release optimization + debug symbols (+ frame pointers if stacks are broken)
3. PROFILE   -> CPU: cargo flamegraph / perf / samply; memory: dhat-rs
4. READ      -> widest frames = inclusive time; flat top edges = self time
5. CLASSIFY  -> CPU-bound, lock/I/O/wait-bound, or allocator-bound
6. FIX       -> change the hotspot only, then profile again the same way
```

## Build for profiling

Default `--release` strips debug info, so frames show as raw addresses or bare symbols. Add a profile that keeps optimization and symbols:

```toml
[profile.profiling]
inherits = "release"
debug = "line-tables-only"   # or debug = true for full variable info
strip = "none"
```

- `debug = "line-tables-only"` is enough for function names and source lines and keeps the binary smaller than full `debug = true`.
- Keep optimization on. Debug builds inline almost nothing and spend time in code that release builds remove.

Frame pointers: on x86-64 Linux, `perf` with DWARF unwinding works without them, but broken or shallow stacks often improve with:

```sh
RUSTFLAGS="-C force-frame-pointers=yes" cargo build --profile profiling
```

Commands and tool setup: [references/profiling-profiles-and-commands.md](references/profiling-profiles-and-commands.md).

## Capture

```sh
# cargo-flamegraph (wraps perf on Linux, dtrace on macOS)
cargo flamegraph --profile profiling --bin myapp -- --workload large.txt

# perf directly
perf record -g --call-graph dwarf -- ./target/profiling/myapp large.txt
perf report

# samply (cross-platform, opens the Firefox Profiler UI)
samply record ./target/profiling/myapp large.txt
```

Heap profiling with dhat-rs, in the binary:

```rust
#[global_allocator]
static ALLOC: dhat::Alloc = dhat::Alloc;

fn main() {
    let _profiler = dhat::Profiler::new_heap();
    run();
}   // profiler drops here and writes dhat-heap.json
```

Gate it behind a feature so production builds keep the system allocator.

## Read the profile

- **Width = inclusive time.** A frame's width is the share of samples where it was on the stack, including callees.
- **Self (exclusive) time** is the part of a frame not covered by callees: wide flat tops with nothing above them.
- A wide frame with wide children is a caller, not necessarily the cost. Follow the stack upward (in a flamegraph, toward the top) to where samples end.
- Look for plateaus: many stacks ending in the same leaf (`memcpy`, `malloc`, `drop_in_place`, hashing, formatting) point at one cause spread across callers.

## Classify the hotspot

| Evidence in profile | Likely class | Direction |
|---|---|---|
| Wide self time in compute, parsing, hashing, compression | CPU-bound | Algorithm, data layout, fewer passes, vectorization |
| Stacks ending in `memcpy`, `memmove`, `drop_in_place`, `String`/`Vec` growth | Copy/allocation-bound | Borrow instead of clone, reuse buffers, pre-size |
| dhat shows many small allocations at one backtrace, or high "at t-gmax" churn | Allocator-bound | Reduce allocation count; see allocation-reduction work |
| Stacks ending in futex/mutex wait, `park`, `epoll_wait`, `read` | Lock/I/O/wait-bound | On-CPU sampling under-reports waits; use off-CPU or wall-clock profiling, reduce contention or batch I/O |

On-CPU sampling only sees threads that are running. A thread blocked on a lock or socket produces few samples, so a program that is slow because it waits can look idle. If CPU samples do not add up to wall time, suspect waiting.

Details: [references/reading-flamegraphs-and-dhat.md](references/reading-flamegraphs-and-dhat.md).

## Anti-patterns

| Anti-pattern | Consequence | Fix |
|---|---|---|
| Profiling a debug build | Hot paths that release builds optimize away | `--profile profiling` inheriting release |
| Release build without debug info | Unreadable or merged frames | `debug = "line-tables-only"` |
| Run too short | Startup and one-off work dominate | Run for seconds; exclude or separate startup |
| Reading wide callers as the cost | Optimizing the wrong function | Use self time; follow stacks to the leaves |
| Trusting on-CPU samples for latency | Missed lock and I/O waits | Compare sample time with wall time; off-CPU profiling |
| Leaving dhat allocator in production | Large overhead | Feature-gate it |
| Optimizing inlined-away frames by name | Frame missing because it was inlined | Check callers; `debug = true` helps line attribution |

## Stop Rules

- **Stop profiling** once one hotspot clearly accounts for a large share and its class is known. More profiles will not change the first fix.
- **Stop and report** if the hotspot is in code you cannot change (dependency internals, kernel, I/O device).
- **Do not** claim an improvement from a profile alone; confirm with a benchmark or timing of the same workload before and after.
- **Do not** profile with instrumentation that changes behaviour (for example dhat) and then report its runtime as the program's runtime.
- **Do not** add `unsafe` based on a profile without proving the safe code is the bottleneck.

## Checklist

- [ ] Reproducible workload that runs long enough
- [ ] Built with release optimization and debug info, frame pointers if stacks were broken
- [ ] Tool and command recorded
- [ ] Hotspots identified by self time and leaf plateaus, not just wide callers
- [ ] Hotspot classified: CPU, copy/allocation, or wait-bound
- [ ] Same workload profiled again after the change, plus a timing comparison
