# Structure-Aware Fuzzing with `arbitrary`

## Feature-Gating `arbitrary` in Your Library Crate

Avoid pulling `arbitrary` into production dependency trees by making it an optional feature:

```toml
# Cargo.toml
[dependencies]
arbitrary = { version = "1", features = ["derive"], optional = true }

[features]
arbitrary = ["dep:arbitrary"]
```

```rust
#[cfg_attr(feature = "arbitrary", derive(arbitrary::Arbitrary))]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub kind: FrameKind,
    pub payload: Vec<u8>,
}
```

Enable the feature inside `fuzz/Cargo.toml`:

```toml
[dependencies]
my_crate = { path = "..", features = ["arbitrary"] }
arbitrary = { version = "1", features = ["derive"] }
libfuzzer_sys = "0.4"
```

## Custom `Arbitrary` Implementation with Bounded Sizes

When a derived `Arbitrary` generates inputs that violate domain preconditions or blow up memory, implement `Arbitrary` manually using `Unstructured`:

```rust
use arbitrary::{Arbitrary, Result, Unstructured};

#[derive(Debug)]
pub struct SmallMatrix {
    pub rows: usize,
    pub cols: usize,
    pub data: Vec<f64>,
}

impl<'a> Arbitrary<'a> for SmallMatrix {
    fn arbitrary(u: &mut Unstructured<'a>) -> Result<Self> {
        let rows = u.int_in_range(1..=16)?;
        let cols = u.int_in_range(1..=16)?;
        let mut data = Vec::with_capacity(rows * cols);
        for _ in 0..(rows * cols) {
            data.push(u.arbitrary()?);
        }
        Ok(Self { rows, cols, data })
    }
}
```

## Differential Fuzzing Pattern

Compare your implementation against a reference crate or simpler slow algorithm:

```rust
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    let fast = my_crate::parse_varint(data);
    let slow = reference_parse_varint(data);
    assert_eq!(fast.ok(), slow.ok());
});
```
