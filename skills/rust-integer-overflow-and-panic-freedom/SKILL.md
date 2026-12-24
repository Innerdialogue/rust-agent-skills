---
name: rust-integer-overflow-and-panic-freedom
description: Use this when Rust code on untrusted, network, file, or otherwise critical paths can panic or silently wrap or truncate, for example from arithmetic overflow, out-of-bounds indexing, slicing a str off a UTF-8 boundary, lossy as casts, unwrap/expect on fallible results, or when adding panic-freedom lints or overflow checks.
---

# Rust Integer Overflow and Panic Freedom

On paths that handle untrusted input or must not crash, every arithmetic operation, index, slice, cast, and unwrap is a potential panic or a silent wrong answer. Debug builds panic on integer overflow; release builds wrap by default. Both outcomes are bugs when input is attacker-controlled. Make the intended behaviour explicit: check, saturate, wrap deliberately, or prove the bound.

## When to Use

- Parsers, decoders, protocol handlers, smart-contract-like logic, financial or metering code, or any library that must not panic on bad input.
- Code computes lengths, offsets, capacities, timestamps, or indices from untrusted numbers.
- Code uses `v[i]`, `&s[a..b]`, `as` casts between integer types, `unwrap()`, `expect()`, or `panic!` on input-dependent values.
- A panic was observed in production, a fuzz target, or a test with edge values (`0`, `usize::MAX`, negative to unsigned casts).

**When NOT to use:**

- Internal invariants in trusted code where a panic signals a programmer bug and crashing is acceptable; document the invariant instead.
- Tests and examples, where `unwrap` keeps code readable.
- Pure performance tuning unrelated to correctness.

## Rules

1. **Pick the overflow semantics deliberately.**
   - `checked_*`: returns `Option`; use when overflow is an error to report.
   - `try_from`-style propagation with `ok_or` turns it into a `Result`.
   - `saturating_*`: clamps to the type's min/max; use only when clamping is the correct domain behaviour.
   - `wrapping_*`: modular arithmetic; use only when wrap-around is intended (hashes, counters, crypto-style arithmetic).
   - `overflowing_*`: returns the wrapped value plus a flag; use when you need both.
2. **Never index with `[]` using an input-derived index** unless the bound is proven just above. Use `.get()`, `.get_mut()`, `.first()`, `.last()`, or slice patterns.
3. **Never slice a `str` with computed byte offsets** without checking `is_char_boundary`; `&s[a..b]` panics if `a` or `b` splits a multi-byte character or is out of range. Prefer `s.get(a..b)`.
4. **Replace lossy `as` casts** between integer types with `TryFrom`/`TryInto` (checked) or `From`/`Into` (lossless widening). Use `as` only for same-width reinterpretation you intend, or when the value is proven in range and the proof is local.
5. **Do not `unwrap`/`expect` on values derived from input.** Propagate or map the error. `expect` is acceptable only with a locally proven invariant, and the message should state it.
6. **Validate lengths and offsets before arithmetic**, for example `offset.checked_add(len).filter(|&end| end <= buf.len())`.
7. **Beware of subtraction on unsigned integers**: `a - b` panics or wraps when `b > a`. Use `checked_sub`, `saturating_sub`, or compare first.
8. **Division and remainder** panic or error on a zero divisor, and `MIN / -1` overflows on signed types. Check the divisor; use `checked_div`/`checked_rem`.
9. **Turn on lints** that flag these patterns (see below) and treat their warnings as review items on critical paths.
10. **Fuzz the parser or decoder** with arbitrary bytes after hardening; panics found by fuzzing are the real acceptance test.

## Before / After

### Overflow in length arithmetic

```rust
// Before: offset + len can overflow; in release it wraps to a small value and passes the check.
fn slice_bad(buf: &[u8], offset: usize, len: usize) -> &[u8] {
    assert!(offset + len <= buf.len());
    &buf[offset..offset + len]
}

// After: checked addition, explicit error.
fn slice_checked(buf: &[u8], offset: usize, len: usize) -> Option<&[u8]> {
    let end = offset.checked_add(len)?;
    buf.get(offset..end)
}
```

### Indexing and UTF-8 boundaries

