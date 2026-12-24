---
name: rust-python-pyo3-bindings
description: Build safe, ergonomic Python extension modules with PyO3. Use when writing or reviewing #[pyclass], #[pymethods], #[pyfunction], or #[pymodule] code, when a Rust extension holds the GIL during CPU or blocking I/O work, when Rust errors must become specific Python exceptions, when per-element Python-Rust crossings make a binding slow, or when packaging and testing wheels with maturin, abi3, and pytest.
---

# Rust Python Bindings with PyO3

## Overview

A PyO3 extension is a boundary layer. Keep that layer thin: convert Python objects into plain Rust data once, run Rust logic without touching Python, convert the result back once, and translate every error into the exception Python callers expect. Most binding bugs and slowdowns come from four places: holding the interpreter attached during long work, crossing the boundary per element, leaking Rust panics or stringly errors into Python, and packaging that only works on the developer's interpreter.

**Core principle:** the Rust core should not know Python exists. The PyO3 layer only adapts types, releases the interpreter during heavy work, and maps errors.

Version note: PyO3 0.26 renamed `Python::with_gil` to `Python::attach` and `py.allow_threads` to `py.detach`. Check `Cargo.lock` and use the names of the locked version. This skill writes the 0.26+ names and notes the older spelling.

## When to Use

- Creating or maintaining a Python extension module implemented in Rust (`crate-type = ["cdylib"]`).
- Exposing Rust structs, functions, or errors to Python with `#[pyclass]`, `#[pymethods]`, `#[pyfunction]`, `#[pymodule]`.
- Python threads stall while the extension computes or waits on I/O.
- Callers see `PanicException`, `RuntimeError`, or unhelpful messages instead of `ValueError`, `OSError`, or a module-specific exception.
- Profiling shows time spent converting lists or calling Python per element.
- Setting up `maturin` builds, `abi3` wheels, or `pytest` coverage for the binding.

**When NOT to use:**

- Embedding Python inside a Rust binary is a different setup (`auto-initialize`, no `extension-module`); reuse the type-conversion rules but not the packaging rules.
- The performance problem is inside the Rust algorithm. Profile first; binding changes will not fix it.
- Pure-Python code is fast enough and a compiled extension adds packaging cost without need.

## Workflow

```text
1. INSPECT   -> read Cargo.toml (pyo3 version, features), pyproject.toml, module layout, Python support matrix
2. SHAPE     -> thin binding layer over a Python-free Rust core; coarse-grained API
3. CONVERT   -> accept/return Rust-owned types; convert once at the boundary
4. RELEASE   -> detach the interpreter around CPU-heavy or blocking work on owned data
5. ERRORS    -> map each Rust error variant to a specific Python exception
6. PACKAGE   -> maturin + pyproject; decide abi3 vs per-version wheels
7. TEST      -> cargo test for the core, pytest for the Python-visible behaviour
```

### 1. Inspect

```sh
grep -n 'pyo3' Cargo.toml Cargo.lock
cat pyproject.toml
cargo tree -p pyo3 -i pyo3
```

Record: PyO3 version (decides `detach` vs `allow_threads`), whether `extension-module` or `abi3-*` features are on, supported Python versions, and whether free-threaded CPython builds are in scope.

### 2. Project shape

```toml
[lib]
name = "fastparse"
crate-type = ["cdylib"]

[dependencies]
pyo3 = "0.28"
```

For maturin projects, enable `extension-module` from `pyproject.toml` rather than hard-coding it in `Cargo.toml`, so `cargo test` can still link libpython:

```toml
# pyproject.toml
[build-system]
requires = ["maturin>=1.7,<2"]
build-backend = "maturin"

[project]
name = "fastparse"
requires-python = ">=3.9"
dynamic = ["version"]

[tool.maturin]
features = ["pyo3/extension-module"]
module-name = "fastparse._fastparse"
```

Keep a pure-Rust core module and a binding module:

```text
src/
  lib.rs        # #[pymodule] registration only
  py_api.rs     # #[pyclass] / #[pyfunction] adapters
  core.rs       # Python-free logic, unit-tested with cargo test
  error.rs      # core error enum + From<CoreError> for PyErr
```

### 3. Classes, methods, functions, modules (Bound API)

Use the modern Bound API: parameters and returns that are Python objects are `Bound<'py, T>` or owned Rust types. Avoid the removed gil-refs style (`&PyAny` arguments tied to the GIL lifetime).

