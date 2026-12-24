---
name: rust-cache-friendly-data-layout
description: Lay out Rust data so hot loops touch fewer cache lines. Use when profiles show high cache-miss or memory-stall rates, when large structs, enums, or collections are iterated in bulk, when code uses Vec<Box<T>>, LinkedList, Rc/Arc graphs, or other pointer-chasing structures on hot paths, when enum or Option sizes look inflated, when choosing struct-of-arrays vs array-of-structs, or when multithreaded atomics may suffer false sharing.
---

# Rust Cache-Friendly Data Layout

## Overview

Once allocation and algorithmic costs are handled, hot loops are often limited by memory: every cache miss costs far more than arithmetic. Layout work makes each cache line carry more useful data: smaller elements, contiguous storage, and only the fields the loop needs. Measure first with hardware counters or a profiler; layout changes trade memory, ergonomics, or API shape for speed and should be justified.

## When to Use

- A CPU profile shows time in memory-bound code: pointer dereferences, scattered loads, high LLC miss rates (`perf stat` cache-miss counters).
- Large collections of structs or enums are scanned, filtered, or updated in bulk.
- Hot structures contain `Box`, `Rc`, `Arc`, `String`, or `Vec` indirections that are followed per element.
- Enums or `Option` wrappers are much larger than expected.
- Concurrent code shares atomics or counters updated by different threads.

**When NOT to use:**

- The path is not hot, or is bound by I/O, locks, or allocation rather than memory access.
- The change would break a layout contract (`#[repr(C)]` FFI structs, serialized binary layouts, `bytemuck`-style casts).
- Gains are unmeasured and the new layout makes code harder to maintain.

## Workflow

1. **Measure**: profile in `--release`; record cache-miss or stall counters where available, plus `size_of`/`align_of` of hot types.
2. **Inspect sizes**: `std::mem::size_of::<T>()` and `align_of::<T>()`. Large gaps between field-size sums and struct size indicate padding.
3. **Shrink elements**: reduce padding where layout is yours to control, box cold or large enum variants, exploit niches, replace `Vec<T>`/`String` with `Box<[T]>`/`Box<str>` for fixed data.
4. **Make storage contiguous**: replace `Vec<Box<T>>`, `LinkedList`, and pointer graphs with `Vec<T>` or arenas with index handles.
5. **Match layout to access**: use SoA when loops touch few fields of many elements.
6. **Fix sharing across threads**: separate frequently written shared data onto distinct cache lines.
7. **Re-measure** with the same inputs and counters; keep only measured wins.

## Rules

### 1. Know who controls field order

- Default `#[repr(Rust)]` lets the compiler reorder fields to reduce padding. Manual reordering usually changes nothing for plain Rust structs, but it is not guaranteed either way.
- `#[repr(C)]` preserves declaration order. Order fields from largest to smallest alignment to minimize padding:

```rust
#[repr(C)]
struct Before { a: u8, b: u64, c: u16, d: u32 } // padding after a and after c: 24 bytes

#[repr(C)]
struct After  { b: u64, d: u32, c: u16, a: u8 } // 16 bytes
```

- Never reorder fields of `#[repr(C)]` types shared with C, or types whose byte layout is read or written directly.
- Avoid `#[repr(packed)]` for performance: unaligned loads are slower on some targets, and creating references to unaligned fields is undefined behaviour.

### 2. Shrink enums and options

The enum size is driven by its largest variant plus the discriminant (unless a niche removes it).

```rust
// Before: every Token is as large as the biggest variant.
enum Token { Eof, Word(String), Span { start: u64, end: u64, file: String, text: [u8; 64] } }

// After: the rare, large variant is behind one pointer.
enum Token { Eof, Word(String), Span(Box<SpanData>) }
struct SpanData { start: u64, end: u64, file: String, text: [u8; 64] }
```

Niche optimization: types with invalid bit patterns let wrappers avoid extra space.

| Type | Typical size (64-bit) |
|---|---|
| `Option<u32>` | 8 bytes (separate discriminant) |
| `Option<NonZeroU32>` | 4 bytes (0 is the niche) |
| `Option<&T>`, `Option<Box<T>>` | 8 bytes (null is the niche) |
| `Option<bool>` | 1 byte |

Use `NonZero*` only when zero is not a valid value; converting at boundaries costs checks.

