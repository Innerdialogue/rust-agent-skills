# Safe Arithmetic and Casts

## Operation replacements

| Risky expression | Panic / wrong result | Safe replacement |
|---|---|---|
| `a + b`, `a * b`, `a - b` | Debug panic, release wrap | `a.checked_add(b)`, `checked_mul`, `checked_sub` |
| `a - b` on unsigned, `b > a` | Panic or huge value | `a.checked_sub(b)` or guard `if a >= b` |
| `a / b`, `a % b`, `b == 0` | Panic | `a.checked_div(b)`, `checked_rem` |
| `i32::MIN / -1`, `i32::MIN % -1` | Overflow panic | `checked_div`, `checked_rem` |
| `-x` on `MIN` | Overflow | `x.checked_neg()` |
| `x.abs()` on `MIN` | Overflow | `x.checked_abs()`, or unsigned result `x.unsigned_abs()` |
| `x.pow(n)` | Overflow | `x.checked_pow(n)` |
| `total += x` in a loop | Accumulates overflow | `total = total.checked_add(x).ok_or(...)?` |
| `1 << n`, `n >= bit width` | Panic in debug, masked shift in release | `1u32.checked_shl(n)` |
| Sum of iterator | Overflow | `iter.try_fold(0usize, |a, b| a.checked_add(b))` |

## Length, offset, and capacity

```rust
#[derive(Debug, PartialEq)]
enum ParseError {
    Truncated,
    TooLarge,
}

/// Read a big-endian u32 length prefix and return the payload that follows.
fn read_frame(buf: &[u8]) -> Result<&[u8], ParseError> {
    let prefix: [u8; 4] = buf
        .get(..4)
        .and_then(|s| s.try_into().ok())
        .ok_or(ParseError::Truncated)?;
    let len = usize::try_from(u32::from_be_bytes(prefix)).map_err(|_| ParseError::TooLarge)?;
    let end = 4usize.checked_add(len).ok_or(ParseError::TooLarge)?;
    buf.get(4..end).ok_or(ParseError::Truncated)
}
```

Rules of thumb:

- Convert wire integers to `usize` with `usize::try_from` before using them as lengths or indices.
- Compute `start + len` with `checked_add`, then let `.get(start..end)` verify the bounds.
- Cap lengths against a protocol maximum *before* allocating (see the unbounded-input skill).

## Cast table

| Conversion | Use |
|---|---|
| Smaller unsigned to larger unsigned (`u8 -> u32`) | `From`/`Into` |
| Same-size signed to larger (`i32 -> i64`) | `From`/`Into` |
| Larger to smaller (`u64 -> u32`, `usize -> u16`) | `TryFrom`/`TryInto` |
| Signed to unsigned (`i64 -> u64`, `i32 -> usize`) | `TryFrom`/`TryInto` |
| Unsigned to signed of same or smaller width | `TryFrom`/`TryInto` |
| `usize -> u64` | `u64::try_from` (fails only on hypothetical >64-bit `usize`) or accept via `as` only with a comment |
| Float to int | `as` saturates since Rust 1.45 but truncates fractions and maps NaN to 0; validate range explicitly if exactness matters |

## Strings and char boundaries

- `s.len()` is bytes, not characters. A byte offset from input may land inside a multi-byte character.
- `s.get(range)` returns `None` if out of bounds or not on a char boundary; `&s[range]` panics.
- To truncate to at most `n` bytes safely, walk back: `(0..=n).rev().find(|&i| s.is_char_boundary(i))`.
- Prefer iterating `char_indices()` when positions are logical.

```rust
fn truncate_bytes(s: &str, max: usize) -> &str {
    if s.len() <= max {
        return s;
    }
    let end = (0..=max).rev().find(|&i| s.is_char_boundary(i)).unwrap_or(0);
    &s[..end] // end is a proven char boundary within bounds
}
```

## Boundary values for tests

- `0`, `1`, type `MAX`, type `MIN` (signed), `MAX - 1`.
- Length prefixes of `u32::MAX`, and `usize::MAX` offsets.
- Empty slices, one-element slices, slices one shorter than required.
- UTF-8 strings with multi-byte characters (`"é"`, `"€"`, emoji) cut at every byte index.
- Negative numbers arriving in signed fields that are later cast to unsigned.
