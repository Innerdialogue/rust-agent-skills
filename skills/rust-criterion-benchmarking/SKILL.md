---
name: rust-criterion-benchmarking
description: Write trustworthy Rust microbenchmarks with criterion. Use when adding or reviewing a criterion benchmark, when a reported speed-up looks too good (near-zero times, whole workload optimized away), when comparing before/after versions or two implementations, when benchmarks include setup, cloning, or drop costs, or when asked to benchmark a Rust function. Covers std::hint::black_box on inputs and outputs, harness = false, warmup and measurement settings, BenchmarkId and Throughput sizing, iter vs iter_batched, and --save-baseline / --baseline comparisons.
---

# Rust Criterion Benchmarking

## Overview

A microbenchmark is only useful if it measures the code you think it measures, with the cost of setup and teardown excluded, and with enough samples to separate signal from noise. Criterion handles statistics, but it cannot tell whether the optimizer deleted your work or whether the timer includes a clone. That part is the benchmark author's job.

**Core principle:** every benchmark must prove that (1) the input is not a compile-time constant the optimizer can fold, (2) the output is consumed, and (3) only the code under test is timed.

## When to Use

- Adding a benchmark for a hot function, parser, collection operation, or algorithm.
- Comparing two implementations, or before/after an optimization, on the same machine.
- Reviewing a benchmark that reports implausibly small times or a huge speed-up.
- A benchmark result changes between runs more than the claimed improvement.

**When NOT to use:**

- You need to know *where* time goes in a real program. Profile first (see the flamegraph/CPU profiling skill); benchmark the hotspot afterwards.
- The question is about end-to-end latency under load (I/O, network, concurrency). Use a load or integration test, not a microbenchmark.
- You want a CI regression gate. Prefer deterministic counters (allocations, comparisons) in `--release` tests; shared CI timing is noisy.

## Setup

In `Cargo.toml`:

```toml
[dev-dependencies]
criterion = "0.5"

[[bench]]
name = "parse"
harness = false
```

`harness = false` turns off libtest's built-in benchmark harness for that file, so criterion owns `main`. Without it, `cargo bench` tries to compile the file as a libtest bench and fails on the missing `#[bench]` functions or the missing nightly feature.

Benchmark files live in `benches/` (for example `benches/parse.rs`). Run with `cargo bench` (always optimized; `--release` is implied for benches).

## Rules

1. **Hide inputs from the optimizer** with `std::hint::black_box(&input)`. A literal such as `parse("abc")` can be constant-folded to its result at compile time.
2. **Consume outputs.** Return the result from the timed closure, or wrap it in `black_box`. An unused result lets the optimizer delete the whole computation.
3. **Exclude setup and drop** from the timed region. Use `iter_batched` / `iter_batched_ref` when each iteration needs fresh input (for example sorting in place) or when dropping a large result would dominate.
4. **Size the input explicitly.** Use `BenchmarkGroup` + `BenchmarkId::from_parameter(n)` for scaling curves, and `Throughput::Bytes` / `Throughput::Elements` so results read as MiB/s or elements/s.
5. **Use realistic input.** Sorted, empty, tiny, or all-identical data can hide branch mispredictions, hashing cost, or allocation growth.
6. **Compare baselines, not memories.** Save `--save-baseline before`, change the code, then run `--baseline before`.
7. **Change one variable at a time**, and keep the machine quiet (no builds, browsers, or other benchmarks running).
8. **Report the configuration** with the numbers: toolchain, CPU, input sizes, and any non-default warmup/measurement settings.

## Before / After

### Input and output both visible to the optimizer

```rust
// Before: constant input can be folded; unused result can be deleted.
b.iter(|| checksum(&[1u8, 2, 3, 4]));

// After: input is opaque at runtime, result is consumed.
b.iter(|| black_box(checksum(black_box(&data))));
```

`black_box` returns its argument, so returning it from the closure is enough.

### Setup cost inside the timer

