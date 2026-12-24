# Serde Zero-Copy Deserialization

How to borrow from input during serde deserialization, what breaks borrowing, and how to convert to owned data at boundaries.

## Borrowing field types

| Field type | Behaviour |
|---|---|
| `String` | Always allocates and copies (after unescaping) |
| `&'a str` with `#[serde(borrow)]` | Borrows from input; errors if the value is not a contiguous decoded slice (for example, escaped JSON strings) |
| `Cow<'a, str>` with `#[serde(borrow)]` | Borrows when possible; allocates an owned `String` when decoding is required |
| `&'a [u8]` with `#[serde(borrow)]` | Borrows byte strings from formats that support them |
| `Vec<u8>` | Owned copy |

`#[serde(borrow)]` can name lifetimes: `#[serde(borrow = "'a + 'b")]` when a field borrows more than one input lifetime.

## Escapes in JSON

JSON strings may contain escapes. The decoded text for `"caf\u00e9"` is not present verbatim in the input bytes, so a deserializer cannot return a `&str` pointing into the input.

```rust
use serde::Deserialize;

#[derive(Debug, Deserialize)]
struct Borrowed<'a> {
    #[serde(borrow)]
    name: &'a str,
}

// from_str(r#"{"name":"plain"}"#)      -> Ok, borrows
// from_str(r#"{"name":"caf\u00e9"}"#) -> Err: cannot borrow escaped string
```

If any producer can emit escapes, use `Cow`:

```rust
use serde::Deserialize;
use std::borrow::Cow;

#[derive(Debug, Deserialize)]
struct Flexible<'a> {
    #[serde(borrow)]
    name: Cow<'a, str>,
}
```

Test both unescaped and escaped inputs; a borrowed-only type can pass tests on ASCII fixtures and fail in production on escaped Unicode.

## Input source matters

- `serde_json::from_str` and `from_slice`: the full input is in memory, so borrowing works.
- `serde_json::from_reader`: input is read incrementally into internal buffers that are reused, so borrows into the original input are not available.
- Formats that transform data while reading (decompression, decryption, some binary encodings with inline decoding) cannot provide borrowed strings.

## Nested borrowed data

Lifetimes propagate through containers:

```rust
use serde::Deserialize;
use std::borrow::Cow;

#[derive(Deserialize)]
struct Batch<'a> {
    #[serde(borrow)]
    items: Vec<Item<'a>>,
}

#[derive(Deserialize)]
struct Item<'a> {
    #[serde(borrow)]
    key: &'a str,
    #[serde(borrow)]
    value: Cow<'a, str>,
}
```

The `Vec` itself is still allocated; zero-copy refers to the element contents, not the container.

## Converting to owned at a boundary

```rust
struct ItemOwned {
    key: String,
    value: String,
}

impl<'a> Item<'a> {
    fn into_owned(self) -> ItemOwned {
        ItemOwned { key: self.key.to_owned(), value: self.value.into_owned() }
    }
}
```

Pattern: parse borrowed, filter or route using borrows, then convert only the items you keep to owned form. Rejected items never allocate.

## Checklist

- [ ] Input is fully buffered in memory for the duration of deserialization
- [ ] Every `&str`/`&[u8]`/`Cow` field considered for `#[serde(borrow)]`
- [ ] Escaped input tested; `Cow` used where escapes are possible
- [ ] Borrowed types do not escape into long-lived storage without conversion
- [ ] Allocation counts compared against the owned baseline
