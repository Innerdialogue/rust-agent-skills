# Atomic File Writes in Rust

## The Crash-Safe Sequence

1. **Create a uniquely named temporary file in the destination's parent directory.** Same directory guarantees the same mount/filesystem so `rename` is atomic.
2. **Write all bytes and flush any `BufWriter`.** Always call `.flush()?` before calling `sync_all()`.
3. **Call `file.sync_all()?`.** Ensures file data and metadata reach durable storage before the rename becomes visible.
4. **Atomically rename the temp file over the target.** On Unix, `rename(2)` atomically replaces an existing file.
5. **(Optional, high-durability Unix) `sync_all()` the parent directory.** Opening the parent directory read-only and calling `sync_all()` ensures the directory entry update survives sudden power loss.
6. **Clean up the temp file on any error** so failed writes do not leak orphaned temp files.

## Recommended Crate: `tempfile`

In production code, prefer `tempfile::NamedTempFile::new_in(parent)`:
- Generates unpredictable collision-free names with `O_EXCL` / `create_new`.
- Automatically removes the temp file on `Drop` if an error occurs before `.persist(target)`.
- Handles platform differences cleanly.

```rust
use std::io::{self, Write};
use std::path::Path;
use tempfile::NamedTempFile;

pub fn write_atomic_durable(target: &Path, data: &[u8]) -> io::Result<()> {
    let parent = target.parent().ok_or_else(|| {
        io::Error::new(io::ErrorKind::InvalidInput, "target has no parent directory")
    })?;
    let mut tmp = NamedTempFile::new_in(parent)?;
    tmp.write_all(data)?;
    tmp.as_file().sync_all()?;
    tmp.persist(target).map_err(|e| e.error)?;
    Ok(())
}
```

## Windows Caveat

On Windows, replacing an existing file fails if another handle holds the target file open without delete-sharing, and `std::fs::rename` maps to `MoveFileExW` with `MOVEFILE_REPLACE_EXISTING`. Close any open reader handles on the target before persisting.
