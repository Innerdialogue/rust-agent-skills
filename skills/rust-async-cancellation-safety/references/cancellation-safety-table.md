# Tokio Cancellation Safety Reference

| Operation | Cancel-Safe? | Hazard if Dropped Mid-Poll | Safe Alternative |
| --- | --- | --- | --- |
| `mpsc::Receiver::recv` | **Yes** | No message lost | Safe directly in `select!` |
| `mpsc::Sender::send(msg)` | **No** (loses `msg`) | `msg` is dropped if cancelled while waiting for capacity | `tx.reserve().await` + `permit.send(msg)` |
| `mpsc::Sender::reserve` | **Yes** | Releases reserved slot cleanly | Safe directly in `select!` |
| `broadcast::Receiver::recv` | **Yes** | No message lost | Safe directly in `select!` |
| `watch::Receiver::changed` | **Yes** | Unseen flag preserved | Safe directly in `select!` |
| `oneshot::Receiver` | **Yes** | Value stays until polled ready (unless dropped permanently) | Safe; pin if reusing across iterations |
| `AsyncReadExt::read` / `read_buf` | **Yes** | Bytes read are already in buffer or not yet read | Preferred in `select!` loops with external `BytesMut` |
| `AsyncReadExt::read_exact` | **No** | Partial bytes already read are lost/overwritten on restart | Use `read_buf` into persistent `BytesMut` |
| `AsyncReadExt::read_to_end` / `read_to_string` | **No** | Partial read progress lost if recreated | Pin the future or accumulate with `read_buf` |
| `AsyncBufReadExt::read_line` / `Lines::next_line` | **Yes** (Tokio `Lines::next_line`) / **No** (`read_line` with fresh buf) | Partial line lost if buffer is recreated | Use `tokio::io::Lines::next_line` or external buffer |
| `AsyncWriteExt::write_all` | **No** | Partial bytes may already be written to socket | Track write cursor outside `select!` and call `write` |
| `TcpListener::accept` | **Yes** | No connection dropped | Safe directly in `select!` |
| `tokio::time::Interval::tick` | **Yes** | Next tick preserved | Safe directly in `select!` |
| `tokio::time::Sleep` | **Yes** (when pinned) | Resets timer if recreated each iteration | Create once outside loop + `tokio::pin!` |
| `tokio::sync::Mutex::lock` | **Yes** | Waiter removed cleanly | Safe (still avoid holding guard across `.await` unless needed) |
| `tokio::sync::Semaphore::acquire` | **Yes** | Permit not leaked | Safe directly in `select!` |