`Vec<T>` and `String` store pointer, length, and capacity (three words). `Box<[T]>` and `Box<str>` store pointer and length (two words). For data that never grows after construction and is stored in large numbers, the boxed slice forms save a word per value and free excess capacity:

```rust
let names: Vec<Box<str>> = inputs.iter().map(|s| s.trim().to_string().into_boxed_str()).collect();
```

Verify every size claim with `size_of` on the target; do not assume.

### 3. Avoid pointer chasing

```rust
// Before: each element is a separate heap allocation; iteration jumps around memory.
let nodes: Vec<Box<Node>> = load_nodes();
let total: u64 = nodes.iter().map(|n| n.weight).sum();

// After: contiguous nodes, one allocation, prefetcher-friendly.
let nodes: Vec<Node> = load_nodes_contiguous();
let total: u64 = nodes.iter().map(|n| n.weight).sum();
```

- `LinkedList`, trees and graphs of `Box`/`Rc` nodes, and `Vec<Box<dyn Trait>>` scatter data across the heap.
- Replace links with indices into a `Vec` (an arena). Indices are small, `Copy`, and keep nodes contiguous.
- Use `enum_dispatch`-style enums instead of `Box<dyn Trait>` when the set of types is closed and the variants are similar in size.

### 4. Choose SoA when loops touch few fields

```rust
// AoS: scanning only `x` loads y, z, and flags too.
struct Particle { x: f32, y: f32, z: f32, flags: u32 }
let particles: Vec<Particle> = Vec::new();

// SoA: scanning `x` streams tightly packed f32 values; also friendlier to auto-vectorization.
struct Particles { x: Vec<f32>, y: Vec<f32>, z: Vec<f32>, flags: Vec<u32> }
```

- SoA wins when hot loops read or write a subset of fields across many elements.
- AoS wins when most operations touch all fields of one element, or when elements are inserted/removed individually and kept together.
- Keep SoA columns the same length; wrap them in a struct with methods so invariants are enforced in one place.

### 5. Prevent false sharing

When two threads write different variables that share a cache line, the line bounces between cores.

```rust
use std::sync::atomic::AtomicU64;

// Before: adjacent counters may share a cache line.
struct Counters { a: AtomicU64, b: AtomicU64 }

// After: each counter starts on its own aligned boundary.
#[repr(align(64))]
struct Padded(AtomicU64);

struct Counters { a: Padded, b: Padded }
```

- 64 bytes is the common cache-line size on x86-64; some platforms (notably some Arm cores) use 128-byte lines or line pairs. Padding increases memory use, so pad only contended, frequently written data.
- Read-mostly shared data does not need padding.

More detail: [references/layout-and-niche-checklist.md](references/layout-and-niche-checklist.md) and [references/soa-and-arena-patterns.md](references/soa-and-arena-patterns.md).

## Anti-patterns

- **Reordering `#[repr(C)]` FFI or serialized fields** to save padding, silently breaking ABI or file formats.
- **`#[repr(packed)]`** to shrink structs.
- **Boxing small, frequently accessed enum variants**, adding an allocation and indirection to the common case.
- **`Vec<Box<T>>`** "to avoid moving large values" when values are small or moved rarely.
- **Converting everything to SoA**, including cold data and code that always touches whole records.
- **Storing `String`/`Vec` for immutable data** held in huge collections, wasting a word of capacity each.
- **Padding every atomic** without evidence of contention.
- **Assuming sizes**; always print `size_of`/`align_of`.

## Stop Rules

- **Stop without measurement.** Layout changes without profile or counter evidence are speculative.
- **Stop at layout contracts.** Do not change field order, representation, or sizes that FFI, serialization, or unsafe code depends on.
- **Do not introduce `unsafe`** (raw pointers, `transmute`, manual niche tricks) for layout; use `NonZero*`, `Box`, and safe containers.
- **Do not box variants or split structs** if it pushes allocation or indirection onto the hot path and the net result is not measured faster.
- **Stop when the loop is not memory-bound.** If the profile shows compute, locking, or I/O dominating, layout work will not help.
- **Revert** if counters and timing do not improve beyond noise or correctness tests change.

## References

- [references/layout-and-niche-checklist.md](references/layout-and-niche-checklist.md): representation rules, padding, enum and niche sizing, boxed slices, false sharing, inspection snippets.
- [references/soa-and-arena-patterns.md](references/soa-and-arena-patterns.md): AoS vs SoA conversion, arena with index handles, generational handles.
