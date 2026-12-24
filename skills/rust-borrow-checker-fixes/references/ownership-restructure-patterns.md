# Ownership Restructuring Patterns

Use these before reaching for `.clone()` or shared ownership.

## 1. Reborrow instead of moving a mutable reference

A `&mut T` is not `Copy`. Passing it to a function moves it, so the original binding cannot be used afterwards. Reborrow with `&mut *r` (often inserted automatically for method calls and function arguments, but not for `let` bindings or returns in every case).

```rust
fn touch(v: &mut Vec<i32>) { v.push(1); }

fn run(r: &mut Vec<i32>) {
    touch(r);          // implicit reborrow
    touch(&mut *r);    // explicit reborrow, same effect
    r.push(2);
}
```

## 2. Non-lexical lifetimes: borrows end at last use

```rust
let mut v = vec![1];
let r = &v[0];
println!("{r}"); // last use of r
v.push(2);       // OK: r is no longer live
```

If an error points at a use that could move earlier, reorder first.

## 3. Split borrows

- Distinct fields: `let a = &mut s.a; let b = &s.b;` works.
- Slices: `split_at_mut`, `chunks_mut`, `iter_mut`.
- Vectors of pairs: iterate with `iter_mut` and keep per-element borrows short.
- Method calls take all of `self`; inside a method, access fields directly when you need disjoint borrows, or move the helper to operate on the specific field.

## 4. Entry API for maps

```rust
use std::collections::HashMap;

fn count(map: &mut HashMap<String, u32>, key: &str) {
    *map.entry(key.to_owned()).or_insert(0) += 1;
}
```

This avoids a lookup borrow that overlaps with an insert. Note that `key.to_owned()` allocates even when the key exists; if that matters on a hot path, check `contains_key` first or use a borrowed-key design.

## 5. mem::take and mem::replace

Replace a value while keeping the slot valid, which is especially useful in `&mut self` methods and `Drop` types:

```rust
enum State { Idle, Running(String), Done }

fn finish(state: &mut State) -> Option<String> {
    match std::mem::replace(state, State::Done) {
        State::Running(job) => Some(job),
        other => { *state = other; None }
    }
}
```

## 6. Collect first, then mutate

```rust
let mut items = vec![3, 1, 2];
let snapshot: Vec<i32> = items.iter().copied().filter(|x| *x > 1).collect();
items.extend(snapshot);
```

Copying a small set of `Copy` values is fine; cloning large owned data to dodge a conflict is not.

## 7. Indices or arenas for graphs

When data has cycles or many cross-references, references between nodes fight the borrow checker. An arena (`Vec<Node>`) with `usize` or newtype indices gives each node one owner and makes links plain values. Use this when the structure is inherently graph-shaped, not to paper over a simple conflict.

## 8. Clone checklist

Clone only if all are true:

- The consumer needs ownership (stores, returns, or sends the value).
- A borrow cannot be used because the lifetimes genuinely overlap.
- The cost is acceptable, or the type is cheap (`Copy`, reference-counted handle).

Otherwise borrow, move, or restructure.
