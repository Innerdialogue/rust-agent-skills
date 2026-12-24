# Allocation Patterns

Catalogue of common heap-allocation sources in Rust and their replacements. Apply only on measured hot paths.

## Where allocations come from

| Source | Allocates | Notes |
|---|---|---|
| `String::from`, `str::to_string`, `to_owned`, `.to_vec()` | Yes | Copies into a new heap buffer |
| `format!` | Yes | Builds a new `String` |
| `a + b` for `String` | Reuses `a`'s buffer, may grow | Consumes `a`; still can reallocate |
| `Vec::new` + `push` in loop | Amortized growth reallocations | Each growth copies existing elements |
| `.collect::<Vec<_>>()` | Yes | Uses the iterator's `size_hint` lower bound |
| `.clone()` on `String`, `Vec`, `HashMap`, `Box<str>` | Yes | `Rc`/`Arc` clones do not copy data |
| `Box::new` | Yes | One heap object |
| `split(...).collect::<Vec<_>>()`, `.chars().collect::<String>()` | Yes | Intermediate collections |
| `HashMap::insert` of a new `String` key | Yes | Plus table growth when capacity is exceeded |
| `Box<dyn Trait>` | Usually | Unless the value fits and is optimized |

`&str` subslicing, `split` iterators themselves, and `&[T]` slicing do not allocate.

## Growth behaviour

- `Vec` and `String` grow geometrically, so `n` pushes cost O(log n) reallocations, each copying the contents so far.
- `with_capacity(n)` removes those reallocations and the copies.
- `HashMap` grows when it passes its load threshold; `HashMap::with_capacity(n)` reserves for at least `n` entries without rehashing.

## Pattern: build once, return owned

```rust
// Before
fn join_csv(parts: &[&str]) -> String {
    let mut s = String::new();
    for (i, p) in parts.iter().enumerate() {
        if i > 0 { s.push(','); }
        s = s + p; // may reallocate repeatedly
    }
    s
}

// After
fn join_csv(parts: &[&str]) -> String {
    let total = parts.iter().map(|p| p.len()).sum::<usize>() + parts.len().saturating_sub(1);
    let mut s = String::with_capacity(total);
    for (i, p) in parts.iter().enumerate() {
        if i > 0 { s.push(','); }
        s.push_str(p);
    }
    s
}
```

Or simply `parts.join(",")`, which already pre-sizes.

## Pattern: reusable output buffer in a struct

```rust
use std::fmt::Write;

struct Encoder {
    buf: String,
}

impl Encoder {
    fn encode(&mut self, key: &str, value: u64) -> &str {
        self.buf.clear();
        let _ = write!(self.buf, "{key}:{value}");
        &self.buf
    }
}
```

The returned `&str` is valid only until the next `encode` call; the borrow checker enforces this through `&mut self`. If callers need to keep the result, have them copy it or return an owned `String` via `mem::take`.

## Pattern: `mem::take` to hand off a reused buffer

```rust
let finished: String = std::mem::take(&mut scratch); // scratch becomes empty (capacity 0)
```

`mem::take` leaves the source empty, so the next use reallocates. To keep capacity, use `std::mem::replace(&mut scratch, String::with_capacity(expected))`, or clone only when the result must be owned and reuse is more valuable.

## Pattern: accept input that can donate its allocation

```rust
// Before: always copies.
fn store(name: &str) -> Record { Record { name: name.to_owned() } }

// After: callers that own a String can move it in; borrowers still copy.
fn store(name: impl Into<String>) -> Record { Record { name: name.into() } }
```

## Pattern: avoid intermediate collections

```rust
// Before: allocates a Vec of owned Strings, then sums lengths.
let total: usize = lines.iter().map(|l| l.trim().to_string()).map(|s| s.len()).sum();

// After: no allocation.
let total: usize = lines.iter().map(|l| l.trim().len()).sum();
```

## Deterministic allocation counting

Counting allocations is stable across runs and machines, unlike timing. A test-only global allocator can count them:

```rust
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

struct Counting;

static ALLOCS: AtomicUsize = AtomicUsize::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCS.fetch_add(1, Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOCS.fetch_add(1, Relaxed); // count growth as an allocation
        unsafe { System.realloc(ptr, layout, new_size) }
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;
```

Rules for using it:

- Put it in an integration test (`tests/alloc_budget.rs`) so it does not affect other binaries.
- The counter is process-wide. Run allocation tests serially (`--test-threads=1`) or measure one scenario per test binary.
- Warm up lazy initialization (for example, the first `HashMap` allocates its random state) before taking the baseline count.
- Assert on a budget with slack, for example `count <= n + 4`, rather than an exact number, so standard-library growth changes do not cause false failures.
- Run with `--release` when comparing against production behaviour.
