# Framing, Partial I/O, and Timeouts

## TCP vs UDP Semantics

| Property | TCP (`TcpStream`) | UDP (`UdpSocket`) |
| --- | --- | --- |
| Delivery | Ordered, reliable byte stream | Unordered, unreliable datagrams |
| Message boundaries | None (must frame explicitly) | Preserved per datagram (truncated if buffer too small) |
| Partial writes | Possible with `write()`; use `write_all()` | Single datagram per `send_to()` |
| Flow control | Built-in | None (application must rate-limit / retry) |

## Framing Checklist

1. **Choose a framing scheme:**
   - **Length-prefixed** (`u32` big-endian header + body): best for binary protocols and arbitrary payloads.
   - **Delimited** (e.g. NDJSON / `\n`): best for text protocols; still enforce a max line size via `Read::take`.
2. **Validate frame length BEFORE allocation:** Reject `len > MAX_FRAME_BYTES` immediately.
3. **Buffer reads/writes:** Wrap `TcpStream` in `BufReader` / `BufWriter` (or `tokio_util::codec::Framed` in async code) to avoid one syscall per 4-byte header, and flush after writing each logical message.
4. **Handle clean EOF vs truncated frame:**
   - `0` bytes before the header starts = clean peer close.
   - `ErrorKind::UnexpectedEof` mid-header or mid-body = protocol error / dropped connection.

## Timeout Rules

- Always set connect timeout (`TcpStream::connect_timeout(&addr, dur)`).
- Set `set_read_timeout` and `set_write_timeout` on blocking sockets, or wrap async operations in `tokio::time::timeout`.
- Note: `WouldBlock` / `TimedOut` on a read timeout leaves the stream in an unknown partial state unless you track progress—close and reconnect on framing timeout.
