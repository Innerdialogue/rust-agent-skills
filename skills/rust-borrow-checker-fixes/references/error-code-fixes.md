# Borrow and Ownership Error Codes: Minimal Examples and Fixes

Each example was checked with `rustc 1.85.1`. Diagnostic wording can change between releases; the error code is the stable signal.

## E0382: use of moved value

```rust
let s = String::from("a");
let t = s;      // s moved here
let u = s;      // E0382: use of moved value: `s`
```

Fixes:

- Borrow: `let t = &s;` if `t` only reads.
- Reorder so the last use happens before the move.
- Clone only when two independent owned values are required.

Partial moves report `use of moved value: `s.a``:

```rust
struct S { a: String, b: String }
fn f(s: S) {
    let a = s.a;
    let S { a: a2, b } = s; // E0382: use of moved value: `s.a`
}
```

Destructure once: `let S { a, b } = s;`.

## E0499: cannot borrow as mutable more than once

```rust
let mut v = vec![1];
let a = &mut v;
let b = &mut v; // E0499
a.push(2);
b.push(3);
```

Fixes: finish with `a` before creating `b`; if both must be live, split the data (`split_at_mut`, `chunks_mut`, `iter_mut`) so each `&mut` covers a disjoint part.

## E0502: mutable borrow while immutably borrowed

```rust
let mut v = vec![1, 2];
let first = &v[0];
v.push(3);            // E0502
println!("{first}");
```

Fixes: copy the `Copy` element out (`let first = v[0];`), or print `first` before `push`. Do not clone the whole vector.

## E0505: cannot move out because it is borrowed

```rust
let v = vec![1];
let r = &v;
drop(v);          // E0505
println!("{r:?}");
```

Fix: use `r` before moving or dropping `v`.

## E0506: cannot assign because it is borrowed

```rust
let mut x = String::from("a");
let r = &x;
x = String::from("b"); // E0506
println!("{r}");
```

Fix: move the assignment after the last use of `r`.

## E0507: cannot move out of borrowed content

```rust
fn f(v: &Vec<String>) -> String { v[0] } // E0507: cannot move out of index of `Vec<String>`
fn g(o: &Option<String>) -> String {
    match *o { Some(s) => s, None => String::new() } // E0507: cannot move out of `o` ... behind a shared reference
}
```

Fixes, in order of preference:

1. Return a reference: `v.first().map(String::as_str)`.
2. Match by reference: `match o { Some(s) => s.clone() }` binds `s: &String` (clone only if the result must be owned).
3. If you own the container, take the value out: `v.swap_remove(0)`, `o.take()`.

## E0509: cannot move out of a type that implements Drop

```rust
struct S { a: String }
impl Drop for S { fn drop(&mut self) {} }
fn f(s: S) { let a = s.a; } // E0509
```

Fix: borrow `&s.a`, clone it, or `std::mem::take(&mut s.a)` through a mutable binding.

## E0597: borrowed value does not live long enough

```rust
let r;
{
    let x = 5;
    r = &x;     // E0597: `x` does not live long enough
}
println!("{r}");
```

Fix: declare `x` in the outer scope, or use the reference inside the inner scope.

## E0716: temporary value dropped while borrowed

```rust
let r = String::from("a").as_str(); // E0716
let t = &format!("x");              // E0716
```

Fix: `let owned = String::from("a"); let r = owned.as_str();`.

## E0515: cannot return reference to local variable

```rust
fn f() -> &String { let s = String::from("a"); &s } // E0515
```

Fix: return `String`, or take the data from a parameter: `fn f(s: &String) -> &String { s }`.

## E0596 and E0594: missing mutability

```rust
fn f(x: &i32) { *x += 1; } // E0594: cannot assign to `*x`, which is behind a `&` reference
```

Fix: take `&mut i32` if mutation is intended. If it is not intended, the assignment is the bug.
