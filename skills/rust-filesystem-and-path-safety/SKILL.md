---
name: rust-filesystem-and-path-safety
description: Use this when handling Rust Path/PathBuf operations, preventing path traversal and symlink escapes, performing atomic file writes, handling non-UTF-8 OsStr paths, or eliminating filesystem TOCTOU race conditions.
---

# Rust Filesystem and Path Safety

Never trust raw path strings from users, archives, or network inputs, and never assume a filesystem check stays valid until the next syscall. Use `Path`/`PathBuf`, enforce root containment after resolving links, write atomically via same-directory temp files, and prefer atomic open flags over check-then-act sequences.

## When to Use (and When Not To)

- **Use this skill** when reading or writing files from untrusted paths (archive extraction, static file servers, upload handlers), implementing crash-safe file updates, preserving non-UTF-8 `OsStr` paths, or fixing TOCTOU bugs.
- **Do not use this skill** for:
  - Buffered I/O flushing or streaming large files without OOM (use `rust-buffered-io-and-streaming`).
  - Cross-platform path separator / case-sensitivity portability audits (use `rust-cross-platform-portability`).
  - General input validation or serde deserialization (use `rust-config-and-env-loading`).

## Core Rules

1. **Reject path traversal and symlink escapes explicitly.** Never use `base.join(user_path)` alone—in Rust, `Path::join` *replaces* `base` if `user_path` is absolute (e.g. `/etc/passwd`), and `..` or symlinks can escape `base`. Validate path components, canonicalize existing roots/targets, and verify `resolved.starts_with(&canonical_root)`. See [references/path-traversal-and-toctou.md](references/path-traversal-and-toctou.md).
2. **Eliminate TOCTOU races with atomic open flags.** Do not call `if !path.exists() { File::create(path) }`. Use `OpenOptions::new().write(true).create_new(true).open(path)` and match `ErrorKind::AlreadyExists`.
3. **Write files atomically: temp file in same directory -> `write_all` -> `sync_all` -> `rename`.** Writing directly to a target file leaves partial/corrupted data on crash or disk-full errors. Create the temp file in the **same directory** (same filesystem/mount) so `rename` is atomic and does not fail with `EXDEV`. See [references/atomic-file-writes.md](references/atomic-file-writes.md).
4. **Preserve `OsStr` / `Path` instead of forcing UTF-8.** Unix paths are arbitrary bytes and Windows paths are WTF-16; avoid `.to_str().unwrap()` on paths. Use `Path`/`OsStr` APIs for filesystem operations and `.display()` only for human-readable logs.
5. **Handle symlink edges intentionally.** Use `std::fs::symlink_metadata` when you need to inspect a link itself without following it, and reject symlinks when unpacking untrusted archives unless explicitly required.

## Concrete Before / After Patterns

### Preventing Path Traversal on Untrusted Relative Paths

**Before (vulnerable to absolute paths, `..`, and symlink escape):**
```rust
use std::path::{Path, PathBuf};

fn resolve_upload(root: &Path, untrusted: &str) -> PathBuf {
    // BUG: if untrusted is "/etc/passwd", join() discards root!
    // BUG: "../../secret" escapes root!
    root.join(untrusted)
}
```

**After (reject non-normal components + canonical containment check):**
```rust
use std::io;
use std::path::{Component, Path, PathBuf};

fn resolve_under_root(root: &Path, untrusted: &Path) -> io::Result<PathBuf> {
    let canonical_root = root.canonicalize()?;

    // Reject absolute paths, prefixes (Windows drive letters), and '..'
    let mut clean_rel = PathBuf::new();
    for comp in untrusted.components() {
        match comp {
            Component::Normal(part) => clean_rel.push(part),
            Component::CurDir => {}
            Component::ParentDir | Component::RootDir | Component::Prefix(_) => {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "path must be relative without parent traversal",
                ));
            }
        }
    }

    let candidate = canonical_root.join(&clean_rel);
    // For existing targets, resolve symlinks and confirm containment:
    let canonical_target = candidate.canonicalize()?;
    if !canonical_target.starts_with(&canonical_root) {
        return Err(io::Error::new(
            io::ErrorKind::PermissionDenied,
            "resolved path escapes root directory",
        ));
    }
    Ok(canonical_target)
}
```

### Eliminating TOCTOU and Writing Atomically

**Before (TOCTOU race + partial write corruption on crash):**
```rust
use std::fs;
use std::path::Path;

fn save_state(path: &Path, data: &[u8]) -> std::io::Result<()> {
    if path.exists() {
        fs::remove_file(path)?; // Race window + data loss if next write fails
    }
    fs::write(path, data)
}
```

**After (atomic create in same directory + `sync_all` + `rename`):**
```rust
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::Path;

fn write_atomic(target: &Path, data: &[u8]) -> io::Result<()> {
    let parent = target.parent().ok_or_else(|| {
        io::Error::new(io::ErrorKind::InvalidInput, "target path has no parent directory")
    })?;

    // Prefer tempfile::NamedTempFile::new_in(parent) in production crates.
    let tmp_name = format!(
        ".{}.tmp.{}",
        target.file_name().and_then(|n| n.to_str()).unwrap_or("file"),
        std::process::id()
    );
    let tmp_path = parent.join(tmp_name);

    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&tmp_path)?;

    let write_res = (|| -> io::Result<()> {
        file.write_all(data)?;
        file.sync_all()?;
        Ok(())
    })();

    drop(file);

    if let Err(err) = write_res {
        let _ = fs::remove_file(&tmp_path);
        return Err(err);
    }

    fs::rename(&tmp_path, target)
}
```

## Anti-Patterns & Stop Rules

- **Using `path.to_str().unwrap()`**—panics on valid non-UTF-8 OS filenames.
- **Checking `path.exists()` or `path.is_file()` before opening**—filesystem state can change between check and use; open directly and handle `io::ErrorKind`.
- **Creating temp files in `/tmp` and renaming into `/var/lib/...`**—fails across mount points (`EXDEV`) and breaks atomicity.
- **Using `starts_with` on un-canonicalized strings** (`path_str.starts_with("/srv/data")`)—`/srv/data_evil` matches a string prefix whereas `Path::starts_with` compares path components.
- **Verification & Budget Mode:** Test path containment with `..`, absolute paths, and symlinks in a temporary directory (`tempfile::tempdir()`), and verify cleanup leaves no stray files. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/path-traversal-and-toctou.md](references/path-traversal-and-toctou.md) — Component validation, symlink-safe creation, TOCTOU replacements, and `OsStr` handling.
- [references/atomic-file-writes.md](references/atomic-file-writes.md) — Same-directory temp files, `sync_all`, parent directory `fsync`, and Windows rename semantics.
