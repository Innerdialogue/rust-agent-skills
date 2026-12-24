# Streaming and Bounded Reads

## Bounded Line Reading (Preventing Single-Line OOM)

Even `read_line(&mut buf)` will allocate unbounded memory if an attacker sends gigabytes without a newline. Wrap the reader per line:

```rust
use std::io::{self, BufRead, Read};

pub fn read_bounded_line<R: BufRead>(
    reader: &mut R,
    buf: &mut String,
    max_len: usize,
) -> io::Result<usize> {
    buf.clear();
    let n = reader.take((max_len as u64).saturating_add(1)).read_line(buf)?;
    if n > max_len {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("line exceeds {max_len} bytes"),
        ));
    }
    Ok(n)
}
```

## Streaming with `std::io::copy`

`std::io::copy(&mut reader, &mut writer)` streams in fixed-size stack/heap chunks (and leverages OS fast paths like `copy_file_range` on Linux where supported) without loading the payload into memory.

```rust
use std::io::{self, Read, Write};

pub fn copy_bounded<R: Read, W: Write>(
    reader: R,
    writer: &mut W,
    max_bytes: u64,
) -> io::Result<u64> {
    let mut limited = reader.take(max_bytes.saturating_add(1));
    let copied = io::copy(&mut limited, writer)?;
    if copied > max_bytes {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("stream exceeded {max_bytes} bytes"),
        ));
    }
    Ok(copied)
}
```

## Pipeline Composition

Chain streaming adapters instead of intermediate `Vec<u8>` buffers:
- `File` -> `BufReader` -> decoder (gzip/zstd/CSV/NDJSON) -> domain handler -> `BufWriter` -> `File`.
- Only allocate per-record state, never the whole file.
