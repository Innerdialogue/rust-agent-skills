# Lifetime and `bytes` Patterns

Ergonomic ways to keep zero-copy views valid without self-referential structs, and how to use `bytes::Bytes`/`BytesMut` safely with respect to memory retention.

## Who owns the input?

| Situation | Recommended approach |
|---|---|
| Parsed data used immediately, inside the function that owns the input | Borrow `&str`/`&[u8]` |
| Parsed data returned to a caller that still owns the input | Return borrowed structs with the input's lifetime |
| Parsed data stored beyond the input's lifetime | Own it, or store the input alongside spans |
| Pieces of a received buffer handed to several async tasks | `Bytes` slices |
| Small piece kept long after a large buffer is otherwise unused | Copy the small piece |

## Self-referential pitfall

This cannot be expressed in safe Rust:

```rust
// Does not compile: `name` would borrow from `raw` in the same struct,
// and moving the struct would invalidate the reference.
struct Parsed {
    raw: String,
    name: &str,
}
```

Do not work around it with `unsafe`, raw pointers, or lifetime extension via `transmute`. Use one of these instead.

### Option 1: spans (indices)

```rust
#[derive(Clone, Copy, Debug)]
pub struct Span { start: u32, end: u32 }

pub struct Document {
    src: String,
    title: Span,
}

impl Document {
    pub fn title(&self) -> &str {
        &self.src[self.title.start as usize..self.title.end as usize]
    }
}
```

The struct owns its input and is freely movable. Accessors re-slice on demand. Ensure span boundaries fall on UTF-8 character boundaries; compute spans from `&str` operations that already respect them.

### Option 2: parse borrowed, then own what you keep

```rust
struct RecordRef<'a> { key: &'a str, value: &'a str }
struct Record { key: String, value: String }

impl RecordRef<'_> {
    fn to_owned_record(&self) -> Record {
        Record { key: self.key.to_owned(), value: self.value.to_owned() }
    }
}
```

### Option 3: shared buffer with `Bytes`

```rust
use bytes::Bytes;

#[derive(Clone)]
struct Record {
    buf: Bytes,     // keeps the backing allocation alive
    key: (u32, u32),
}

impl Record {
    fn key(&self) -> &[u8] {
        &self.buf[self.key.0 as usize..self.key.1 as usize]
    }
}
```

Because `Bytes` is reference-counted and owns its allocation, the record is `'static` and can move across tasks and threads.

## `Bytes` and `BytesMut` essentials

- `Bytes::from(vec)` / `Bytes::from(string)` takes ownership without copying the bytes.
- `clone()` increments a reference count; it does not copy data.
- `slice(range)` returns a view; `slice_ref(&subslice)` returns a view of a subslice previously obtained from the same `Bytes`.
- `split_to(n)` / `split_off(n)` divide a buffer into two views.
- `BytesMut::with_capacity(n)` for building; `freeze()` turns it into immutable `Bytes`.
- `BytesMut` implements `BufMut`; `Bytes` implements `Buf`.

## Retention pitfall

A `Bytes` slice keeps its entire backing allocation alive until the last view is dropped. A 16-byte header sliced from a 16 MiB buffer and stored in a long-lived map keeps 16 MiB alive.

Mitigations:

- Copy small, long-lived pieces: `Bytes::copy_from_slice(header)`.
- Drop views promptly; avoid storing slices in caches.
- Split large reads into reasonably sized buffers when small fragments are retained.

## Lifetime ergonomics tips

- Put the lifetime on the parser's output types, not on the parser's configuration or long-lived state.
- Use `'_` in impl headers and return types where elision applies, to reduce noise.
- Avoid returning borrowed data from `async` functions that also hold locks or guards across `.await`; copy or convert to `Bytes` first.
- If a borrowed API forces callers to restructure ownership, that is a signal to own at that boundary.

## Checklist

- [ ] Input ownership and required lifetime of each parsed value documented
- [ ] No self-referential structs; spans or `Bytes` used where data must be stored
- [ ] Small retained slices of large buffers copied
- [ ] UTF-8 boundaries respected when slicing strings
- [ ] Tests cover empty, truncated, and non-UTF-8 inputs
