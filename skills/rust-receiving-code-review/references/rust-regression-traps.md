# Rust Regression Traps in Review Suggestions

Review suggestions are often locally reasonable and globally harmful. Check each of these before applying one.

## 1. Silent `Send`/`Sync` auto-trait loss

`Send` and `Sync` are auto traits: a type gets them automatically when all of its fields have them. They are part of a public type's effective contract even though they never appear in its declaration.

Common suggestions that drop them:

- "Use `Rc`/`RefCell` instead of `Arc`/`Mutex`/`RwLock`; atomics are overhead."
- "Store `Box<dyn Handler>`" where it was `Box<dyn Handler + Send + Sync>`.
- "Cache this in a thread-local" or adding an `Rc`-based cache field.
- Holding a raw pointer or `*const T` in a new field.

The crate usually still compiles, and unit tests that never cross threads still pass. The break shows up in contract tests or downstream crates:

```text
error[E0277]: `Rc<RefCell<BTreeMap<String, u64>>>` cannot be sent between threads safely
```

Check: add or look for a compile-time assertion in an integration test:

```rust
fn assert_send_sync<T: Send + Sync>() {}

#[test]
fn registry_is_send_and_sync() {
    assert_send_sync::<Registry>();
}
```

Fixture pair B demonstrates this: `safe-kept` passes; `blind-applied` fails `cargo test --no-run` with `E0277` for both `Send` and `Sync`.

## 2. Public API and semver breaks

Changes that look like cleanups but break downstream callers:

| Suggestion | Why it can break |
|------------|------------------|
| `impl AsRef<str>` / `impl Into<String>` → `&str` | Callers passing `String` or other convertible types stop compiling |
| `&str` → `String` parameter or return | Callers' ownership and allocation assumptions change |
| Change public error type or variant | Callers matching on errors break; `?` conversions change |
| Add a trait bound to a public generic | Existing callers whose types lack the bound stop compiling |
| Remove `#[non_exhaustive]` from an enum/struct, or add a variant to a non-`non_exhaustive` enum | Downstream exhaustive matches break |
| Remove a `pub use` re-export | Downstream paths stop resolving |
| Narrow `pub` to `pub(crate)` | Downstream users lose access |
| Change `#[must_use]`, derives, or auto-trait-relevant fields | Subtle contract changes |

Integration tests (`tests/*.rs`) compile as external crates, so they catch visibility and signature breaks that unit tests inside `src/` cannot.

Fixture pair C demonstrates this: tightening `normalize_key(key: impl AsRef<str>)` to `normalize_key(key: &str)` makes `cargo test --no-run` fail with:

```text
error[E0308]: mismatched types
... expected `&str`, found `String`
```

If a reviewer's API suggestion is good but breaking, the decision is about versioning policy (major bump, deprecation period), not just code. Escalate if the policy is unclear.

## 3. `Drop` order and side effects

Destructors run in a defined order: local variables in reverse declaration order, struct fields in declaration order, temporaries at the end of the statement.

Suggestions that can change observable behaviour:

- Reordering struct fields (changes drop order of guards, file handles, connections).
- "Inline this variable" — a named local lives to the end of the scope; a temporary is dropped at the end of the statement. Inlining a lock guard releases the lock earlier.
- Replacing a scope guard with manual cleanup that is skipped on early return or panic.
- Moving a value into a closure or thread, changing when it is dropped.

Check: tests that observe side effects (flush on drop, lock availability, close), not just return values.

## 4. Panic and error-type changes

- Replacing `?`/`Result` with `unwrap`/`expect` turns a recoverable error into a panic.
- Removing an `unwrap` may be right, but check what error the caller expects instead.
- Integer overflow panics in debug builds and wraps in release builds. A suggestion tested only in one profile can hide a change in the other (`cargo test --release`).
- Changing an error variant, message, or source chain can break callers that match on or display errors.

Check: contract tests for error variants; run tests in both debug and release if arithmetic is involved.

## 5. `.clone()` removal vs lifetime-signature churn

"Remove this unnecessary clone" is often correct for private code. For public signatures it can:

- Change an owned return (`String`) into a borrowed one (`&str`), adding a lifetime that callers must hold.
- Add lifetime parameters to a public struct, spreading annotations through callers.
- Introduce borrow conflicts in callers that mutate while holding the returned reference.

Check: does the change alter any public signature? If yes, treat it as an API change (trap 2). If the clone is in private code and behaviour is unchanged, it is usually safe; still run the gates.

## 6. `unsafe` invariant erosion

Suggestions around `unsafe` blocks can remove the very check that makes them sound:

- Removing a bounds or alignment check described as "redundant".
- Replacing `get_unchecked` guards, changing `MaybeUninit` initialisation order, or widening a safe constructor's accepted inputs.
- Changing a `Send`/`Sync` `unsafe impl` without re-checking the thread-safety argument.

Check: identify the documented safety invariant (`// SAFETY:` comments), confirm it still holds after the change, and run Miri if available. If soundness cannot be confirmed, do not apply; push back or escalate.

## 7. Features, macros, and MSRV

- A suggested standard-library method may be newer than the crate's `rust-version`.
- A change may compile with default features but fail with `--no-default-features` or `--all-features`.
- Macro-generated code may change meaning when moved or renamed.

Check: run the project's feature legs and, if MSRV matters, check against `rust-version`.
