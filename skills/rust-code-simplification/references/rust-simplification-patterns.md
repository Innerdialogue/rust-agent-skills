# Rust Simplification Patterns

Concrete before/after patterns for working Rust code. Apply a pattern only when it preserves exact behaviour (outputs, error variants/messages, panic behaviour, side-effect order, MSRV) and makes the code faster to read.

## 1. Flatten Nested Control Flow

### `let ... else` and early returns (MSRV >= 1.65)

```rust
// Before: pyramid of doom
fn parse_port(input: Option<&str>) -> Result<u16, &'static str> {
    if let Some(raw) = input {
        let trimmed = raw.trim();
        if !trimmed.is_empty() {
            match trimmed.parse::<u16>() {
                Ok(port) => {
                    if port > 0 {
                        Ok(port)
                    } else {
                        Err("port must be non-zero")
                    }
                }
                Err(_) => Err("invalid port"),
            }
        } else {
            Err("empty port")
        }
    } else {
        Err("missing port")
    }
}

// After: flat guard clauses, identical errors
fn parse_port(input: Option<&str>) -> Result<u16, &'static str> {
    let Some(raw) = input else {
        return Err("missing port");
    };
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("empty port");
    }
    let port = trimmed.parse::<u16>().map_err(|_| "invalid port")?;
    if port == 0 {
        return Err("port must be non-zero");
    }
    Ok(port)
}
```

### Prefer `?` and focused combinators over boilerplate `match`

```rust
// Before
let user = match find_user(id) {
    Some(u) => u,
    None => return Err(AppError::NotFound),
};
let label = match user.nickname.as_deref() {
    Some(nick) => nick.to_string(),
    None => default_label(id),
};

// After
let user = find_user(id).ok_or(AppError::NotFound)?;
let label = user
    .nickname
    .clone()
    .unwrap_or_else(|| default_label(id));
```

Watch lazy vs. eager evaluation: prefer `unwrap_or_else` / `ok_or_else` when the fallback allocates, formats, or computes.

## 2. Replace Noisy Manual Loops with Readable Iterators

```rust
// Before: manual index + accumulator
let mut total = 0u64;
let mut i = 0;
while i < items.len() {
    if items[i].active {
        total += items[i].cents;
    }
    i += 1;
}

// After: clear iterator pipeline
let total: u64 = items
    .iter()
    .filter(|item| item.active)
    .map(|item| item.cents)
    .sum();
```

**When to keep a `for` loop:**
- Multiple mutable accumulators updated together.
- Early `return Err(...)` with complex context where `try_fold` would obscure control flow.
- Loops with side effects or logging where ordering must stay obvious at a glance.

## 3. Remove Redundant Clones, Allocations & Boolean Verbosity

### Borrow instead of allocating

```rust
// Before: allocates temporary String and Vec unnecessarily
fn has_prefix(tags: &[String], wanted: &str) -> bool {
    let owned: Vec<String> = tags.iter().map(|t| t.clone()).collect();
    let needle = wanted.to_string();
    for tag in owned {
        if tag.starts_with(&needle) {
            return true;
        }
    }
    false
}

// After: zero allocations, identical result
fn has_prefix(tags: &[String], wanted: &str) -> bool {
    tags.iter().any(|tag| tag.starts_with(wanted))
}
```

### Boolean verbosity

```rust
// Before
if count > 0 && count <= limit {
    true
} else {
    false
}

// After
count > 0 && count <= limit
```

### Remove pass-through local helpers (keep meaningful names)

- **Remove** a private helper like `fn wrap_trim(s: &str) -> &str { s.trim() }` that adds indirection without naming a domain rule.
- **Keep** a private helper like `fn is_within_grace_window(elapsed_secs: u64) -> bool` when the name documents a domain rule clearer than the raw comparison at the call site.

## 4. Contract Preservation Reminders

- **Error messages & variants:** changing `Err("bad value")` to `Err("invalid value")` breaks callers/tests matching exact text. Keep messages byte-identical.
- **Panic behaviour:** if an unchecked slice index or arithmetic overflow behaviour is part of the existing contract, do not silently turn a panic into `None` or vice versa.
- **Iterator side effects:** iterators are lazy—never drop an iterator without consuming it if the original loop performed side effects.
- **Public signatures:** keep parameter types, return types, lifetimes, and trait bounds unchanged so external callers and semver guarantees stay intact.
