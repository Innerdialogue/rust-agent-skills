---
name: rust-enums-and-pattern-matching
description: Model state and data with Rust enums and match them safely - use exhaustive matching so new variants cause compile errors (E0004 non-exhaustive patterns), prefer enums over boolean flags and loosely related Option fields, choose match versus Option/Result combinators, use let ... else for early exits, matches! for boolean tests, and avoid catch-all _ arms that silently swallow new variants. Use when designing enums, refactoring flag-heavy state, reviewing match statements, or fixing bugs where an unhandled case fell through a wildcard.
---

# Rust Enums and Pattern Matching

## Overview

Enums model "one of several possibilities", and `match` makes the compiler check that every possibility is handled. Most bugs in this area come from representing state with booleans and `Option`s that allow impossible combinations, or from wildcard arms that keep compiling when a new variant appears.

**Core principle:** represent each valid state as a variant, and let exhaustiveness checking tell you when a change needs attention.

## When to Use

- Designing types that represent states, commands, messages, or results.
- Code with boolean flags (`is_loading`, `has_error`) or several `Option` fields that are only meaningful together.
- `E0004`: non-exhaustive patterns.
- Reviewing `match` statements with `_ =>` arms or long combinator chains that obscure logic.
- Bugs where a new variant was handled as a default case.

## Rules

1. **Prefer enums over boolean blindness.** Replace pairs of flags with named variants that carry the data valid in that state.
2. **Put data in the variant that owns it** instead of keeping parallel `Option` fields.
3. **Match exhaustively on enums you control.** List variants explicitly.
4. **Avoid `_ =>` on enums** unless the default behaviour is genuinely correct for every future variant. If a wildcard is needed, consider matching the remaining variants by name.
5. **Use combinators for simple transformations** (`map`, `and_then`, `unwrap_or`, `ok_or`) and `match` when there are several branches or side effects.
6. **Use `let ... else`** for early return, continue, or break when a pattern does not match.
7. **Use `matches!`** for a boolean test against a pattern.
8. **Use match guards sparingly** and keep them free of side effects; guards do not contribute to exhaustiveness.
9. **Respect `#[non_exhaustive]`** on enums from other crates: downstream matches need a wildcard arm.

## Boolean blindness to enums

```rust
// Before: four combinations, only three are meaningful.
struct JobFlags {
    running: bool,
    failed: bool,
    error: Option<String>,
}

// After: each state carries exactly its data.
enum Job {
    Queued,
    Running { progress: u8 },
    Failed { error: String },
    Done { output: String },
}

fn describe(job: &Job) -> String {
    match job {
        Job::Queued => String::from("queued"),
        Job::Running { progress } => format!("running {progress}%"),
        Job::Failed { error } => format!("failed: {error}"),
        Job::Done { .. } => String::from("done"),
    }
}
```

## Exhaustiveness (E0004)

```rust
enum E { A, B, C }

// E0004: non-exhaustive patterns: `E::C` not covered
// fn f(e: E) -> u8 { match e { E::A => 0, E::B => 1 } }

fn f(e: E) -> u8 {
    match e {
        E::A => 0,
        E::B => 1,
        E::C => 2,
    }
}
```

A wildcard hides this error:

```rust
enum E { A, B, C }

fn g(e: E) -> u8 {
    match e {
        E::A => 0,
        _ => 1, // C silently gets 1; adding D later will also get 1 without a warning
    }
}
```

## match vs combinators

```rust
fn port_or_default(input: Option<&str>) -> u16 {
    input.and_then(|s| s.parse().ok()).unwrap_or(8080)
}

fn classify(input: Option<&str>) -> &'static str {
    match input.map(str::trim) {
        None => "missing",
        Some("") => "empty",
        Some(_) => "present",
    }
}
```

Combinators are good for pipelines that transform or supply defaults. Switch to `match` when combinators nest deeply or hide which case does what.

## let ... else

```rust
fn parse_pair(line: &str) -> Option<(String, u32)> {
    let Some((key, value)) = line.split_once('=') else {
        return None;
    };
    let Ok(value) = value.trim().parse::<u32>() else {
        return None;
    };
    Some((key.trim().to_owned(), value))
}
```

The `else` block must diverge (`return`, `break`, `continue`, `panic!`, or a diverging call).

## matches! and if let

```rust
enum Status { Ready, Busy, Offline }

fn available(statuses: &[Status]) -> usize {
    statuses.iter().filter(|s| matches!(s, Status::Ready)).count()
}

fn first_busy(statuses: &[Status]) -> bool {
    if let Some(Status::Busy) = statuses.first() { true } else { false }
}
```

`if let` handles one pattern; use `match` when other cases matter. Let-chains (`if let ... && ...`) are stable since Rust 1.88, so do not use them if the crate supports older compilers such as 1.85.

## Guards

```rust
fn label(n: Option<i32>) -> &'static str {
    match n {
        Some(x) if x < 0 => "negative",
        Some(0) => "zero",
        Some(_) => "positive",
        None => "missing",
    }
}
```

Because guarded arms do not count toward exhaustiveness, the unguarded arms must still cover every case.

## Non-exhaustive enums from dependencies

```rust
mod dep {
    #[non_exhaustive]
    pub enum Error { Timeout, Refused }
}

fn describe(e: dep::Error) -> &'static str {
    match e {
        dep::Error::Timeout => "timeout",
        dep::Error::Refused => "refused",
        // A downstream crate must add a wildcard arm here, because it cannot
        // assume these are all the variants. Inside the defining crate, a
        // wildcard is unnecessary and warns as an unreachable pattern.
    }
}
```

Inside the crate that defines the enum, `#[non_exhaustive]` does not require a wildcard.

Details: [references/enum-modeling.md](references/enum-modeling.md) and [references/matching-patterns.md](references/matching-patterns.md).

## Anti-patterns

- Multiple booleans encoding one state.
- `Option` fields that are only valid for some states.
- `_ =>` arms on enums that hide newly added variants.
- Deeply nested `map`/`and_then` chains that are harder to read than `match`.
- Matching on strings or integers instead of parsing into an enum once.
- Using `unreachable!()` in a wildcard arm for variants that can actually occur.
- Cloning values in patterns just to avoid borrowing (`match &value`, `ref` patterns are rarely needed in modern Rust).

## Stop Rules

- Stop and ask before changing public enums or their variants in a library; adding a variant to a public enum without `#[non_exhaustive]` is breaking, and changing variant shape is breaking.
- If a wildcard arm is required by `#[non_exhaustive]`, keep it, but make its behaviour safe for unknown variants.
- If state transitions depend on runtime input and are stored heterogeneously, an enum is fine; use typestate only when compile-time enforcement is wanted (see `rust-typestate-and-newtypes`).

## Verification Checklist

- [ ] States represented by enum variants with their own data
- [ ] Matches on owned enums list variants explicitly; wildcards justified
- [ ] New variants cause compile errors where handling is required
- [ ] Combinators vs `match` chosen for readability
- [ ] `let ... else` blocks diverge
- [ ] Public enum changes reviewed for semver impact
- [ ] `cargo check --all-targets` and `cargo test` pass

## References

- [references/enum-modeling.md](references/enum-modeling.md): modelling states, data-carrying variants, non_exhaustive, and conversions.
- [references/matching-patterns.md](references/matching-patterns.md): match, if let, let ... else, matches!, guards, bindings, and wildcard guidance.
