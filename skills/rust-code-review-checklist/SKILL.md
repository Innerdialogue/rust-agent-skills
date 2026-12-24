---
name: rust-code-review-checklist
description: "Review a Rust diff, pull request or snippet with a structured, severity-ordered checklist — separate Blocker/Critical issues (unsound unsafe, missing SAFETY invariants, data races, locks held across .await, panics in library or request paths, injection and secret leaks, SemVer breaks) from Major/Should-fix (needless clones and allocations, lost error context, anyhow in libraries, swallowed Results, missing must_use, leaky pub, blocking in async, missing edge-case tests) and Minor/Nit (naming, idioms, docs), write actionable comments with concrete before/after suggestions, and stay read-only unless asked to change code."
---

# Rust Code Review Checklist

## Overview

A Rust review should find the defects that matter most first and report them in a way the author can act on. The compiler removes many bug classes, but not all: unsound `unsafe`, logic errors, panics, deadlocks, blocking in async code, secret leaks, and SemVer breaks all compile.

**Core principle:** review read-only, order findings by severity, tie each finding to a location and a consequence, and propose a concrete fix without rewriting the author's design unasked.

## When to Use (and When Not To)

Use this skill when:

- Reviewing a pull request, diff, patch, or code snippet written in Rust.
- Asked for a "code review", "review this PR", "check this unsafe block", or "is this API change breaking?".
- Auditing a change before merge for soundness, security, async correctness, or API stability.
- Triaging many comments into severities for a review summary.

Do **not** use this skill for:

- Acting on review feedback you received (`rust-receiving-code-review`).
- Refactoring or fixing code yourself (`rust-safe-refactor`, `rust-code-simplification`) unless the user asks for changes.
- Debugging a known failure (`rust-systematic-debugging`).

## Severity Levels

| Level | Meaning | Merge impact |
|-------|---------|--------------|
| **Blocker / Critical** | Unsoundness, memory unsafety, data races, security holes, secret leaks, deadlock risk, panics on untrusted input in libraries/services, breaking public API without a major bump, data loss | Must fix before merge |
| **Major / Should-fix** | Correctness risks on edge cases, lost error context, swallowed errors, performance regressions on hot paths, leaky API surface, missing tests for changed behaviour | Should fix before merge or be explicitly accepted |
| **Minor / Nit** | Naming, idiom, doc polish, style consistency | Optional; label as nit |

Severity follows consequence, not size. A one-line `unwrap` on request input can be a Blocker; a 50-line rename is a Nit.

## Workflow

Run the review in passes, highest severity first, so critical issues are never buried under style notes.

### Step 1: Establish scope and context (read-only)

1. Identify the diff range and changed files. Read the PR description and linked issue if available.
2. Note the crate type: library (public API, SemVer) vs binary/service (runtime behaviour, request paths).
3. Run the project's gates if allowed: `cargo fmt --check`, `cargo clippy --all-targets --all-features`, `cargo test`. Report each as Passed / Failed / Not run.
4. Do not modify files, commit, push, or post review comments unless asked.

### Step 2: Blocker / Critical pass

Check for:

- **Unsound `unsafe`:** missing or wrong `// SAFETY:` justification; violated invariants (alignment, initialization, aliasing, provenance, UTF-8, `Send`/`Sync` claims); safe public functions that let callers trigger UB.
- **Manual `Send`/`Sync` impls** not justified by the contained types.
- **Data races** via unjustified `unsafe impl`, raw pointers shared across threads, or unsound interior mutability.
- **Locks held across `.await`** with `std::sync::Mutex`/`RwLock` guards (stalled tasks, non-`Send` futures, deadlock risk), or inconsistent lock ordering.
- **Panics in library or request paths:** `unwrap`, `expect`, indexing, slicing off UTF-8 char boundaries, overflow in debug builds, on inputs the caller or user controls.
- **Security:** SQL/command/path injection, path traversal, unvalidated boundary input, weak randomness for secrets, non-constant-time secret comparison, secrets logged or embedded in errors, TLS verification disabled.
- **SemVer breaks** in a library without the right bump: removed/renamed public items, changed signatures, new public fields on exhaustive structs, new variants on exhaustive enums, tightened bounds, unplanned MSRV increases, changed feature defaults.
- **Cancellation and drop hazards:** resource leaks, partial writes lost when a `select!` branch is cancelled.

