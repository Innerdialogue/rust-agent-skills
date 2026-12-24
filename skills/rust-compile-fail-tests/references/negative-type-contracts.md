# Negative Type-System Contract Templates

## 1. `!Send` / `!Sync` Guard Check

```rust
// tests/ui/fail_not_send.rs
use my_crate::TransactionGuard;

fn assert_send<T: Send>() {}

fn main() {
    assert_send::<TransactionGuard<'_>>();
}
// Expected error: E0277 (`TransactionGuard<'_>` cannot be sent between threads safely)
```

## 2. Lifetime Escape Prevention (Borrow Checker Contract)

```rust
// tests/ui/fail_lifetime_escape.rs
use my_crate::Arena;

fn main() {
    let leaked;
    {
        let arena = Arena::new();
        leaked = arena.alloc(42);
    }
    let _ = leaked;
}
// Expected error: E0597 (`arena` does not live long enough)
```

## 3. Typestate Transition Enforcement

```rust
// tests/ui/fail_send_before_connect.rs
use my_crate::Client;

fn main() {
    let client = Client::new(); // Client<Disconnected>
    client.send(b"hello");      // Only defined on Client<Connected>
}
// Expected error: E0599 (no method named `send` found for struct `Client<Disconnected>`)
```

## 4. Sealed Trait Prevention

```rust
// tests/ui/fail_impl_sealed_trait.rs
use my_crate::SealedCodec;

struct ExternalType;

impl SealedCodec for ExternalType {}
// Expected error: E0277 (the trait bound `ExternalType: private::Sealed` is not satisfied)
```

## `compile_fail` Doc-Test vs `trybuild`

| Criterion | `compile_fail` Doc-Test | `trybuild` UI Test |
|---|---|---|
| Checks exact error message/span | No (only optional error code like `E0277`) | Yes (full `.stderr` snapshot) |
| Extra dev-dependency | None | `trybuild` |
| Best for | Quick public-doc illustration of a single error code | Library safety contracts, typestates, proc-macro diagnostics |
| Drift sensitivity | Low | Medium (pin `rustc` version in CI) |
