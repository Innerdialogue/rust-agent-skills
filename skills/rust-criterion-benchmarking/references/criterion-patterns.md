# Criterion Patterns

Templates for common benchmark shapes. APIs target criterion 0.5 on stable Rust; `std::hint::black_box` is stable since Rust 1.66.

## Minimal benchmark

`Cargo.toml`:

```toml
[dev-dependencies]
criterion = "0.5"

[[bench]]
name = "words"
harness = false
```

`benches/words.rs`:

```rust
use criterion::{criterion_group, criterion_main, Criterion};
use std::hint::black_box;

fn count_words(s: &str) -> usize {
    s.split_whitespace().count()
}

fn bench_count_words(c: &mut Criterion) {
    let text = "the quick brown fox jumps over the lazy dog ".repeat(64);
    c.bench_function("count_words/64 sentences", |b| {
        b.iter(|| black_box(count_words(black_box(&text))))
    });
}

criterion_group!(benches, bench_count_words);
criterion_main!(benches);
```

Run: `cargo bench --bench words`.

## Which iteration method

| Method | Timed region | Use when |
|---|---|---|
| `b.iter(\|| ...)` | The closure | Function borrows its input or builds cheap output |
| `b.iter_with_setup(setup, \|x\| ...)` | Only the routine; setup runs once per iteration | Setup is needed each time but small; output drop is timed |
| `b.iter_batched(setup, routine, batch)` | Only the routine; setup and output drop are untimed | Input is consumed or mutated; dropping output is costly |
| `b.iter_batched_ref(setup, \|x\| ..., batch)` | Only the routine; input passed by `&mut` | Routine mutates input in place and you want to inspect it after |

```rust
// In-place mutation measured without timing the reset.
b.iter_batched_ref(
    || data.clone(),
    |v| v.sort_unstable(),
    BatchSize::SmallInput,
);
```

`iter_with_setup` times the destructor of the routine's return value. If the result owns a large allocation, prefer `iter_batched`.

## Comparing implementations at several sizes

```rust
use criterion::{criterion_group, criterion_main, BenchmarkId, Criterion, Throughput};
use std::hint::black_box;

fn bench_dedup(c: &mut Criterion) {
    let mut group = c.benchmark_group("dedup");
    for &n in &[100usize, 1_000, 10_000, 100_000] {
        let input: Vec<u32> = (0..n as u32).map(|i| (i * 7) % (n as u32 / 2).max(1)).collect();
        group.throughput(Throughput::Elements(n as u64));

        group.bench_with_input(BenchmarkId::new("linear_scan", n), &input, |b, input| {
            b.iter(|| black_box(dedup_linear(black_box(input))))
        });
        group.bench_with_input(BenchmarkId::new("hash_set", n), &input, |b, input| {
            b.iter(|| black_box(dedup_hash(black_box(input))))
        });
    }
    group.finish();
}
```

Each size produces two adjacent bars or lines, which shows the crossover point where one implementation overtakes the other.

## Fallible or async code

- Fallible: benchmark the success path and assert `unwrap()` outside the timed part only if construction is cheap; otherwise use `iter_batched` and unwrap inside, but keep error paths out of the measurement.
- Async: use `b.to_async(&rt).iter(...)` with a runtime created once outside the benchmark. A runtime built per iteration measures runtime startup.

```rust
let rt = tokio::runtime::Runtime::new().unwrap();
b.to_async(&rt).iter(|| async { black_box(fetch_cached(black_box(&key)).await) });
```

Only benchmark async code this way if the future does real CPU work; otherwise you mostly measure executor overhead.

## Baseline workflow

```sh
git stash            # or check out the old revision in another worktree
cargo bench --bench dedup -- --save-baseline before
git stash pop
cargo bench --bench dedup -- --baseline before
```

Baselines are stored under `target/criterion/<group>/<id>/<baseline>/`. They are local and not portable across machines.

Useful flags:

| Flag | Effect |
|---|---|
| `--save-baseline NAME` | Store this run as NAME |
| `--baseline NAME` | Compare this run against NAME |
| `--noplot` | Skip plots (faster, for headless CI) |
| `--quick` | Shorter run for smoke-testing the benchmark itself, not for results |
| `--warm-up-time`, `--measurement-time`, `--sample-size` | Override timing settings |
| `FILTER` (positional) | Run only benchmarks whose id matches |

## Reporting template

```text
Benchmark: dedup (benches/dedup.rs), criterion 0.5
Toolchain: rustc 1.xx, --release defaults
Machine: <CPU>, <OS>, otherwise idle
Inputs: n = 100, 1k, 10k, 100k; values (i*7) mod n/2
Before: <median> [low, high] per size
After:  <median> [low, high] per size
Change: <percent> via --baseline before; unchanged rerun varied by <percent>
Correctness: both versions produce identical output on the benchmark inputs
```
