# Iterator Allocation Mechanics

How `collect`, `extend`, and `FromIterator` choose capacity, and where that information gets lost.

## Where capacity comes from

When a `Vec` is built with `FromIterator`, it:

1. Asks the iterator for `size_hint()`, which returns `(lower, Option<upper>)`.
2. Allocates based on the lower bound.
3. Pushes items, growing (typically doubling) whenever the buffer is full.

So the **lower bound** of `size_hint` controls pre-sizing. An iterator whose lower bound is 0 starts empty and grows as items arrive.

## size_hint behaviour by adapter

| Adapter / source | Lower bound | Notes |
|---|---|---|
| Slice iterators, `Vec::IntoIter`, ranges `a..b` | Exact length | Implement `ExactSizeIterator` |
| `map`, `cloned`, `copied`, `inspect`, `enumerate`, `rev` | Same as source | Preserve exactness |
| `zip` | Minimum of both inputs | Exact if both are |
| `take(n)` | `min(n, source lower)` | |
| `skip(n)` | Source lower minus `n`, saturating at 0 | |
| `chain` | Sum of both | |
| `filter`, `filter_map` | 0 | Unknown how many items pass |
| `flat_map`, `flatten` | 0 | Inner lengths unknown in general |
| `scan` | 0 | |
| `take_while`, `skip_while` | 0 | Depends on the predicate |
| `step_by` | Computed from source | Exact if source is |
| `peekable` | Same as source | |
| `str::chars` | 0 (upper bound is the byte length) | UTF-8 character widths vary |
| `split`, `split_whitespace` | 0 | Segment count unknown |
| `HashMap` / `BTreeMap` iteration | Exact length | |

`ExactSizeIterator` adds `len()`; for well-behaved iterators it equals the lower bound.

`TrustedLen` is an unstable marker (`#![feature(trusted_len)]`) promising that `size_hint` is exact and reliable, which lets the standard library skip repeated capacity checks while filling. Stable code cannot implement it for custom iterators. On stable, return an accurate `size_hint` from custom iterators and pre-size manually at the collection site.

## Inspecting a hint

```rust
let filtered = nums.iter().filter(|n| **n > 0);
assert_eq!(filtered.size_hint(), (0, Some(nums.len())));

let mapped = nums.iter().map(|n| n + 1);
assert_eq!(mapped.size_hint(), (nums.len(), Some(nums.len())));
```

Printing `size_hint()` just before `collect()` quickly shows whether pre-sizing will happen.

## collect vs extend

```rust
// New container: capacity from the size_hint lower bound.
let v: Vec<_> = iter.collect();

// Existing container: reserves the lower bound of additional items, then appends.
v.extend(other_iter);
```

`extend` also relies on the lower bound, so an iterator with lower bound 0 can still make an existing `Vec` grow repeatedly. If you know an upper bound:

```rust
v.reserve(upper_bound);
v.extend(iter_with_unknown_size);
```

`reserve(n)` guarantees room for at least `n` more elements, so pushes within that bound do not reallocate.

`extend_from_slice` is the better choice for appending a slice of `Copy` elements, because it copies in bulk:

```rust
dst.extend_from_slice(&src);
```

## Reusing buffers

```rust
// One scratch buffer for the whole loop.
let mut scratch: Vec<&Item> = Vec::new();
for batch in batches {
    scratch.clear(); // keeps capacity, drops elements
    scratch.extend(batch.iter().filter(|x| x.active));
    process(&scratch);
}
```

`clear()` sets the length to 0 but keeps the allocation. For element types that own resources, it drops each element, which is required for correctness.

`String` follows the same pattern: `s.clear()` then `s.push_str(...)` or `write!`.

### clone_from

```rust
dst.clone_from(&src);
```

For `Vec<T>` where `T: Clone`, `clone_from` reuses `dst`'s allocation when it can: it clones into existing elements, drops any extras, and clones the remainder into new slots. Compared with `dst = src.clone()`, it avoids freeing and reallocating when the existing capacity is large enough. `String::clone_from` reuses the buffer in the same way.

Use `clone_from` when the destination already exists and is refilled repeatedly, for example snapshots or per-frame copies.

## Counting allocations deterministically

A counting global allocator in a `--release` integration test gives a stable number to compare before and after:

```rust
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering};

static ALLOCS: AtomicUsize = AtomicUsize::new(0);

struct Counting;

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCS.fetch_add(1, Ordering::Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOCS.fetch_add(1, Ordering::Relaxed);
        unsafe { System.realloc(ptr, layout, new_size) }
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;
```

The counter is process-wide, so run such tests single-threaded or isolate the measured section; allocations from the test harness or other threads are otherwise included. When only growth matters, checking `Vec::capacity()` before and after is simpler.

## Decision table

| Observation | Action |
|---|---|
| Temporary `Vec` collected and then iterated again | Remove the collect |
| Final collect after `filter` / `flat_map`, repeated reallocations | `with_capacity(upper_bound)` + `extend` |
| Output rebuilt on every call | Accept a `&mut` buffer; `clear` + `extend` |
| Owned container reassigned from a clone | `clone_from` |
| Buffer grows a little on each call | Reserve a typical size once |
