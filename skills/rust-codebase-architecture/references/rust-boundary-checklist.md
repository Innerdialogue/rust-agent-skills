# Rust Boundary & Seam Checklist

Use this checklist during Phase 2 diagnosis (read-only) and again during Phase 5 verification after refactoring.

## A. Visibility & Public Surface
- [ ] Are any `pub struct` fields exposed only so callers or tests can read/mutate internal state?
- [ ] Are internal helper modules marked `pub mod` when `mod` or `pub(crate) mod` would suffice?
- [ ] Do `pub use` re-exports leak third-party or internal representation types into the public interface?
- [ ] Are invariants encoded in types/constructors (e.g. validated domain structs) instead of documented "call `validate()` before `calculate()`" ordering rules?
- [ ] Are there `#[doc(hidden)] pub` items that exist only for internal cross-crate glue?

## B. Interior Mutability, Locks & Ownership
- [ ] Does any public field or return type expose `Rc<RefCell<_>>`, `Arc<Mutex<_>>`, `Arc<RwLock<_>>`, `Ref<'_, _>`, `RefMut<'_, _>`, or `MutexGuard<'_, _>`?
- [ ] Could a caller trigger a runtime `BorrowMutError` panic or deadlock by calling two public methods back-to-back or holding a returned guard?
- [ ] Are any `std::sync::Mutex` / `RwLock` guards held across `.await` points or external callbacks?
- [ ] Is `Rc<RefCell<_>>` used where single-owner `&self` / `&mut self` works cleanly?
- [ ] Is `.clone()` used across a seam solely to dodge a borrow error caused by a poorly placed seam?

## C. Pass-Through Indirection & Speculative Seams
- [ ] Does deleting a wrapper module, struct, or helper trait collapse complexity instead of duplicating it across N callers?
- [ ] Does a `pub trait` have only one concrete implementation (and no planned test double/second transport)?
- [ ] Is `Box<dyn Trait>` or generic parameterization exposed publicly when a concrete type suffices?
- [ ] Are pure helpers split out just for unit testing while bugs hide in the untested glue calling them?

## D. Crate Layout, Workspace Graph & Features
- [ ] Do two workspace crates change together in nearly every commit with no independent downstream consumer?
- [ ] Are there duplicate major versions of the same dependency (`cargo tree --duplicates`) or unnecessary transitive edges across crates?
- [ ] Are there dev-dependency cycles or bloated `build.rs` / proc-macro coupling across unrelated crates?
- [ ] Are Cargo features strictly **additive** (enabling feature `X` never removes API items, changes default math/policy semantics, or breaks callers expecting default behaviour)?
- [ ] Do optional dependency types leak into public error or return types?

## E. Diagnostic & Verification Commands

Run only against authorised code. Record exact outcomes as `Passed`, `Failed`, or `Not run` (and mark missing optional tools clearly).

### Phase 1 (Git Hot Spots — read-only)
```sh
# Recent history
git log --oneline -n 60

# Highest-churn Rust files & manifests
git log --format= --name-only -n 120 -- '*.rs' 'Cargo.toml' \
  | grep -v '^$' | sort | uniq -c | sort -rn | head -n 25
```

### Phase 2 & Phase 5 (Workspace & Boundary Checks)
```sh
# Workspace member graph & feature declarations
cargo metadata --no-deps --format-version 1

# Dependency tree, duplicate major versions, and feature unification
cargo tree -p <crate> --depth 2
cargo tree --workspace --duplicates
cargo tree -p <crate> -e features

# Optional public API diff / snapshot (requires cargo-public-api + nightly rustdoc JSON)
cargo public-api -p <crate>
```

### Phase 5 (Lint & Behaviour Verification)
```sh
# Targeted lint (mark Not run if clippy is not installed)
cargo clippy -p <crate> --all-targets

# Targeted tests first (keep compilation separate from behaviour checks)
cargo test -p <crate> <test_filter>
cargo test -p <crate>

# Feature-gate matrix when features were touched (avoid blindly enabling --all-features)
cargo test -p <crate> --no-default-features
cargo test -p <crate> --no-default-features --features <feature>
```
