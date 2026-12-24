# Profiling Profiles and Commands

Setup and capture commands for the common Rust profiling tools. Install only what you need.

## Profiling profile

```toml
[profile.profiling]
inherits = "release"
debug = "line-tables-only"
strip = "none"
```

| Setting | Effect |
|---|---|
| `inherits = "release"` | Same optimization as production |
| `debug = true` | Full debug info: functions, lines, variables |
| `debug = "line-tables-only"` | Functions and lines; smaller binary |
| `strip = "none"` | Prevents a workspace that strips release builds from removing symbols |

If `[profile.release]` sets `strip = true` or `debug = false`, the profiling profile must override both.

Frame pointers:

```sh
RUSTFLAGS="-C force-frame-pointers=yes" cargo build --profile profiling
```

Use when stacks are truncated or collapsed into `[unknown]`. Frame pointers cost one register and a little prologue/epilogue code.

Alternative for release builds: `.cargo/config.toml`

```toml
[build]
rustflags = ["-C", "force-frame-pointers=yes"]
```

## cargo-flamegraph

```sh
cargo install flamegraph
cargo flamegraph --profile profiling --bin myapp -- arg1 arg2
cargo flamegraph --profile profiling --bench mybench -- --bench   # profile a benchmark binary
cargo flamegraph --profile profiling -o out.svg -- ./ignored
```

Output: `flamegraph.svg` in the current directory. Open in a browser; click a frame to zoom.

Options worth knowing:

| Option | Use |
|---|---|
| `--profile profiling` | Build with the profiling profile |
| `-F 997` | Sampling frequency in Hz (avoid exact multiples of common timers) |
| `--root` | Linux: run `perf` via sudo if permissions require it |
| `--palette rust` / `--reverse` | Visual variants; reversed (icicle) groups by leaf |

Linux perf permissions: if `perf_event_paranoid` is restrictive, lower it temporarily (needs admin) or run with elevated privileges. Record what you changed.

## perf directly

```sh
perf record -g --call-graph dwarf -F 997 -- ./target/profiling/myapp input.txt
perf report                      # interactive
perf report --stdio --no-children | head -50   # flat self-time view

# Whole-system or attach to a running process
perf record -g -p <pid> -- sleep 10
```

`--no-children` sorts by self time, which is the fastest way to find leaf hotspots. Symbol names are demangled by recent perf; otherwise pipe through `rustfilt`.

## samply

```sh
cargo install samply
samply record ./target/profiling/myapp input.txt
samply record -- ./target/profiling/myapp input.txt
```

Opens the Firefox Profiler in a browser. Useful views: call tree sorted by self time, timeline (shows phases and idle gaps), and per-thread tracks (shows whether threads run in parallel or wait).

## dhat-rs (heap)

`Cargo.toml`:

```toml
[dependencies]
dhat = { version = "0.3", optional = true }

[features]
dhat-heap = ["dep:dhat"]
```

`src/main.rs`:

```rust
#[cfg(feature = "dhat-heap")]
#[global_allocator]
static ALLOC: dhat::Alloc = dhat::Alloc;

fn main() {
    #[cfg(feature = "dhat-heap")]
    let _profiler = dhat::Profiler::new_heap();

    run();
}
```

```sh
cargo run --profile profiling --features dhat-heap -- input.txt
# writes dhat-heap.json; open it in the DHAT viewer (online or local copy)
```

In tests, `dhat::Profiler::builder().testing().build()` enables dhat assertions on allocation counts.

dhat slows the program substantially and changes timing. Use it for allocation counts and sites, never for runtime numbers.

## Choosing a tool

| Question | Tool |
|---|---|
| Which functions use CPU time? | cargo flamegraph, perf, samply |
| How does behaviour change over time? Which threads wait? | samply timeline |
| Where do allocations come from, how many, how large? | dhat-rs |
| Is time spent waiting off-CPU? | samply/perf scheduler views, or compare CPU samples with wall-clock time |

## Workload hygiene

- Use production-like input sizes.
- Run long enough for the steady state to dominate startup.
- For servers, profile under representative load, attaching to the running process.
- Close other heavy processes.
- Record command, profile, toolchain, and input with the result.
