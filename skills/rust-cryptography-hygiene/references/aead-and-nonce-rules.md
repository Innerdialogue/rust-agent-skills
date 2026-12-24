# AEAD and Nonce Rules

## Why nonce uniqueness matters

AEAD modes turn a key and nonce into a keystream and an authentication key. If the same `(key, nonce)` encrypts two messages:

- The XOR of the two ciphertexts equals the XOR of the plaintexts, leaking information.
- In GCM, repeated nonces can allow recovery of the authentication key, enabling forgeries.

"Nonce" means "number used once" *per key*. Uniqueness across different keys is not required.

## Choosing a strategy

| Strategy | Nonce size | Safe when | Risks |
|---|---|---|---|
| Random | 96 bits | Messages per key stay far below ~2^32 (aim much lower, rotate early) | Birthday collisions grow with message count; needs a working CSPRNG |
| Random | 192 bits (XChaCha20-Poly1305) | Essentially any practical volume | Slightly larger nonce to store |
| Counter | 96 bits | Single writer, durable counter that survives crashes and is never restored from backup | Clones, snapshots, rollbacks, or multiple writers repeat counters |
| Derived (e.g. from message ID) | varies | IDs are provably unique per key | ID reuse, truncation collisions |

Rules of thumb:

1. Prefer 192-bit random nonces when you cannot bound message counts per key.
2. If using 96-bit random nonces, track or estimate messages per key and rotate keys with margin.
3. Use counters only with durable state; if a process might be cloned or restored, prefer random nonces.
4. Never let callers pass in a nonce unless the API guarantees uniqueness; generate it inside the encryption function.
5. Never use all-zero or fixed nonces outside test vectors.

## Counter nonce layout

```text
[ 32-bit fixed prefix per key/device | 64-bit counter ]
```

Partition the prefix across writers if several must encrypt under one key, and persist the counter *before* using it.

## Associated data

AAD is authenticated but not encrypted. Put context there:

- Format version and algorithm ID.
- Record, object, or row identifier.
- Tenant or user identifier.
- Purpose label ("file-content", "cookie").

Decryption must supply the same AAD; otherwise verification fails. This stops an attacker from moving a valid ciphertext to another record or context.

## Ciphertext framing

Store everything needed to decrypt, except the key:

```text
[ version | key_id | nonce | ciphertext || tag ]
```

- Include the header bytes in the AAD so they cannot be altered.
- `key_id` enables rotation: encrypt new data with the new key, decrypt old data by looking up its ID.
- Reject unknown versions.

## Decryption handling

- Return plaintext only after tag verification succeeds (AEAD APIs do this).
- Use one generic error for any authentication failure.
- Limit failed decryptions if they can be triggered remotely, to reduce abuse.

## Misuse checklist

- [ ] Is the mode an AEAD?
- [ ] Is the nonce generated inside the encrypt function?
- [ ] Is the nonce strategy stated, with per-key message limits?
- [ ] Are nonces random from an OS CSPRNG, or counters with durable state?
- [ ] Is context bound through AAD?
- [ ] Is there a key rotation path?
- [ ] Are keys stored and wiped appropriately, never logged?
