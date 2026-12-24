---
name: rust-auth-and-session-security
description: Implement secure authentication, password hashing, JWT validation, session cookies, and RBAC guards in Rust web services. Use when comparing secrets in constant time (subtle::ConstantTimeEq), hashing passwords with argon2id, validating JWTs (explicit alg, exp, nbf, aud, iss, kid rotation), setting HttpOnly/Secure/SameSite/__Host- cookies, or enforcing RBAC via Axum extractors and middleware.
---

# Rust Auth and Session Security

Build authentication and authorization boundaries that fail closed, resist timing and algorithm-confusion attacks, protect session cookies, and enforce permissions through types instead of ad-hoc checks.

**Core principle:** security checks must be **impossible to forget at the handler boundary** and **never trust untrusted metadata** (such as a JWT's `alg` header, a client-supplied role claim, or variable-time string equality).

## When to Use (and When Not To)

- **Use this skill** when implementing or auditing password hashing, API key / HMAC / webhook secret verification, JWT validation and key rotation, session cookie attributes, or Axum authentication/RBAC extractors.
- **Do not use this skill** for:
  - General Axum router layout or error envelopes unrelated to auth (use an Axum service design skill).
  - Outbound HTTP client retries or TLS setup (use an HTTP client resilience skill).

## Imperative Rules

1. **Compare secrets in constant time using `subtle::ConstantTimeEq`.** Never use `==` on API keys, session tokens, CSRF tokens, or HMAC signatures. Compare fixed-length digests (or fixed-length MAC outputs) so secret length is not leaked either.
2. **Hash passwords exclusively with `argon2` (`Argon2id`) and per-password random salts—inside `tokio::task::spawn_blocking`.** Never store plaintext passwords or hash them with SHA-256, SHA-512, MD5, or unsalted digests. Offloading to `spawn_blocking` prevents CPU-heavy hashing from stalling async runtime workers.
3. **Pin the JWT `Algorithm` server-side and validate `exp`, `nbf`, `iss`, and `aud` explicitly.** Never read `header.alg` from the untrusted token to choose verification mode, never allow `alg: none`, and resolve `kid` strictly against a server-side key allowlist.
4. **Lock down session cookies with `__Host-` prefix, `HttpOnly`, `Secure`, `Path=/`, and `SameSite=Lax` (or `Strict`).** Never store session tokens in `localStorage` when cookies are available, and never omit `HttpOnly` or `Secure`.
5. **Enforce authentication and RBAC via typed Axum extractors (`FromRequestParts`) or `.route_layer()`, never ad-hoc `if` checks inside handlers.** Handlers that require admin permissions should take `RequireAdmin` / `AuthenticatedUser` as a parameter so forgetting the check is a compile error.
6. **Prevent user enumeration on login and password-reset endpoints.** Return uniform generic errors (`"invalid credentials"`) and avoid observable timing gaps between unknown usernames and wrong passwords.

## Concrete Before / After Patterns

### 1. Constant-time secret comparison with `subtle`

**Before** — `==` short-circuits on the first mismatched byte, leaking timing information:

```rust
fn verify_api_key(provided: &str, expected: &str) -> bool {
    provided == expected // timing side-channel!
}
```

**After** — compare fixed-length SHA-256 digests using `subtle::ConstantTimeEq`:

```rust
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;

pub fn constant_time_eq_secret(provided: &[u8], expected: &[u8]) -> bool {
    let a = Sha256::digest(provided);
    let b = Sha256::digest(expected);
    bool::from(a.ct_eq(&b))
}
```

### 2. Password hashing with `argon2id` offloaded to `spawn_blocking`

**Before** — fast unsalted hash (crackable at billions/sec on GPUs) or running Argon2 directly on an async worker:

```rust
// BAD: SHA-256 is not a password hash!
let hash = format!("{:x}", Sha256::digest(password.as_bytes()));
```

**After** — `Argon2id` with per-password CSPRNG salt, executed on the blocking thread pool:

```rust
use argon2::{
    password_hash::{rand_core::OsRng, PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Algorithm, Argon2, Params, Version,
};

fn argon2id() -> Argon2<'static> {
    // OWASP floor: >= 19 MiB memory, 2 iterations, 1 lane (tune upward for your hardware)
    let params = Params::new(19 * 1024, 2, 1, None).expect("valid argon2 params");
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
}

pub async fn hash_password(password: String) -> Result<String, anyhow::Error> {
    tokio::task::spawn_blocking(move || {
        let salt = SaltString::generate(&mut OsRng);
        argon2id()
            .hash_password(password.as_bytes(), &salt)
            .map(|h| h.to_string())
            .map_err(|e| anyhow::anyhow!("password hashing failed: {e}"))
    })
    .await?
}

pub async fn verify_password(password: String, phc_hash: String) -> Result<bool, anyhow::Error> {
    tokio::task::spawn_blocking(move || {
        let parsed = PasswordHash::new(&phc_hash)
            .map_err(|e| anyhow::anyhow!("invalid stored password hash: {e}"))?;
        Ok(argon2id().verify_password(password.as_bytes(), &parsed).is_ok())
    })
    .await?
}
```

### 3. Hardened JWT validation with explicit `Algorithm`, `kid` allowlist, and required claims

**Before** — trusting token header `alg`, skipping `aud`/`iss`, or disabling expiry:

```rust
// BAD: algorithm confusion + accepts tokens minted for other audiences/issuers!
let header = jsonwebtoken::decode_header(token)?;
let validation = jsonwebtoken::Validation::new(header.alg);
let data = jsonwebtoken::decode::<Claims>(token, &key, &validation)?;
```

**After** — server-pinned `Algorithm`, strict `kid` lookup, and explicit `exp`/`nbf`/`iss`/`aud` enforcement:

```rust
use std::collections::HashMap;
use jsonwebtoken::{Algorithm, DecodingKey, Validation};
use serde::Deserialize;

#[derive(Debug, Deserialize)]
pub struct Claims {
    pub sub: String,
    pub iss: String,
    pub aud: String,
    pub exp: usize,
    pub nbf: usize,
    pub role: Role,
}

pub struct JwtVerifier {
    keys_by_kid: HashMap<String, DecodingKey>,
    validation: Validation,
}

impl JwtVerifier {
    pub fn new(
        keys_by_kid: HashMap<String, DecodingKey>,
        issuer: &str,
        audience: &str,
    ) -> Self {
        let mut validation = Validation::new(Algorithm::EdDSA);
        validation.validate_exp = true;
        validation.validate_nbf = true;
        validation.leeway = 30;
        validation.set_issuer(&[issuer]);
        validation.set_audience(&[audience]);
        validation.set_required_spec_claims(&["exp", "nbf", "sub", "iss", "aud"]);
        Self { keys_by_kid, validation }
    }

    pub fn verify(&self, token: &str) -> Result<Claims, jsonwebtoken::errors::Error> {
        let header = jsonwebtoken::decode_header(token)?;
        // Reject unexpected alg early (redundant with pinned Validation, defense-in-depth)
        if header.alg != Algorithm::EdDSA {
            return Err(jsonwebtoken::errors::ErrorKind::InvalidAlgorithm.into());
        }
        let kid = header
            .kid
            .as_deref()
            .ok_or(jsonwebtoken::errors::ErrorKind::InvalidToken)?;
        let key = self
            .keys_by_kid
            .get(kid)
            .ok_or(jsonwebtoken::errors::ErrorKind::InvalidKeyFormat)?;

        let data = jsonwebtoken::decode::<Claims>(token, key, &self.validation)?;
        Ok(data.claims)
    }
}
```

### 4. Hardened session cookie + typed RBAC Axum extractor

```rust
use axum_extra::extract::cookie::{Cookie, SameSite};

pub fn build_session_cookie(token: String) -> Cookie<'static> {
    // __Host- prefix enforces Secure, Path=/, and no Domain attribute in browsers
    Cookie::build(("__Host-session", token))
        .http_only(true)
        .secure(true)
        .same_site(SameSite::Lax)
        .path("/")
        .build()
}
```

Details on Argon2id tuning, timing-safe login, and JWT key rotation: [references/jwt-and-password-checklist.md](references/jwt-and-password-checklist.md).
Details on cookie security, CSRF boundaries, and typed Axum RBAC extractors: [references/cookies-and-rbac-extractors.md](references/cookies-and-rbac-extractors.md).

## Common Anti-Patterns

- **Comparing secrets or HMAC tags with `==`.** Vulnerable to byte-by-byte timing attacks.
- **Using `RS256`/`HS256` interchangeably by trusting `header.alg`.** Classic algorithm-confusion attack (signing with the server's public key as an HMAC secret).
- **Fetching JWKS from a `jku` or `x5u` URL inside an untrusted JWT header.** Enables SSRF and arbitrary key injection; always load keys from a pinned, trusted issuer configuration.
- **Logging raw `Authorization` headers, cookies, passwords, or JWTs.** Leaks live credentials into log aggregators.
- **Putting `#[derive(Debug)]` directly on structs holding passwords, tokens, or signing keys.** Wrap secrets in `secrecy::SecretString` or implement a custom redacted `Debug`.
- **Checking authorization only in frontend code or ad-hoc inside some handlers.** Missing a single check creates an IDOR or privilege-escalation bug; enforce ownership and roles in extractors and domain queries (`WHERE id = $1 AND owner_id = $2`).

## Stop Rules

Stop and ask the user before proceeding when:

- **Choosing between stateless JWTs and server-side revocable sessions:** JWTs cannot be revoked immediately before `exp` without a denylist/short TTL + refresh-token rotation; confirm revocation requirements before designing the session architecture.
- **Cross-subdomain SSO or cross-site cookie embedding is requested:** `__Host-` and `SameSite=Strict/Lax` intentionally block cross-subdomain/cross-site cookies; confirm the exact domain and CSRF mitigation plan before relaxing flags.
- **Multi-tenant authorization model is ambiguous:** confirm whether resource isolation is role-based (RBAC), tenant-scoped (`tenant_id` on every query), or fine-grained per-resource (ABAC/ReBAC) before wiring guards.

## Verification Checklist

- [ ] All secret, API key, CSRF, and HMAC comparisons use `subtle::ConstantTimeEq` on fixed-length inputs
- [ ] Passwords hashed with `argon2id` + random per-password salt inside `tokio::task::spawn_blocking`
- [ ] JWT validation pins `Algorithm` server-side, validates `exp`, `nbf`, `iss`, `aud`, and looks up `kid` in an explicit allowlist
- [ ] Session cookies use `__Host-`, `HttpOnly`, `Secure`, `Path=/`, and `SameSite=Lax` (or `Strict`)
- [ ] Auth and RBAC enforced via typed Axum `FromRequestParts` extractors or `.route_layer()` (fail-closed)
- [ ] Secret fields redacted in `Debug`/`tracing` output and never returned in API error responses
- [ ] Unit/integration tests verify expired tokens, wrong `aud`/`iss`, `alg: none`, missing auth (401), and insufficient role (403)
