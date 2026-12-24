# Public API Review Checklist

Companion to [`../SKILL.md`](../SKILL.md). Walk each public item through the relevant section.

## 1. Functions and methods

- [ ] String inputs are `&str` (read) or `impl Into<String>` (stored).
- [ ] Slice inputs are `&[T]` or `impl IntoIterator`.
- [ ] Path inputs are `impl AsRef<Path>` or `&Path`.
- [ ] No `&String`, `&Vec<T>`, `&PathBuf`, `&Box<T>` parameters.
- [ ] Ownership is taken only when the value is stored or consumed.
- [ ] Return types are concrete; borrowed returns are tied to the right input lifetime.
- [ ] No `&Vec<T>` / `&Option<T>` returns; use `&[T]` / `Option<&T>`.
- [ ] Fallible operations return `Result` with a typed error; absence returns `Option`.
- [ ] Pure functions whose result is the point carry `#[must_use]`.
- [ ] Generic parameters do not impose bounds stronger than needed.
- [ ] No private or internal dependency types appear in the signature.

## 2. Parameter type decision table

| Input meaning | Signature | Notes |
|---------------|-----------|-------|
| Read text | `fn f(s: &str)` | Accepts `&String` via deref coercion |
| Store text | `fn f(s: impl Into<String>)` | Avoids forcing `.to_string()` on owned inputs |
| Read bytes/elements | `fn f(xs: &[T])` | Accepts arrays, vecs, slices |
| Consume a sequence | `fn f(xs: impl IntoIterator<Item = T>) ` | Flexible; generic |
| Read a path | `fn f(p: impl AsRef<Path>) ` | Accepts `&str`, `String`, `&Path`, `PathBuf` |
| Optional value | `fn f(x: Option<&T>) ` or `Option<impl Into<T>>` | Prefer explicit `Option` over sentinel values |
| Callback | `fn f(cb: impl FnMut(&Item)) ` | Use `&mut dyn FnMut` to cut code size if needed |
| Reader/writer | `fn f(r: impl Read) ` / `fn f(w: impl Write) ` | Generic over I/O sources |

## 3. Return type decision table

| Result meaning | Return | Notes |
|----------------|--------|-------|
| View into `self` or input | `&str`, `&[T]`, `&T` | Zero allocation |
| Newly computed value | `String`, `Vec<T>`, own type | Caller owns it |
| Lazy sequence | `impl Iterator<Item = ...> + '_ ` | Caller decides whether to collect |
| Maybe present | `Option<T>` | Not `Result` unless absence is an error |
| Success/failure | `Result<T, E>` | Typed `E` |
| Guard / resource | Guard type with `Drop` and `#[must_use]` | Dropping early releases resource |

## 4. Types

- [ ] `Debug` implemented (redacted if sensitive).
- [ ] `Clone` implemented if duplication is reasonable.
- [ ] `PartialEq` (and `Eq`, `Hash` where consistent) for value types.
- [ ] `Default` only if a sensible default exists.
- [ ] `Display` for types users print (IDs, errors, statuses).
- [ ] `Copy` only for small trivially copyable types.
- [ ] `Send`/`Sync` status asserted at compile time if it matters to users.
- [ ] Public-field structs and growable enums are `#[non_exhaustive]`, with constructors.
- [ ] Domain concepts use newtypes, not bare primitives.
- [ ] Invariants are enforced in constructors; fields that could break invariants are private.

## 5. Standard trait matrix

| Trait | Implement when | Caution |
|-------|----------------|---------|
| `Debug` | Always for public types | Redact secrets |
| `Clone` | Duplication is meaningful and not surprising | Document expensive clones |
| `PartialEq` / `Eq` | Value equality is meaningful | Floating-point fields make `Eq` impossible |
| `Hash` | Type is used as map/set key | Must agree with `Eq` |
| `Default` | A natural default exists | Do not invent arbitrary defaults |
| `Display` | Human-readable output exists | Keep stable if users parse it (usually they should not) |
| `Error` | Type is an error | Provide `source()` for wrapped causes |
| `From` / `TryFrom` | Conversion from another type | `From` must be infallible and lossless |
| `AsRef` / `Borrow` | Transparent wrapper | `Borrow` requires matching `Eq`/`Hash` |
| `Iterator` | Type is a lazy sequence | Consider `ExactSizeIterator`/`DoubleEndedIterator` when cheap |

## 6. Traits

- [ ] Traits intended only for crate-internal implementors are sealed.
- [ ] Traits meant as extension points are documented with required vs provided methods.
- [ ] Object safety considered if `dyn Trait` is expected (no generic methods without `where Self: Sized`).
- [ ] Adding a method later is planned: default implementation or sealed.

## 7. Errors

- [ ] Implements `std::error::Error` + `Display` + `Debug`.
- [ ] Distinct causes are distinguishable (enum variants or query methods).
- [ ] Growable error enums are `#[non_exhaustive]`.
- [ ] Wrapped causes exposed via `source()`; dependency error types not leaked unintentionally.
- [ ] Messages are lowercase, concise, no trailing punctuation.

## 8. Docs

- [ ] Every public item has a doc comment (consider `#![warn(missing_docs)]`).
- [ ] Examples compile as doctests.
- [ ] Panics, errors, and safety requirements are documented in dedicated sections.
- [ ] Feature-gated items state their feature.