```rust
// Before: cloning the input and dropping the sorted copy are timed too.
b.iter(|| {
    let mut v = black_box(&data).clone();
    v.sort();
    v
});

// After: clone happens untimed; the sorted Vec is dropped after timing.
b.iter_batched(
    || data.clone(),
    |mut v| { v.sort(); v },
    BatchSize::SmallInput,
);
```

`BatchSize::SmallInput` prepares many inputs per batch (input is small). Use `BatchSize::LargeInput` when each input is large, and `BatchSize::PerIteration` when setup itself is expensive.

### Scaling and throughput

```rust
let mut group = c.benchmark_group("checksum");
for &n in &[1_024usize, 16_384, 262_144] {
    let data = make_data(n);
    group.throughput(Throughput::Bytes(n as u64));
    group.bench_with_input(BenchmarkId::from_parameter(n), &data, |b, data| {
        b.iter(|| black_box(checksum(black_box(data))));
    });
}
group.finish();
```

Full runnable-style templates: [references/criterion-patterns.md](references/criterion-patterns.md).

## Baselines

```sh
# On the current (old) code:
cargo bench --bench parse -- --save-baseline before
# After editing the code:
cargo bench --bench parse -- --baseline before
```

Criterion prints the change with a confidence interval and says whether the difference is statistically significant. A "significant" change of 1–2% on a noisy laptop is usually not worth acting on. Treat changes smaller than the run-to-run variance of unchanged code as noise.

To compare two implementations in one run, bench both in the same group with `BenchmarkId::new("impl_name", n)`.

## Timing Settings

Defaults are usually fine (3 s warmup, 5 s measurement, 100 samples). Adjust only with a reason:

```rust
let mut c = Criterion::default()
    .warm_up_time(Duration::from_secs(1))
    .measurement_time(Duration::from_secs(8))
    .sample_size(50);
```

- Slow functions: lower `sample_size` (minimum 10) rather than letting a run take many minutes.
- High variance: lengthen `measurement_time`, close background work, and rerun.

## Anti-patterns

| Anti-pattern | Why it misleads | Fix |
|---|---|---|
| Literal inputs (`fib(20)`) | Constant folding computes the answer at compile time | `black_box` the input, or use runtime-built data |
| Ignoring the return value | Dead-code elimination removes the work | Return it or wrap in `black_box` |
| `black_box` on the output but not the input | Still foldable for pure functions of constants | Guard both |
| Cloning or allocating inside `iter` | Setup and allocation are timed as part of the function | `iter_batched` |
| Timing `drop` of a huge result | Deallocation cost attributed to the function | `iter_batched`, which drops outputs untimed |
| Only one input size | Misses that one version wins at small N and loses at large N | `BenchmarkId` over several sizes |
| Comparing against a number from another day or machine | Environment drift | Save and compare baselines back to back |
| Benchmarking debug builds | Unoptimized code, meaningless ratios | Use `cargo bench` |
| Cherry-picking the best run | Hides variance | Report criterion's interval and rerun |

More traps: [references/benchmark-pitfalls.md](references/benchmark-pitfalls.md).

## Stop Rules

- **Stop** when the measured difference is within the noise of running the unchanged benchmark twice. Report "no measurable difference".
- **Stop** and fix the benchmark, not the code, if times are near zero (nanoseconds for real work) or scale flat with input size. That usually means the work was optimized away.
- **Do not** claim a speed-up from a benchmark whose correctness you have not checked. Confirm both versions produce the same output.
- **Do not** add `unsafe` or change behaviour just to win a microbenchmark.
- **Do not** present microbenchmark ratios as end-to-end application speed-ups.

## Checklist

- [ ] `[[bench]]` entry with `harness = false`
- [ ] Inputs passed through `black_box`; outputs returned or passed through `black_box`
- [ ] Setup, cloning, and drops excluded with `iter_batched` where relevant
- [ ] Multiple realistic input sizes; `Throughput` set where meaningful
- [ ] Baseline saved before the change and compared with `--baseline`
- [ ] Both versions verified to produce identical results
- [ ] Toolchain, machine, and settings recorded with the result
