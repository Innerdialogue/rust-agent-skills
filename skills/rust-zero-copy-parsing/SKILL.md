---
name: rust-zero-copy-parsing
description: Parse and pass data in Rust by borrowing slices instead of copying. Use when parsers, deserializers, protocol handlers, or tokenizers allocate owned Strings/Vecs for data that could be &[u8] or &str views into the input; when serde deserialization should borrow with #[serde(borrow)] or Cow<'de, str>; when bytes::Bytes or BytesMut slicing can share buffers across async tasks; or when borrowed outputs cause lifetime problems and the code should own instead.
---

# Rust Zero-Copy Parsing

## Overview

Zero-copy parsing returns views (`&str`, `&[u8]`, `Bytes`) into the input buffer instead of allocating and copying each field. It removes allocations and memory traffic, but ties the output's lifetime to the input, or to a shared buffer. The right question is not "can this borrow?" but "does borrowing here pay for the lifetime and ownership constraints it introduces?"

## When to Use

- A parser, decoder, tokenizer, or protocol handler allocates one `String`/`Vec<u8>` per field or token, and profiles show those allocations matter.
- Deserialized serde types own every string although the data is read and dropped within the input's lifetime.
- Network or async code copies the same received buffer repeatedly to hand pieces to different tasks.
- Large inputs where only a few fields are inspected (early rejection, routing, filtering).

**When NOT to use:**

- Parsed values must outlive the input buffer (stored in caches, sent to other threads with independent lifetimes, persisted).
- Most strings are transformed (unescaped, decoded, normalized, case-folded): the transform allocates anyway.
- Input is small or the path is cold. The lifetime complexity is not worth it.
- The borrowed API would leak into a public interface whose users need owned data.

## Workflow

1. **Measure** allocations and copies on the parse path in `--release`.
2. **Map ownership**: who owns the input buffer, and how long must each parsed value live?
3. **Borrow internally first**: change private helpers to return `&str`/`&[u8]` tied to the input.
4. **Use serde borrowing** where the format allows it (`#[serde(borrow)]`, `Cow<'de, str>`).
5. **Use `Bytes`** when slices must be shared or outlive a stack frame across async boundaries.
6. **Own at the boundary**: convert to owned data where values are stored long-term.
7. **Re-measure** and run correctness tests, including inputs with escapes, invalid UTF-8, and empty fields.

## Rules

### 1. Return slices of the input

```rust
// Before: one allocation per line and per field.
fn parse_line(line: &str) -> (String, String) {
    let (k, v) = line.split_once('=').unwrap_or((line, ""));
    (k.trim().to_string(), v.trim().to_string())
}

// After: views into `line`.
fn parse_line(line: &str) -> (&str, &str) {
    let (k, v) = line.split_once('=').unwrap_or((line, ""));
    (k.trim(), v.trim())
}
```

- Prefer iterator APIs that already yield borrows: `split`, `split_once`, `lines`, `strip_prefix`, `trim`.
- On bytes, split with `memchr`-style searches or `split`; validate UTF-8 once per field with `std::str::from_utf8` only when text is needed.
- Keep the input alive: a struct holding borrows is declared `struct Header<'a> { name: &'a str }`.

### 2. Borrow with serde when the format allows

```rust
use serde::Deserialize;
use std::borrow::Cow;

#[derive(Deserialize)]
struct Event<'a> {
    #[serde(borrow)]
    id: &'a str,             // fails if the JSON string contains escapes
    #[serde(borrow)]
    name: Cow<'a, str>,      // borrows when possible, allocates when escaped
    count: u32,
}
```

- `#[serde(borrow)]` is required for `&'a str` and `&'a [u8]` fields. A `Cow<'a, str>` field also needs it to actually borrow: without the attribute, `Cow` silently deserializes as an owned `String` every time.
- In JSON, a string containing escape sequences (`\"`, `\n`, `\u00e9`) does not exist as a contiguous decoded slice of the input, so deserializing it into `&str` returns an error. Use `Cow<'de, str>` if escaped input is possible.
- Borrowing from `serde_json::from_str`/`from_slice` works because the whole input is in memory. `serde_json::from_reader` streams and generally cannot hand out borrows into the input.
- Formats that decode or decompress on the fly cannot yield borrowed strings.

