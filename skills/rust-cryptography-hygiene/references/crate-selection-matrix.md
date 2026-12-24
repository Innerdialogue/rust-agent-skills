# Crate Selection Matrix

## By job

| Job | Good choices | Avoid |
|---|---|---|
| Authenticated encryption | `aes-gcm`, `chacha20poly1305` (incl. XChaCha20-Poly1305), `ring::aead`, `aws-lc-rs::aead` | `aes` + `cbc` without MAC, ECB, XOR schemes |
| General-purpose file/stream encryption | High-level libraries built on AEAD (chunked/STREAM constructions) | Encrypting a large file as one message without chunk authentication |
| Password hashing | `argon2` (Argon2id) | `sha2`, `md-5`, plain `blake3` for passwords |
| Key derivation from strong secrets | `hkdf` | Bare hash of secret + context without domain separation |
| Key derivation from passwords (for encryption keys) | `argon2` | HKDF directly on a password |
| Hashing / integrity | `sha2`, `blake3` (non-keyed integrity), `blake2` | `md-5`, `sha1` for security |
| Message authentication | `hmac`, AEAD tags | Custom "hash(key || msg)" |
| Signatures | `ed25519-dalek`, `ring`, `aws-lc-rs` | Hand-rolled signature code |
| Secure random | `getrandom`, `rand` OS-backed RNG (`OsRng` / `SysRng`) | `SmallRng`, seeded `StdRng`, time-based seeds |

Crate APIs change across major versions (for example random-number trait paths and AEAD constructors). Check the version in `Cargo.lock` and its docs before copying snippets.

## Library families

- **RustCrypto**: many small pure-Rust crates; portable, easy to audit individually; some primitives may not be constant time on all targets, so read each crate's notes.
- **ring**: focused set of primitives with assembly-optimised code; opinionated API.
- **aws-lc-rs**: bindings to a C library; broad algorithm coverage and hardware acceleration; needs a C toolchain.

Pick one family per concern where possible to reduce dependency sprawl, and track security advisories.

## Randomness rules

1. Secrets (keys, tokens, salts, nonces) come from `getrandom` or the OS-backed `rand` RNG only.
2. `StdRng` from `rand` is a CSPRNG only if seeded from a CSPRNG; never seed it from a small or guessable value.
3. `SmallRng` and similar fast generators are for simulations and tests, not secrets.
4. Handle RNG failure: if the OS source fails, abort the operation rather than falling back to weaker randomness.
5. Session tokens: at least 128 bits of CSPRNG output.

```rust
fn fill_secret(buf: &mut [u8]) -> Result<(), getrandom::Error> {
    getrandom::fill(buf) // getrandom 0.2 named this function `getrandom`
}
```

## Password storage

- Use Argon2id with a unique random salt per password.
- Store the PHC string, which includes algorithm, version, parameters, and salt.
- Choose parameters based on current guidance and measured latency on production hardware; raise them over time and rehash on login when parameters are outdated.
- Optionally add a server-side pepper stored separately from the database.
- Run hashing in a blocking thread pool in async servers.

## KDF usage

- HKDF-Extract then HKDF-Expand: salt should be non-secret; `info` separates purposes.
- Derive separate keys for encryption and other uses rather than reusing one key.
- Never truncate a password hash ad hoc to form a key without a defined KDF.
