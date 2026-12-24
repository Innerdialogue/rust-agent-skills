# Limits and Normalization Checklist

Use this checklist when auditing any untrusted input boundary.

## Transport & Parser Limits

| Surface | What to Cap | Recommended Practice |
|---|---|---|
| HTTP JSON body | Byte length | `DefaultBodyLimit::max(64 * 1024)` (or route-specific budget); never disable globally |
| File / multipart upload | Per-field and total bytes | Stream to disk/object store with a hard byte counter; cap file count and filename length |
| JSON nesting depth | Recursion depth | Keep `serde_json`'s default recursion limit (128); never call `disable_recursion_limit()` |
| Collections (`Vec`, `HashMap`) | Element count + key/value size | Enforce inside `Deserialize` visitor; clamp `size_hint().min(MAX)` |
| Pagination query params | `limit` / `per_page` / `offset` | Clamp or reject `limit == 0` or `limit > MAX_PAGE_SIZE` (e.g. 100); prefer cursor pagination |
| String fields | Byte length AND char/grapheme length | Check byte length first (O(1)) before expensive Unicode or regex work |
| HTTP headers / query string | Count and byte length | Configure server header limits (`hyper` `max_buf_size`, `max_headers`) |

## Normalization Ordering

Always run steps in this order:

1. **Length pre-check (raw bytes):** Reject absurdly large strings (e.g. > 4x max allowed bytes) before running Unicode normalization.
2. **Control character check:** Reject NUL (`\0`) and ASCII control characters (`0x00..=0x1F`, `0x7F`), allowing `\n`/`\t` only in explicit multiline text fields.
3. **Canonicalization:**
   - Trim leading/trailing whitespace on identifiers, emails, display names, slugs.
   - Lowercase ASCII identifiers (emails, hostnames, hex hashes, slugs).
   - Apply Unicode NFC when comparing or storing human text across platforms.
4. **Domain invariant checks:** Check non-empty, min/max length, allowed character class, range bounds, and cross-field invariants (e.g. `start_date < end_date`).
5. **Construct the newtype:** Store the canonicalized value inside the private field.

## Fields You Must NEVER Normalize Silently

- **Passwords / secrets / API tokens:** Never trim, lowercase, or truncate; validate length bounds only (with a generous max like 128–1024 bytes to bound hashing cost).
- **Cryptographic signatures / webhook raw bodies:** Verify HMAC/signature over the exact raw bytes before parsing JSON.
- **Arbitrary binary blobs:** Treat as `bytes::Bytes` with an explicit size cap.

## HTTP Status Code Selection

| Failure Class | Status | Response Detail |
|---|---|---|
| Missing or wrong `Content-Type` | `415 Unsupported Media Type` | Expected media type |
| Body exceeds byte limit | `413 Payload Too Large` | Generic size-limit message |
| Malformed JSON, wrong primitive type, missing required wire field | `400 Bad Request` | Generic syntax/schema message (no serde internals) |
| Valid JSON violating domain rules (bad email, range, cross-field) | `422 Unprocessable Entity` | Structured `errors: [{ field, message }]` list |
