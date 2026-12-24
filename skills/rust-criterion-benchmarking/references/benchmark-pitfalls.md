# Benchmark Pitfalls

How microbenchmarks lie, how to spot it, and how to fix it.

## 1. Constant folding

**Symptom:** time does not grow with input size, or is a few nanoseconds for work that should touch memory.

```rust
b.iter(|| fib(30));   // compiler may compute 832040 once
```

**Fix:** `b.iter(|| fib(black_box(30)))`. For data, build it at runtime from values the compiler cannot see through (for example read a length from an argument, or use `black_box` on the collection reference).

## 2. Dead-code elimination

**Symptom:** same as above; assembly (when inspected) shows the call missing.

```rust
b.iter(|| { expensive(&data); });        // result discarded
b.iter(|| black_box(expensive(black_box(&data))));  // result consumed
```

Returning the value from `iter`'s closure also consumes it; criterion passes the return value through its own black box. Using `black_box` explicitly makes the intent obvious to reviewers.

## 3. Setup and teardown in the timer

| Hidden cost | Example | Fix |
|---|---|---|
| Input clone | `data.clone()` inside `iter` | `iter_batched(\|| data.clone(), ...)` |
| Allocation of output containers | building a new `Vec` that the function fills | measure separately or accept and state it |
| Drop of large output | returning a `Vec<String>` | `iter_batched` drops untimed |
| Lazy initialization | first call builds a cache or regex | warm up outside; or benchmark cold and warm paths separately |

## 4. Unrealistic inputs

- Sorted input makes branch prediction and insertion sorts look better than they are.
- All-equal hash keys stress collision handling.
- Tiny inputs fit in L1 cache; production data may not.
- ASCII-only strings hide Unicode paths.

**Fix:** build inputs that match production distributions, and benchmark several shapes (best, typical, worst) when they differ.

## 5. Noise and environment

- CPU frequency scaling and thermal throttling shift results over a long run.
- Other processes steal cache and cores.
- Virtual machines and shared CI runners add variance.

**Fix:** run back to back on an idle machine, compare baselines, rerun the unchanged benchmark to learn the noise floor, and do not act on differences below it.

## 6. Misreading criterion output

- The bracketed interval is a confidence interval for the estimate, not a guarantee.
- "Change within noise threshold" means criterion could not distinguish the runs; report it as unchanged.
- Outliers are reported; many outliers usually mean interference, not a property of the code.

## 7. Benchmark-only code paths

Do not add `#[cfg(bench)]` branches or test-only shortcuts. The benchmark must call the same code production calls.

## 8. Comparing across builds

Profile settings change results: `lto`, `codegen-units`, `target-cpu=native`, and panic strategy all matter. Keep `[profile.bench]` identical between compared runs and record it.

## Diagnostic checklist

1. Does time scale with input size as expected?
2. Are both input and output guarded by `black_box`?
3. Is any clone, allocation, or drop inside the timed region unintentionally?
4. Do both versions return the same result?
5. Is the difference larger than the rerun variance of unchanged code?
