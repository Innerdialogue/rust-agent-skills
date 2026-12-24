# Generic Parameters vs Associated Types

## Decision guide

Ask: **can one type implement this trait more than once, with different choices?**

| Answer | Use | Examples in std |
|---|---|---|
| No, there is one natural choice | Associated type | `Iterator::Item`, `Deref::Target` |
| Yes | Trait type parameter | `From<T>`, `TryFrom<T>`, `AsRef<T>`, `Add<Rhs>` |

## Why Iterator uses an associated type

```rust
fn first<I: Iterator>(mut it: I) -> Option<I::Item> {
    it.next()
}
```

If `Item` were a parameter, a type implementing the trait for two item types would make `first` ambiguous.

## Why From uses a parameter

```rust
#[derive(Debug, PartialEq)]
struct Meters(f64);

impl From<u32> for Meters {
    fn from(v: u32) -> Self { Meters(f64::from(v)) }
}

impl From<f64> for Meters {
    fn from(v: f64) -> Self { Meters(v) }
}
```

One type, two implementations, distinguished by the parameter.

## Associated types in callers

```rust
fn sum_all<I>(iter: I) -> i64
where
    I: Iterator<Item = i64>,
{
    iter.sum()
}
```

Constrain associated types with `Trait<Assoc = Type>`.

## Generic associated types

```rust
trait PointerFamily {
    type Pointer<T>: AsRef<T>;
}

struct Boxed;
impl PointerFamily for Boxed {
    type Pointer<T> = Box<T>;
}

struct Shared;
impl PointerFamily for Shared {
    type Pointer<T> = std::rc::Rc<T>;
}
```

GATs are useful for:

- Lending iterators and views that borrow from `self`.
- Families of pointer or container types parameterized by the element type.

Costs: more complex signatures, harder error messages, and bounds on the GAT (`where Self: 'a`) that callers must sometimes restate.

## Bounds

```rust
use std::collections::HashMap;
use std::hash::Hash;

// Only bound what is used: K must be hashable and comparable for HashMap keys.
fn count<K: Eq + Hash>(items: impl IntoIterator<Item = K>) -> HashMap<K, usize> {
    let mut map = HashMap::new();
    for k in items {
        *map.entry(k).or_insert(0) += 1;
    }
    map
}

fn debug_all<T: std::fmt::Debug>(items: &[T]) {
    for item in items {
        println!("{item:?}");
    }
}
```

Put bounds on `impl` blocks only when the methods need them, so types that do not meet the bound can still use other methods:

```rust
struct Wrapper<T> { value: T }

impl<T> Wrapper<T> {
    fn new(value: T) -> Self { Wrapper { value } }
}

impl<T: Clone> Wrapper<T> {
    fn duplicate(&self) -> T { self.value.clone() }
}
```

## Const generics

```rust
fn sum_array<const N: usize>(xs: [u32; N]) -> u32 {
    xs.iter().sum()
}
```

Use const generics for fixed-size arrays and compile-time sizes rather than runtime length parameters.
