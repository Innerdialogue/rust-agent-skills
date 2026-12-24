# Maturin Packaging and Testing Checklist

Reference for [../SKILL.md](../SKILL.md). Commands assume a virtualenv is active.

## Project files

- [ ] `Cargo.toml`: `[lib] crate-type = ["cdylib"]`; `pyo3` dependency without a hard-coded `extension-module` feature.
- [ ] `pyproject.toml`: `[build-system]` requires `maturin`, `build-backend = "maturin"`.
- [ ] `[tool.maturin] features = ["pyo3/extension-module"]` so wheels link correctly but `cargo test` still links libpython.
- [ ] `module-name` set if the Rust library lives under a Python package (for example `mypkg._mypkg`).
- [ ] `requires-python` matches the minimum Python version the wheels support.
- [ ] `Cargo.lock` committed for reproducible extension builds.
- [ ] Type stubs (`.pyi`) and `py.typed` included if the package promises typing support.

## Minimal layout for a mixed Rust/Python package

```text
mypkg/
  pyproject.toml
  Cargo.toml
  Cargo.lock
  src/lib.rs
  python/mypkg/__init__.py
  python/mypkg/_mypkg.pyi
  tests/test_mypkg.py
```

```toml
# pyproject.toml
[build-system]
requires = ["maturin>=1.7,<2"]
build-backend = "maturin"

[project]
name = "mypkg"
requires-python = ">=3.9"
dynamic = ["version"]

[tool.maturin]
python-source = "python"
module-name = "mypkg._mypkg"
features = ["pyo3/extension-module"]
```

```python
# python/mypkg/__init__.py
from ._mypkg import Counter, parse_records

__all__ = ["Counter", "parse_records"]
```

## Local loop

```sh
python -m venv .venv && . .venv/bin/activate
pip install maturin pytest
maturin develop            # debug build, fast iteration
maturin develop --release  # realistic performance
pytest -q
cargo test                 # Python-free core
```

## Wheel builds

```sh
maturin build --release                       # current interpreter and platform
maturin build --release --find-interpreter    # every available interpreter
# CI: use a maintained wheel-building action or container image for manylinux/musllinux wheels
```

- [ ] Linux wheels target a manylinux/musllinux policy the project supports.
- [ ] macOS and Windows wheels built on matching runners or cross-compiled with a supported toolchain.
- [ ] Each wheel installed into a clean virtualenv and smoke-tested (`python -c "import mypkg"` plus pytest).

## abi3 decision

| Question | If yes |
|---|---|
| Want one wheel per platform across CPython versions? | Consider `abi3-<min>` |
| Need free-threaded CPython support? | Check current PyO3/CPython stable-ABI support for free-threaded builds first; otherwise build per version |
| Use APIs unavailable in the stable ABI of the minimum version? | Build per-version wheels |
| Support PyPy? | `abi3` is CPython-specific; build separate wheels |

```toml
[dependencies]
pyo3 = { version = "0.28", features = ["abi3-py39"] }
```

Test an `abi3` wheel on the minimum Python version, not only on the newest.

## Pytest coverage for bindings

- [ ] Happy-path return values and types (`bytes` vs `list`, tuples vs lists).
- [ ] Keyword arguments, defaults, and keyword-only parameters.
- [ ] Exception types and messages (`pytest.raises(..., match=...)`).
- [ ] `repr`, equality, hashing if implemented.
- [ ] Invalid inputs: empty, huge, wrong types, non-UTF-8 bytes where relevant.
- [ ] Concurrency: threads make progress while a long call runs, if the binding detaches.
- [ ] Pickling or copying if the class claims to support it.

## Release checks

- [ ] Version in `Cargo.toml` (or dynamic source) matches the release tag.
- [ ] Changelog notes Python-visible API or exception changes.
- [ ] `cargo audit` / `cargo deny check` clean for the Rust dependency tree, if the project uses them.
- [ ] Publishing to an index is an explicit, approved step; do not publish from automation without approval.
