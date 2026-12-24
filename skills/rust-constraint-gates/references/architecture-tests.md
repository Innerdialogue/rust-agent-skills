# Executable Architecture and Contract Tests

Some invariants cannot be expressed by `rustc`, lints, or Cargo: "no `.unwrap()` in production code" when Clippy is not configured, "`storage` must not use `crate::http`", "no new dependencies without review". Encode them as ordinary integration tests in `tests/` so `cargo test` enforces them with zero extra dependencies.

## Pattern

```rust
// tests/architecture.rs
use std::fs;
use std::path::Path;

#[test]
fn production_code_has_no_unwrap() {
    let src = Path::new(env!("CARGO_MANIFEST_DIR")).join("src");
    let mut violations = Vec::new();
    for entry in fs::read_dir(&src).unwrap() {
        let path = entry.unwrap().path();
        if path.extension().is_some_and(|e| e == "rs") {
            let text = fs::read_to_string(&path).unwrap();
            for (i, line) in text.lines().enumerate() {
                if line.contains(".unwrap()") {
                    violations.push(format!("{}:{}", path.display(), i + 1));
                }
            }
        }
    }
    assert!(violations.is_empty(), "architecture gate violated: {:?}", violations);
}
```

`env!("CARGO_MANIFEST_DIR")` is the crate root at compile time, so the test works from any working directory.

## Rules worth encoding

| Rule | What the test inspects |
|------|------------------------|
| No panicking shortcuts in production code | `.unwrap()`, `.expect(`, `panic!(`, `todo!(`, `unimplemented!(`, `dbg!(` in `src/`, excluding `#[cfg(test)]` modules |
| Module dependency direction | `use crate::...` lines: e.g. `src/domain/` must not mention `crate::http` |
| Layering across workspace crates | `Cargo.toml` `[dependencies]` of each member, or `cargo metadata` JSON parsed minimally |
| Dependency allow-list | `[dependencies]` keys compared with an approved list |
| Lint configuration present | `[lints]` table or `workspace = true` in each member manifest |
| Public API facade | No `pub mod` declarations at the crate root for internal modules |

## Keeping these tests high-signal

- Skip comments and string literals, or the gate flags documentation that mentions `.unwrap()`.
- Skip `#[cfg(test)]` modules, where `unwrap` is normal.
- Recurse into subdirectories of `src/`.
- Fail with a message that names the rule and lists every `file:line`, so the fix is obvious.
- Assert that at least one source file was scanned; an empty scan that passes is a false green.
- Keep the scanner simple. If a lint expresses the rule and Clippy is part of the project's toolchain, prefer the lint.
- Treat edits that weaken the test (removed patterns, added ignores, `#[ignore]`) as review findings.

## Limits

Text scanning is approximate: it does not understand macros, multi-line constructs, or raw strings perfectly. Use it for conventions, not for safety guarantees. For safety-critical invariants, use types or `unsafe` audits instead.

The fixture pair `fixtures/c-architecture-test-gate/` contains a complete scanner that ignores comments, string literals, and `#[cfg(test)]` modules.
