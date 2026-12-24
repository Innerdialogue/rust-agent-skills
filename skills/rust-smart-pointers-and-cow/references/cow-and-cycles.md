# Cow and Reference Cycles

## Cow basics

`Cow<'a, B>` is an enum with two variants: `Borrowed(&'a B)` and `Owned(<B as ToOwned>::Owned)`. Common forms:

- `Cow<'a, str>`: borrowed `&'a str` or owned `String`.
- `Cow<'a, [T]>`: borrowed `&'a [T]` or owned `Vec<T>`.

It implements `Deref` to `B`, so read-only methods work on both variants.

## When Cow helps

```rust
use std::borrow::Cow;

fn escape_csv(field: &str) -> Cow<'_, str> {
    if field.contains([',', '"', '\n']) {
        let escaped = field.replace('"', "\"\"");
        Cow::Owned(format!("\"{escaped}\""))
    } else {
        Cow::Borrowed(field)
    }
}
```

Use it when:

- Most inputs pass through unchanged.
- The caller can work with a type that dereferences to the borrowed form.

Avoid it when:

- The result is nearly always owned.
- The function only reads the input; take `&str` instead.
- Callers need a concrete `String` anyway.

## Cow in stored data

```rust
use std::borrow::Cow;

struct Header<'a> {
    name: Cow<'a, str>,
}
```

A struct holding `Cow<'a, str>` can borrow from input when possible and own data when it had to transform it. The lifetime makes the struct borrowed, so weigh that cost.

## Reference cycles

```rust
use std::cell::RefCell;
use std::rc::Rc;

struct Node {
    next: RefCell<Option<Rc<Node>>>,
}

fn leak_cycle() {
    let a = Rc::new(Node { next: RefCell::new(None) });
    let b = Rc::new(Node { next: RefCell::new(Some(Rc::clone(&a))) });
    *a.next.borrow_mut() = Some(Rc::clone(&b));
    // a and b keep each other alive; neither is dropped at the end of the function.
}
```

Strong counts never reach zero in a cycle, so the values and anything they own leak.

### Breaking cycles with Weak

- Decide the ownership direction: the owner holds `Rc`/`Arc` to owned children.
- The back-reference from child to owner is `Weak`.

### Arena alternative

```rust
struct Node { edges: Vec<usize> }

struct Graph { nodes: Vec<Node> }

impl Graph {
    fn neighbours(&self, i: usize) -> &[usize] {
        &self.nodes[i].edges
    }
}
```

Indices avoid reference counting entirely and make cycles ordinary data.

## Detecting leaks

- Track `Rc::strong_count` in tests; counts that stay above zero after owners are dropped suggest cycles.
- Use heap profilers or leak detectors if available in the project.
