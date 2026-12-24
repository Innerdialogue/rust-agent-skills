---
name: rust-tcp-udp-and-tls-networking
description: Use this when writing TCP/UDP or TLS networking code in Rust (TcpListener, TcpStream, UdpSocket, rustls), implementing message framing, handling partial reads/writes, enforcing timeouts, or configuring safe TLS certificate verification.
---

# Rust TCP, UDP, and TLS Networking

TCP is a byte stream, not a message protocol; UDP is an unreliable datagram protocol with MTU limits; and TLS is only safe when certificate and hostname verification remain enabled. Frame every TCP message explicitly, handle partial reads/writes, set explicit timeouts, and configure `rustls` with verified roots.

## When to Use (and When Not To)

- **Use this skill** when implementing custom TCP/UDP clients or servers, fixing truncated reads or hanging sockets, configuring `rustls` TLS connections, or bounding frame sizes against memory exhaustion.
- **Do not use this skill** for:
  - High-level buffered file/stream pipelines (use `rust-buffered-io-and-streaming`).
  - Async task spawning or Tokio runtime setup (use `rust-tokio-runtime-and-tasks`).
  - Graceful server shutdown and draining connections (use `rust-graceful-shutdown`).

## Core Rules

1. **Frame TCP streams explicitly—never assume one `read()` equals one message.** TCP splits and coalesces bytes arbitrarily. Use length-prefixed frames (`u32` big-endian length + payload) or delimited frames, cap maximum frame size before allocating, and use `read_exact` / `write_all`. See [references/framing-and-partial-io.md](references/framing-and-partial-io.md).
2. **Always set explicit connect, read, and write timeouts.** A socket without timeouts can hang a thread or task indefinitely when a peer silently disappears (half-open TCP connection). Use `TcpStream::connect_timeout`, `set_read_timeout`, and `set_write_timeout` (or `tokio::time::timeout` in async code).
3. **Never assume `read()` or `write()` transfers the full buffer.** `Read::read` and `Write::write` may return fewer bytes than requested—use `read_exact` and `write_all` (or loop until complete) and handle `ErrorKind::Interrupted` (`EINTR`) cleanly.
4. **Configure `rustls` with valid root CAs and SNI—never disable certificate verification.** Use `rustls-native-certs` or `webpki-roots`, pass the real `ServerName` for hostname verification, and never ship a custom `ServerCertVerifier` that skips checks. See [references/rustls-tls-checklist.md](references/rustls-tls-checklist.md).
5. **Respect UDP datagram boundaries and MTU limits.** A single `UdpSocket::recv_from` reads one datagram and silently truncates excess bytes if the buffer is too small. Keep payloads within safe MTU limits (~1200–1400 bytes) or handle fragmentation at the application layer.

## Concrete Before / After Patterns

### Length-Prefixed TCP Framing with Timeout and Size Cap

**Before (assumes 1 `read()` == 1 message, no timeout, ignores short writes):**
```rust
use std::io::{Read, Write};
use std::net::TcpStream;

fn send_and_recv(stream: &mut TcpStream, msg: &[u8]) -> std::io::Result<Vec<u8>> {
    let _ = stream.write(msg)?; // BUG: partial write possible
    let mut buf = vec![0u8; 4096];
    let n = stream.read(&mut buf)?; // BUG: may read half a message or two messages
    buf.truncate(n);
    Ok(buf)
}
```

**After (explicit timeouts, length prefix, max frame cap, `write_all` / `read_exact`):**
```rust
use std::io::{self, Read, Write};
use std::net::TcpStream;
use std::time::Duration;

const MAX_FRAME_BYTES: usize = 64 * 1024;

fn write_frame(stream: &mut TcpStream, payload: &[u8]) -> io::Result<()> {
    if payload.len() > MAX_FRAME_BYTES {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "frame too large"));
    }
    let len = u32::try_from(payload.len())
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "length overflow"))?;
    stream.write_all(&len.to_be_bytes())?;
    stream.write_all(payload)?;
    stream.flush()
}

fn read_frame(stream: &mut TcpStream) -> io::Result<Vec<u8>> {
    let mut hdr = [0u8; 4];
    stream.read_exact(&mut hdr)?;
    let len = u32::from_be_bytes(hdr) as usize;
    if len > MAX_FRAME_BYTES {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "frame exceeds limit"));
    }
    let mut body = vec![0u8; len];
    stream.read_exact(&mut body)?;
    Ok(body)
}

fn configure_timeouts(stream: &TcpStream) -> io::Result<()> {
    stream.set_read_timeout(Some(Duration::from_secs(10)))?;
    stream.set_write_timeout(Some(Duration::from_secs(10)))?;
    Ok(())
}
```

## Anti-Patterns & Stop Rules

- **Allocating `vec![0u8; untrusted_len]` before checking `untrusted_len <= MAX_FRAME_BYTES`**—a 4-byte header claiming 4 GiB triggers an instant OOM panic.
- **Disabling TLS certificate verification** ("just for dev" or via an unguarded `dangerous()` verifier)—never ship or default to skipped verification; use a test CA in local fixtures instead.
- **Binding `0.0.0.0` by default** for local-only tools or admin endpoints—default to `127.0.0.1` unless external exposure is explicitly configured.
- **Ignoring `0` returned by `read()`**—`Ok(0)` means clean EOF (peer closed the write half); looping without breaking causes a 100% CPU spin.
- **Verification & Budget Mode:** Test framing over `127.0.0.1:0` (ephemeral port) with split writes, oversized headers, and EOF mid-frame. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/framing-and-partial-io.md](references/framing-and-partial-io.md) — Stream vs datagram rules, length-prefixed framing, partial I/O, and timeout patterns.
- [references/rustls-tls-checklist.md](references/rustls-tls-checklist.md) — Safe `rustls` client/server configuration, root stores, SNI, ALPN, and local test CAs.
