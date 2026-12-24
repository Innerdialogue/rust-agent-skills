# Layout and Niche Checklist

Inspection steps and rules for shrinking and organizing Rust types. Confirm all sizes on the actual target with `size_of`/`align_of`.

## Inspect

```rust
use std::mem::{align_of, size_of};

fn report<T>(name: &str) {
    println!("{name}: size={} align={}", size_of::<T>(), align_of::<T>());
}
```

Run it in a test or small binary for each hot type, and for wrappers such as `Option<T>`, `Vec<T>`, and the enclosing enum.

Optional: the nightly `#[rustc_layout(debug)]` attribute prints a type's full layout in compiler output. Use it only for investigation, never in committed stable code.

## Representation rules

| Representation | Field order | Use |
|---|---|---|
| default (`repr(Rust)`) | Compiler may reorder | Normal Rust types |
| `#[repr(C)]` | Declaration order | FFI, shared binary layouts |
| `#[repr(transparent)]` | Single non-zero-sized field | Newtype wrappers with the inner type's ABI |
| `#[repr(packed)]` | Declaration order, no padding | Avoid for performance; unaligned references are UB |
| `#[repr(align(N))]` | As underlying representation | Raise alignment (for example, cache-line separation) |
| `#[repr(u8)]` etc. on enums | Explicit discriminant type | Control discriminant size; required for some FFI enums |

For `repr(C)` structs and tuples, sorting fields by descending alignment usually minimizes padding. For default layout, the compiler already optimizes; measure before assuming a change.

## Padding example

```rust
#[repr(C)] struct A { a: u8, b: u64, c: u8 } // typically 24 bytes
#[repr(C)] struct B { b: u64, a: u8, c: u8 } // typically 16 bytes
```

## Enum sizing checklist

- [ ] Identify the largest variant; check whether it is common or rare.
- [ ] If rare and large, box it: `Variant(Box<Data>)`. If common, boxing adds an allocation and a pointer chase to the hot case.
- [ ] If several variants are large, consider whether all instances belong in one collection or should be split by kind.
- [ ] Check whether a niche removes the discriminant (`Option<Box<T>>`, `Option<&T>`).
- [ ] For C-like enums, an explicit discriminant representation can reduce size.

## Niche optimization

A niche is an invalid bit pattern of a type. The compiler can use it to store another variant's discriminant.

- `bool` has niches for values other than 0 and 1.
- References, `Box<T>`, and function pointers are never null, so null represents `None`.
- `NonZeroU8` ... `NonZeroUsize`, `NonZeroI32`, etc. exclude zero.
- Nested niches can combine: `Option<Option<Box<T>>>` is the same size as `Box<T>`.

Use niches when they reduce the size of elements stored in bulk. Do not contort domain types into `NonZero*` if zero is meaningful.

## Boxed slices and strings

| Type | Words on stack/in struct | Growable |
|---|---|---|
| `Vec<T>` | 3 (ptr, len, cap) | Yes |
| `Box<[T]>` | 2 (ptr, len) | No |
| `String` | 3 | Yes |
| `Box<str>` | 2 | No |
| `&[T]`, `&str` | 2 | No |

`vec.into_boxed_slice()` and `string.into_boxed_str()` shrink excess capacity and drop the capacity word. Convert back with `into_vec()` / `into_string()` if mutation that grows is needed later.

Tradeoff: `Box<str>` cannot reuse capacity for appending, and cloning still allocates.

## Indirection audit

For each hot loop, list pointer dereferences per element:

- `Vec<T>`: none beyond the vector's own buffer.
- `Vec<Box<T>>`, `Vec<Rc<T>>`: one per element.
- `Vec<String>`: one per element to reach the bytes.
- `LinkedList`: one per node, with poor locality.
- `HashMap<K, V>`: hashing plus bucket access; consider whether iteration order or lookup pattern matters.

Each extra dereference risks a cache miss and blocks prefetching.

## False sharing checklist

- [ ] Identify atomics or mutable fields written frequently by different threads.
- [ ] Check whether they sit in the same struct or adjacent allocations.
- [ ] Give each contended writer its own cache line: `#[repr(align(64))]` wrapper, or per-thread local counters merged later.
- [ ] Prefer sharding or thread-local accumulation over padding when contention is high.
- [ ] Measure with contention benchmarks or hardware counters; padding uncontended data only wastes memory.

```rust
#[repr(align(64))]
pub struct CacheLine<T>(pub T);
```

Alignment also raises the type's size to a multiple of the alignment.

## Checklist summary

- [ ] Sizes and alignments printed for hot types
- [ ] Representation contracts (FFI, serialization, unsafe) identified and preserved
- [ ] Large rare enum variants boxed; common ones left inline
- [ ] Niches used where valid
- [ ] Fixed data stored as boxed slices/strings where the saved word matters
- [ ] Pointer chasing in hot loops removed or reduced
- [ ] False sharing checked for contended writes
- [ ] Before/after counters recorded
