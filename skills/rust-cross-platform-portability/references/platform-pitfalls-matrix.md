# Linux / macOS / Windows Portability Matrix

| Area | Linux | macOS | Windows | Portable Rust Solution |
| --- | --- | --- | --- | --- |
| Path separator | `/` | `/` | `\` (and `/`) | `Path::join`, `PathBuf::push`, `MAIN_SEPARATOR` |
| Line endings | `\n` | `\n` | `\r\n` | `str::lines()` when reading; explicit `\n` when writing machine formats |
| Case sensitivity | Usually case-sensitive | Usually case-insensitive (APFS) | Case-insensitive (NTFS) | Never rely on two files differing only by case |
| Temp directory | `/tmp` | `$TMPDIR` | `%TEMP%` | `std::env::temp_dir()` or `tempfile` crate |
| User config/cache | `$XDG_CONFIG_HOME` | `~/Library/Application Support` | `%APPDATA%` | `directories` crate |
| Executable suffix | `""` | `""` | `".exe"` | `std::env::consts::EXE_SUFFIX` |
| Open-file deletion | Allowed (unlinks) | Allowed (unlinks) | Fails while handle is open | Close file handles before `remove_file` / `rename` |
| Symlinks | Unprivileged | Unprivileged | Often requires Developer Mode / Admin | Do not require symlinks in core flows or tests on Windows |
| `PATH` list separator | `:` | `:` | `;` | `std::env::split_paths` / `std::env::join_paths` |