Details: [references/serde-zero-copy.md](references/serde-zero-copy.md).

### 3. Share buffers across async boundaries with `bytes::Bytes`

```rust
use bytes::Bytes;

// Before: each frame copies its payload.
fn split_frames_owned(buf: &[u8], lens: &[usize]) -> Vec<Vec<u8>> {
    let mut out = Vec::new();
    let mut rest = buf;
    for &n in lens {
        out.push(rest[..n].to_vec());
        rest = &rest[n..];
    }
    out
}

// After: frames are ref-counted views into one shared allocation.
fn split_frames(buf: Bytes, lens: &[usize]) -> Vec<Bytes> {
    let mut out = Vec::with_capacity(lens.len());
    let mut rest = buf;
    for &n in lens {
        out.push(rest.split_to(n));
    }
    out
}
```

- `Bytes` is a cheaply clonable, reference-counted, immutable byte buffer. `slice`, `slice_ref`, and `split_to` produce views without copying.
- `BytesMut` is the mutable counterpart for building or receiving data; `freeze()` converts it into `Bytes`.
- A tiny slice keeps the *whole* backing allocation alive. If you keep a few bytes from a large buffer for a long time, copy those bytes (`Bytes::copy_from_slice`) so the large buffer can be freed.

Details: [references/lifetime-and-bytes-patterns.md](references/lifetime-and-bytes-patterns.md).

### 4. Keep lifetimes from spreading

- Borrowed outputs put a lifetime on every type that holds them. Keep borrowed types at the parsing layer.
- Convert to owned at storage boundaries: `.to_owned()`, `.into_owned()`, or a `into_owned(self)` method on the borrowed struct.
- Prefer passing the input buffer and parsed indices (`(start, end)` ranges) to avoid lifetime parameters in stored data; resolve ranges to slices when reading.

```rust
#[derive(Clone, Copy)]
struct Span { start: u32, end: u32 }

impl Span {
    fn of<'a>(&self, input: &'a str) -> &'a str {
        &input[self.start as usize..self.end as usize]
    }
}
```

Spans are plain `Copy` data with no lifetime, can be stored anywhere, and stay valid as long as they are resolved against the same input.

## Anti-patterns

- **`.to_string()` / `.to_vec()` on every token** when the consumer only reads it.
- **`&'de str` for JSON fields that may contain escapes**, causing deserialization errors on valid input.
- **Storing borrowed parse results in a cache** and then trying to keep the input buffers alive forever.
- **Self-referential structs** (a struct owning a `String` and a `&str` into it). Safe Rust cannot express this; do not reach for `unsafe` or `transmute` lifetimes. Use spans/indices, or owned data.
- **Holding small `Bytes` slices of huge buffers** indefinitely, pinning memory.
- **Validating UTF-8 repeatedly** on the same bytes in each accessor.
- **Making public APIs generic over lifetimes** only to save a copy on a cold path.

## Stop Rules

- **Stop and own** when values must outlive the input, cross threads with independent lifetimes, or be mutated.
- **Stop** when most fields are transformed anyway; zero-copy saves nothing if decoding allocates.
- **Do not introduce `unsafe` self-referential structs** or lifetime transmutes to make borrowed data storable.
- **Do not change public API signatures** from owned to borrowed without approval; it is a breaking change for callers.
- **Do not skip correctness tests** for escaped strings, non-UTF-8 bytes, empty input, and truncated frames.
- **Revert** if allocation counts do not meaningfully drop or the added lifetime complexity spreads beyond the parsing layer.

## References

- [references/serde-zero-copy.md](references/serde-zero-copy.md): serde borrowing rules, escapes, `Cow`, owned conversion, and format caveats.
- [references/lifetime-and-bytes-patterns.md](references/lifetime-and-bytes-patterns.md): lifetime ergonomics, spans instead of references, `Bytes`/`BytesMut` usage and retention pitfalls.
