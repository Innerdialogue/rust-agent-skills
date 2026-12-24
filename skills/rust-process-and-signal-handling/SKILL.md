---
name: rust-process-and-signal-handling
description: Use this when spawning subprocesses with std::process::Command or tokio::process::Command, preventing shell injection and stdout/stderr pipe deadlocks, enforcing child timeouts and kill_on_drop, or handling OS signals (SIGINT, SIGTERM) cleanly.
---

# Rust Process and Signal Handling

Pass arguments as arrays directly to `Command`, never through a shell string; drain `stdout` and `stderr` concurrently to prevent pipe deadlocks; bound child lifetime with explicit timeouts and cleanup; and handle `SIGINT`/`SIGTERM` explicitly so processes exit cleanly.

## When to Use (and When Not To)

- **Use this skill** when invoking external tools with `std::process::Command` or `tokio::process::Command`, capturing or streaming child I/O, killing timed-out children, or wiring `ctrlc` / `tokio::signal` handlers.
- **Do not use this skill** for:
  - Draining Tokio services and flushing pools on shutdown (use `rust-graceful-shutdown`).
  - Designing CLI flags or subcommands (use `rust-clap-cli-design`).
  - Setting process exit codes and terminal output formatting (use `rust-terminal-ux-and-exit-codes`).

## Core Rules

1. **Never pass untrusted input through `sh -c` or `cmd /C`.** Use `Command::new(program).args([...])` so arguments are passed via `execve`/`CreateProcess` without shell parsing or injection. See [references/subprocess-safety-checklist.md](references/subprocess-safety-checklist.md).
2. **Avoid pipe deadlocks when capturing both `stdout` and `stderr`.** If you set both to `Stdio::piped()` and read `stdout` to EOF before reading `stderr`, a child that fills the ~64 KiB `stderr` pipe buffer will block forever. Use `Command::output()` (which drains both safely) or read them concurrently on separate threads/tasks.
3. **Always reap spawned children (`wait()` / `wait_with_output()`).** Dropping a `std::process::Child` does **not** kill or wait for the child—it leaves a zombie process on Unix. In async code, set `.kill_on_drop(true)` on `tokio::process::Command` so cancelled futures do not leak runaway processes.
4. **Enforce timeouts on untrusted or external commands.** Bound execution time, kill the child on expiry, and call `wait()` after `kill()` to reap it.
5. **Handle `SIGINT` and `SIGTERM` cleanly across platforms.** Use `ctrlc` for synchronous binaries and `tokio::signal` for async binaries, gating Unix-only signals (`SIGTERM`) behind `#[cfg(unix)]`. See [references/signal-handling-cross-platform.md](references/signal-handling-cross-platform.md).

## Concrete Before / After Patterns

### Preventing Shell Injection and Pipe Deadlocks

**Before (shell injection + deadlock if `stderr` fills pipe):**
```rust
use std::io::Read;
use std::process::{Command, Stdio};

fn run_grep(pattern: &str, file: &str) -> std::io::Result<String> {
    // BUG 1: shell injection via pattern or file!
    let mut child = Command::new("sh")
        .args(["-c", &format!("grep {pattern} {file}")])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;

    // BUG 2: reading stdout before stderr can deadlock!
    let mut out = String::new();
    child.stdout.take().unwrap().read_to_string(&mut out)?;
    let _ = child.wait()?;
    Ok(out)
}
```

**After (direct `Command::new` arg array + `output()` drains both pipes safely):**
```rust
use std::io;
use std::path::Path;
use std::process::Command;

fn run_grep(pattern: &str, file: &Path) -> io::Result<String> {
    let output = Command::new("grep")
        .arg("--")
        .arg(pattern)
        .arg(file)
        .output()?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        return Err(io::Error::other(format!(
            "grep exited with {}: {}",
            output.status,
            stderr.trim()
        )));
    }
    String::from_utf8(output.stdout)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))
}
```

### Async Subprocess with Timeout and `kill_on_drop(true)`

**Before (cancelling the timeout leaves the child running in the background):**
```rust
use std::time::Duration;
use tokio::process::Command;

async fn run_check() -> std::io::Result<()> {
    let fut = Command::new("my-linter").output();
    let _ = tokio::time::timeout(Duration::from_secs(5), fut).await;
    Ok(())
}
```

**After (`kill_on_drop(true)` + explicit timeout error handling):**
```rust
use std::io;
use std::time::Duration;
use tokio::process::Command;

async fn run_check() -> io::Result<std::process::Output> {
    let child = Command::new("my-linter")
        .kill_on_drop(true)
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .spawn()?;

    match tokio::time::timeout(Duration::from_secs(5), child.wait_with_output()).await {
        Ok(res) => res,
        Err(_) => Err(io::Error::new(io::ErrorKind::TimedOut, "my-linter timed out")),
    }
}
```

## Anti-Patterns & Stop Rules

- **Interpolating user strings into `sh -c` / `cmd /C`**—always pass arguments individually via `.arg()` / `.args()`, and insert `"--"` before positional filenames that might start with `-`.
- **Ignoring `output.status.success()`**—`Command::output()` returns `Ok(output)` even when the child exited with a non-zero code or was killed by a signal.
- **Calling `child.kill()` without `child.wait()`**—leaves zombie entries in the process table.
- **Doing heavy work or non-async-signal-safe calls inside raw signal handlers**—set an `AtomicBool` flag or send through a signal-safe channel (`ctrlc` / `tokio::signal`) and exit from the main loop.
- **Verification & Budget Mode:** Test subprocess helpers with fast built-in commands or small test binaries, including non-zero exit and timeout paths. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/subprocess-safety-checklist.md](references/subprocess-safety-checklist.md) — Arg injection defenses, pipe deadlock avoidance, environment sanitization, and exit-status inspection.
- [references/signal-handling-cross-platform.md](references/signal-handling-cross-platform.md) — `ctrlc` vs `tokio::signal`, Unix `SIGTERM` vs Windows `Ctrl+C`, and clean cancellation loops.
