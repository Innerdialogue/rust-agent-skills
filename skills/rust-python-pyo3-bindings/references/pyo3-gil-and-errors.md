# PyO3 Interpreter Attachment and Error Mapping

Reference for [../SKILL.md](../SKILL.md). Names below follow PyO3 0.26 and later; in PyO3 0.25 and earlier read `allow_threads` for `detach` and `with_gil` for `attach`.

## Attachment vocabulary

| Term (0.26+) | Older term | Meaning |
|---|---|---|
| attached | holding the GIL | The current thread may use Python objects and APIs |
| `py.detach(\|| ...)` | `py.allow_threads(\|| ...)` | Release attachment while running pure-Rust code |
| `Python::attach(\|py\| ...)` | `Python::with_gil(\|py\| ...)` | Attach the current thread, run a closure with a `Python<'py>` token |

On GIL-enabled CPython only one thread is attached at a time. On free-threaded builds several threads can be attached, but Python objects still have their own synchronisation rules; detaching during long pure-Rust work remains good practice.

## When to detach

| Work inside the call | Detach? |
|---|---|
| CPU work over owned data lasting milliseconds or more | Yes |
| Blocking file, socket, or database I/O | Yes |
| Waiting on a Rust channel, lock, or thread join | Yes (also avoids deadlocks with threads that need Python) |
| Tiny computations (microseconds) | No; the switch costs more than it saves |
| Work that reads or builds Python objects | No; convert first, detach, then convert back |

## Pattern: convert, detach, convert back

```rust
use pyo3::prelude::*;

#[pyfunction]
fn longest_word_len(py: Python<'_>, words: Vec<String>) -> usize {
    // `words` is already owned Rust data; safe to use while detached
    py.detach(|| words.iter().map(String::len).max().unwrap_or(0))
}
```

## Pattern: calling Python from a worker thread

```rust
use pyo3::prelude::*;

fn notify_from_thread(callback: Py<PyAny>, value: i64) -> PyResult<()> {
    Python::attach(|py| callback.call1(py, (value,)).map(|_| ()))
}
```

`Py<T>` is an owned, interpreter-independent handle. It can be sent to another thread (`T: Send`), but using it requires attachment.

## Deadlock checklist

- A thread detached from Python holds a Rust lock, while another thread attached to Python waits for that lock and the first thread later tries to reattach. Keep lock scopes short and avoid reattaching while holding locks.
- A destructor of a Python-owned object runs while attached; do not block in `Drop` on work that needs another thread to acquire Python.
- Blocking channel receives inside an attached call can stall the whole interpreter.

## Error mapping table

| Rust situation | Python exception |
|---|---|
| Invalid argument value | `ValueError` |
| Wrong argument type (usually raised by PyO3 conversion) | `TypeError` |
| Index outside range | `IndexError` |
| Missing key | `KeyError` |
| File not found | `FileNotFoundError` |
| Permission denied | `PermissionError` |
| Other I/O | `OSError` |
| Operation exceeded a time budget | `TimeoutError` |
| Feature not compiled in | `NotImplementedError` |
| Domain-specific failure | module exception from `create_exception!` |
| Rust panic | `pyo3_runtime.PanicException` (a bug; fix it) |

## Custom exception hierarchy

```rust
use pyo3::create_exception;
use pyo3::exceptions::PyException;
use pyo3::prelude::*;

create_exception!(mymod, MyModError, PyException, "Base error for mymod.");
create_exception!(mymod, ConfigError, MyModError, "Invalid configuration.");
create_exception!(mymod, TransportError, MyModError, "Network or I/O failure.");

#[pymodule]
fn mymod(m: &Bound<'_, PyModule>) -> PyResult<()> {
    let py = m.py();
    m.add("MyModError", py.get_type::<MyModError>())?;
    m.add("ConfigError", py.get_type::<ConfigError>())?;
    m.add("TransportError", py.get_type::<TransportError>())?;
    Ok(())
}
```

Python callers can then catch `MyModError` for any module failure or a specific subclass.

## Mapping with context

```rust
use pyo3::exceptions::PyValueError;
use pyo3::prelude::*;

fn parse_port(text: &str) -> PyResult<u16> {
    text.parse::<u16>()
        .map_err(|e| PyValueError::new_err(format!("invalid port {text:?}: {e}")))
}
```

Include the offending value and the cause. Do not include secrets or full payloads in exception messages.

## Pytest checks for errors

```python
import pytest
import mymod

def test_invalid_port_raises_value_error():
    with pytest.raises(ValueError, match="invalid port"):
        mymod.parse_port("abc")

def test_config_error_is_module_error():
    with pytest.raises(mymod.MyModError):
        mymod.load_config("")
```
