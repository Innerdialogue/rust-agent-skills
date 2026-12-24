---
name: rust-cryptography-hygiene
description: Use this when Rust code encrypts, decrypts, signs, hashes passwords, derives keys, or generates tokens or nonces, or when a review finds unauthenticated modes (ECB/CBC), reused or predictable nonces, non-cryptographic RNGs (StdRng seeded from a number, SmallRng, rand::random for secrets), bare SHA-256 password hashes, or hand-written cryptographic primitives.
---

# Rust Cryptography Hygiene

Use vetted libraries, authenticated encryption, unique nonces, the operating system's CSPRNG, and memory-hard password hashing. Most cryptographic failures in application code are misuse of good primitives: nonce reuse, missing authentication, weak randomness, or a fast hash where a password hash is required.

## When to Use

- Implementing or reviewing encryption at rest or in transit at the application layer.
- Generating tokens, session IDs, salts, nonces, or keys.
- Storing or verifying passwords.
- Deriving keys from a master secret, shared secret, or key-exchange output.
- Seeing `aes`, `cbc`, `ecb`, `sha2` used for passwords, `rand::rngs::StdRng`, `SmallRng`, or home-made MAC/cipher code.

**When NOT to use:**

- TLS configuration of HTTP clients/servers, unless application-level crypto is also involved.
- Secret storage, redaction, and constant-time comparison of tokens; see the secrets skill.
- Designing new protocols or primitives. Escalate to a cryptographer.

## Rules

1. **Use vetted crates**: RustCrypto (`aes-gcm`, `chacha20poly1305`, `argon2`, `hkdf`, `sha2`, `hmac`, `ed25519-dalek`), `ring`, or `aws-lc-rs`. Pin versions and watch advisories.
2. **Use AEAD** (AES-GCM, ChaCha20-Poly1305, XChaCha20-Poly1305). Never use ECB, and never use CBC/CTR without a separate, verified MAC. AEAD gives confidentiality and integrity together.
3. **Never reuse a `(key, nonce)` pair.** Nonce reuse in GCM/ChaCha20-Poly1305 can reveal plaintext relationships and, for GCM, can compromise authentication.
4. **Choose a nonce strategy explicitly:**
   - 96-bit random nonces: fine for a limited number of messages per key; keep well under about 2^32 messages per key (birthday bound on random 96-bit values).
   - 192-bit random nonces (`XChaCha20Poly1305`, `Aes256Gcm` with large nonces is not standard; use XChaCha): collision probability is negligible for random generation at any practical volume.
   - Counter nonces: unique by construction, but require durable, never-rolled-back state and a single writer; dangerous across restarts, clones, or multiple processes.
