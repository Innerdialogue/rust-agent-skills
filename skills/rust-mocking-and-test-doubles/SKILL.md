---
name: rust-mocking-and-test-doubles
description: Design testable Rust boundaries using real in-memory fakes, thin boundary traits, and clean dependency injection instead of heavy mock frameworks or over-genericized production code. Use when isolating external I/O (HTTP, databases, clocks, filesystems), testing error/retry paths deterministically, or refactoring brittle mock-heavy test suites.
---

# Rust Mocking and Test Doubles

Prefer real in-memory fakes and thin boundary traits over heavy mocking frameworks. Keep production signatures clean, test observable behavior instead of call counts, and inject faults explicitly to cover error paths.

## When to Use (and When Not To)

**Use when:**
- Code depends on external boundaries: HTTP APIs, databases, message queues, payment gateways, wall clocks, or random generators.
- You need to trigger hard-to-reproduce failure modes (timeouts, HTTP 429/503, partial writes, disk full) deterministically in unit tests.
- You want fast, isolated tests without infecting every production struct with 5 generic type parameters.

**Do not use when:**
- Pure computation or data transformation can be tested directly with real structs and inputs (no test double needed at all).
- A local real dependency (e.g., SQLite in-memory, `tempfile::TempDir`, local loopback `TcpListener`) is already fast and deterministic — prefer the real thing over a fake.
- You are tempted to mock an internal helper struct or private module — test through the public boundary instead.

## Core Rules

1. **Follow the test-double hierarchy: Real > In-Memory Fake > Stub > Mock.** Reach for an in-memory fake (e.g., a `Mutex<HashMap<K, V>>` implementing a small repository trait) before reaching for `mockall` or call-expectation mocks.
2. **Keep boundary traits thin and domain-oriented.** Define traits around *your* application's needs (`fn get_user(&self, id: UserId) -> Result<Option<User>, StoreError>`), not a 40-method mirror of a third-party SDK client.
3. **Do not over-genericize production code.** Avoid `struct Service<R: Repo, C: Clock, M: Mailer, L: Logger>` viral generics across every call site. Prefer:
   - Concrete structs with an enum/closure for simple policies (e.g., `Clock`), or
   - `Arc<dyn BoundaryTrait>` at I/O boundaries where dynamic dispatch overhead is negligible compared to network/disk I/O, or
   - Default type parameters (`struct Service<R = PostgresRepo>`) if static dispatch is genuinely required.
4. **Test error paths via explicit fault injection.** Give your fake a simple failure mode (e.g., `fail_next(StoreError::Unavailable)` or a scripted response queue) rather than fragile mock call-order expectations.
5. **Run the same contract tests against both the real implementation and the fake.** A fake that drifts from real behavior creates false-green unit tests.
6. **Assert state and outputs, not internal interaction sequences.** Verify "the order was saved with status Paid" instead of "method X was called exactly once before method Y".

## Before / After

### Bad: viral generics + brittle call-order mock assertions

```rust
// Viral generics leak into every caller and signature
pub struct BillingService<G: PaymentGateway, R: ReceiptRepo, C: Clock> {
    gateway: G,
    repo: R,
    clock: C,
}

// Brittle mock test coupled to internal call counts rather than outcomes
#[test]
fn bad_charge_test() {
    let mut gateway = MockPaymentGateway::new();
    gateway.expect_charge().times(1).returning(|_| Ok(ChargeId("ch_1".into())));
    let mut repo = MockReceiptRepo::new();
    repo.expect_save().times(1).returning(|_| Ok(()));
    // Refactoring save() to upsert() breaks this test even though behavior is identical.
}
```

### Good: thin trait + in-memory fake + clean boundary injection

```rust
use std::collections::HashMap;
use std::sync::{Arc, Mutex};

pub trait ReceiptStore: Send + Sync {
    fn save(&self, receipt: Receipt) -> Result<(), StoreError>;
    fn get(&self, id: &ReceiptId) -> Result<Option<Receipt>, StoreError>;
}

pub struct BillingService {
    store: Arc<dyn ReceiptStore>,
}

#[cfg(test)]
#[derive(Default)]
struct InMemoryReceiptStore {
    rows: Mutex<HashMap<ReceiptId, Receipt>>,
    next_error: Mutex<Option<StoreError>>,
}

#[cfg(test)]
impl InMemoryReceiptStore {
    fn fail_next(&self, err: StoreError) {
        *self.next_error.lock().unwrap() = Some(err);
    }
}

#[cfg(test)]
impl ReceiptStore for InMemoryReceiptStore {
    fn save(&self, receipt: Receipt) -> Result<(), StoreError> {
        if let Some(err) = self.next_error.lock().unwrap().take() {
            return Err(err);
        }
        self.rows.lock().unwrap().insert(receipt.id.clone(), receipt);
        Ok(())
    }

    fn get(&self, id: &ReceiptId) -> Result<Option<Receipt>, StoreError> {
        Ok(self.rows.lock().unwrap().get(id).cloned())
    }
}
```

## Common Anti-Patterns

- **Mocking everything by default.** Wrapping every struct in a trait solely for unit testing doubles boilerplate and hides integration bugs.
- **Asserting mock call counts on refactors.** Tests that assert `.times(1)` on helper methods break whenever you batch, cache, or simplify calls while preserving external behavior.
- **Unverified fakes.** Writing an in-memory fake that accepts invalid states the real database rejects (e.g., duplicate unique keys or missing transactions) causes tests to pass while production fails.
- **Using `#[cfg(test)]` to swap production function bodies silently.** Conditional compilation inside business logic makes production code diverge from tested code; inject dependencies explicitly instead.

## Stop Rules

- **Stop and delete the trait** if a trait has only one production implementation, performs no external I/O, and exists purely to mock an internal struct.
- **Stop and write an integration test** if the behavior depends on real SQL semantics, HTTP wire framing, or TLS — fakes cannot verify external protocol fidelity.
- **Stop adding generic parameters** when a struct accumulates more than 1–2 dependency generics — switch to `Arc<dyn Trait>` at the I/O boundary or extract pure logic functions.

## References

- [references/fakes-and-di-patterns.md](references/fakes-and-di-patterns.md) — Concrete DI options in Rust (pure core, `Arc<dyn Trait>`, default generics, function pointers/closures) and in-memory fake templates.
- [references/fault-injection-and-contracts.md](references/fault-injection-and-contracts.md) — Shared contract test suites for fake/real parity, deterministic fault injection, and when a mock crate is justified.
