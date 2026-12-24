---
name: rust-buffered-io-and-streaming
description: Use this when optimizing or fixing Rust buffered I/O (BufReader, BufWriter), flushing errors safely before drop, reusing line buffers, bounding untrusted reads with take(), or streaming large files with io::copy without OOM.
---

# Rust Buffered I/O and Streaming

Buffer small reads and writes to avoid syscall overhead, flush `BufWriter` explicitly so I/O errors are never silently swallowed on drop, and bound or stream every untrusted input so large files cannot exhaust memory.

## When to Use (and When Not To)

- **Use this skill** when reading/writing files or sockets in loops, processing multi-gigabyte logs or CSV/NDJSON streams, fixing silent data loss on `BufWriter` drop, or preventing OOM from `read_to_end` / `read_to_string`.
- **Do not use this skill** for:
  - Async `futures::Stream` backpressure and `buffer_unordered` (use `rust-streams-and-backpressure`).
  - TCP message framing and socket timeouts (use `rust-tcp-udp-and-tls-networking`).
  - Atomic file replacement and path validation (use `rust-filesystem-and-path-safety`).

## Core Rules

1. **Wrap unbuffered `File` / `TcpStream` in `BufReader` / `BufWriter` for small I/O.** Every direct `File::write` or `File::read` is a syscall; buffering amortizes thousands of small calls into 8 KiB+ chunks.
2. **Always call `.flush()?` on `BufWriter` before it drops.** `BufWriter::drop` ignores flush errors—disk full, broken pipe, or write failure will disappear silently unless you call `writer.flush()?` (or `writer.into_inner()?`). See [references/buffering-and-flush-rules.md](references/buffering-and-flush-rules.md).
3. **Reuse a single `String` or `Vec<u8>` buffer for hot line-by-line loops.** `BufRead::lines()` allocates a fresh `String` for every line; use `read_line(&mut buf)` (or `read_until`) and `buf.clear()` between iterations on large inputs.
4. **Bound untrusted reads with `Read::take(limit)`.** Never call `read_to_end` or `read_to_string` on an unbounded network stream, HTTP body, or untrusted file. Wrap the reader in `.take(max_bytes + 1)` and reject if bytes read exceed `max_bytes`. See [references/streaming-and-bounded-reads.md](references/streaming-and-bounded-reads.md).
5. **Stream large transfers with `std::io::copy`.** Do not load an entire file into a `Vec<u8>` just to copy, hash, compress, or forward it.

## Concrete Before / After Patterns

### Explicit Flush + Reusing Line Buffers

**Before (allocates per line + silently swallows flush error on drop):**
```rust
use std::fs::File;
use std::io::{self, BufRead, BufReader, BufWriter, Write};

fn filter_errors(input: File, output: File) -> io::Result<()> {
    let reader = BufReader::new(input);
    let mut writer = BufWriter::new(output);
    for line in reader.lines() {
        let line = line?;
        if line.contains("ERROR") {
            writeln!(writer, "{line}")?;
        }
    }
    Ok(()) // BUG: BufWriter::drop ignores flush errors!
}
```

**After (reused line buffer + explicit `flush()?`):**
```rust
use std::fs::File;
use std::io::{self, BufRead, BufReader, BufWriter, Write};

fn filter_errors(input: File, output: File) -> io::Result<()> {
    let mut reader = BufReader::new(input);
    let mut writer = BufWriter::new(output);
    let mut line = String::new();

    loop {
        line.clear();
        if reader.read_line(&mut line)? == 0 {
            break; // EOF
        }
        if line.contains("ERROR") {
            writer.write_all(line.as_bytes())?;
        }
    }

    writer.flush()?; // Surface disk-full or I/O errors explicitly
    Ok(())
}
```

### Bounding Untrusted Reads with `take()`

**Before (unbounded allocation—trivial OOM DoS):**
```rust
use std::io::{self, Read};

fn read_payload(mut r: impl Read) -> io::Result<Vec<u8>> {
    let mut buf = Vec::new();
    r.read_to_end(&mut buf)?;
    Ok(buf)
}
```

**After (strict byte cap using `take(max + 1)`):**
```rust
use std::io::{self, Read};

fn read_payload_bounded(r: impl Read, max_bytes: usize) -> io::Result<Vec<u8>> {
    let mut buf = Vec::new();
    let limit = (max_bytes as u64).saturating_add(1);
    r.take(limit).read_to_end(&mut buf)?;
    if buf.len() > max_bytes {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("payload exceeds limit of {max_bytes} bytes"),
        ));
    }
    Ok(buf)
}
```

## Anti-Patterns & Stop Rules

- **Relying on `BufWriter::drop` to report errors**—always call `flush()?` (and `sync_all()?` when durability is required).
- **Double-buffering** (e.g., `BufReader::new(BufReader::new(file))`) or wrapping an in-memory `&[u8]` / `Cursor<Vec<u8>>` in `BufReader`—adds pointless copies.
- **Calling `fs::read` or `read_to_string` on multi-gigabyte files**—stream line-by-line or chunk-by-chunk with `io::copy` instead.
- **Using `read_line` on untrusted input without a line-length cap**—a single 10 GB line with no `\n` still OOMs unless the reader is wrapped in `.take(max_line_len)`.
- **Verification & Budget Mode:** Test bounded readers at `limit - 1`, `limit`, and `limit + 1` bytes, and test EOF / empty inputs. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/buffering-and-flush-rules.md](references/buffering-and-flush-rules.md) — `BufReader`/`BufWriter` buffer sizing, `flush()` vs `into_inner()`, and line-buffer reuse.
- [references/streaming-and-bounded-reads.md](references/streaming-and-bounded-reads.md) — `Read::take`, `io::copy`, chunked streaming pipelines, and bounded line reading.
