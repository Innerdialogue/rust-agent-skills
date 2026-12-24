# Clap Derive Patterns

## Essential Derive Attributes

| Need | Attribute / Idiom | Notes |
| --- | --- | --- |
| Root CLI struct | `#[derive(Parser)]` + `#[command(version, about)]` | Pulls version/about from `Cargo.toml` |
| Subcommands | `#[derive(Subcommand)]` | Doc comments on variants become subcommand summaries |
| Reusable flag group | `#[derive(Args)]` + `#[command(flatten)]` | Keeps shared flags DRY without making them global |
| Fixed string choices | `#[derive(ValueEnum, Clone, Copy)]` | Generates valid values in `--help` and shell completions |
| Countable verbosity | `#[arg(short, long, action = clap::ArgAction::Count)]` | Supports `-v`, `-vv`, `-vvv` as `u8` |
| Env fallback | `#[arg(long, env = "APP_TIMEOUT")]` | Requires `clap` `env` feature; CLI flag overrides env |
| Mutual exclusion | `#[arg(long, conflicts_with = "quiet")]` or `#[group(multiple = false)]` | Enforced at parse time with clear error messages |
| Custom validation | `#[arg(long, value_parser = parse_non_empty)]` | Fails fast with argument context before app logic runs |

## Custom `value_parser` Example

```rust
fn parse_port(s: &str) -> Result<u16, String> {
    let port: u16 = s.parse().map_err(|_| format!("'{s}' is not a valid port number"))?;
    if port == 0 {
        return Err("port must be between 1 and 65535".to_string());
    }
    Ok(port)
}
```

## Shell Completions with `clap_complete`

Add a dedicated subcommand so users can generate completions on demand:

```rust
use clap::CommandFactory;
use clap_complete::{generate, Shell};

pub fn print_completions(shell: Shell) {
    let mut cmd = crate::Cli::command();
    let bin_name = cmd.get_name().to_string();
    generate(shell, &mut cmd, bin_name, &mut std::io::stdout());
}
```

## Precedence Checklist

1. **Explicit CLI flag** (`--timeout 30`) wins over everything.
2. **Environment variable** (`APP_TIMEOUT=30`) applies when the flag is omitted.
3. **Config file** (if used) sits below env vars; use `Option<T>` on the CLI struct so you can distinguish "user omitted flag" from "user passed default" before merging (see `rust-config-and-env-loading`).
4. **Compiled default** applies last.
