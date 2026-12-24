# Elision, Explicit Lifetimes, and Higher-Ranked Trait Bounds

## The three elision rules

| Rule | Statement |
|---|---|
| 1 | Each elided lifetime in input position becomes a distinct lifetime parameter. |
| 2 | If there is exactly one input lifetime, it is assigned to all elided output lifetimes. |
| 3 | If there are multiple input lifetimes, but one is `&self` or `&mut self`, the lifetime of `self` is assigned to all elided output lifetimes. |

If the compiler cannot determine an output lifetime after applying these rules, it reports `E0106`.

## Worked examples

```rust
// Rule 2: one input lifetime.
fn trim(s: &str) -> &str { s.trim() }

// Rule 1 only: two input lifetimes, no output borrow. No annotation needed.
fn starts_with_any(s: &str, prefixes: &[&str]) -> bool {
    prefixes.iter().any(|p| s.starts_with(*p))
}

// Rule 3: output tied to self.
struct Config { name: String }
impl Config {
    fn name(&self) -> &str { &self.name }
    fn pick<'a>(&self, other: &'a str) -> &'a str { other } // explicit: output is NOT from self
}

// E0106: two inputs, no self.
// fn pick(a: &str, b: &str, first: bool) -> &str { if first { a } else { b } }
```

## impl blocks and structs

```rust
struct Window<'a, T> { data: &'a [T] }

impl<'a, T> Window<'a, T> {
    fn first(&self) -> Option<&'a T> { self.data.first() } // explicit 'a: tied to the data
    fn len(&self) -> usize { self.data.len() }
}
```

Without the explicit `'a` on `first`, rule 3 would tie the returned reference to `&self`.

## Lifetime bounds on type parameters

```rust
// T may contain references; they must live at least as long as 'a.
struct Holder<'a, T: 'a> { value: &'a T }

// T contains no non-'static references.
fn take_owned<T: Send + 'static>(value: T) { let _ = value; }
```

Write `T: 'a` only when the compiler asks or it clarifies intent.

## Higher-ranked trait bounds

A higher-ranked bound says "for every lifetime". It appears most often with closures and trait objects of function-like traits.

```rust
fn call_with_local<F>(f: F) -> usize
where
    F: for<'a> Fn(&'a str) -> usize,
{
    let local = String::from("abc");
    f(&local) // OK: F works for the local's lifetime
}

// Trait object with an elided HRTB: dyn for<'a> Fn(&'a str) -> bool
type Predicate = Box<dyn Fn(&str) -> bool>;
```

A function pointer `fn(&str) -> bool` also satisfies such bounds.

When a closure must return a borrow of its argument, tie the output lifetime to the input:

```rust
fn first_word<F>(f: F) -> usize
where
    F: for<'a> Fn(&'a str) -> &'a str,
{
    f("hello world").len()
}

fn demo() -> usize {
    first_word(|s| s.split(' ').next().unwrap_or(s))
}
```

If the closure returned a reference to something it captured, it would not compile, which is the point of the bound.

## When NOT to add explicit lifetimes

- The elided signature already expresses the relationship (rules 2 and 3).
- There is no output reference.
- The only reason is style consistency; explicit lifetimes add noise for readers.
- The real fix is ownership: if the function creates new data, return it owned.