```rust
use pyo3::prelude::*;

#[pyclass]
struct Counter {
    value: i64,
}

#[pymethods]
impl Counter {
    #[new]
    #[pyo3(signature = (start = 0))]
    fn new(start: i64) -> Self {
        Counter { value: start }
    }

    fn increment(&mut self, by: i64) -> i64 {
        self.value += by;
        self.value
    }

    #[getter]
    fn value(&self) -> i64 {
        self.value
    }

    fn __repr__(&self) -> String {
        format!("Counter(value={})", self.value)
    }
}

#[pyfunction]
fn sum_of_squares(values: Vec<f64>) -> f64 {
    values.iter().map(|x| x * x).sum()
}

#[pymodule]
fn _fastparse(m: &Bound<'_, PyModule>) -> PyResult<()> {
    m.add_class::<Counter>()?;
    m.add_function(wrap_pyfunction!(sum_of_squares, m)?)?;
    Ok(())
}
```

Rules:

- `#[pyfunction]` arguments that are plain data (`Vec<f64>`, `String`, `Vec<u8>`) are converted by PyO3 on entry. That conversion copies; it is still usually cheaper than iterating Python objects element by element inside Rust.
- Use `#[pyo3(signature = (...))]` for defaults and keyword-only arguments (`*`).
- Doc comments on `#[pyfunction]`, `#[pyclass]`, and methods become Python `__doc__`; write them for Python users.
- For binary data, accept `&[u8]` via `Bound<'py, PyBytes>` or the buffer protocol (`pyo3::buffer::PyBuffer<u8>`) instead of `Vec<u8>` when the input is large and only read.
- `PyBackedStr` / `PyBackedBytes` hold a reference-counted view of Python string/bytes data that can outlive the call; use them when you need to keep input without copying into `String`.

### 4. Release the interpreter during heavy work

Only one thread can execute Python bytecode at a time under the GIL, and even on free-threaded builds, holding Python objects across long work blocks other users of those objects. Detach while doing pure-Rust work.

```rust
use pyo3::prelude::*;

// Before: the interpreter stays attached for the whole parse
#[pyfunction]
fn count_records_slow(data: Vec<u8>) -> usize {
    core_count_records(&data) // CPU-heavy
}

// After: detach while computing on owned Rust data
#[pyfunction]
fn count_records(py: Python<'_>, data: Vec<u8>) -> usize {
    py.detach(|| core_count_records(&data)) // PyO3 < 0.26: py.allow_threads(...)
}

fn core_count_records(data: &[u8]) -> usize {
    data.iter().filter(|&&b| b == b'\n').count()
}
```

Rules:

- The closure passed to `detach` must not use Python objects. The `Ungil` bound enforces this at compile time for most cases; do not work around it.
- Convert Python inputs to owned Rust data **before** detaching, and convert results back **after** reattaching.
- Detach for blocking I/O (file, network, database) and for CPU work long enough to matter. Do not detach for microsecond calls; the detach/attach switch has its own cost.
- To call back into Python from a detached thread, reattach with `Python::attach(|py| ...)` (PyO3 < 0.26: `Python::with_gil`).
- Releasing the interpreter does not make a single call parallel. Parallelism inside Rust (for example `rayon`) is a separate decision; make sure the core is `Send` and does not touch Python.

Details: [references/pyo3-gil-and-errors.md](references/pyo3-gil-and-errors.md).

### 5. Map Rust errors to Python exceptions

```rust
use pyo3::exceptions::{PyIOError, PyValueError};
use pyo3::prelude::*;
use pyo3::create_exception;

create_exception!(_fastparse, ParseError, PyValueError, "Raised when input cannot be parsed.");

#[derive(Debug)]
enum CoreError {
    Empty,
    BadRecord { line: usize },
    Io(std::io::Error),
}

impl From<CoreError> for PyErr {
    fn from(e: CoreError) -> PyErr {
        match e {
            CoreError::Empty => PyValueError::new_err("input is empty"),
            CoreError::BadRecord { line } => ParseError::new_err(format!("bad record at line {line}")),
            CoreError::Io(err) => PyIOError::new_err(err.to_string()),
        }
    }
}

#[pyfunction]
fn parse_records(data: Vec<u8>) -> PyResult<usize> {
    if data.is_empty() {
        return Err(CoreError::Empty.into());
    }
    Ok(core_count_records(&data))
}
```

Rules:

- Return `PyResult<T>` from every fallible binding function. Do not `unwrap`, `expect`, or index unchecked on user input.
- Map each variant deliberately: bad arguments -> `ValueError`/`TypeError`, missing files -> `FileNotFoundError`, other I/O -> `OSError`, domain failures -> a module exception created with `create_exception!`.
- Register custom exceptions on the module: `m.add("ParseError", m.py().get_type::<ParseError>())?;` (API spelling varies slightly by version; check the compiler).
- A Rust panic inside a PyO3 binding becomes `pyo3_runtime.PanicException`, which subclasses `BaseException`. Treat any panic reaching Python as a bug to fix, not an error channel.
- Avoid `panic = "abort"` for extension modules unless you accept that a panic kills the whole Python process.

