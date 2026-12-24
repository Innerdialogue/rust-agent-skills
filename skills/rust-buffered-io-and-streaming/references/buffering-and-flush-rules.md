# Buffering and Flush Rules

## `BufWriter` Drop Behavior

When a `BufWriter<W>` drops, it attempts to flush its internal buffer, **but `Drop::drop` cannot return a `Result`**, so any write error is discarded.

Always end a `BufWriter` scope with one of:
- `writer.flush()?;` — flushes the buffer and surfaces any `io::Error`.
- `let inner = writer.into_inner().map_err(|e| e.into_error())?;` — flushes and returns the underlying writer (useful when you need to call `inner.sync_all()?`).

## Buffer Sizing

- Default capacity for `BufReader` and `BufWriter` is 8 KiB.
- For sequential throughput on large files or fast NVMe storage, `BufReader::with_capacity(64 * 1024, file)` (64 KiB) often reduces syscall overhead further.
- For `stdout` in tight loops, lock once with `let mut out = BufWriter::new(io::stdout().lock());` and call `out.flush()?;` before returning.

## Line Reading Comparison

| Method | Allocation behavior | Trailing `\n` / `\r\n` | Best for |
| --- | --- | --- | --- |
| `reader.lines()` | Allocates new `String` per line | Stripped | Small inputs, quick readability |
| `reader.read_line(&mut buf)` | Reuses `buf` (call `buf.clear()`) | Preserved (`trim_end_matches`) | Large files, hot loops |
| `reader.read_until(b'\n', &mut vec)` | Reuses `Vec<u8>`, no UTF-8 check | Preserved | Non-UTF-8 logs or binary delimiters |
