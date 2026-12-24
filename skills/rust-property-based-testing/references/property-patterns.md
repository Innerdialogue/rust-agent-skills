# Property Patterns for Rust

Pick the strongest invariant the code under test must uphold.

## 1. Round-Trip (Codec / Serialization / Parser-Printer)

```rust
use proptest::prelude::*;

proptest! {
    #[test]
    fn binary_codec_round_trips(msg in arb_message()) {
        let encoded = encode(&msg);
        let decoded = decode(&encoded).expect("encoded message must decode");
        prop_assert_eq!(decoded, msg);
    }
}
```

- **Strong form:** `decode(encode(x)) == Ok(x)`.
- **Weak form (lossy or canonicalizing formats):** `encode(decode(encode(x))) == encode(x)`.

## 2. Idempotence (Normalization / Formatting / Deduplication)

Applying an operation twice yields the exact same result as applying it once:

```rust
proptest! {
    #[test]
    fn normalize_path_is_idempotent(raw in "[a-z0-9/._-]{0,80}") {
        let once = normalize_path(&raw);
        let twice = normalize_path(&once);
        prop_assert_eq!(once, twice);
    }
}
```

## 3. Oracle / Differential Testing

Compare a fast, complex, or optimized implementation against a simple, obviously correct reference model:

```rust
proptest! {
    #[test]
    fn fast_radix_sort_matches_std_sort(mut xs in prop::collection::vec(any::<u32>(), 0..256)) {
        let mut expected = xs.clone();
        expected.sort_unstable();
        radix_sort(&mut xs);
        prop_assert_eq!(xs, expected);
    }
}
```

## 4. Algebraic & Structural Invariants

When no oracle exists, assert properties that must always hold:
- **Conservation:** total balance across transfers stays constant; compression + decompression preserves byte length.
- **Monotonicity / ordering:** adding an element never decreases set cardinality; `x <= y => f(x) <= f(y)`.
- **Commutativity / associativity:** merge operations (CRDTs, set unions, monoids).
- **Totality (no-panic):** parsers on arbitrary `&[u8]` or `&str` return `Ok(_)` or `Err(_)` and never panic.

## 5. Model-Based State Machine Testing

Generate a `Vec<Op>` of commands, apply each to both the real stateful system (e.g., an LRU cache or ring buffer) and a trivial `HashMap`/`VecDeque` model, and assert observable outputs match after every step:

```rust
#[derive(Debug, Clone)]
enum CacheOp {
    Put(u8, u16),
    Get(u8),
    Remove(u8),
}

// Generate Vec<CacheOp> of length 0..100 and step both SUT and reference model.
```

Tip: keep the key space small (e.g., `0u8..8`) so collisions, overwrites, and evictions actually happen frequently.
