# Stack vs Heap Tradeoffs for Small Collections

Inline (stack or enclosing-struct) storage removes a heap allocation when data is small, but it is not free. Use it only when measurement shows the avoided allocations matter.

## Options

| Type | Storage | Overflow behaviour | Size of the container |
|---|---|---|---|
| `[T; N]` | Inline, fixed length | Compile-time length | `N * size_of::<T>()` |
| `ArrayVec<T, N>` (crate `arrayvec`) | Inline, variable length up to `N` | `try_push` returns an error; `push` panics | Inline array plus length |
| `ArrayString<N>` (crate `arrayvec`) | Inline UTF-8, up to `N` bytes | `try_push_str` returns an error | Inline bytes plus length |
| `SmallVec<[T; N]>` (crate `smallvec`) | Inline up to `N`, then heap | Spills to heap | Larger than `Vec`: must hold the inline array or heap pointer, plus length/discriminant |
| `Vec<T>` / `String` | Heap | Grows | Three words (pointer, length, capacity) |

Check exact sizes with `std::mem::size_of` on your target; they vary by type and version.

## When inline storage helps

- Many short-lived collections with a small, predictable maximum (for example, a handful of children, a few path segments, short identifiers).
- Allocation shows up in the profile at this site.
- The collection is created and dropped frequently, not stored in huge numbers where its larger footprint hurts.

## When inline storage hurts

- Most instances exceed `N` and spill: you pay the branch and still allocate, and the container is bigger than `Vec`.
- The container is moved often: moving a large inline array copies all its bytes, whereas moving a `Vec` copies three words.
- Instances are stored in large `Vec`s or maps: bigger elements mean fewer per cache line.
- `N * size_of::<T>()` is large (kilobytes): big stack frames risk stack overflow, especially in recursion.

## Choosing `N`

1. Measure the distribution of lengths at the site (histogram of `len()` in a debug counter or test).
2. Pick `N` that covers the common case (for example, the 90th or 99th percentile), not the maximum.
3. Check `size_of` of the container and of any struct that holds it.
4. Re-measure allocations and, if relevant, timing.

## Example: short identifier keys

```rust
use arrayvec::ArrayString;

// Before: every key allocates.
fn make_key(prefix: &str, id: u32) -> String {
    format!("{prefix}:{id}")
}

// After: no heap allocation when the result fits in 32 bytes.
fn make_key(prefix: &str, id: u32) -> Option<ArrayString<32>> {
    use std::fmt::Write;
    let mut key = ArrayString::<32>::new();
    write!(key, "{prefix}:{id}").ok()?;
    Some(key)
}
```

Decide explicitly what happens on overflow: return an error, fall back to `String`, or use `SmallVec`-style spilling. Never truncate silently.

## Example: `Cow` vs inline storage

- Use `Cow<'_, str>` when the data usually already exists in the input and only sometimes needs modification. The borrowed case costs nothing beyond a reference.
- Use `ArrayString` when the data is newly constructed (formatted) and short.
- They combine: `Cow<'_, str>` can own a `String` only in the modified case; inline storage helps when constructing is frequent.

## Checklist

- [ ] Profile shows allocations at this site
- [ ] Length distribution measured; `N` chosen from it
- [ ] `size_of` of the container checked before and after
- [ ] Overflow path handled explicitly
- [ ] Move frequency and storage density considered
- [ ] Allocation count re-measured and reduced
