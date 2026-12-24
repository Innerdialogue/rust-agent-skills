---
name: rust-terminal-ux-and-exit-codes
description: Use this when designing Rust CLI terminal output—separating stdout data from stderr diagnostics, detecting TTYs with std::io::IsTerminal, respecting NO_COLOR, supporting --json output, and returning conventional ExitCode values.
---

# Rust Terminal UX and Exit Codes

Make CLIs equally pleasant for humans in interactive terminals and reliable for scripts in pipelines: send primary data to `stdout` and diagnostics to `stderr`, detect TTYs before emitting ANSI escapes or spinners, respect `NO_COLOR`, support `--json` for structured output, and return conventional exit codes.

## When to Use (and When Not To)

- **Use this skill** when fixing polluted `stdout` in pipes, adding color/TTY detection, designing `--json` machine output, handling broken pipes (`EPIPE`), or standardizing CLI exit codes with `std::process::ExitCode`.
- **Do not use this skill** for:
  - Defining `clap` flags, subcommands, and shell completions (use `rust-clap-cli-design`).
  - Spawning child processes or catching OS signals (use `rust-process-and-signal-handling`).
  - Application-wide `tracing` / OpenTelemetry setup (use `rust-observability-and-tracing`).

## Core Rules

1. **Strict stream separation: `stdout` is for primary data, `stderr` is for everything else.** Progress bars, warnings, error messages, and interactive prompts belong on `stderr` so `mytool list --json | jq` never breaks. See [references/streams-tty-and-color.md](references/streams-tty-and-color.md).
2. **Gate colors, spinners, and prompts on `std::io::IsTerminal` and `NO_COLOR`.** Check `io::stdout().is_terminal()` (or `stderr`) before emitting ANSI escape codes. Disable color whenever `NO_COLOR` is set to a non-empty value (per no-color.org), unless an explicit `--color=always` flag overrides it.
3. **Offer `--json` (or `--format json`) with a stable, typed schema.** Serialize structured data with `serde_json` directly to `stdout` without mixing human prose into the same stream.
4. **Return `std::process::ExitCode` from `main()` with conventional codes.** Never call `std::process::exit()` mid-function (it skips `Drop` destructors and unflushed buffers). Use `0` for success, `1` for general/runtime failure, and `2` for CLI usage/argument errors. See [references/exit-code-conventions.md](references/exit-code-conventions.md).
5. **Handle `ErrorKind::BrokenPipe` cleanly.** When a user runs `mytool list | head -n 5`, `stdout` closes early; exit cleanly instead of panicking on `println!`.

## Concrete Before / After Patterns

### Stream Separation, Color Gating, and Clean `ExitCode`

**Before (mixes logs into `stdout`, always emits ANSI codes, panics on broken pipe, skips destructors):**
```rust
fn main() {
    println!("Loading items..."); // Pollutes stdout!
    println!("\x1b[32mOK\x1b[0m: 42 items"); // ANSI codes even when piped!
    if something_failed() {
        println!("Error: failed"); // Error on stdout!
        std::process::exit(1); // Skips Drop!
    }
}
```

**After (clean `stdout`/`stderr` split, `IsTerminal` + `NO_COLOR`, `BrokenPipe` handling, `ExitCode`):**
```rust
use std::io::{self, IsTerminal, Write};
use std::process::ExitCode;

#[derive(Clone, Copy)]
enum ColorChoice {
    Auto,
    Always,
    Never,
}

fn use_color(choice: ColorChoice, stream_is_tty: bool) -> bool {
    match choice {
        ColorChoice::Always => true,
        ColorChoice::Never => false,
        ColorChoice::Auto => {
            let no_color = std::env::var_os("NO_COLOR").is_some_and(|v| !v.is_empty());
            stream_is_tty && !no_color
        }
    }
}

fn run(as_json: bool, color: ColorChoice) -> io::Result<()> {
    let mut out = io::stdout().lock();
    let mut err = io::stderr().lock();

    if as_json {
        writeln!(out, r#"{{"count":42}}"#)?;
    } else if use_color(color, io::stdout().is_terminal()) {
        writeln!(out, "\x1b[32m42 items\x1b[0m")?;
    } else {
        writeln!(out, "42 items")?;
    }

    writeln!(err, "note: completed scan")?;
    out.flush()
}

fn main() -> ExitCode {
    match run(false, ColorChoice::Auto) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) if e.kind() == io::ErrorKind::BrokenPipe => ExitCode::SUCCESS,
        Err(e) => {
            let _ = writeln!(io::stderr(), "error: {e}");
            ExitCode::FAILURE
        }
    }
}
```

## Anti-Patterns & Stop Rules

- **Printing banners, spinners, or "Done!" messages to `stdout`**—breaks shell pipelines and JSON consumers.
- **Ignoring `NO_COLOR` or emitting ANSI codes when `!is_terminal()`**—pollutes redirected log files and CI logs with raw `^[[32m` escapes.
- **Using `println!` in streaming CLIs without handling `BrokenPipe`**—panics with `failed printing to stdout: Broken pipe` when piped to `head`.
- **Calling `std::process::exit()` inside library functions**—bypasses `Drop`, leaves temp files behind, and makes code untestable.
- **Verification & Budget Mode:** Unit-test color-decision logic (TTY on/off, `NO_COLOR` set/empty/unset, `--color=always|never`), JSON output validity, and exit code mapping. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/streams-tty-and-color.md](references/streams-tty-and-color.md) — `stdout`/`stderr` rules, `IsTerminal`, `NO_COLOR`, `--json` schemas, and `BrokenPipe`.
- [references/exit-code-conventions.md](references/exit-code-conventions.md) — Standard `0`/`1`/`2` exit codes, `sysexits.h` conventions, and signal exit offsets.
