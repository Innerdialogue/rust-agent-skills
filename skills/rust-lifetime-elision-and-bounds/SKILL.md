---
name: rust-lifetime-elision-and-bounds
description: Work with Rust lifetimes correctly - apply the elision rules, decide when explicit lifetime annotations are needed (E0106 missing lifetime specifier, "lifetime may not live long enough"), use higher-ranked trait bounds (for<'a>), reason about variance, and tell a 'static bound apart from owned or 'static data. Use when writing or reviewing functions, structs, impls, or closures that carry references, when rustc asks for lifetime specifiers or reports lifetime mismatches, or when lifetimes are being added where elision or owned data would be clearer.
---

# Rust Lifetime Elision and Bounds

## Overview

Lifetimes describe how long a reference is valid; they do not change how long data lives. Most references in signatures need no annotation because the elision rules fill them in. Add explicit lifetimes only when the compiler cannot infer the relationship, and prefer owned data when a reference would tie a value to a scope it must outlive.

**Core principle:** annotate relationships, not every reference. An explicit lifetime is a statement that an output borrow comes from a particular input.

## When to Use

- `E0106` (missing lifetime specifier) or "lifetime may not live long enough".
- `E0521` (borrowed data escapes outside of function), `E0597`, `E0716`, `E0515`.
- Designing APIs with borrowed inputs or outputs, structs that hold references, or closures passed to generic functions.
- Reviewing code where lifetimes were added mechanically, or where `'static` is used to silence an error.

**When NOT to use:** borrow conflicts that are about overlapping mutable access rather than lifetimes (use `rust-borrow-checker-fixes`).

## Elision Rules

For function signatures (including `impl` methods):

1. Each elided input reference gets its own distinct lifetime parameter.
2. If there is exactly one input lifetime, it is assigned to every elided output lifetime.
3. If there are several input lifetimes but one of them is `&self` or `&mut self`, the lifetime of `self` is assigned to every elided output lifetime.

If output lifetimes remain undetermined after these rules, `rustc` reports `E0106`.

```text
// Elided                                   // Equivalent explicit form
fn first(s: &str) -> &str                   // fn first<'a>(s: &'a str) -> &'a str
fn len_of(s: &str) -> usize                 // no output borrow, nothing to tie
impl Parser { fn rest(&self) -> &str }      // output tied to &self (rule 3)
```

Elision does **not** apply inside struct definitions: a struct holding a reference must name the lifetime (`struct Cursor<'a> { buf: &'a [u8] }`).

## Rules

1. **Start with elided signatures.** Write the signature without lifetimes and let `rustc` tell you if it cannot infer them.
2. **Annotate only when outputs could come from more than one input** and the intended relationship matters.
3. **Do not tie unrelated lifetimes together.** If a function returns a borrow from `a` only, do not force `b` to share its lifetime; that shortens `b`'s usable scope for callers.
4. **Prefer returning owned data** (`String`, `Vec<T>`) when the result is built inside the function or must outlive the inputs.
5. **Treat `'static` bounds as "contains no borrowed data shorter than 'static"**, not "lives forever". `String`, `Vec<u8>`, and `T: 'static` owned types satisfy `T: 'static`; `&'a str` satisfies it only if `'a` is `'static`.
6. **Use `for<'a>` when a bound must hold for every lifetime**, typically closures that take references.
7. **Keep structs that borrow small and short-lived** (parsers, views, guards). Long-lived borrowed structs spread lifetime parameters through the codebase.

## Decisions

### Multiple inputs (E0106)

```rust
// E0106: missing lifetime specifier. Output could come from `a` or `b`.
// fn longest(a: &str, b: &str) -> &str { if a.len() >= b.len() { a } else { b } }

// Fixed: say both inputs and the output share one lifetime.
fn longest<'a>(a: &'a str, b: &'a str) -> &'a str { if a.len() >= b.len() { a } else { b } }

// If the result always comes from `a`, give `b` its own lifetime:
fn from_a<'a, 'b>(a: &'a str, b: &'b str) -> &'a str { let _ = b; a }
```

### Lifetime may not live long enough

```rust
// Returns `b` (lifetime 'b) but promises 'a.
// fn first<'a, 'b>(a: &'a str, b: &'b str) -> &'a str { if a.is_empty() { b } else { a } }
// help: consider adding the following bound: `'b: 'a`

// Better here: if the result may come from either input, give them one lifetime.
fn first_fixed<'a>(a: &'a str, b: &'a str) -> &'a str { if a.is_empty() { b } else { a } }
```

Add an outlives bound (`'b: 'a`) only when the two lifetimes are genuinely different and one must outlive the other.

### 'static bound vs owned data (E0521)

```rust
fn store<T: 'static>(_: T) {}

// fn f(s: &str) {
//     store(s); // E0521: borrowed data escapes outside of function
//               // argument requires that `'1` must outlive `'static`
// }

fn g(s: &str) {
    store(s.to_owned()); // OK: String is owned and 'static
}
```

Threads and spawned tasks usually need `'static` data. Move ownership in (`move` closures, owned copies) rather than trying to extend a borrow.

### Higher-ranked trait bounds

```rust
// The closure must work for any lifetime of the input reference.
fn apply_all<F>(items: &[String], mut f: F)
where
    F: for<'a> FnMut(&'a str) -> usize,
{
    for item in items {
        let _ = f(item);
    }
}
```

`Fn(&str) -> &str` in a bound is shorthand for `for<'a> Fn(&'a str) -> &'a str`. A closure that returns a reference to captured state cannot satisfy that bound.

### Structs holding references

```rust
struct Lines<'a> { rest: &'a str }

impl<'a> Lines<'a> {
    fn next_line(&mut self) -> Option<&'a str> {
        // Returns a borrow of the original data, not of &mut self.
        let idx = self.rest.find('\n')?;
        let (line, rest) = self.rest.split_at(idx);
        self.rest = &rest[1..];
        Some(line)
    }
}
```

Here the explicit `'a` matters: elision would tie the output to `&mut self`, which would stop callers from keeping earlier lines while calling `next_line` again.

### Variance in one paragraph

- `&'a T` is covariant in both `'a` and `T`: a longer borrow can be used where a shorter one is expected.
- `&'a mut T` is covariant in `'a` but invariant in `T`.
- `fn(T)` is contravariant in `T`; `Cell<T>`, `UnsafeCell<T>`, and `*mut T` are invariant in `T`.

Invariance is why you cannot freely substitute lifetimes inside a mutable reference to a reference. If a variance error appears, check whether a mutable reference to a reference is forcing exact lifetimes. Details: [references/variance-and-static.md](references/variance-and-static.md).

## Anti-patterns

- Writing `<'a>` on every function although elision gives the same signature.
- Using one lifetime for all inputs when the output only borrows one of them.
- Adding `'static` to parameters or bounds to make an error disappear, which pushes ownership problems onto callers.
- Storing borrows in long-lived structs (caches, services, config) when owned data is simpler.
- Leaking (`Box::leak`) to obtain `'static` references.
- Using `unsafe` to extend a lifetime (`transmute`).

## Stop Rules

- Stop and ask before changing public signatures in a library in ways that affect callers' lifetime inference, even when the change compiles locally.
- If satisfying the lifetimes requires self-referential data, stop and consider owned data, indices, or pinning (see `rust-pin-and-unpin`) instead of unsafe lifetime tricks.
- If a lifetime error comes from an async block or future crossing threads, check whether the captured data needs to be owned (`'static`) rather than annotating lifetimes.

## Verification Checklist

- [ ] Elided form tried first; explicit lifetimes added only where required or clarifying
- [ ] Each output lifetime is tied to the input it actually borrows from
- [ ] No unnecessary `'static` bounds or leaked data
- [ ] `cargo check --all-targets` passes with no warnings
- [ ] `cargo test` passes, including doctests that show intended borrowing
- [ ] Public API changes reviewed for caller impact

## References

- [references/elision-and-hrtb.md](references/elision-and-hrtb.md): elision rules with examples, explicit lifetimes, and higher-ranked trait bounds.
- [references/variance-and-static.md](references/variance-and-static.md): variance table, subtyping of lifetimes, and `'static` in bounds, data, and tasks.
