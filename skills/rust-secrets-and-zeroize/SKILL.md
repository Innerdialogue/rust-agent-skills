---
name: rust-secrets-and-zeroize
description: Use this when Rust code stores, passes, compares, loads, or logs keys, tokens, passwords, or other secrets, or when a review finds secrets in plain String/Vec fields, derived Debug output, log lines, error messages, hardcoded literals, or variable-time equality checks.
---

# Rust Secrets and Zeroize

Keep secret material inside types that wipe their memory on drop, never print it, compare it in constant time, and load it from runtime configuration instead of source code. The goal is to shrink the number of copies and the number of places a secret can leak (logs, panics, core dumps, swap, freed heap), not to claim that memory can be made perfectly secret in a garbage-free language with an optimizer.

## When to Use

- Code holds API keys, database passwords, signing keys, session tokens, webhook secrets, or private key bytes.
- A struct with secrets derives `Debug` or `Clone`, or is printed with `{:?}` / `{}`.
- Secrets appear in `tracing`/`log` fields, `anyhow`/`thiserror` messages, or panic output.
- Secret strings are compared with `==`.
- Credentials are string literals in source, tests committed to the repo, or defaults in config structs.
- Secrets are assembled with `format!`, `push_str`, or `extend` that may reallocate.

**When NOT to use:**

- Data that is merely personal or sensitive but not a credential (use redaction and access-control practices; zeroizing helps but is secondary).
- General authentication flow design (password hashing, JWT, cookies): that belongs to an auth skill. This skill is about handling the secret bytes themselves.
- Public identifiers such as key IDs, usernames, or non-secret fingerprints.

## Rules

1. **Wrap every secret in a dedicated type.** Prefer `secrecy::SecretBox<T>` / `secrecy::SecretString` (which redact debug output and zeroize on drop). If you write your own wrapper, derive `zeroize::ZeroizeOnDrop` and hand-write `Debug`.
2. **Never derive `Debug` or `Display` on a type that contains a secret.** Implement `Debug` manually and print a fixed placeholder such as `"[REDACTED]"`. Do not print a prefix, suffix, or length.
3. **Do not derive or expose `Clone` on secrets without a reason.** Every clone is another copy to track and wipe. Pass `&SecretString` instead.
4. **Expose the inner value only at the point of use** (`expose_secret()`), and keep the borrow short. Do not convert a secret back into a plain `String` for convenience.
5. **Compare secrets with `subtle::ConstantTimeEq`**, never `==`, `starts_with`, or `HashMap` lookup keyed by the secret.
6. **Never log secrets.** Do not put them in `tracing` fields, span attributes, `Debug` dumps of requests/configs, or error messages. Log an identifier (key ID, user ID) instead.
7. **Build secrets without reallocation.** Reallocation copies bytes into a new buffer and frees the old one without wiping it. Preallocate exact capacity, or construct the secret directly into its final buffer.
8. **Load secrets at runtime** from environment variables, mounted files, or a secret manager. Never hardcode them, and never commit them in tests; generate test secrets or read them from the test environment.
9. **Wipe intermediate buffers** you had to use (decoded bytes, file contents) with `zeroize()` once copied into the wrapper.
10. **Treat zeroization as best effort.** Copies made earlier by the deserializer, the OS, or the allocator may remain. Minimize copies rather than relying on wiping.

## Before / After

### Storing a secret

```rust
// Before: plain String, derived Debug and Clone, compared with ==.
#[derive(Debug, Clone)]
struct PlainDbConfig {
    host: String,
    password: String,
}

// After: secret wrapper, redacted Debug, no Clone.
use secrecy::{ExposeSecret, SecretString};
use std::fmt;

struct DbConfig {
    host: String,
    password: SecretString,
}

impl fmt::Debug for DbConfig {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("DbConfig")
            .field("host", &self.host)
            .field("password", &"[REDACTED]")
            .finish()
    }
}

fn connect(cfg: &DbConfig) {
    // Expose only where the secret is actually consumed.
    let _pw: &str = cfg.password.expose_secret();
}
```

