---
name: rust-iterators-and-collect-costs
description: Cut iterator and collect costs in Rust. Use when code chains lazy iterators through intermediate .collect::<Vec<_>>() calls, when Vec/String/HashMap growth reallocates because size_hint is lost through filter, flat_map, or other adapters, when a buffer could be reused with extend or clone_from instead of being rebuilt by collect, when internal iteration with try_fold or try_for_each could replace external loops over chained or segmented iterators, or when deciding whether a plain for loop is clearer or faster than combinators.
---

# Rust Iterators and Collect Costs

## Overview

Iterator adapters are lazy and usually compile to the same code as a hand-written loop. The costs come from the edges: collecting into temporary containers, losing the length information a collection uses to pre-size itself, rebuilding buffers that could be reused, and combinators that hide control flow. Fix those edges; do not rewrite readable chains for style.

**Core principle:** keep data flowing lazily until a container is actually needed, give that container an accurate size up front, and reuse containers across calls.

## When to Use

- A chain collects into a `Vec` only to iterate again (`.collect::<Vec<_>>().iter()`).
- Allocation profiling or capacity checks show repeated growth in `collect`, `extend`, or `from_iter`.
- A function rebuilds its output collection on every call.
- Loops over chained, flattened, or segmented iterators (for example `Chain` or `VecDeque::iter`) are slower than expected.
- Reviewing iterator code for readability or early-exit behaviour.

**When NOT to use:**

- The code is not on a hot path and the allocations are negligible. Readability wins.
- The bottleneck is elsewhere (I/O, algorithm complexity). Profile first.

## Rules

1. **Delete intermediate collects.** Replace `.collect::<Vec<_>>().into_iter()` or `.collect::<Vec<_>>().iter()` with the lazy adapter directly.
2. **Collect once, at the end**, and only if the caller needs a container.
3. **Know your size hints.** `map`, `cloned`, `copied`, `enumerate`, `zip`, `take`, `skip`, and `rev` keep exact sizes. `filter`, `filter_map`, `flat_map`, `flatten`, `scan`, `take_while`, `skip_while`, `str::chars`, and most custom iterators do not give a useful lower bound.
4. **Pre-size when the hint is lost** but a bound is known: `Vec::with_capacity`, then `extend`.
5. **Reuse buffers** with `clear()` + `extend(...)` instead of assigning a fresh `collect()`.
6. **Use `clone_from`** to copy into an existing `Vec` or `String`, which reuses its allocation.
7. **Consider `try_fold` / `try_for_each`** (internal iteration) for chained or segmented sources that need early exit; they can avoid per-element segment checks that external `next()` pays.
8. **Use a `for` loop** when it is clearer: early exit with complex conditions, mutable state across iterations, borrowing conflicts, or multiple outputs.

## Before / After

### Intermediate collect

```rust
// Before: allocates a Vec only to iterate it again.
let doubled: Vec<u32> = nums.iter().map(|n| n * 2).collect();
let total: u32 = doubled.iter().filter(|n| **n > 10).sum();

// After: one lazy pass, no temporary container.
let total: u32 = nums.iter().map(|n| n * 2).filter(|n| *n > 10).sum();
```

### Lost size hint after filter

```rust
// Before: filter reports a lower bound of 0, so collect grows from empty.
let evens: Vec<u32> = nums.iter().copied().filter(|n| n % 2 == 0).collect();

// After: reserve the upper bound once; at most one allocation.
let mut evens = Vec::with_capacity(nums.len());
evens.extend(nums.iter().copied().filter(|n| n % 2 == 0));
```

Over-reserving trades memory for fewer reallocations. If few items pass the filter, reserve a better estimate or leave it alone.

### Rebuilding a buffer on each call

```rust
// Before: new allocations on every call (temporary Vec plus the joined String).
fn join_names(items: &[Item]) -> String {
    items.iter().map(|i| i.name.as_str()).collect::<Vec<_>>().join(",")
}

// After: caller-owned buffer reused across calls, no temporary Vec.
fn join_names_into(items: &[Item], out: &mut String) {
    out.clear();
    for (i, item) in items.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        out.push_str(&item.name);
    }
}
```

