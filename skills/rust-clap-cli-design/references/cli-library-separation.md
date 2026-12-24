# Separating CLI Parsing from Library Logic

## Recommended Crate Layout

```text
src/
  main.rs   # Parses Cli, initializes logging, calls lib::run, maps Result -> ExitCode
  cli.rs    # #[derive(Parser)] structs and ValueEnums (or inside main.rs for small binaries)
  lib.rs    # Pure domain API accepting plain structs, returning Result<T, AppError>
```

## Why Separate `Cli` from Domain Options

- **Unit testing without spawning processes:** Library functions can be tested directly with plain structs and in-memory `Read`/`Write` streams.
- **No `clap` dependency in library consumers:** If another crate or integration test calls your library, it does not pull in `clap` or parse argv.
- **Clean error handling:** `main.rs` is the single place that formats user-facing errors to `stderr` and chooses an `ExitCode`.

## Minimal `main.rs` Skeleton

```rust
use clap::Parser;
use std::process::ExitCode;

fn main() -> ExitCode {
    let cli = mytool::cli::Cli::parse();
    match mytool::run(cli.into_request()) {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("error: {err}");
            ExitCode::FAILURE
        }
    }
}
```

## Testing Checklist

1. Add a unit test calling `Cli::command().debug_assert()` to validate all `clap` attributes at test time.
2. Test representative valid invocations with `Cli::try_parse_from([...])`.
3. Test invalid combinations (missing required args, conflicting flags, bad enum values) and assert `try_parse_from` returns `Err`.
4. Avoid mutating process-wide env vars in parallel unit tests when testing `env = "..."` flags; pass explicit args or isolate env-dependent tests.
