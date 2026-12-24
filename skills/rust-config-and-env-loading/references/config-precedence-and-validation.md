# Config Precedence and Startup Validation

## Standard Layering Order (Lowest to Highest Priority)

1. **Compiled defaults** (documented safe baseline)
2. **Config file** (e.g. `config.toml` or `--config /path/to/config.toml`)
3. **Environment variables** (e.g. `MYAPP_PORT=9000`)
4. **CLI flags** (e.g. `--port 9000`)

## Avoiding the Default-Shadowing Bug

If `clap` defines `#[arg(long, default_value_t = 8080)]`, you cannot tell whether the user passed `--port 8080` or omitted `--port`. Instead:
- Define `pub port: Option<u16>` on both `CliArgs` and `FileConfig`.
- Resolve with `cli.port.or(env.port).or(file.port).unwrap_or(8080)`.
- Document the effective default in the `clap` doc comment.

## Startup Validation Checklist

- **Unknown keys:** Annotate file structs with `#[serde(deny_unknown_fields)]` so typos fail immediately.
- **Bounds & units:** Include units in key names (`timeout_secs`, `max_body_bytes`) and convert to `Duration` / `NonZeroUsize` during validation.
- **Cross-field invariants:** Check relationships (e.g. `min_connections <= max_connections`, TLS `cert_path` and `key_path` both present when TLS is enabled) before returning `Ok(Config)`.
- **Testable loader:** Pass an env lookup closure or map into `load_config` in tests so unit tests never mutate process-wide environment variables in parallel.
