# std Replacements for Common Micro-Crates

Check the project's `rust-version` before applying any replacement. Versions below are the stable release that introduced the std API.

## 1. Lazy and one-time initialisation

| Pattern | std API | Since |
|---------|---------|-------|
| Write-once cell | `std::sync::OnceLock<T>` | 1.70 |
| Lazy static | `std::sync::LazyLock<T>` | 1.80 |
| `no_std` lazy cell | `core::cell::OnceCell<T>` (single-threaded) | 1.70 |

```rust
use std::sync::{LazyLock, OnceLock};

static TABLE: LazyLock<Vec<u32>> = LazyLock::new(|| (0..10).map(|n| n * n).collect());

static NAME: OnceLock<String> = OnceLock::new();

fn name() -> &'static str {
    NAME.get_or_init(|| std::env::var("APP_NAME").unwrap_or_else(|_| "app".into()))
}
```

`OnceLock::get_or_try_init` is still unstable; for fallible initialisation, store a `Result` or initialise explicitly.

## 2. Terminal detection

```rust
use std::io::{IsTerminal, stderr, stdout};

let colour = stdout().is_terminal() && std::env::var_os("NO_COLOR").is_none();
let log_to_tty = stderr().is_terminal();
```

`IsTerminal` is stable since 1.70 and implemented for stdin/stdout/stderr and files.

## 3. Scoped threads

```rust
use std::thread;

fn sum_parallel(data: &[u64]) -> u64 {
    let (left, right) = data.split_at(data.len() / 2);
    thread::scope(|s| {
        let a = s.spawn(|| left.iter().sum::<u64>());
        let b = s.spawn(|| right.iter().sum::<u64>());
        a.join().unwrap() + b.join().unwrap()
    })
}
```

`thread::scope` (1.63) lets spawned threads borrow stack data and joins them before returning. It does not replace work-stealing pools or async runtimes.

## 4. Parallelism and timing

```rust
use std::time::Instant;

let workers = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
let start = Instant::now();
// work
let elapsed = start.elapsed();
```

`available_parallelism` (1.59) can fail on some platforms; always provide a fallback. `Instant` is monotonic but not guaranteed on all platforms to be steady across suspend; for wall-clock time use `SystemTime`.

## 5. Errors

Minimal error type with source chaining:

```rust
use std::fmt;

#[derive(Debug)]
pub struct LoadError {
    pub path: std::path::PathBuf,
    pub source: std::io::Error,
}

impl fmt::Display for LoadError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "failed to load {}", self.path.display())
    }
}

impl std::error::Error for LoadError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.source)
    }
}
```

Application-level boxed errors without a helper crate:

```rust
type DynError = Box<dyn std::error::Error + Send + Sync>;

fn run() -> Result<(), DynError> {
    let text = std::fs::read_to_string("config.txt")?;
    let _port: u16 = text.trim().parse()?;
    Ok(())
}
```

## 6. Environment, paths, and files

```rust
use std::path::PathBuf;

let home: Option<PathBuf> = std::env::var_os("HOME").map(PathBuf::from);
let tmp = std::env::temp_dir();
let args: Vec<String> = std::env::args().skip(1).collect();
```

- Platform config/cache directories (`dirs`-style logic) involve platform conventions; std has no direct equivalent. Either accept a small dependency or require explicit paths from the caller.
- Secure temporary files need unique creation with correct permissions; do not emulate with predictable names in `temp_dir()`.

## 7. Strings and slices

| Need | std API |
|------|---------|
| Split once | `str::split_once`, `rsplit_once` (1.52) |
| Trim prefix/suffix | `strip_prefix`, `strip_suffix` (1.45) |
| ASCII case-insensitive compare | `eq_ignore_ascii_case` |
| Byte search in small inputs | iterator methods, `windows`, `split` |
| Ceiling division | `u32::div_ceil` (1.73) and siblings |
| Checked arithmetic | `checked_*`, `saturating_*`, `overflowing_*` |

Note: `to_lowercase`/`to_uppercase` are Unicode-aware but not full case folding; locale-sensitive or caseless matching belongs to a Unicode crate.

## 8. When the replacement is not equivalent

- Behaviour differences (platform handling, error kinds) need tests.
- `LazyLock` poisoning semantics differ from some third-party lazy types when initialisation panics; check if that matters.
- If the crate version in use exposes extra features (for example `once_cell` race helpers) confirm they are unused before removal.