5. **Bind context with associated data (AAD)**: include version, record ID, tenant, or purpose so ciphertext cannot be swapped between contexts.
6. **Generate randomness only from a CSPRNG** backed by the OS: `getrandom` (or `OsRng` / `SysRng`, depending on the `rand` version). Never use `StdRng::seed_from_u64`, `SmallRng`, time, counters, or process IDs for secrets.
7. **Hash passwords with Argon2id** (via `argon2` and the `password-hash` PHC string format) with a unique random salt per password. Never store passwords or use bare SHA-256/SHA-512/MD5.
8. **Derive keys with HKDF** (or the protocol's specified KDF) from high-entropy input. Do not use a password directly as an AEAD key, and do not use a bare hash as a KDF for low-entropy input.
9. **Verify MACs and tags with the library's verification** (constant time); return one generic error on failure and never release plaintext before verification succeeds. AEAD `decrypt` already does this.
10. **Never roll custom primitives**, padding schemes, "encryption" by XOR with a repeated key, or homemade KDFs.
11. **Plan for key rotation and limits**: include a key ID/version in ciphertext headers, and rotate keys before nonce or message limits are approached.

## Before / After

### Unauthenticated CBC to AEAD

```rust
// Before: AES-CBC without authentication; malleable, padding-oracle risk,
// and a fixed IV in this sketch.
// let ciphertext = cbc_encrypt(&key, &[0u8; 16], plaintext);

// After: AES-256-GCM with a fresh random nonce and context-binding AAD.
use aes_gcm::{
    aead::{Aead, Generate, KeyInit, Payload},
    Aes256Gcm, Nonce,
};

pub struct Sealed {
    pub nonce: [u8; 12],
    pub ciphertext: Vec<u8>,
}

pub fn seal(key: &[u8; 32], aad: &[u8], plaintext: &[u8]) -> Result<Sealed, aes_gcm::Error> {
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| aes_gcm::Error)?;
    let nonce = Nonce::generate(); // fresh random nonce from the OS CSPRNG
    let ciphertext = cipher.encrypt(&nonce, Payload { msg: plaintext, aad })?;
    Ok(Sealed { nonce: nonce.into(), ciphertext })
}

pub fn open(key: &[u8; 32], aad: &[u8], sealed: &Sealed) -> Result<Vec<u8>, aes_gcm::Error> {
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| aes_gcm::Error)?;
    let nonce = Nonce::try_from(&sealed.nonce[..]).map_err(|_| aes_gcm::Error)?;
    cipher.decrypt(&nonce, Payload { msg: &sealed.ciphertext, aad })
}
```

The nonce is not secret; store or transmit it alongside the ciphertext. The tag is appended to the ciphertext by the crate.

For high message volumes under one key, prefer `XChaCha20Poly1305` with a 24-byte random nonce:

```rust
use chacha20poly1305::{
    aead::{Aead, Generate, KeyInit},
    XChaCha20Poly1305, XNonce,
};

pub fn seal_xchacha(key: &[u8; 32], plaintext: &[u8]) -> (Vec<u8>, Vec<u8>) {
    let cipher = XChaCha20Poly1305::new_from_slice(key).expect("32-byte key");
    let nonce = XNonce::generate(); // 192-bit random nonce
    let ct = cipher.encrypt(&nonce, plaintext).expect("encryption failure");
    (nonce.to_vec(), ct)
}
```

### Weak randomness to CSPRNG

```rust
// Before: predictable seed; output can be reproduced by anyone who guesses the time.
// let mut rng = StdRng::seed_from_u64(now_seconds());
// let token: u64 = rng.gen();

// getrandom 0.3+/0.4: getrandom::fill. Older 0.2: getrandom::getrandom.
// rand 0.8 exposed OsRng; rand 0.9+ exposes the OS source as SysRng.
pub fn new_token() -> [u8; 32] {
    let mut t = [0u8; 32];
    getrandom::fill(&mut t).expect("OS CSPRNG unavailable");
    t
}
```

If the OS random source fails, abort the operation; never fall back to a weaker generator.

### Password hashing

```rust
use argon2::{
    Argon2,
    password_hash::{PasswordHasher, PasswordVerifier, phc::PasswordHash},
};

pub fn hash_password(password: &[u8]) -> Result<String, argon2::password_hash::Error> {
    // Argon2::default() is Argon2id and generates a fresh random salt internally.
    // Store the returned PHC string, which embeds algorithm, params, and salt.
    Ok(Argon2::default().hash_password(password)?.to_string())
}

pub fn verify_password(password: &[u8], stored: &str) -> bool {
    match PasswordHash::new(stored) {
        Ok(parsed) => Argon2::default().verify_password(password, &parsed).is_ok(),
        Err(_) => false,
    }
}
```

(Older `argon2` 0.5 APIs took an explicit `SaltString`; check the version in `Cargo.lock`.)

Tune memory, iteration, and parallelism parameters to the deployment and current guidance; Argon2 is deliberately expensive, so run it off async worker threads.

### Key derivation with HKDF

```rust
use hkdf::Hkdf;
use sha2::Sha256;

pub fn derive_key(shared_secret: &[u8], salt: &[u8], context: &[u8]) -> [u8; 32] {
    let hk = Hkdf::<Sha256>::new(Some(salt), shared_secret);
    let mut okm = [0u8; 32];
    hk.expand(context, &mut okm).expect("32 bytes is a valid HKDF length");
    okm
}
```

Use distinct `context` (info) strings for different purposes (for example encryption key vs MAC key) so derived keys are independent.

## Anti-patterns

- AES-ECB, or CBC with a fixed or predictable IV and no MAC.
- A constant nonce, a zero nonce, or a nonce derived from a timestamp with low resolution.
- Random 96-bit nonces under one key for billions of messages.
- Counter nonces kept only in memory and reset on restart.
- `SmallRng`, `StdRng::seed_from_u64`, or `thread_rng` seeded from time for tokens or keys.
- `sha256(password)` or `sha256(password + salt)` for password storage.
- Using a password or a short PIN directly as an AES key.
- Reusing one key for both encryption and authentication in an ad-hoc construction.
- Decrypting and using plaintext before checking the tag, or returning different errors for "bad padding" and "bad MAC".
- Implementing AES, ChaCha, or a MAC by hand "for learning" in production code.

## Stop Rules

- **Stop and ask** before designing a protocol, key hierarchy, or multi-party scheme; use a standard protocol or library (for example TLS, Noise, age) instead.
- **Stop and ask** before changing algorithms, nonce schemes, or stored ciphertext formats; it affects stored data and interoperability.
- **Do not** implement primitives yourself, even if tests pass against known vectors.
- **Do not** disable authentication or certificate/tag verification to "make it work".
- **Do not** log keys, nonces-with-keys, passwords, or plaintext secrets.
- **Stop** when AEAD is used, nonces are unique by a stated strategy, randomness is OS-backed, passwords use Argon2id, derived keys use a KDF, and dependencies are vetted and current.

## References

- [references/aead-and-nonce-rules.md](references/aead-and-nonce-rules.md): nonce strategies and limits, AAD, ciphertext framing, misuse checklist.
- [references/crate-selection-matrix.md](references/crate-selection-matrix.md): which vetted crate fits which job, RNG rules, password and KDF choices.
