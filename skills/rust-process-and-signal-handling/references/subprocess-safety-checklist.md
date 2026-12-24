# Subprocess Safety Checklist

## Argument & Environment Hygiene

1. **No shell interpolation:** Use `Command::new(bin).arg(a).arg(b)`.
2. **Guard leading dashes:** For tools that accept flags and filenames (`grep`, `git`, `rm`), pass `.arg("--")` before untrusted positional arguments so `-rf` is not interpreted as a flag.
3. **Sanitize inherited environment when needed:** By default, `Command` inherits the parent's environment (including secrets). For untrusted or isolated child tools, call `.env_clear()` and pass only required variables (`PATH`, `LANG`, etc.) via `.env()`.
4. **Set `current_dir` explicitly** rather than relying on global `std::env::set_current_dir` (which mutates process-wide state and races with other threads).

## Pipe Deadlock Rules

| Pattern | Safe? | Why |
| --- | --- | --- |
| `Command::new(...).output()` | Yes | Drains `stdout` and `stderr` concurrently |
| `Stdio::inherit()` or `Stdio::null()` | Yes | No unread pipe buffer to fill |
| Piped `stdout` + `stderr`, read sequentially | **No** | Deadlocks when the unread pipe fills (~64 KiB) |
| Piped `stdout` + `stderr`, read on 2 threads / `tokio::join!` | Yes | Both pipes drain concurrently |
| Piped `stdin`, write large payload then `wait_with_output()` | **Careful** | Write `stdin` on a separate thread/task and **drop** `stdin` handle to send EOF |

## Inspecting `ExitStatus`

- `status.success()` is `true` only when exit code is `0`.
- `status.code()` returns `None` on Unix if the child was terminated by a signal; inspect `std::os::unix::process::ExitStatusExt::signal(&status)` behind `#[cfg(unix)]` for clear diagnostics.