`SecretString` already implements a redacted `Debug`, so a derived `Debug` on `DbConfig` would also be safe if every secret field is a `secrecy` type. Write `Debug` by hand as soon as any secret field is a plain type.

### A hand-rolled wrapper with zeroize

```rust
use zeroize::{Zeroize, ZeroizeOnDrop};

#[derive(Zeroize, ZeroizeOnDrop)]
struct ApiKey(Vec<u8>);

impl std::fmt::Debug for ApiKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("ApiKey([REDACTED])")
    }
}
```

`ZeroizeOnDrop` implements `Drop` for you; do not also implement `Drop` manually.

### Constant-time comparison

```rust
use subtle::ConstantTimeEq;

// Before: == returns early on the first differing byte.
fn token_ok_bad(given: &[u8], expected: &[u8]) -> bool {
    given == expected
}

// After: compares all bytes; length mismatch still returns early,
// so compare fixed-length values (for example MACs or hashes of tokens).
fn token_ok(given: &[u8], expected: &[u8]) -> bool {
    given.len() == expected.len() && bool::from(given.ct_eq(expected))
}
```

The `len()` check leaks only the length, which is usually public for tokens of fixed format. For variable-length secrets, compare digests of both sides so the compared buffers always have equal length.

### Building a secret without reallocation

```rust
// Before: format! allocates, may grow, and the temporary is dropped unwiped.
fn basic_auth_bad(user: &str, pass: &str) -> String {
    format!("{user}:{pass}")
}

// After: allocate the exact size once and wrap immediately.
use secrecy::SecretString;

fn basic_auth(user: &str, pass: &str) -> SecretString {
    let mut buf = String::with_capacity(user.len() + 1 + pass.len());
    buf.push_str(user);
    buf.push(':');
    buf.push_str(pass);
    SecretString::from(buf)
}
```

### Loading from the environment

```rust
use secrecy::SecretString;

fn load_api_key() -> Result<SecretString, std::env::VarError> {
    // Before: const API_KEY: &str = "sk_live_...";  // hardcoded
    let raw = std::env::var("SERVICE_API_KEY")?;
    Ok(SecretString::from(raw))
}
```

## Logging and Errors

- `tracing::info!(?config)` prints `Debug`; make sure every secret-bearing type in the dump is redacted.
- `#[instrument]` records function arguments by default. Use `skip(password)` or `skip_all` and add only non-secret fields.
- Error types should carry context ("invalid API key for client X"), never the value that failed.
- Panic messages and `unwrap` output can include `Debug` of values; do not `unwrap` on values that contain secrets.

More detail: [references/logging-and-constant-time.md](references/logging-and-constant-time.md).

## Anti-patterns

- `#[derive(Debug, Clone)]` on a config or request struct that holds a token.
- `tracing::debug!("auth header: {}", header)` or logging the whole request.
- `if provided_key == stored_key`.
- Returning `String` from a getter for a secret.
- Storing secrets in `Arc<String>` shared widely across tasks.
- `format!("{prefix}{secret}")` inside a loop.
- Reading a `.env` file into the repo or committing real keys in fixtures.
- Assuming `zeroize` erases copies in registers, OS buffers, or swapped pages.

## Stop Rules

- **Stop and ask** before changing a public type's fields or trait impls (removing `Clone`, changing `Debug`) in a library; it can be a breaking API change.
- **Stop and ask** before adding `mlock`/memory-locking or custom allocators; they need platform review and privileges.
- **Do not** invent encryption for secrets at rest in config; use the platform's secret manager or the cryptography skill.
- **Do not** claim a secret is "fully erased" from memory. Say it is wiped on drop on a best-effort basis.
- **Stop** when every secret is wrapped, redacted in `Debug`, absent from logs and errors, compared in constant time, and loaded at runtime.

## References

- [references/secret-wrapper-patterns.md](references/secret-wrapper-patterns.md): wrapper designs, serde loading, reallocation and copy hygiene.
- [references/logging-and-constant-time.md](references/logging-and-constant-time.md): logging/error redaction checklist and constant-time comparison rules.
