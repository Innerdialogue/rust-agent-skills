# Bounded Parsing Patterns

## Checklist for any decoder

- [ ] Maximum total input bytes.
- [ ] Maximum declared length per field/frame, checked before allocation.
- [ ] Maximum element counts (items, entries, members).
- [ ] Maximum nesting depth.
- [ ] Maximum decompressed bytes and expansion ratio where relevant.
- [ ] Maximum work per request (for example iterations, regex program size).
- [ ] Errors are returned, not panics; limits are tested at boundary values.

## Bounded read helpers

```rust
use std::io::{self, Read};

/// Read the whole reader but fail if it exceeds `limit` bytes.
pub fn read_all_limited<R: Read>(r: R, limit: u64) -> io::Result<Vec<u8>> {
    let mut out = Vec::new();
    r.take(limit.saturating_add(1)).read_to_end(&mut out)?;
    if out.len() as u64 > limit {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "input too large"));
    }
    Ok(out)
}
```

`Read::take(n)` yields at most `n` bytes and then reports EOF, so it cannot distinguish "stream ended" from "limit reached" by itself; reading `limit + 1` and checking the length does.

## Length-prefixed fields

```rust
pub fn take_field<'a>(buf: &mut &'a [u8], max: usize) -> Result<&'a [u8], &'static str> {
    let (len_bytes, rest) = buf.split_at_checked(2).ok_or("truncated")?;
    let len = usize::from(u16::from_be_bytes([len_bytes[0], len_bytes[1]]));
    if len > max {
        return Err("field too long");
    }
    let (field, tail) = rest.split_at_checked(len).ok_or("truncated")?;
    *buf = tail;
    Ok(field)
}
```

`split_at_checked` returns `Option` instead of panicking, which keeps malformed input on the error path.

## Capacity versus length

- `Vec::with_capacity(n)` allocates for `n` elements even if nothing is ever read. An attacker who declares a huge `n` and disconnects still costs memory per connection.
- Prefer `with_capacity(declared.min(SMALL))` plus growth on demand, or read into a fixed buffer.
- Watch multiplication: `count * element_size` can overflow; use `checked_mul`.
- Beware of `HashMap::with_capacity` and similar reservations from untrusted counts.

## Decompression

| Format / source | Risk | Mitigation |
|---|---|---|
| gzip/zlib/zstd streams | Small input expands to gigabytes | Wrap decoder with `take(limit + 1)` on the *output* side |
| Zip/tar archives | Many members, nested archives, declared sizes | Limit members, per-member and total output, nesting; stream each member through a limited reader |
| Compressed HTTP bodies | Request body small, decoded body huge | Limit decoded size, not just wire size |
| Images | Small file, huge pixel buffer | Check dimensions before decoding; cap pixels |

Also consider a ratio limit (output / input) for formats where legitimate ratios are known, as a secondary check.

## Depth limiting for deserializers

- Keep an explicit `depth: usize` parameter or field; increment on entering a container, decrement on leaving.
- Count depth for every recursive production: arrays, objects, groups, unary operators.
- Choose limits from legitimate data (typical depth plus margin), often 32 to 128.
- For `serde` visitors that recurse into nested user types, enforce the limit inside the visitor.
- Post-parse traversals and destructors recurse too; use explicit stacks for untrusted trees.

## Regex and pattern engines

- `regex` and `regex-automata` guarantee linear-time matching; backtracking engines can take exponential time on crafted patterns or inputs.
- `RegexBuilder::size_limit` bounds compiled program size; `dfa_size_limit` bounds the lazy DFA cache; `nest_limit` bounds pattern nesting.
- Cap pattern length before compiling.
- Cache compiled regexes instead of recompiling per request, but bound the cache size.
- Apply the same thinking to glob, JSONPath, XPath, or template engines that accept user expressions: bound input size, depth, and evaluation steps.
