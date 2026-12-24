# Dyn Compatibility and Dispatch Choices

"Dyn compatible" is the current name for what older documentation calls "object safe". The error code is `E0038`.

## Rules of thumb

A trait is dyn compatible if:

1. It does not require `Self: Sized`.
2. All its supertraits are dyn compatible.
3. Every associated function is dispatchable, or explicitly opted out with `where Self: Sized`.

A method is not dispatchable if it:

- Has generic type parameters.
- Uses `Self` by value in arguments or return type (except through some indirections), unless opted out.
- Has no receiver (an associated function).

Associated constants also prevent dyn compatibility on current stable Rust. `async fn` in a trait desugars to a method returning an opaque future that depends on `Self`, so such traits are not dyn compatible; returning a boxed future explicitly is the usual workaround when trait objects are required.

## Examples

```rust
// E0038: method returns Self by value.
trait Make { fn make(&self) -> Self; }

// E0038: generic method.
trait G { fn m<T>(&self, t: T); }

// E0038: Clone requires Self: Sized.
trait Clone2: Clone { fn f(&self) {} }

// E0038: async fn in trait.
trait AsyncT { async fn m(&self); }
```

## Making a trait dyn compatible

```rust
trait Store {
    fn get(&self, key: &str) -> Option<String>;

    // Opt out: not available on dyn Store, but the trait stays dyn compatible.
    fn get_or<T: Into<String>>(&self, key: &str, default: T) -> String
    where
        Self: Sized,
    {
        self.get(key).unwrap_or_else(|| default.into())
    }

    // Dyn-compatible clone via a boxed trait object.
    fn duplicate(&self) -> Box<dyn Store>;
}

fn lookup(store: &dyn Store, key: &str) -> Option<String> {
    store.get(key)
}
```

Note that `duplicate` must be implemented to return a boxed object, and implementors must be `'static` or carry an explicit lifetime bound on the trait object.

## Static vs dynamic dispatch

| Question | Prefer generics (`impl Trait` / type parameters) | Prefer `dyn Trait` |
|---|---|---|
| One concrete type per call site? | Yes | No |
| Heterogeneous collection? | No | Yes |
| Hot path where inlining matters? | Yes | Only if measured cost is irrelevant |
| Binary size / compile time a concern? | Maybe not (monomorphization duplicates code) | Yes |
| Trait not dyn compatible? | Yes | No |

## Enum alternative

When the set of variants is closed and known, an enum can be simpler than trait objects: matching is exhaustive, no allocation is required, and methods can be inherent.

```rust
enum Shape {
    Circle { r: f64 },
    Rect { w: f64, h: f64 },
}

impl Shape {
    fn area(&self) -> f64 {
        match self {
            Shape::Circle { r } => std::f64::consts::PI * r * r,
            Shape::Rect { w, h } => w * h,
        }
    }
}
```

Use trait objects when downstream crates must add new implementations.
