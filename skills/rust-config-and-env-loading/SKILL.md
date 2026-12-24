---
name: rust-config-and-env-loading
description: Use this when designing layered Rust configuration loading (defaults < file < env < CLI flags), enforcing strict serde deserialization with deny_unknown_fields, validating config at startup, or keeping secrets out of config files and logs.
---

# Rust Config and Env Loading

Load configuration once at startup in a strict, predictable precedence order, reject unknown keys and invalid values immediately, and wrap secrets so they can never leak into logs or debug output.

## When to Use (and When Not To)

- **Use this skill** when combining config files (TOML/YAML/JSON), environment variables, and CLI overrides; adding startup validation; or preventing accidental secret exposure in `Debug`/`Display` logs.
- **Do not use this skill** for:
  - Designing CLI flags and subcommands with `clap` (use `rust-clap-cli-design`).
  - Atomic config file writes on disk (use `rust-filesystem-and-path-safety`).
  - Structured logging/tracing setup beyond secret redaction (use `rust-observability-and-tracing`).

## Core Rules

1. **Enforce one clear precedence order: defaults < config file < environment variables < CLI flags.** Use an intermediate partial struct with `Option<T>` fields for file/env/CLI layers so you can tell "omitted" from "explicitly set to default", then materialize a validated final `Config`. See [references/config-precedence-and-validation.md](references/config-precedence-and-validation.md).
2. **Use `#[serde(deny_unknown_fields)]` on config structs.** Silent typo acceptance (`timout_secs` instead of `timeout_secs`) causes production outages; fail fast on unknown keys unless forward-compatibility is explicitly required.
3. **Validate invariants at startup into strong types.** Reject zero ports, empty URLs, out-of-range timeouts, or invalid paths before binding sockets or spawning workers. Parse into typed values (`NonZeroU16`, `Duration`, `Url`, `SocketAddr`).
4. **Never log or `#[derive(Debug)]` raw secrets.** Keep API keys, tokens, and database passwords out of committed config files; load them from environment variables or secret files, and wrap them in a redacted `SecretString` type whose `Debug` prints `[REDACTED]`. See [references/secrets-in-config.md](references/secrets-in-config.md).
5. **Avoid scattering `std::env::var` across domain modules.** Read environment variables in one dedicated config loader at startup and pass typed config structs down explicitly.

## Concrete Before / After Patterns

### Strict Deserialization + Fail-Fast Startup Validation

**Before (typos silently ignored, raw `String` secrets printed in `Debug`, scattered `env::var`):**
```rust
use serde::Deserialize;

#[derive(Debug, Deserialize)]
struct AppConfig {
    #[serde(default = "default_port")]
    port: u16,
    api_token: String, // Printed in plaintext by Debug!
}
fn default_port() -> u16 { 8080 }
```

**After (`deny_unknown_fields`, redacted secret wrapper, explicit validation):**
```rust
use serde::Deserialize;
use std::fmt;
use std::num::NonZeroU16;

#[derive(Clone, Deserialize)]
#[serde(transparent)]
pub struct SecretString(String);

impl SecretString {
    pub fn expose(&self) -> &str {
        &self.0
    }
}

impl fmt::Debug for SecretString {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("[REDACTED]")
    }
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct RawFileConfig {
    port: Option<u16>,
    request_timeout_secs: Option<u64>,
}

#[derive(Debug)]
pub struct AppConfig {
    pub port: NonZeroU16,
    pub request_timeout: std::time::Duration,
    pub api_token: SecretString,
}

pub fn load_config(
    file: RawFileConfig,
    env_port: Option<u16>,
    cli_port: Option<u16>,
    api_token: Option<String>,
) -> Result<AppConfig, String> {
    let raw_port = cli_port.or(env_port).or(file.port).unwrap_or(8080);
    let port = NonZeroU16::new(raw_port).ok_or("port must be between 1 and 65535")?;

    let timeout_secs = file.request_timeout_secs.unwrap_or(30);
    if timeout_secs == 0 || timeout_secs > 3600 {
        return Err("request_timeout_secs must be between 1 and 3600".into());
    }

    let token = api_token
        .filter(|s| !s.trim().is_empty())
        .ok_or("missing required APP_API_TOKEN")?;

    Ok(AppConfig {
        port,
        request_timeout: std::time::Duration::from_secs(timeout_secs),
        api_token: SecretString(token),
    })
}
```

## Anti-Patterns & Stop Rules

- **Using `#[derive(Debug)]` on structs containing raw `String` credentials**—a single `tracing::info!(?config)` leaks secrets into logs.
- **Calling `std::env::var` inside request handlers or deep library functions**—makes testing fragile and hides configuration requirements until runtime.
- **Merging CLI structs that already have `default_value_t` over a config file**—the CLI default will overwrite the config file's value! Use `Option<T>` on the CLI struct and apply defaults last.
- **Printing secret values in validation error messages** (e.g. `invalid token '{val}'`)—report the field name and rule violated, never the secret value.
- **Verification & Budget Mode:** Unit-test precedence (CLI > env > file > default), unknown-field rejection, invalid-value errors, and `format!("{config:?}")` redaction. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/config-precedence-and-validation.md](references/config-precedence-and-validation.md) — Layering pattern with `Option<T>` partial structs, `deny_unknown_fields`, and startup validation rules.
- [references/secrets-in-config.md](references/secrets-in-config.md) — Redacted wrappers, `secrecy` crate patterns, `*_FILE` secret loading, and log-safety checks.
