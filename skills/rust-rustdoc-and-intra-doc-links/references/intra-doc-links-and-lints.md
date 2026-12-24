# Intra-Doc Links and Rustdoc Lints

Deep reference for link syntax, resolution behaviour, disambiguation, and the lints that guard them.

## Link forms

| Form | Example | Notes |
| --- | --- | --- |
| Shortcut | `[`Config`]` | Most common; resolves by name from current module |
| Labelled shortcut | `[the config][`Config`]` | Custom visible text |
| Inline target | `[the configuration](crate::config::Config)` | Custom label with explicit target path; if the label already resolves to the same item, `redundant_explicit_links` warns |
| Collapsed | `[`Config`][]` | Equivalent to shortcut |
| Plain Markdown URL | `[docs](https://example.com)` | For external resources only |

Paths may be qualified: `crate::a::b::Item`, `self::Item`, `super::Item`, or start with a dependency crate name.

Namespace suffixes in paths:

- `foo()` or `fn@foo`: value namespace function.
- `foo!` or `macro@foo`: macro namespace.
- `Foo` alone: type namespace first, then others.

## Resolution order (practical view)

1. Items in the current module (including imports and re-exports).
2. Associated items when written as `Type::method`.
3. Primitive types (`str`, `u8`, `slice`) and standard library paths.

If resolution fails, rustdoc emits `broken_intra_doc_links`. If it finds several candidates, it emits an ambiguity warning listing them; add a disambiguator or a full path.

## Links from different doc positions

- Docs on a module resolve relative to that module.
- Docs on an item inside a module resolve relative to the containing module.
- Impl block docs and trait item docs resolve in the module where the impl or trait lives.
- Re-exported items keep their original docs, so links inside them resolve in the original module. Prefer paths that work from the defining module.

## Common link failures and fixes

| Warning symptom | Likely cause | Fix |
| --- | --- | --- |
| Unresolved link to `Foo` | Typo, item renamed, or not in scope | Fix spelling or use `crate::path::Foo` |
| Unresolved link to a private item | Public docs link to `pub(crate)` item | Make the target public, or drop the link / use plain code |
| Ambiguous link | Same name in type, value, or macro namespace | Add `fn@`, `struct@`, `macro@`, or `foo()` |
| Link to feature-gated item fails in default build | Target compiled out | Build docs with the feature, or gate the linking doc text with matching `cfg` |
| Link to dependency item fails | Dependency docs not available or item private | Use the public re-export path, or a URL to that crate's docs |
| Link inside ``` fences treated as code | Links are not resolved inside code blocks | Put links in prose |

## Rustdoc and doc-related lints

| Lint | Default | Catches | Recommended setting |
| --- | --- | --- | --- |
| `rustdoc::broken_intra_doc_links` | warn | Links that do not resolve | `deny` for libraries |
| `rustdoc::private_intra_doc_links` | allow | Public docs linking to private items | `warn` |
| `rustdoc::missing_crate_level_docs` | allow | No `//!` crate docs | `warn` |
| `rustdoc::invalid_codeblock_attributes` | warn | Unknown doctest attributes | leave; denied by `-D warnings` |
| `rustdoc::bare_urls` | warn | URLs not wrapped in `<>` | leave |
| `rustdoc::invalid_html_tags` | warn | Malformed HTML in docs | leave |
| `missing_docs` | allow | Public items without docs | `warn` then `deny` for libraries |
| `rustdoc::redundant_explicit_links` | allow | `[`X`](X)` where shortcut works | optional `warn` |

Configure in `src/lib.rs` or `Cargo.toml`:

```toml
[lints.rustdoc]
broken_intra_doc_links = "deny"
private_intra_doc_links = "warn"
missing_crate_level_docs = "warn"
```

Workspace inheritance: define under `[workspace.lints.rustdoc]` and opt in per member with `[lints] workspace = true`.

## Verification commands

```bash
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --no-default-features
cargo rustdoc --lib -- -D rustdoc::broken_intra_doc_links
```

Checklist:

- [ ] Every public module has a one-line summary.
- [ ] Crate root has `//!` overview and quick start.
- [ ] All intra-doc links resolve in both `--all-features` and `--no-default-features` doc builds.
- [ ] No public doc links to private items.
- [ ] Ambiguous names disambiguated.
- [ ] CI denies rustdoc warnings.
