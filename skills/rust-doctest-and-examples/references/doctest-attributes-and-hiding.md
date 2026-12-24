# Rustdoc Code-Block Attributes and Hidden Boilerplate

## Code-Block Fence Attributes

| Attribute | Compiles? | Runs? | When to use |
|---|---|---|---|
| *(none)* / `rust` | Yes | Yes | Default for all pure/in-memory API examples |
| `no_run` | Yes | No | Network servers, real HTTP requests, filesystem mutations, infinite loops |
| `should_panic` | Yes | Yes (must panic) | Documenting panic preconditions (e.g., out-of-bounds indexing) |
| `compile_fail` | Must fail | No | Illustrating a deliberate compile-time error; specify error code when stable (`compile_fail,E0597`) |
| `ignore` | No | No | Last resort only; explain why in the text immediately above |
| `text` / `toml` / `bash` | No | No | Non-Rust snippets (CLI output, `Cargo.toml`, shell commands) |
| `edition2021` / `edition2024` | Yes | Yes | Explicitly pin edition for an example that relies on edition-specific syntax |

## Hidden Lines (`# `) Rules

- Prefix a line with `# ` (or bare `#` for a hidden blank line) to compile and run it while hiding it from rendered HTML docs.
- Attributes (`#[derive(Debug)]`) are **not** treated as hidden lines; to hide an attribute, write `# #[derive(Debug)]`.
- To show a literal `#` at the start of a line in rendered docs (e.g., inside a raw string), double it: `##`.

## Async Doc-Test Pattern

Avoid pulling a heavy runtime setup into the visible docs:

```rust
/// Fetches the current status from the client.
///
/// ```no_run
/// # async fn run() -> Result<(), my_crate::Error> {
/// let client = my_crate::Client::new("https://api.example.com")?;
/// let status = client.status().await?;
/// assert!(status.healthy);
/// # Ok(())
/// # }
/// ```
```

If the example is pure async (no real network) and you want it to execute, drive it with a hidden `tokio::runtime::Runtime::new()?.block_on(async { ... })` when `tokio` is in `[dev-dependencies]`.
