# Readability vs. Cleverness Rubric

Every candidate simplification must pass one core test: **does a Rust developer unfamiliar with this function understand it faster after the edit?**

## Quick Decision Table

| Check | Keep the simplification | Revert it |
|---|---|---|
| **Control flow** | Flat top-to-bottom guard clauses (`let ... else`, `?`, early `return`). | Nested closures inside `.and_then(...)` / `.map_or_else(...)` that force tracking 3 levels of `Option`/`Result`. |
| **Iterators** | 2–4 linear steps (`iter().filter(...).map(...).collect()`) with obvious types. | `try_fold` / `scan` / multi-tuple `zip` chains needing turbofish or mental simulation. |
| **Allocations** | Drops a genuinely redundant `.clone()`, `.to_string()`, or throwaway `Vec` with cleaner borrowing. | Introduces tricky lifetime annotations or `Cow<'a, str>` gymnastics in cold code just to save one small allocation. |
| **Helpers** | Inlines a pointless 1-line forwarding wrapper or extracts a repeated 8-line block under a clear domain name. | Inlines a well-named helper so the call site becomes a wall of raw conditions. |
| **Line count** | Shorter *because* redundant scaffolding disappeared. | Shorter only because expressions were packed onto one dense line. |
| **Debuggability** | Easy to set a breakpoint, inspect an intermediate value, or read a compiler error. | One giant chained expression where type errors point at the whole block. |

## Concrete Rust Examples

### Combinator chain vs. plain `if` / `let ... else`

```rust
// CLEVER (harder to parse quickly):
let host = cfg
    .endpoint
    .as_deref()
    .map(str::trim)
    .filter(|s| !s.is_empty())
    .map_or_else(|| default_host().to_owned(), str::to_owned);

// CLEAR (reads linearly):
let host = match cfg.endpoint.as_deref().map(str::trim) {
    Some(s) if !s.is_empty() => s.to_owned(),
    _ => default_host().to_owned(),
};
```

### `try_fold` golf vs. clear `for` loop

```rust
// CLEVER (mental overhead for little gain):
let (sum, max) = values.iter().try_fold((0u64, 0u64), |(s, m), &v| {
    s.checked_add(v).map(|ns| (ns, m.max(v)))
})?;

// CLEAR (obvious overflow and accumulator semantics):
let mut sum = 0u64;
let mut max = 0u64;
for &v in values {
    sum = sum.checked_add(v)?;
    if v > max {
        max = v;
    }
}
```

## Tie-Breaker Rule

If you hesitate over whether the new version is clearer than the original, **keep the original**. Unnecessary churn costs review time and risks subtle regressions.
