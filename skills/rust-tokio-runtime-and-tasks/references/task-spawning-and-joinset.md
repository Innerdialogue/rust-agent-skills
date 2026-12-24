# Task Spawning & Structured Concurrency

| Primitive | Needs `Send + 'static`? | Runs in Parallel Across Cores? | Cleanup on Drop | Best For |
| --- | --- | --- | --- | --- |
| `tokio::join!` / `try_join!` | No | No (concurrent on current task) | Drops all sibling futures | Fixed small set of I/O calls sharing borrows |
| `tokio::spawn` | Yes | Yes (on `multi_thread`) | **Detaches** (keeps running) | Long-lived actor/service owned by a supervisor handle |
| `tokio::task::JoinSet` | Yes | Yes | **Aborts** all tracked tasks | Dynamic fan-out where owner wants all results or clean abort |
| `tokio::task::LocalSet` + `spawn_local` | `'static` only (no `Send`) | No (single thread) | Drops local tasks with set | `!Send` futures, `Rc`, thread-local FFI |

## Handling `JoinError`

`JoinHandle::await` returns `Result<T, JoinError>`:
- `err.is_cancelled()` — the task was aborted via `abort()` or `JoinSet::abort_all()`.
- `err.is_panic()` — the task panicked. Log or propagate it explicitly; in tests, `std::panic::resume_unwind(err.into_panic())` surfaces the panic cleanly.

## Resolving `future cannot be sent between threads safely`

1. Read the compiler note naming the exact `!Send` type held across an `.await` point.
2. Drop non-`Send` guards/values in an inner block `{ ... }` before `.await`.
3. Replace `Rc<T>` with `Arc<T>` and `RefCell<T>` with a mutex or message passing when crossing threads.
4. Do **not** add `unsafe impl Send` to silence the compiler.
