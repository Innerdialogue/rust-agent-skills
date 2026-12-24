# Fault Injection and Contract Tests

## Shared Contract Suite (Keeping Fakes Honest)

Prevent fake drift by writing one generic contract function and invoking it for both the in-memory fake (in unit tests) and the real implementation (in integration tests):

```rust
pub fn assert_store_contract(store: &dyn ReceiptStore) {
    let r = Receipt::sample("rcpt_1");
    assert_eq!(store.get(&r.id).unwrap(), None);

    store.save(r.clone()).unwrap();
    assert_eq!(store.get(&r.id).unwrap(), Some(r.clone()));

    // Verify duplicate key policy matches real DB behavior
    let dup = store.save(r);
    assert!(matches!(dup, Err(StoreError::DuplicateKey)));
}
```

Run `assert_store_contract(&InMemoryReceiptStore::default())` in fast unit tests and `assert_store_contract(&real_pg_store)` in integration tests.

## Deterministic Fault Injection

Use a `VecDeque` of scripted outcomes on your fake to test retry, backoff, and partial-failure paths cleanly:

```rust
#[cfg(test)]
struct ScriptedGateway {
    outcomes: Mutex<std::collections::VecDeque<Result<ChargeId, GatewayError>>>,
}

#[cfg(test)]
impl ScriptedGateway {
    fn with_outcomes(outcomes: impl IntoIterator<Item = Result<ChargeId, GatewayError>>) -> Self {
        Self {
            outcomes: Mutex::new(outcomes.into_iter().collect()),
        }
    }
}
```

Example test: queue `[Err(GatewayError::Timeout), Ok(ChargeId("ch_42".into()))]` and assert that the service retries once and returns `Ok(ChargeId("ch_42"))`.

## When a Mock Crate (`mockall`) Is Justified

- Only when verifying an external side-effect contract with no queryable state (e.g., an audit/telemetry sink) *and* a 10-line hand-written recording fake (`Vec<Event>`) would somehow be more complex.
- Even then, prefer a simple `RecordingSink { events: Mutex<Vec<Event>> }` over macro-generated mock expectations — it compiles faster, produces clearer failure diffs, and survives refactors.
