# Comment Examples and Severity Calibration

## 1. Anatomy of an actionable comment

```text
[Severity] path:line — what is wrong.
Why it matters (consequence and triggering condition).
Suggestion: concrete change (short snippet if helpful).
```

## 2. Examples

### Blocker: SQL injection

```text
[Blocker] src/db.rs:88 — the query is built with format! and interpolates `name` into SQL text.
`name` comes from the request, so a crafted value can change the statement.
Suggestion: bind the parameter, e.g. sqlx::query("SELECT id FROM users WHERE name = $1").bind(name).
```

### Blocker: SemVer break

```text
[Blocker] src/config.rs:12 — `pub timeout: Duration` was added to the public, exhaustive `Config`.
Downstream struct literals of `Config` stop compiling, so this is breaking, but the crate
version was not bumped accordingly.
Suggestion: keep the field private and add a builder/setter, introduce `#[non_exhaustive]`
in an earlier release, or plan the breaking-level version bump.
```

### Major: swallowed error

```text
[Major] src/store.rs:51 — `let _ = file.sync_all();` ignores a durability failure.
A failed sync can be reported as a successful save, risking data loss.
Suggestion: propagate with `file.sync_all()?;`, or log and return an error explicitly.
```

### Major: blocking in async

```text
[Major] src/handlers.rs:30 — `std::fs::read_to_string` runs inside an async handler.
Blocking file I/O occupies the executor thread and delays unrelated tasks under load.
Suggestion: use `tokio::fs::read_to_string(..).await`, or `spawn_blocking` for heavier work.
```

### Nit: idiom

```text
nit: src/parse.rs:17 — the match returning the inner value or None can be written as
`let Some(v) = x else { return None };`, or simply `let v = x?;`.
```

### Question when intent is unclear

```text
[Question] src/retry.rs:40 — retries are unbounded. Is that intentional for a long-running
worker, or should there be a maximum attempt count and backoff?
```

## 3. Severity calibration

| Situation | Severity | Reason |
|-----------|----------|--------|
| `unwrap()` on a required env var at startup in `main` | Minor / Major | Fails fast at startup; acceptable if documented |
| `unwrap()` on a request field in a handler | Blocker | Remote input can crash the task or request path |
| `.clone()` of an `Arc` | Nit or none | Cheap reference-count bump |
| `.clone()` of a large `Vec` in a per-request loop | Major | Measurable cost on a hot path |
| Missing `// SAFETY:` on clearly correct unsafe code | Major | Invariant undocumented; becomes Blocker if the invariant is wrong |
| Public `#[non_exhaustive]` enum gains a variant | Minor or none | Downstream matches already need a wildcard arm |
| Public exhaustive enum gains a variant | Blocker for libraries | Breaks downstream exhaustive matches |
| `anyhow` in a CLI | None | Appropriate for applications |
| `anyhow::Error` in a library's public signature | Major | Callers cannot match on error kinds |
| Typo in a comment | Nit | No behavioural impact |
| Secret exposed through a derived `Debug` and logged | Blocker | Credential leak |

## 4. Review summary template

```text
## Summary
Verdict: Request changes

## Blockers
- src/db.rs:88 — SQL injection via string-formatted query.

## Major
- src/store.rs:51 — ignored sync_all error.
- src/handlers.rs:30 — blocking fs read in async handler.

## Nits
- src/parse.rs:17 — simplify match to `?`.

## Checks
- cargo fmt --check: Passed
- cargo clippy --all-targets --all-features: Failed (1 warning)
- cargo test: Passed
- cargo semver-checks: Not run
```

## 5. Read-only boundary

- Review output is text: findings, suggestions, and a verdict.
- Do not apply fixes, reformat files, commit, push, or submit reviews on a hosting platform unless the user explicitly asks.
- If asked to fix, switch to a change workflow and verify with the project's Cargo gates.