Before (safe function that lets callers trigger UB):

```rust
pub fn nth(bytes: &[u8], i: usize) -> u8 {
    unsafe { *bytes.as_ptr().add(i) }
}
```

After (safe, bounds-checked API):

```rust
pub fn nth(bytes: &[u8], i: usize) -> Option<u8> {
    bytes.get(i).copied()
}
```

If an unchecked variant is genuinely needed, make it `unsafe` and document the contract:

```rust
/// Returns the byte at `i` without bounds checks.
///
/// # Safety
/// `i` must be less than `bytes.len()`.
pub unsafe fn nth_unchecked(bytes: &[u8], i: usize) -> u8 {
    debug_assert!(i < bytes.len());
    // SAFETY: the caller guarantees `i < bytes.len()`, so the offset is within
    // the allocation behind `bytes`, and every byte in a `[u8]` is initialized.
    unsafe { *bytes.as_ptr().add(i) }
}
```

Before (std mutex guard held across `.await`):

```rust
use std::future::Future;
use std::sync::Mutex;

pub async fn refresh(cache: &Mutex<u64>, fetch: impl Future<Output = u64>) {
    let mut guard = cache.lock().unwrap();
    *guard = fetch.await;
}
```

After (await first, then lock briefly):

```rust
use std::future::Future;
use std::sync::Mutex;

pub async fn refresh(cache: &Mutex<u64>, fetch: impl Future<Output = u64>) {
    let value = fetch.await;
    let mut guard = cache.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
    *guard = value;
}
```

If the lock must span the await (for example to serialize updates), use `tokio::sync::Mutex` and check that holding it does not serialize unrelated work.

### Step 3: Major / Should-fix pass

Check for:

- **Unnecessary `.clone()`**, `to_owned()`, `to_vec()`, or `collect()` on hot paths where borrowing or lazy iterators work.
- **Error handling:** `map_err(|_| ...)` discarding the source; `anyhow` in library public APIs instead of typed errors; `let _ = fallible()` or `.ok()` swallowing failures; placeholder `expect("todo")`.
- **API surface:** public items missing `#[must_use]` where ignoring the result is a bug; `pub` items that should be `pub(crate)`; internal or private-dependency types leaked in public signatures; missing expected derives (`Debug`, `Clone`, `PartialEq`).
- **Blocking in async:** `std::thread::sleep`, blocking file/network I/O, or long CPU loops on executor threads without `spawn_blocking`.
- **Unbounded resources:** unbounded channels, reads without size limits, retries without limits or backoff.
- **Tests:** changed behaviour without tests; missing edge cases (empty input, boundaries, Unicode, overflow, error paths); tests depending on time, ordering, or network.

Before (error context lost; failures swallowed):

```rust
pub fn load_port(raw: &str) -> Result<u16, String> {
    raw.trim().parse::<u16>().map_err(|_| "invalid port".to_string())
}

pub fn save_all(items: &[String]) {
    for item in items {
        let _ = std::fs::write(format!("{item}.txt"), item);
    }
}
```

After:

```rust
#[derive(Debug)]
pub struct PortError {
    pub input: String,
    pub source: std::num::ParseIntError,
}

impl std::fmt::Display for PortError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "invalid port {:?}: {}", self.input, self.source)
    }
}

impl std::error::Error for PortError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.source)
    }
}

pub fn load_port(raw: &str) -> Result<u16, PortError> {
    raw.trim().parse::<u16>().map_err(|source| PortError {
        input: raw.to_owned(),
        source,
    })
}

pub fn save_all(items: &[String]) -> std::io::Result<()> {
    for item in items {
        std::fs::write(format!("{item}.txt"), item)?;
    }
    Ok(())
}
```

