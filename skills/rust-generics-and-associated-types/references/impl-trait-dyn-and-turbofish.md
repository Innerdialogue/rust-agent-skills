# impl Trait, dyn Trait, and Turbofish

## impl Trait

| Position | Meaning |
|---|---|
| Argument: `fn f(x: impl Trait)` | Shorthand for a generic parameter; caller picks the type |
| Return: `fn f() -> impl Trait` | One hidden concrete type chosen by the function |

Differences from explicit generics in argument position:

- Callers cannot use turbofish to specify an `impl Trait` argument.
- Explicit generics allow naming the same type twice (a function taking two parameters of one type `T`), while two `impl Trait` arguments may be different types.

## Returning closures

```rust
fn adder(n: i32) -> impl Fn(i32) -> i32 {
    move |x| x + n
}

fn choose(add: bool) -> Box<dyn Fn(i32) -> i32> {
    if add { Box::new(|x| x + 1) } else { Box::new(|x| x - 1) }
}
```

Each closure has its own anonymous type, so two branches returning different closures need `Box<dyn Fn...>` or an enum.

## Returning futures

`async fn` returns an opaque future, equivalent to `impl Future`. When branches produce different future types, box and pin them:

```rust
use std::future::Future;
use std::pin::Pin;

fn work(fast: bool) -> Pin<Box<dyn Future<Output = u32>>> {
    if fast {
        Box::pin(async { 1 })
    } else {
        Box::pin(async { 2 })
    }
}
```

## dyn Trait

Use `dyn Trait` when:

- A collection holds values of different concrete types.
- You want to reduce code duplication from monomorphization.
- The concrete type is chosen at runtime.

Costs: dynamic dispatch, pointer indirection, and the trait must be dyn compatible.

```rust
trait Draw { fn draw(&self) -> String; }

struct Button;
struct Label;

impl Draw for Button { fn draw(&self) -> String { String::from("button") } }
impl Draw for Label { fn draw(&self) -> String { String::from("label") } }

fn render(items: &[Box<dyn Draw>]) -> Vec<String> {
    items.iter().map(|i| i.draw()).collect()
}
```

## Turbofish

```rust
fn demo() {
    let a = "42".parse::<u32>().unwrap();
    let b: u32 = "42".parse().unwrap();
    let v = Vec::<String>::with_capacity(4);
    assert_eq!(a, b);
    assert!(v.is_empty());
}
```

Prefer whichever reads better. Turbofish is required when there is no binding to annotate, for example in the middle of a method chain.

## Inference errors

- `E0282`: type annotations needed.
- `E0283`: type annotations needed; cannot satisfy through multiple possible types.
- `E0107`: wrong number of generic arguments.

Fix by adding the smallest annotation that tells the compiler the intended type.
