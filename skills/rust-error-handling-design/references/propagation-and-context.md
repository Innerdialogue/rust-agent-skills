# Propagation and Context

## The ? operator

`?` returns early with the error if the value is `Err`, converting it with `From::from` into the function's error type. It also works in functions returning `Option`.

```rust
fn read_port(path: &str) -> std::io::Result<u16> {
    let text = std::fs::read_to_string(path)?;
    Ok(text.trim().parse().unwrap_or(0))
}
```

In `main`, returning `Result<(), E>` prints the `Debug` form of the error and exits with a non-zero code.

## From vs map_err

- Use `From` when the lower-level error maps to exactly one variant and no extra context is needed.
- Use `map_err` when you need to add context or choose the variant based on the situation.

```rust
#[derive(Debug)]
enum AppError {
    Config { path: String, source: std::io::Error },
}

fn read_config(path: &str) -> Result<String, AppError> {
    std::fs::read_to_string(path).map_err(|source| AppError::Config {
        path: path.to_owned(),
        source,
    })
}
```

## Adding context without losing the cause

A context wrapper stores a message and the original error as its source:

```rust
use std::fmt;

#[derive(Debug)]
pub struct Context<E> {
    pub message: String,
    pub source: E,
}

impl<E: fmt::Display> fmt::Display for Context<E> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.message)
    }
}

impl<E: std::error::Error + 'static> std::error::Error for Context<E> {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.source)
    }
}
```

If `anyhow` is already a dependency, `.with_context(|| format!("loading {path}"))?` does the same with less code.

## Printing the cause chain

```rust
fn report(err: &dyn std::error::Error) {
    eprintln!("error: {err}");
    let mut source = err.source();
    while let Some(e) = source {
        eprintln!("  caused by: {e}");
        source = e.source();
    }
}
```

## Option to Result

```rust
fn first_char(s: &str) -> Result<char, &'static str> {
    s.chars().next().ok_or("empty string")
}
```

Use `ok_or_else` when building the error is expensive.

## Panics vs errors

| Situation | Choice |
|---|---|
| Invalid user input, missing file, network failure | Return `Err` |
| Index out of bounds due to a caller bug | Prefer returning `Option`/`Result` in libraries |
| Internal invariant broken | `panic!` or `expect("invariant: ...")` |
| Tests | `unwrap`/`expect` acceptable |
