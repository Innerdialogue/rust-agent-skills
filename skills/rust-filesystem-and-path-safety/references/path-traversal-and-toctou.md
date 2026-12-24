# Path Traversal, Symlinks, and TOCTOU

## Why `Path::join` Alone Is Unsafe

| Input `untrusted` | `Path::new("/srv/app").join(untrusted)` | Risk |
| --- | --- | --- |
| `"/etc/passwd"` | `"/etc/passwd"` | `join` replaces the base path entirely |
| `"../secrets.env"` | `"/srv/app/../secrets.env"` | Escapes root directory |
| `"link_to_etc/passwd"` | `"/srv/app/link_to_etc/passwd"` | Follows symlink outside root |
| `"C:\Windows\win.ini"` | `"C:\Windows\win.ini"` | Windows drive prefix replaces base |

## Safe Containment Rules

1. **For existing files:** Validate components first, join onto `canonical_root`, call `canonicalize()` on the candidate, and verify `canonical_target.starts_with(&canonical_root)`.
2. **For files to be created (do not exist yet):** `canonicalize()` fails on non-existent paths. Instead, canonicalize the deepest existing ancestor directory, verify it starts with `canonical_root`, reject any `ParentDir`/`RootDir`/`Prefix` in the remaining relative suffix, and create directories/files without following symlinks (`O_NOFOLLOW` on Unix via `OpenOptionsExt::custom_flags(libc::O_NOFOLLOW)` when needed).
3. **Never compare paths as raw strings:** `Path::starts_with` compares whole path components (`/srv/data_2` does **not** start with `/srv/data`), whereas `str::starts_with` would falsely match.

## Replacing TOCTOU Checks

| Fragile Check-Then-Act | Atomic Replacement |
| --- | --- |
| `if !p.exists() { File::create(p)?; }` | `OpenOptions::new().write(true).create_new(true).open(p)` |
| `if !dir.exists() { create_dir(dir)?; }` | `create_dir_all(dir)` or match `ErrorKind::AlreadyExists` |
| `if p.exists() { remove_file(p)?; }` | `remove_file(p)` and ignore `ErrorKind::NotFound` |
| `if p.is_file() { read(p)?; }` | `File::open(p)` and inspect `file.metadata()` on the open fd |

## Handling Non-UTF-8 `OsStr` Paths

- Keep paths as `&Path` / `PathBuf` / `&OsStr` / `OsString` end-to-end.
- Use `path.display()` for log messages (lossy replacement, never panics).
- If a protocol strictly requires UTF-8 (e.g. JSON), convert explicitly with `path.to_str().ok_or(MyError::NonUtf8Path)` rather than `.unwrap()`.
