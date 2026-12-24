# Panic-Freedom Lints and Build Settings

## Lint catalogue

| Lint | Flags | Typical fix |
|---|---|---|
| `clippy::arithmetic_side_effects` | `+`, `-`, `*`, `/`, `%` on integers that may overflow | `checked_*`, or prove bounds and `#[allow]` locally with a reason |
| `clippy::indexing_slicing` | `v[i]`, `v[a..b]`, `s[a..b]` | `.get()`, `.get_mut()`, slice patterns |
| `clippy::cast_possible_truncation` | `as` that may lose high bits | `TryFrom` |
| `clippy::cast_possible_wrap` | `as` that may change sign interpretation | `TryFrom` |
| `clippy::cast_sign_loss` | signed `as` unsigned | `TryFrom`, or `unsigned_abs` |
| `clippy::cast_precision_loss` | int `as` float losing precision | Accept explicitly or restructure |
| `clippy::unwrap_used` | `.unwrap()` | `?`, `ok_or`, `let ... else` |
| `clippy::expect_used` | `.expect()` | Same, or keep where invariant is proven |
| `clippy::panic`, `clippy::unreachable`, `clippy::todo`, `clippy::unimplemented` | explicit panic paths | Return errors |
| `clippy::string_slice` | slicing `str` by byte range | `.get()` |
| `clippy::integer_division` | integer division truncation | Confirm intent |

Availability and names vary by Clippy version; run `cargo clippy -- -W clippy::indexing_slicing` and read the output rather than assuming.

## Configuration

Workspace-wide via `Cargo.toml` (Cargo 1.74+):

```toml
[workspace.lints.clippy]
indexing_slicing = "warn"
unwrap_used = "warn"
cast_possible_truncation = "warn"
```

Each member opts in:

```toml
[lints]
workspace = true
```

CI can deny on critical crates only:

```sh
cargo clippy -p parser-core --all-targets -- -D clippy::indexing_slicing -D clippy::unwrap_used
```

## Rollout advice

1. Start with `warn` on one crate that handles untrusted input.
2. Fix real findings; allow false positives locally with `#[allow(clippy::indexing_slicing)] // index < len checked above`.
3. Promote to `deny` in CI once the count is zero.
4. Keep tests exempt if desired: `#![cfg_attr(test, allow(clippy::unwrap_used))]`.

`arithmetic_side_effects` is noisy: it flags even `i += 1` in loops with proven bounds. Enable it selectively on modules that do length or money arithmetic.

## overflow-checks in release

| Setting | Debug build | Release build (default) | Release with `overflow-checks = true` |
|---|---|---|---|
| `a + b` overflows | Panic | Wraps | Panic |

- Enable per profile:

```toml
[profile.release]
overflow-checks = true
```

- Pros: silent wrap-around becomes a detectable failure; behaviour matches debug builds, so tests catch more.
- Cons: runtime cost from added checks; panics still abort the operation, so pair with panic isolation (for example catching panics per request is not a substitute for returning errors) and with explicit checked arithmetic in parsers.
- `wrapping_*`, `overflowing_*`, and the `Wrapping<T>` type keep modular semantics regardless of this setting.

## Verifying panic freedom

- Unit tests with boundary values (see the arithmetic reference).
- `cargo fuzz` targets that feed arbitrary bytes to parsers and assert no panic.
- Property tests asserting that parsing never panics and that round-trips hold.
- Grep for `unwrap(`, `expect(`, `panic!`, `[` indexing on input-derived values during review.