### 6. Avoid per-element boundary overhead

```rust
use pyo3::prelude::*;
use pyo3::types::PyList;

// Before: one Python call and type check per element, and a Python list built per element
#[pyfunction]
fn lengths_slow(py: Python<'_>, items: Bound<'_, PyList>) -> PyResult<Vec<usize>> {
    let mut out = Vec::with_capacity(items.len());
    for item in items.iter() {
        let s: String = item.extract()?;
        out.push(s.len());
    }
    let _ = py;
    Ok(out)
}

// After: accept a converted Vec<String> (one bulk conversion), compute in Rust, return a Vec
#[pyfunction]
fn lengths(items: Vec<String>) -> Vec<usize> {
    items.iter().map(String::len).collect()
}
```

Rules:

- Prefer coarse APIs: one call that processes a whole batch beats a Python loop calling Rust per item.
- Prefer bulk conversions (`Vec<T>`, `HashMap<K, V>`) or borrowed views over repeated `extract` calls, when the copy cost is acceptable. Measure with realistic input sizes.
- Do not call Python callbacks in a tight inner loop unless the design requires it; each call crosses the boundary and re-acquires interpreter state.
- Return types: `Vec<T>` becomes a Python list; `Vec<u8>` becomes `list[int]`, not `bytes`. Return `pyo3::types::PyBytes` for byte results.
- For numeric arrays, consider the buffer protocol or a NumPy interop crate instead of nested lists.

### 7. Package and test

```sh
pip install maturin
maturin develop --release          # build and install into the active virtualenv
pytest -q
maturin build --release            # wheel in target/wheels
```

`abi3` builds one wheel per platform that works on a range of CPython versions:

```toml
[dependencies]
pyo3 = { version = "0.28", features = ["abi3-py39"] }
```

- Use `abi3` only if every API you use is available in the stable ABI from the chosen minimum version, and the project does not need free-threaded builds (the stable ABI story differs there). Otherwise build per-version wheels.
- Test from Python with `pytest`: return values, exception types (`pytest.raises(ParseError)`), keyword arguments, `repr`, and thread behaviour if the module releases the interpreter.
- Keep core logic covered by `cargo test`; binding tests check translation, not algorithms.

Checklist: [references/maturin-packaging-checklist.md](references/maturin-packaging-checklist.md).

## Anti-patterns

- Holding the interpreter attached during long CPU work or blocking I/O, stalling other Python threads.
- `unwrap()`/`expect()` in binding code, turning bad input into `PanicException`.
- Mapping every error to `RuntimeError` or a bare `Exception`.
- Python loops calling a Rust function once per element when a batch API would do.
- Returning `Vec<u8>` expecting `bytes` on the Python side.
- Using removed gil-refs signatures (`&PyAny`) in new code, or mixing `allow_threads` and `detach` without checking the PyO3 version.
- Hard-coding `extension-module` in `[dependencies]` so `cargo test` fails to link.
- Building `abi3` wheels without testing on the minimum supported Python version.
- Shipping without `pytest` coverage of exception types and keyword arguments.

## Stop Rules

- **Stop and ask** before changing the Python-visible API (names, signatures, exception types) of a released package.
- **Stop and ask** before enabling `abi3` or changing the minimum Python version.
- **Stop and report** if a panic reaches Python; fix the cause rather than catching it.
- **Do not add `unsafe`** to speed up conversions unless it is necessary, documented with `// SAFETY:`, and reviewed.
- **Do not claim** a speedup from detaching or batching without measuring the Python-side workload.
- **Stop** when bindings translate correctly, errors map to intended exceptions, long work releases the interpreter, and tests pass on the supported Python versions.

## Verification Checklist

- [ ] PyO3 version checked; `detach`/`allow_threads` names match it
- [ ] Core logic is Python-free and covered by `cargo test`
- [ ] Bound API used; no gil-refs signatures
- [ ] Long CPU or blocking work runs inside `detach` on owned data
- [ ] Every fallible binding returns `PyResult` with deliberate exception mapping
- [ ] Custom exceptions registered on the module
- [ ] Batch-oriented API; no avoidable per-element crossings
- [ ] `maturin develop` builds; `pytest` covers values, errors, kwargs
- [ ] Wheels built for each supported platform/Python (or `abi3` tested on the minimum version)
