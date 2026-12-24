# JWT Hardening & Password Security Checklist

## 1. `argon2id` Configuration & Login Hygiene

- **Algorithm:** Always `Algorithm::Argon2id`, `Version::V0x13`.
- **Parameters:** Meet or exceed OWASP minimums (e.g., `m_cost >= 19 MiB`, `t_cost >= 2`, `p_cost = 1`, or `46 MiB / t=1`). Benchmark on your production CPU so each verification takes roughly `50–250ms`.
- **Async safety:** Always run `hash_password` and `verify_password` inside `tokio::task::spawn_blocking` (and bound concurrency with a semaphore if login endpoints can be flooded, preventing CPU exhaustion).
- **Dummy verify for unknown users:** When a login lookup finds no user, run `verify_password` against a precomputed dummy Argon2id PHC hash before returning `401 Invalid credentials` so response latency does not reveal whether an email exists.
- **Zeroizing secrets:** Wrap password strings and signing keys in `secrecy::SecretString` (which uses `zeroize` on drop and prints `[REDACTED]` in `Debug`).

## 2. JWT Validation Hardening Checklist

| Check | Requirement | Failure Mode Prevented |
|---|---|---|
| **Pinned `Algorithm`** | Set `Validation::new(Algorithm::EdDSA)` (or `RS256`/`ES256`) from server config, never from `header.alg` | `alg: none` bypass & RSA-to-HMAC key-confusion attacks |
| **`kid` allowlist** | Look up `header.kid` in an in-memory map of trusted keys; reject unknown or missing `kid` | Key injection, path traversal if `kid` were used in file paths/SQL |
| **`exp` & `nbf`** | `validate_exp = true`, `validate_nbf = true`, small `leeway` (e.g. `30s`) | Replay of expired or prematurely minted tokens |
| **`iss` & `aud`** | Explicitly call `set_issuer` and `set_audience` | Cross-service token replay (a token for Service A accepted by Service B) |
| **Required claims** | `set_required_spec_claims(&["exp", "nbf", "sub", "iss", "aud"])` | Tokens omitting optional claims slipping past validation |
| **No untrusted key URLs** | Ignore `jku`, `x5u`, and inline `jwk` in token headers | SSRF & attacker-controlled signing keys |

## 3. Safe Key Rotation Pattern

1. **Publish new public key** under a new `kid` (e.g., `"2026-12-key-2"`) in the verifier's `keys_by_kid` map while keeping the previous `kid` active.
2. **Switch the signer** to mint new tokens with the new `kid` once all verifier replicas have loaded it.
3. **Retire the old `kid`** after `max_token_ttl + clock_skew` has elapsed so zero valid tokens signed with the old key remain in flight.
