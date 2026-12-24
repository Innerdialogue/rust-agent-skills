---
name: rust-clap-cli-design
description: Use this when designing or refactoring Rust command-line interfaces with clap derive (Parser, Subcommand, ValueEnum), defining flag/env precedence, generating shell completions, or separating CLI argument parsing from testable library logic.
---

# Rust Clap CLI Design

Treat the CLI layer as a thin, declarative adapter over a pure library API. Use `clap`'s derive macros for type-safe parsing, explicit help text, predictable precedence, and zero-boilerplate validation.

## When to Use (and When Not To)

- **Use this skill** when building or reviewing a Rust CLI with `clap`, structuring subcommands and flags, wiring environment-variable fallbacks, generating shell completions with `clap_complete`, or making CLI parsing unit-testable.
- **Do not use this skill** for:
  - `stdout` vs `stderr`, TTY detection, `NO_COLOR`, JSON output, or exit codes (use `rust-terminal-ux-and-exit-codes`).
  - Layered config file + env + CLI merging and secret redaction (use `rust-config-and-env-loading`).
  - Spawning child processes or handling OS signals (use `rust-process-and-signal-handling`).

## Core Rules

1. **Prefer `clap` derive macros over manual `Arg` builders.** Define `#[derive(Parser)]`, `#[derive(Subcommand)]`, `#[derive(Args)]`, and `#[derive(ValueEnum)]` structs so argument types, defaults, and doc-comment help text stay in sync. See [references/clap-derive-patterns.md](references/clap-derive-patterns.md).
2. **Parse directly into domain types.** Use `PathBuf`, `ValueEnum`, `SocketAddr`, or custom `value_parser` functions instead of accepting raw `String` and re-parsing deeper in the app.
3. **Keep `main.rs` thin and push execution into `lib.rs`.** Parse CLI args at the edge, convert them into a plain command/config struct, and pass that to a library function that returns `Result`. Never call `std::process::exit` inside library code. See [references/cli-library-separation.md](references/cli-library-separation.md).
4. **Make flag/env/default precedence explicit.** Enable `clap`'s `env` feature only when needed, document env var names in help text, and follow standard precedence: CLI flag > environment variable > default value.
5. **Ship shell completions and version metadata cleanly.** Use `#[command(version, about, long_about = None)]` and offer a `completions` subcommand backed by `clap_complete::generate` rather than hand-writing completion scripts.
6. **Test CLI parsing with `try_parse_from` and `CommandFactory::debug_assert`.** Catch duplicate short flags, conflicting defaults, and invalid arg definitions in unit tests.

## Concrete Before / After Patterns

### Type-Safe Parsing and Thin Entrypoint

**Before (manual `std::env::args`, stringly-typed flags, exits inside logic):**
```rust
fn main() {
    let args: Vec<String> = std::env::args().collect();
    let format = args.get(1).map(String::as_str).unwrap_or("text");
    if format != "text" && format != "json" {
        eprintln!("invalid format");
        std::process::exit(2);
    }
    let port: u16 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(8080);
    run_server(format, port);
}
```

**After (`clap` derive + `ValueEnum` + testable library boundary):**
```rust
use clap::{Parser, Subcommand, ValueEnum};
use std::path::PathBuf;

#[derive(Debug, Parser)]
#[command(name = "mytool", version, about = "Process and inspect local archives")]
pub struct Cli {
    /// Output format for command results
    #[arg(long, value_enum, default_value_t = OutputFormat::Text, global = true)]
    pub format: OutputFormat,

    #[command(subcommand)]
    pub command: Command,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum OutputFormat {
    Text,
    Json,
}

#[derive(Debug, Subcommand)]
pub enum Command {
    /// Serve the index over HTTP
    Serve {
        /// TCP port to listen on
        #[arg(short, long, env = "MYTOOL_PORT", default_value_t = 8080)]
        port: u16,
        /// Directory containing index files
        #[arg(long)]
        data_dir: PathBuf,
    },
}

#[cfg(test)]
mod tests {
    use super::*;
    use clap::CommandFactory;

    #[test]
    fn verify_cli_definition() {
        Cli::command().debug_assert();
    }

    #[test]
    fn parses_serve_subcommand() {
        let cli = Cli::try_parse_from(["mytool", "serve", "--port", "9090", "--data-dir", "./data"])
            .expect("valid args");
        assert_eq!(cli.format, OutputFormat::Text);
        match cli.command {
            Command::Serve { port, data_dir } => {
                assert_eq!(port, 9090);
                assert_eq!(data_dir, PathBuf::from("./data"));
            }
        }
    }
}
```

### Reusable Flag Groups with `#[command(flatten)]`

**Before (copy-pasting common flags across every subcommand):**
```rust
#[derive(Subcommand)]
enum Command {
    Build { #[arg(long)] config: Option<PathBuf>, #[arg(short, long)] verbose: bool },
    Check { #[arg(long)] config: Option<PathBuf>, #[arg(short, long)] verbose: bool },
}
```

**After (shared `Args` struct flattened cleanly):**
```rust
use clap::{Args, Subcommand};
use std::path::PathBuf;

#[derive(Debug, Args)]
pub struct CommonArgs {
    /// Path to configuration file
    #[arg(long)]
    pub config: Option<PathBuf>,
    /// Increase diagnostic verbosity
    #[arg(short, long, action = clap::ArgAction::Count)]
    pub verbose: u8,
}

#[derive(Debug, Subcommand)]
pub enum Command {
    Build { #[command(flatten)] common: CommonArgs },
    Check { #[command(flatten)] common: CommonArgs },
}
```

## Anti-Patterns & Stop Rules

- **Parsing `std::env::args()` by hand** for anything beyond a single positional argument—edge cases like `--`, combined short flags (`-vv`), `--flag=val`, and `--help` quickly break.
- **Accepting secrets via CLI flags (`--password`, `--api-key`)**—command-line arguments are visible to other users via `ps` / `/proc`. Read secrets from env vars, files, or `stdin` instead.
- **Overusing `global = true` on flags** when they only apply to a subset of subcommands—it confuses `--help` output and hides invalid invocations.
- **Passing `Cli` structs deep into domain modules**—decouple library code from `clap` so callers can invoke the library without depending on CLI parsing.
- **Verification & Budget Mode:** Run `cargo test` (including `Cli::command().debug_assert()`) and check `--help` output for readability before broad workspace runs. Report every check honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/clap-derive-patterns.md](references/clap-derive-patterns.md) — Derive attributes, `ValueEnum`, custom `value_parser`, `env` precedence, and `clap_complete` generation.
- [references/cli-library-separation.md](references/cli-library-separation.md) — Thin `main.rs` / `lib.rs` layout, `try_parse_from` unit tests, and avoiding `clap` leakage into domain crates.
