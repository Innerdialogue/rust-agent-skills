# Characterization & Contract Tests (Rust)

Write characterization and contract tests **before** moving code so the compiler and test runner prove that behaviour and compatibility survive every step. All patterns below require zero external dependencies.

## 1. Public Path & Re-Export Contract
Place contract tests in `tests/*.rs` (an integration test target) so they compile as an **external consumer** of the crate—catching accidental `pub` removals, broken `pub use` paths, and visibility leaks that unit tests inside `src/` cannot see.

```rust
use my_crate::{price_order, Order, PricingError};

#[test]
fn preserves_public_behaviour_and_errors() {
    let ok = price_order(&Order::new("sku-1", 2, 500)).unwrap();
    assert_eq!(ok, 1_000);
    assert_eq!(
        price_order(&Order::new("", 1, 100)),
        Err(PricingError::EmptySku)
    );
}
```

## 2. Compile-Time Auto-Trait Contract (`Send` / `Sync` / `Unpin`)
Catch silent auto-trait regressions at compile time when internal fields change:

```rust
fn assert_send_sync<T: Send + Sync>() {}

#[test]
fn public_types_remain_send_and_sync() {
    assert_send_sync::<my_crate::SessionStore>();
    assert_send_sync::<my_crate::PricingError>();
}
```

## 3. `Drop`-Order Contract
When refactoring structs that own guards, handles, or cleanup hooks, record drop sequence in an integration test before touching field order or ownership:

```rust
use std::sync::{Arc, Mutex};

#[test]
fn preserves_drop_order() {
    let log = Arc::new(Mutex::new(Vec::new()));
    {
        let _guard = my_crate::ScopedSession::new(Arc::clone(&log));
    }
    assert_eq!(*log.lock().unwrap(), vec!["flush", "close"]);
}
```

## 4. Macro Expansion & Feature-Gate Contracts
- For exported `macro_rules!`, invoke the macro from `tests/*.rs` (outside the crate) so `$crate::` path resolution is actually tested.
- For feature-gated APIs, gate characterization tests with `#[cfg(feature = "...")]` and run both `--no-default-features` and `--features ...` before and after the refactor.