```rust
// Before: panics if the input is shorter than 4 bytes or byte 4 splits a character.
fn header_bad(s: &str) -> &str {
    &s[..4]
}

// After: None when out of range or not on a char boundary.
fn header(s: &str) -> Option<&str> {
    s.get(..4)
}

// Slice patterns avoid indexing for fixed prefixes.
fn first_two(v: &[u8]) -> Option<(u8, u8)> {
    match v {
        [a, b, ..] => Some((*a, *b)),
        _ => None,
    }
}
```

### Lossy casts

```rust
// Before: a wire length of 5_000_000_000 becomes a small usize on 32-bit targets,
// and u64 -> u32 truncates silently everywhere.
fn reserve_bad(wire_len: u64) -> usize {
    wire_len as usize
}

// After: fails loudly if the value does not fit.
fn reserve_checked(wire_len: u64) -> Option<usize> {
    usize::try_from(wire_len).ok()
}

// Lossless widening needs no check.
fn widen(x: u16) -> u64 {
    u64::from(x)
}
```

Signed-to-unsigned casts are a common source of huge values: `-1i32 as u32 == u32::MAX`. Use `u32::try_from(x)`.

### Deliberate saturation

```rust
// A progress counter that must not exceed 100 and must not wrap.
fn add_progress(current: u8, delta: u8) -> u8 {
    current.saturating_add(delta).min(100)
}
```

Do not use saturation to hide overflow in accounting or length logic; it converts an error into a plausible wrong value.

## Lints and Build Settings

Clippy lints worth enabling on critical crates (all allow-by-default, so opt in explicitly):

```toml
# Cargo.toml or in lib.rs/main.rs via attributes
[lints.clippy]
arithmetic_side_effects = "warn"
indexing_slicing = "warn"
cast_possible_truncation = "warn"
cast_possible_wrap = "warn"
cast_sign_loss = "warn"
unwrap_used = "warn"
expect_used = "warn"
panic = "warn"
```

```rust
// Or crate-level, often only for non-test builds:
#![cfg_attr(not(test), warn(clippy::unwrap_used, clippy::indexing_slicing))]
```

Make release builds panic on overflow instead of wrapping:

```toml
[profile.release]
overflow-checks = true
```

Tradeoff: overflow checks add branches and can cost measurable runtime and inhibit some optimisations. They turn silent corruption into a crash, which is safer for integrity but is still a denial of service if the panic aborts a server request. Prefer explicit `checked_*` in input-handling code; use `overflow-checks = true` as defence in depth, and measure the cost. See [references/panic-free-lints.md](references/panic-free-lints.md).

## Anti-patterns

- `len as u32` or `n as usize` on values read from the wire.
- `buf[pos]` or `&buf[pos..pos + n]` where `pos` and `n` come from input.
- `&text[..n]` where `n` is a byte count on UTF-8 text.
- `a - b` on unsigned values without proving `a >= b`.
- `x.unwrap()` on `parse()`, `get()`, channel receives, or lock results in request handlers.
- Using `wrapping_add` to silence overflow without intending modular arithmetic.
- Using `saturating_*` in billing, quota, or size calculations.
- Disabling lints crate-wide with `#![allow(...)]` to get a clean build.

## Stop Rules

- **Stop and ask** before enabling restrictive lints crate-wide in a large existing codebase; propose a scoped rollout (new modules, CI diff-only) instead.
- **Stop and ask** before enabling `overflow-checks` in release for a performance-sensitive binary; report the measured cost first.
- **Do not** change overflow or error behaviour of a public API silently; it can be a breaking change.
- **Do not** replace panics with silently ignored errors. Every removed panic must become a propagated or handled error.
- **Do not** use `unsafe` (`get_unchecked`, `unwrap_unchecked`) to avoid checks on untrusted input.
- **Stop** when untrusted-path arithmetic is checked, indexing and slicing are fallible, casts are lossless or checked, and fuzzing/tests with boundary values pass.

## References

- [references/safe-arithmetic-and-casts.md](references/safe-arithmetic-and-casts.md): operation-by-operation safe replacements, cast table, and boundary test values.
- [references/panic-free-lints.md](references/panic-free-lints.md): lint catalogue, configuration, rollout, and overflow-check tradeoffs.
