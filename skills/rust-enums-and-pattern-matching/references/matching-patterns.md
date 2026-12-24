# Matching Patterns

## match

```rust
fn sign(n: i32) -> &'static str {
    match n {
        i32::MIN..=-1 => "negative",
        0 => "zero",
        _ => "positive",
    }
}
```

Wildcards are fine for open domains such as integers, where listing every value is impossible.

## Borrowing in patterns

```rust
fn total_len(items: &[String]) -> usize {
    items.iter().map(String::len).sum()
}

fn first_word(s: &Option<String>) -> Option<&str> {
    match s {
        Some(text) => text.split_whitespace().next(),
        None => None,
    }
}
```

Matching on a reference binds inner values by reference (match ergonomics), so explicit `ref` is rarely needed.

## if let and while let

```rust
fn drain(stack: &mut Vec<i32>) -> i32 {
    let mut sum = 0;
    while let Some(top) = stack.pop() {
        sum += top;
    }
    sum
}
```

## let ... else

```rust
fn username(input: Option<&str>) -> &str {
    let Some(name) = input else {
        return "anonymous";
    };
    name
}
```

Bindings from the pattern stay in scope after the statement, which keeps the happy path unindented.

## matches!

```rust
fn is_ok_or_retry(code: u16) -> bool {
    matches!(code, 200..=299 | 429)
}
```

## Or-patterns and bindings

```rust
enum Key { Char(char), Enter, Escape }

fn describe(k: Key) -> &'static str {
    match k {
        Key::Char('q') | Key::Escape => "quit",
        Key::Char(_) | Key::Enter => "input",
    }
}
```

## Guards

```rust
fn bucket(pair: (Option<u8>, bool)) -> &'static str {
    match pair {
        (Some(n), true) if n > 10 => "big enabled",
        (Some(_), true) => "enabled",
        (Some(_), false) => "disabled",
        (None, _) => "missing",
    }
}
```

## Wildcard guidance

| Situation | Recommendation |
|---|---|
| Enum defined in your crate, all variants need distinct handling | List variants |
| Enum defined in your crate, some variants share behaviour | List them in an or-pattern |
| `#[non_exhaustive]` enum from another crate | Wildcard required; handle unknown cases safely |
| Integers, chars, strings | Wildcard or range patterns |
| Temporary placeholder during development | Prefer `todo!()` locally and remove before merge; never ship a silent default |

Compiler warnings help: `unreachable_patterns` warns about arms that can never match, and unused matches may be flagged by lints, but no warning reports a wildcard that swallows a newly added variant. Explicit arms are the safeguard.
