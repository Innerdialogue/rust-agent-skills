# Secret Wrapper Patterns

## Choosing a wrapper

| Need | Choice |
|---|---|
| Secret text (password, token) | `secrecy::SecretString` |
| Secret bytes or a fixed-size key | `secrecy::SecretBox<[u8]>` / `SecretBox<[u8; N]>` |
| Custom invariant or extra methods | Own newtype with `Zeroize` + `ZeroizeOnDrop` and manual `Debug` |
| Secret must be shared | `Arc<SecretBox<T>>`; share the wrapper, not the inner bytes |

Enable the crate features you need (for example serde support) explicitly in `Cargo.toml` rather than assuming defaults.

## Loading through serde

Deserialize configuration directly into the secret type so the plain value is not kept in an intermediate field.

```rust
use secrecy::SecretString;
use serde::Deserialize;

#[derive(Deserialize)]
struct Settings {
    listen: String,
    #[serde(rename = "db_password")]
    db_password: SecretString,
}
```

The deserializer may still hold a transient copy of the input buffer. Keep config input buffers short-lived and avoid logging the raw config text.

## Copy hygiene checklist

- [ ] Secret enters the process once (env, file, vault) and is moved into a wrapper immediately.
- [ ] Any temporary (`Vec<u8>` from base64 decoding, `String` read from a file) is wiped with `.zeroize()` after the move.
- [ ] No `Clone`, no `to_string()`, no `to_vec()` on exposed secrets unless unavoidable; if unavoidable, wipe the copy after use.
- [ ] Buffers that grow are preallocated to their final size, or the secret is written into a fixed-size array.
- [ ] Secrets are not stored in collections keyed or ordered by the secret value.
- [ ] Long-lived secrets are not placed in types that are frequently moved; moves copy bytes to new stack slots that are not wiped. Prefer holding them behind a `Box`.

## Wiping a temporary after decoding

```rust
use zeroize::Zeroize;

fn take_key(mut decoded: Vec<u8>) -> Vec<u8> {
    let key = decoded.clone();
    decoded.zeroize();
    key
}
```

Better: move `decoded` straight into the wrapper so no clone is needed.

## Review questions

1. Which types can reach a secret? List them.
2. Does each one redact `Debug`? Does any implement `Display`?
3. How many copies exist between load and use?
4. Where could the secret be formatted into a string (errors, logs, metrics labels)?
5. Is the secret compared with `==` anywhere, including tests that assert on values in failure messages?
