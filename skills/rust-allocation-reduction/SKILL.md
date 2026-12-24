---
name: rust-allocation-reduction
description: Remove avoidable heap allocations from hot Rust paths. Use when a profile, heap tool (dhat, allocation counter), or review shows per-iteration String/Vec allocations, repeated growth and reallocation, format! or .to_string() in loops, cloned map keys, or temporary owned copies that are only read. Covers with_capacity and reserve, scratch-buffer reuse with clear(), write! into reusable buffers, Cow for rarely-modified data, SmallVec/ArrayString tradeoffs, and the entry() API.
---

# Rust Allocation Reduction

## Overview

Every heap allocation is a call into the allocator, possible lock contention, and cache noise. On hot paths the biggest wins usually come from not allocating at all: size buffers once, reuse scratch memory across iterations, write formatted output straight into its destination, and borrow instead of copying. This skill is about *how* to remove allocations once you know where they happen. For the overall measure-identify-fix-verify workflow, use `rust-performance-optimization`.

## When to Use

- A heap profile (`dhat`), an allocation-counting global allocator, or a flamegraph shows allocator traffic (`malloc`, `__rust_alloc`, `RawVec::grow`) high in the hot path.
- Loops build temporary `String`/`Vec` values, call `format!`, `.to_string()`, or `.to_owned()` per element.
- Containers start empty and grow repeatedly although the final size is known or estimable.
- Map updates clone keys or look up the same key twice.

**When NOT to use:**

- Cold paths: startup, configuration loading, CLI argument handling, error formatting that only runs on failure. Allocations there are free in practice.
- No evidence the allocations matter. Removing allocations can cost readability, add lifetime or capacity bookkeeping, and is not automatically faster.

## Workflow

1. **Confirm the site is hot.** Use a profiler or allocation counter in `--release`. Attribute allocations to call sites, not to guesses.
2. **Classify each allocation** with the table below.
3. **Apply the smallest change** that removes it: capacity first, then reuse, then borrowing, then inline storage.
4. **Re-measure allocations deterministically** (count or peak bytes) and run the same correctness tests.
5. **Stop** when the allocation budget is met or the remaining allocations are required by the contract (for example, the function must return an owned value).

| Symptom | Fix |
|---|---|
| Container grows from empty, final size known or bounded | `with_capacity`, `reserve`, `reserve_exact` |
| Fresh temporary buffer every loop iteration | Hoist one buffer; `clear()` each iteration |
| `format!` / `.to_string()` builds a temporary that is then copied elsewhere | `write!` directly into the destination |
| Owned value needed only sometimes (escape, normalize, lowercase) | `Cow<'_, str>` / `Cow<'_, [T]>` |
| Small collection, usually a few elements, many instances | `SmallVec` / `ArrayVec` / `ArrayString`, only if measured |
| `contains_key` then `insert`, or key cloned for lookup | `entry()`, or `get_mut` first and clone only on miss |
| `.collect::<Vec<_>>()` only to iterate again | Keep the iterator lazy, or `extend` into a reused buffer |

## Rules

### 1. Pre-size when the size is known

```rust
// Before: grows 0 -> 4 -> 8 -> ... with copies on each realloc.
let mut out = Vec::new();
for x in input { out.push(transform(x)); }

// After: one allocation, and the iterator path can pre-size too.
let mut out = Vec::with_capacity(input.len());
for &x in &input { out.push(transform(x)); }
let out: Vec<_> = input.iter().copied().map(transform).collect(); // collect uses size_hint
```

- Use an *upper bound* if exact size is unknown (for example, input byte length for an output that cannot be longer).
- `reserve(n)` guarantees room for `n` *more* elements; `reserve_exact` avoids over-allocation for long-lived buffers whose size is final.
- Do not pre-size with a huge guess: over-reservation wastes memory and cache.

### 2. Reuse scratch buffers across iterations

`clear()` sets the length to zero and keeps the capacity, so later iterations reuse the same allocation.

```rust
// Before: one Vec allocation (or more) per line.
for line in lines {
    let fields: Vec<&str> = line.split(',').collect();
    process(&fields);
}

// After: allocate once, reuse.
let mut fields: Vec<&str> = Vec::new();
for line in lines {
    fields.clear();
    fields.extend(line.split(','));
    process(&fields);
}
```

- Keep a scratch buffer in a struct field for functions called repeatedly (`struct Parser { scratch: String }`), or pass `&mut Vec<T>` down.
- `clear()` drops elements; for `Vec<String>` that frees each inner `String`. To reuse inner allocations, keep the outer vector and `clear()` each inner one instead, or use a flat buffer with offsets.
- Never return or store a reference into a scratch buffer that the next iteration will overwrite; copy out the result if it must outlive the iteration.

