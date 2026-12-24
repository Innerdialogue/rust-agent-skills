# Additive Feature Patterns

Companion to [`../SKILL.md`](../SKILL.md).

## 1. What "additive" means in practice

A feature is additive when, for every pair of feature sets S ⊆ T:

- Every public item available with S is available with T, with the same name, signature, and meaning.
- Every program that compiles with S still compiles with T (no new conflicting impls, and no new ambiguity that breaks existing calls unless documented).
- Behaviour of existing items does not change because T is enabled.

Quick test: build a downstream crate that uses only default items, then rebuild it while a second dependency enables one of your features. Outputs and compilation should not change.

## 2. Pattern catalogue

### Add new items

```rust
#[cfg(feature = "serde")]
impl serde::Serialize for Record {
    fn serialize<S: serde::Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        // ...
        s.serialize_str(&self.name)
    }
}
```

Guard both the impl and any helper items. Ensure no two features add overlapping impls for the same trait and type.

### Runtime selection instead of cfg switching

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[non_exhaustive]
pub enum HashKind {
    Simple,
    Fast,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct UnsupportedHash(pub HashKind);

pub fn checksum_with(kind: HashKind, data: &[u8]) -> Result<u64, UnsupportedHash> {
    match kind {
        HashKind::Simple => Ok(simple_hash(data)),
        HashKind::Fast => {
            #[cfg(feature = "fast")]
            {
                Ok(fast_hash(data))
            }
            #[cfg(not(feature = "fast"))]
            {
                let _ = data;
                Err(UnsupportedHash(kind))
            }
        }
    }
}
```

The caller states intent; enabling `fast` elsewhere never changes what existing callers get.

### Type selection (generic backend)

```rust
pub trait Compressor {
    fn compress(&self, input: &[u8]) -> Vec<u8>;
}

#[derive(Debug, Default, Clone, Copy)]
pub struct DefaultCompressor;

impl Compressor for DefaultCompressor {
    fn compress(&self, input: &[u8]) -> Vec<u8> {
        input.to_vec()
    }
}

#[cfg(feature = "fast-compress")]
pub struct FastCompressor;

pub struct Encoder<C = DefaultCompressor> {
    compressor: C,
}

impl<C: Compressor> Encoder<C> {
    pub fn new(compressor: C) -> Self {
        Self { compressor }
    }

    pub fn encode(&self, input: &[u8]) -> Vec<u8> {
        self.compressor.compress(input)
    }
}
```

### Separate crates for conflicting backends

```text
acme-core            # defines trait Transport
acme-transport-a     # impl Transport using stack A
acme-transport-b     # impl Transport using stack B
acme-cli             # picks one (or both) explicitly
```

Each backend crate can depend on its own heavy stack without features fighting in `acme-core`.

## 3. Exclusive-option decision matrix

| Constraint | Runtime selection | Generic/type selection | Separate crates | `compile_error!` |
|------------|-------------------|------------------------|-----------------|------------------|
| Both backends cheap to compile | Good | Good | Overkill | No |
| Backends pull heavy deps | Acceptable if opt-in features gate each backend | Good | Good | No |
| Backends define conflicting global state (allocator, panic hook, exported symbols) | No | No | Maybe | Last resort |
| Library used widely downstream | Good | Good | Good | Avoid: unification failures hit users indirectly |
| Application/binary crate | Good | Good | Rarely needed | Acceptable (the app controls the graph) |

## 4. `dep:` and weak dependency features

| Syntax | Effect | Since |
|--------|--------|-------|
| `foo = { version = "1", optional = true }` | Creates implicit feature `foo` unless `dep:foo` appears anywhere in `[features]` | always |
| `"dep:foo"` | Enables optional dependency `foo` without creating/using an implicit feature | Cargo 1.60 |
| `"foo/bar"` | Enables `foo` (if optional) **and** its feature `bar` | always |
| `"foo?/bar"` | Enables `bar` on `foo` only if `foo` is already enabled | Cargo 1.60 |
| `"dep:foo"` + `"foo?/bar"` in one feature | Enables `foo` and its `bar` feature | Cargo 1.60 |

Keeping an optional dependency's name out of the feature namespace by renaming it:

```toml
[dependencies]
serde_json_impl = { package = "serde_json", version = "1", optional = true }

[features]
json = ["dep:serde_json_impl"]
```

## 5. Unification diagnosis checklist

- [ ] Does `cargo tree -e features -p <lib>` differ from `cargo tree -e features --workspace` for the library?
- [ ] Does `cargo check -p <lib> --all-targets` pass while `cargo check -p <lib> --no-default-features` fails?
- [ ] Do tests pass only because `[dev-dependencies]` enable a feature? Try `cargo hack check --no-dev-deps` or inspect `cargo tree -e features`.
- [ ] Does any `#[cfg(feature = "...")]` guard miss a use of an optional dependency (error only when the feature is off)?
- [ ] Does a public type or trait impl change when a feature is toggled?
- [ ] Are dependency defaults re-enabled by another crate in the graph (`cargo tree -e features -i <dep>`)?

## 6. Feature aliasing for renames

Keep the old feature name as an alias so downstream manifests keep working:

```toml
[features]
checksum = ["digest"]          # old name forwards to the new one
digest = []
```

Document the alias as deprecated in the crate docs; remove it only in a major release.