Before (two allocations per call):

```rust
pub fn has_prefix(name: &str, prefix: &str) -> bool {
    name.to_lowercase().starts_with(&prefix.to_lowercase())
}
```

After (no allocation; ASCII case-insensitive):

```rust
pub fn has_prefix(name: &str, prefix: &str) -> bool {
    name.get(..prefix.len())
        .is_some_and(|head| head.eq_ignore_ascii_case(prefix))
}
```

Note the semantic difference: `to_lowercase` is Unicode-aware, `eq_ignore_ascii_case` is ASCII-only. Flag allocation fixes that change semantics unless ASCII comparison is intended.

### Step 4: Minor / Nit pass

- Naming: `snake_case` functions, `UpperCamelCase` types, `SCREAMING_SNAKE_CASE` constants; conversion prefixes (`as_` cheap borrow, `to_` expensive copy, `into_` consuming).
- Idioms: `let ... else`, `matches!`, `?` instead of verbose `match`, iterator adapters where clearer.
- Docs: missing `# Errors`, `# Panics`, `# Safety` sections on public items; stale comments.
- Consistency with surrounding code and the project's lint configuration.

Prefix these with `nit:` so the author knows they are optional.

### Step 5: Write actionable comments

Each comment gives **severity + location + problem + consequence + suggestion**.

```text
[Blocker] src/cache.rs:42 — std MutexGuard is held across fetch.await.
While this task is suspended it keeps the lock, so other tasks needing the cache stall;
the guard also makes the future non-Send, which fails if the task is spawned on a
multi-thread runtime.
Suggestion: let value = fetch.await; before locking, then update the cache.
```

Rules:

- Comment on the code, not the author.
- Separate facts (compiler or test output) from judgement (design preference).
- Ask a question when intent is unclear instead of asserting a bug.
- One issue per comment.
- Do not request large redesigns inside nits.

### Step 6: Summarize

```text
Verdict: Request changes | Approve with nits | Approve
Blockers (2): ...
Major (3): ...
Nits (4): ...
Checks: cargo test Passed; clippy Failed (2 warnings); cargo semver-checks Not run
```

Details: [Full review checklist](references/review-checklist.md) and [Comment examples and severity calibration](references/comment-examples-and-severity.md).

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| Style nits listed before soundness bugs | Critical issues get lost | Severity-ordered passes and summary |
| Suggesting `unsafe` for speed without evidence | Invites unsoundness | Require measurement and documented invariants |
| Accepting `unsafe` without `// SAFETY:` | Invariants cannot be verified | Require documented invariants |
| Treating every `.clone()` as a bug | Noise; many clones are cheap or required | Flag clones on hot paths or of large data |
| Demanding typed errors instead of `anyhow` in binaries | Unnecessary churn | Libraries: typed errors; applications: `anyhow` is often fine |
| Reviewer rewrites the PR | Scope creep; author loses ownership | Suggest; change code only if asked |
| Vague comments ("this is wrong") | Author cannot act | Location, consequence, suggestion |
| Approving without checking gates | Missed compile/test failures | Report gate status honestly |
| Ignoring public API changes in libraries | Accidental SemVer breaks | Check the API diff and version bump |
| Posting review comments automatically | Externally visible action | Deliver review text; post only if asked |

## Stop Rules

Stop and stay read-only when:

- The review is complete: deliver findings; do not edit, commit, push, or post comments unless explicitly asked.
- The change touches cryptography, authentication, or `unsafe` invariants you cannot verify: say what could not be verified and recommend deeper checks (for example Miri or a dedicated audit) instead of approving.
- Build or test tools are unavailable: mark checks `Not run`.
- The diff is too large to review meaningfully: say so and suggest splitting it or name priority areas.
- Severity depends on unstated requirements (performance targets, MSRV, API policy): state the assumption.

## References

- [Full review checklist](references/review-checklist.md)
- [Comment examples and severity calibration](references/comment-examples-and-severity.md)
