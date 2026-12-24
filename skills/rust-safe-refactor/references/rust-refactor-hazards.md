# Rust Refactor Hazards

Structural moves that look harmless in other languages can silently break compilation, semver compatibility, thread safety, or runtime cleanup in Rust. Check each hazard before applying a refactor step.

## 1. Public API & Semver Breaks
- Moving a `pub struct`, `pub enum`, or `pub fn` into a submodule breaks callers unless re-exported at the original path (`pub use new_mod::Item;`).
- Adding a private field to a `pub struct` whose fields were all `pub` breaks struct-literal construction and exhaustive destructuring.
- Adding a variant to an exhaustive `pub enum` breaks downstream `match` expressions.
- Changing default generic type parameters or adding bounds to existing generic parameters is a breaking change.

## 2. Trait Coherence & Orphan Rules
- Moving a type or trait between workspace crates can break `impl ForeignTrait for LocalType` or `impl LocalTrait for ForeignType` under Rust's orphan rules.
- Blanket implementations (`impl<T: Foo> Bar for T`) can collide with concrete implementations after consolidating traits or types into one crate.
- Always check every crate in the workspace (`cargo check --workspace --all-targets`) before splitting or merging crates that define traits or core types.

## 3. Lifetime & Borrow Signature Changes
- Extracting helpers or changing struct fields from owned values to references can alter lifetime elision on public methods (e.g. tying a returned reference to `&self` when it previously had an independent lifetime `'a`).
- Changing `&self` to `&mut self` (or requiring `'static`) on a public method breaks callers holding shared references or non-`'static` borrows.

## 4. `Send` / `Sync` Auto-Trait Leaks
- `Send` and `Sync` are structural auto-traits derived automatically from a type's private fields.
- Swapping an internal `Arc<Mutex<T>>` or owned `HashMap` for `Rc<RefCell<T>>`, `Cell<T>`, or a raw pointer (`*const T` / `*mut T`) silently strips `Send` and/or `Sync` from a public struct—even when zero public signatures changed!
- Lock down public concurrency contracts with a compile-time assertion in integration tests (`fn assert_send_sync<T: Send + Sync>() {}`).

## 5. `#[non_exhaustive]` Changes
- Adding `#[non_exhaustive]` to an existing public struct or enum breaks callers that construct literals or match exhaustively without `_`.
- Removing `#[non_exhaustive]` locks the crate into a narrower future evolution contract. Never toggle it opportunistically during a refactor.

## 6. Visibility & `pub(crate)` Re-Export Leaks
- When extracting code into a new file (`src/pricing.rs`), declare it `mod pricing;` or `pub(crate) mod pricing;`—not `pub mod pricing;`—unless callers actually need the new module path.
- Avoid `pub use internal::*;` glob re-exports, which accidentally leak helper types into the public API.

## 7. `Drop` Order & Side Effects
- Rust drops **struct fields in declaration order** (top to bottom), and **local variables in reverse declaration order** (LIFO).
- Reordering fields during a "clean up field grouping" refactor can reverse lock release order, flush-before-close order, or audit/cleanup side effects.
- Extracting a scoped block into a helper function changes when temporary values and guards drop. Verify drop order explicitly whenever types implement `Drop`.

## 8. `unsafe` Invariants
- Moving a field, changing `#[repr(C)]` / `#[repr(transparent)]`, or separating a bounds/validity check from an `unsafe` block can invalidate `SAFETY:` invariants without triggering a compiler error.
- Treat any `unsafe` block as a hard stop unless every safety invariant is documented, locally verifiable, and covered by tests (and Miri/sanitizers if the project uses them).

## 9. Feature Gates & Macro Impact
- `macro_rules!` macros that expand to `$crate::internal_helper` break when `internal_helper` moves or changes visibility (exported macros need `$crate::` paths to remain accessible to external crates, often via `#[doc(hidden)] pub`).
- Moving `#[cfg(feature = "...")]` items can leave unused imports, dead code, or missing symbols under `--no-default-features` or `--all-features`. Always test the crate's feature matrix after moving gated items.
