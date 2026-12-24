# Conventional CLI Exit Codes

## Standard Codes

| Code | Constant / Meaning | When to Use |
| --- | --- | --- |
| `0` | `ExitCode::SUCCESS` | Command completed cleanly (including expected `BrokenPipe` on `stdout`) |
| `1` | `ExitCode::FAILURE` | General runtime error (I/O failure, network error, check failed) |
| `2` | `ExitCode::from(2)` | Invalid CLI usage, bad flags, or syntax error (`clap` exits with `2` by default) |
| `128 + N` | Signal termination | E.g. `130` for `SIGINT` (`128 + 2`), `143` for `SIGTERM` (`128 + 15`) |

## Mapping Domain Errors to `ExitCode`

Define a small helper at the binary boundary:

```rust
use std::process::ExitCode;

pub enum CliError {
    Usage(String),
    Runtime(String),
}

impl CliError {
    pub fn exit_code(&self) -> ExitCode {
        match self {
            CliError::Usage(_) => ExitCode::from(2),
            CliError::Runtime(_) => ExitCode::FAILURE,
        }
    }
}
```

Always document non-zero exit codes in `--help` or the README when scripts rely on them (for example, linters or diff tools returning `1` for "issues found" vs `2` for "tool error").
