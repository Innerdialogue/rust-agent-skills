# Combinators vs Loops

Choosing between iterator combinators and explicit loops, with equivalent forms.

## Equivalent forms

| Combinator | Loop form |
|---|---|
| `iter.map(f).collect()` | `for x in iter { out.push(f(x)); }` |
| `iter.filter(p).count()` | `for x in iter { if p(x) { n += 1; } }` |
| `iter.find(p)` | `for x in iter { if p(&x) { return Some(x); } }` |
| `iter.any(p)` / `iter.all(p)` | Loop with early `return true` / `return false` |
| `iter.fold(init, f)` | `let mut acc = init; for x in iter { acc = f(acc, x); }` |
| `iter.try_for_each(f)` | Loop using `?` or early `break` |
| `iter.sum()` | `let mut s = 0; for x in iter { s += x; }` |

For slice iterators in release builds, these usually compile to the same machine code. Choose by readability unless a measurement shows a difference.

## Prefer combinators when

- The pipeline is a direct map/filter/reduce without side effects.
- Laziness avoids building intermediate containers.
- The chain is short (about two to four adapters) and reads left to right.
- Short-circuiting is expressed directly with `find`, `any`, `position`, or `try_fold`.

```rust
let first_long = lines
    .iter()
    .map(|l| l.trim())
    .filter(|l| !l.is_empty())
    .find(|l| l.len() > 80);
```

## Prefer loops when

### Multiple outputs in one pass

```rust
let mut low = Vec::new();
let mut high = Vec::new();
let mut sum = 0u64;
for &x in &values {
    sum += u64::from(x);
    if x < threshold {
        low.push(x);
    } else {
        high.push(x);
    }
}
```

Combinators would need `partition` plus a separate `sum` (two passes), or a fold carrying a tuple of accumulators.

### Early exit with context

```rust
for (i, record) in records.iter().enumerate() {
    if record.len > MAX {
        return Err(Error::TooLong { index: i, len: record.len });
    }
    seen.insert(record.id);
}
```

`try_for_each` can express this, but the index needs `enumerate`, and building errors inside a closure is usually harder to follow.

### Borrowing and mutation

```rust
for item in &mut self.items {
    item.score += self.bonus; // disjoint field borrows
}
```

A closure that captures `self` while iterating `self.items` mutably often fails the borrow check, because the closure borrows all of `self`.

### Stateful scanning

Loops with indices handle look-ahead, skipping, and neighbour comparisons directly. `windows`, `chunks`, and `peekable` help, but complex state machines usually read better as loops.

## Internal iteration with try_fold and try_for_each

`try_fold` runs the iteration inside the iterator: it calls the closure for each item and stops when the closure returns a value that signals exit, such as `ControlFlow::Break` or `Err`.

```rust
use std::ops::ControlFlow;

fn first_above<'a>(head: &'a [u32], tail: &'a [u32], limit: u32) -> Option<&'a u32> {
    head.iter()
        .chain(tail.iter())
        .try_for_each(|x| {
            if *x > limit { ControlFlow::Break(x) } else { ControlFlow::Continue(()) }
        })
        .break_value()
}
```

Why it can be faster: external iteration asks `next()` for one item at a time. For `Chain`, `VecDeque`, or `Flatten`, each call re-checks which inner iterator is active and handles the boundary. Internal iteration can run through one inner segment before moving to the next. For plain slices, `next()` is trivial and any gain is negligible.

`try_for_each` returns the `Try` type itself; call `.break_value()` on a `ControlFlow` result to recover the payload passed to `Break`.

`fold` (without early exit) gives the same internal-iteration benefit when every element must be visited:

```rust
let total = head.iter().chain(tail.iter()).fold(0u64, |acc, &x| acc + u64::from(x));
```

## Checklist before rewriting

1. Is this code on a measured hot path?
2. Does the current version allocate intermediate containers? Fix that first; it usually matters more than combinators vs loops.
3. Does the rewrite keep behaviour identical, including order, duplicates, and early exit?
4. Is the rewrite easier or harder to read?
5. After rewriting, does a benchmark or allocation count show a real improvement? If not, keep the original.