### clone_from to reuse capacity

```rust
// Before: drops the old allocation and creates a new one.
snapshot = source.to_vec();

// After: clones into existing slots and reuses capacity when large enough.
snapshot.clone_from(&source);
```

Details: [references/iterator-allocation-mechanics.md](references/iterator-allocation-mechanics.md).

## Internal vs external iteration

`for` loops and external consumers call `next()` once per element. For `Chain`, `VecDeque::iter`, or `Flatten`, each `next()` checks which segment is current. Internal iteration (`fold`, `try_fold`, `for_each`, `try_for_each`) lets the iterator drive the loop and can process each segment in a tight inner loop.

```rust
use std::ops::ControlFlow;

// External: each next() decides which half of the chain to read.
let mut found = None;
for x in a.iter().chain(b.iter()) {
    if predicate(x) {
        found = Some(x);
        break;
    }
}

// Internal with early exit.
let found = a
    .iter()
    .chain(b.iter())
    .try_for_each(|x| {
        if predicate(x) { ControlFlow::Break(x) } else { ControlFlow::Continue(()) }
    })
    .break_value();
```

`try_fold` / `try_for_each` stop when the closure returns `ControlFlow::Break` or `Err`. Measure before switching: for plain slice iterators the difference is usually negligible, and the loop may be easier to read.

## When a plain loop is better

| Situation | Why a loop wins |
|---|---|
| Multiple outputs in one pass (split into buckets, running stats) | Mutable locals; combinators need several passes or awkward folds |
| Early exit with side effects or error context | `break`, `return`, and `?` read naturally |
| Borrowing conflicts (mutate one field while reading another) | Loops allow disjoint field borrows that a closure capturing `self` blocks |
| Index-dependent logic or neighbour access | Indexing is explicit |
| Deep adapter chains that obscure intent | A loop with named steps is easier to review |

Combinators are better for straightforward map/filter/reduce pipelines, especially when laziness avoids allocation.

Details: [references/combinators-vs-loops.md](references/combinators-vs-loops.md).

## Anti-patterns

| Anti-pattern | Cost | Fix |
|---|---|---|
| `.collect::<Vec<_>>().iter()` mid-chain | Temporary allocation and an extra pass | Remove the collect |
| `collect()` after `filter` assuming pre-sizing | Repeated growth | `with_capacity` + `extend` if hot and a bound is known |
| `out = iter.collect()` inside a loop | Frees and reallocates each iteration | `out.clear(); out.extend(iter);` |
| `x = y.clone()` for owned containers in a loop | Drops existing capacity | `x.clone_from(&y)` |
| `.cloned()` on large items when borrows suffice | Deep copies | Keep references, or use `.copied()` only for `Copy` types |
| Collecting a `Vec<&str>` only to `join` it | Extra allocation | Write directly into the output `String` |
| `collect::<Result<Vec<_>, _>>()` followed by more iteration | Allocation even when later stages discard items | Keep it lazy until a container is needed |
| Rewriting clear loops as clever folds for speed without measuring | Harder code, no proven gain | Measure; keep the loop if equal |

## Stop Rules

- **Stop** when the hot path no longer allocates intermediate containers and output buffers are pre-sized or reused.
- **Do not** change public return types (for example returning `impl Iterator` instead of `Vec`) without approval; that is an API change.
- **Do not** replace readable combinators with loops, or loops with combinators, unless measurement or a clear readability gain justifies it.
- **Do not** reserve a guessed capacity that can be far larger than the result without checking the memory impact.
- **Do not** add `unsafe` iterator tricks (`get_unchecked`, custom length promises) for performance without profiling proof and documented safety invariants.

## Checklist

- [ ] No intermediate `collect` whose result is only iterated again
- [ ] Size hints checked for adapters that feed `collect` / `extend`
- [ ] Hot output buffers pre-sized or reused (`clear` + `extend`, `clone_from`)
- [ ] Internal iteration considered for chained or segmented sources, and measured
- [ ] Loops kept where they are clearer or handle control flow better
- [ ] Behaviour unchanged, tests pass, allocation counts compared before and after