### 3. Write formatted output directly into its destination

```rust
use std::fmt::Write;

// Before: one temporary String per record, then copied into `out`.
for r in records {
    out.push_str(&format!("{}={};", r.key, r.value));
}

// After: formatted straight into `out`; reserve once.
out.reserve(records.len() * 16);
for r in records {
    // write! to a String only fails if the formatter fails, which Display for these types does not.
    let _ = write!(out, "{}={};", r.key, r.value);
}
```

- `String` and `&mut String` implement `std::fmt::Write`; `Vec<u8>` implements `std::io::Write`.
- Integers: `write!` is fine. For maximum throughput on integer-heavy output, a dedicated crate such as `itoa` writes into a stack buffer without formatting machinery.
- If the temporary is genuinely needed as a separate value, keep it, but hoist and reuse it: `tmp.clear(); write!(tmp, ...)`.

### 4. Borrow by default; use `Cow` when ownership is occasional

```rust
use std::borrow::Cow;

// Before: always allocates, even when nothing changes.
fn normalize(path: &str) -> String {
    path.replace("//", "/")
}

// After: allocates only when a replacement happens.
fn normalize(path: &str) -> Cow<'_, str> {
    if path.contains("//") { Cow::Owned(path.replace("//", "/")) } else { Cow::Borrowed(path) }
}
```

- `Cow<'_, str>` derefs to `str`, so callers that only read need no change; callers that need ownership call `.into_owned()`.
- Changing a public return type from `String` to `Cow` is an API change. Keep it internal unless approved.
- If the modified case is the common case, `Cow` adds a branch and a larger type for no gain.

### 5. Use the `entry()` API to avoid duplicate lookups and key clones

```rust
// Before: two lookups; clones the key even when it already exists.
if !counts.contains_key(word) {
    counts.insert(word.to_string(), 0);
}
*counts.get_mut(word).unwrap() += 1;

// After: one lookup; allocates the key only on insertion.
*counts.entry(word.to_string()).or_insert(0) += 1;
```

The `entry` form still builds a `String` before discovering the key exists. When hits dominate, look up by borrow first:

```rust
if let Some(c) = counts.get_mut(word) {
    *c += 1;
} else {
    counts.insert(word.to_string(), 1);
}
```

`entry(k).or_default()` is the idiomatic form for `Vec`/`HashSet` values (`map.entry(k).or_default().push(v)`).

### 6. Consider inline storage only with evidence

`SmallVec<[T; N]>`, `ArrayVec<T, N>`, and `ArrayString<N>` keep up to `N` elements inline and avoid a heap allocation when the data fits. They make the container itself larger, add a branch (for `SmallVec`), and can make moves more expensive. See [references/stack-vs-heap-tradeoffs.md](references/stack-vs-heap-tradeoffs.md).

## Anti-patterns

- **`clone()` to satisfy the borrow checker** on data that is only read. Restructure borrows or take `&str`/`&[T]` parameters instead.
- **`s.to_string()` / `s.to_owned()` on `&str` parameters** when the function could accept `impl Into<String>` and reuse the caller's allocation, or just borrow.
- **`vec![...]` or `String::new()` inside a loop** for scratch work.
- **`format!("{a}{b}")` used only for concatenation.** Use `push_str` or `write!`.
- **Collecting intermediate `Vec`s** in an iterator chain that is immediately consumed.
- **`shrink_to_fit()` on reused buffers.** It frees capacity that the next iteration needs again.
- **Replacing `Vec` with `SmallVec` everywhere** without measuring; inline arrays inflate struct size and hurt cache density.

## Stop Rules

- **Stop on cold paths.** If the allocation is not in a profiled hot path, leave clear code alone.
- **Stop when the API requires ownership.** A function that must return `String` or store owned data cannot avoid that final allocation; remove only the intermediate ones.
- **Do not introduce `unsafe`** (`set_len`, uninitialized buffers, `from_utf8_unchecked`) to save an allocation or zeroing unless profiling proves it matters and the safety invariants are documented and tested. Prefer `spare_capacity_mut` patterns only with the same bar.
- **Do not add lifetime parameters to public APIs** just to avoid an allocation unless the gain is measured and the API change is approved.
- **Do not trade correctness for allocations**: truncation into fixed buffers (`ArrayString`) must be handled, not silently ignored.
- **Revert** if allocation counts do not drop or correctness tests change.

## References

- [references/allocation-patterns.md](references/allocation-patterns.md): catalogue of allocation sources and replacements, plus a deterministic allocation-counting test.
- [references/stack-vs-heap-tradeoffs.md](references/stack-vs-heap-tradeoffs.md): when inline storage (`SmallVec`, `ArrayVec`, `ArrayString`, arrays) helps or hurts.
