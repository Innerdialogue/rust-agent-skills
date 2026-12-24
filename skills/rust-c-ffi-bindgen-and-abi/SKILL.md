---
name: rust-c-ffi-bindgen-and-abi
description: Use this when writing or reviewing Rust code that calls or is called from C (extern "C" / "C-unwind", #[repr(C)], CStr/CString, opaque handles, null and length checks, panic containment with catch_unwind, bindgen or cbindgen setup, core::ffi::c_* types, #[unsafe(no_mangle)] in edition 2024).
---

# Rust C FFI, bindgen, and ABI

Every FFI boundary is `unsafe` in both directions: the compiler cannot check the other language's layout, ownership, nullability, threading, or panic behaviour. Keep the boundary thin, validate everything that crosses it, translate into safe Rust types immediately, and never let a panic escape into C.

## When to Use (and When Not To)

**Use when:**
- Declaring `extern "C"` functions or writing `#[no_mangle]` / `#[unsafe(no_mangle)]` exports.
- Passing structs, strings, slices, or opaque handles across a C boundary.
- Generating bindings with `bindgen` (C → Rust) or headers with `cbindgen` (Rust → C).
- Reviewing FFI for null dereferences, interior NULs, leaks, double frees, or panics crossing the boundary.

**Do not use when:**
- The binding target is Python — use `rust-python-pyo3-bindings`.
- The target is WebAssembly/JavaScript — use `rust-wasm-and-wasm-bindgen`.
- The question is general unsafe soundness inside Rust — use `rust-unsafe-soundness-audit`.

## Rules

1. **Use `core::ffi` types** (`c_int`, `c_uint`, `c_char`, `c_void`, `c_size_t`, …) instead of assuming `i32`/`u32` match C on every target. `c_char` is `i8` or `u8` depending on platform.
2. **Match layout explicitly.** Shared structs use `#[repr(C)]`; C enums use `#[repr(C)]` or an explicit integer repr, and treat unknown discriminants from C as invalid rather than transmuting them into a Rust enum.
3. **Pick the ABI by unwind behaviour.** `extern "C"` must not unwind: since Rust 1.81 an unwind out of an `extern "C"` function aborts the process (previously it was UB). Use `extern "C-unwind"` only when unwinding across the boundary is intended and supported on both sides.
4. **Contain panics at every export.** Wrap exported function bodies in `std::panic::catch_unwind` and map panics to an error code. `catch_unwind` requires the closure to be unwind-safe; use `AssertUnwindSafe` only after checking that no broken invariant can be observed.
5. **Validate pointers and lengths.** Check for null before dereferencing; check lengths against realistic limits; never build a slice from a null pointer (use an empty slice for `len == 0` after deciding the null policy).
6. **Handle strings carefully.** `CStr::from_ptr` requires a valid, NUL-terminated pointer that stays alive. `CString::new` fails on interior NUL bytes — propagate that error; do not `unwrap`. Borrowed `CStr` must not outlive the C buffer.
7. **Make ownership explicit for handles.** Expose opaque types as pointers; provide paired `create`/`destroy` functions; convert with `Box::into_raw` / `Box::from_raw`; document which side frees what, and make `destroy(NULL)` a no-op.
8. **Keep exported signatures ABI-safe.** Do not pass Rust types without a defined layout (`String`, `Vec`, `&str`, trait objects, Rust enums without repr). Return status codes and write outputs through out-parameters.
9. **Edition syntax.** In edition 2021 write `#[no_mangle]` and `extern "C" { ... }`. In edition 2024, attributes with unsafe semantics use `#[unsafe(no_mangle)]`, `#[unsafe(export_name = "...")]`, and extern blocks are written `unsafe extern "C" { ... }`. Items inside an `unsafe extern` block in 2024 can be marked `safe` if calling them is always sound.
10. **Generate, don't hand-write, large bindings.** Use `bindgen`/`cbindgen` in `build.rs`, review generated output, and commit or regenerate deliberately (see [references/bindgen-and-cbindgen-hygiene.md](references/bindgen-and-cbindgen-hygiene.md)).

## Before / After

### Exporting a function to C

```rust
// Before: panics can escape; null unchecked; UTF-8 unchecked.
#[no_mangle] // edition 2021 spelling; rejected as a bare attribute in edition 2024
pub extern "C" fn count_words(s: *const std::os::raw::c_char) -> i32 {
    let s = unsafe { std::ffi::CStr::from_ptr(s) }.to_str().unwrap();
    s.split_whitespace().count() as i32
}
```

```rust
use std::ffi::{c_char, CStr};
use std::panic::{catch_unwind, AssertUnwindSafe};

/// Counts whitespace-separated words in a NUL-terminated UTF-8 string.
/// Returns the count (>= 0), or -1 for null, invalid UTF-8, or a panic.
///
/// # Safety
/// `s` must be null or point to a valid NUL-terminated string that stays
/// alive and unmodified for the duration of the call.
#[unsafe(no_mangle)] // edition 2024; use `#[no_mangle]` on edition 2021
pub unsafe extern "C" fn count_words(s: *const c_char) -> i32 {
    let result = catch_unwind(AssertUnwindSafe(|| {
        if s.is_null() {
            return -1;
        }
        // SAFETY: caller guarantees `s` is NUL-terminated and valid for this call.
        let cstr = unsafe { CStr::from_ptr(s) };
        match cstr.to_str() {
            Ok(text) => i32::try_from(text.split_whitespace().count()).unwrap_or(i32::MAX),
            Err(_) => -1,
        }
    }));
    result.unwrap_or(-1)
}
```

### Passing strings from Rust into C

```rust
use std::ffi::{CString, NulError};

// Before: panics if `name` contains an interior NUL.
fn to_c_bad(name: &str) -> CString {
    CString::new(name).unwrap()
}
```

```rust
use std::ffi::{CString, NulError};

// After: interior NUL is a recoverable error.
fn to_c(name: &str) -> Result<CString, NulError> {
    CString::new(name)
}

// Keep the `CString` alive while C uses the pointer; `as_ptr()` borrows it.
fn call_with_name(name: &str) -> Result<(), NulError> {
    let c = to_c(name)?;
    // SAFETY: `c.as_ptr()` is valid and NUL-terminated while `c` is alive.
    unsafe { register_name(c.as_ptr()) };
    Ok(())
}

unsafe extern "C" {
    fn register_name(name: *const std::ffi::c_char);
}
```

Never write `CString::new(s).unwrap().as_ptr()`: the temporary is dropped at the end of the statement, leaving a dangling pointer.

### Opaque handles

```rust
use std::panic::{catch_unwind, AssertUnwindSafe};

pub struct Engine { /* private */ }

/// Creates an engine. Returns null on panic.
#[unsafe(no_mangle)]
pub extern "C" fn engine_new(size: usize) -> *mut Engine {
    catch_unwind(|| Box::into_raw(Box::new(Engine { /* ... */ })))
        .unwrap_or(std::ptr::null_mut())
}

/// Destroys an engine created by `engine_new`. Null is a no-op.
///
/// # Safety
/// `e` must be null or a pointer returned by `engine_new` that has not
/// already been destroyed, and must not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn engine_free(e: *mut Engine) {
    if e.is_null() {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: caller guarantees `e` came from `engine_new` and is uniquely owned.
        drop(unsafe { Box::from_raw(e) });
    }));
}
```

In the C header, declare the type as incomplete so C cannot inspect or allocate it:

```c
typedef struct Engine Engine;
Engine *engine_new(size_t size);
void engine_free(Engine *e);
```

### Slices across the boundary

```rust
/// Sums `len` bytes.
///
/// # Safety
/// If `len > 0`, `data` must be non-null and valid for reads of `len` bytes
/// for the duration of the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sum_bytes(data: *const u8, len: usize) -> u64 {
    if data.is_null() || len == 0 {
        return 0;
    }
    if len > isize::MAX as usize {
        return 0; // cannot form a slice; or return an error code
    }
    // SAFETY: `data` non-null (checked), `len` in range, caller guarantees readable.
    let bytes = unsafe { std::slice::from_raw_parts(data, len) };
    bytes.iter().map(|&b| u64::from(b)).sum()
}
```

## Common Anti-Patterns

- **`unwrap()` / `expect()` / indexing panics in exported functions** — aborts the process when it unwinds into `extern "C"`.
- **`CString::new(..).unwrap().as_ptr()`** — dangling pointer to a freed temporary.
- **Assuming `c_char` is `i8`** — breaks on platforms where it is `u8`.
- **Transmuting a C integer into a Rust `enum`** — invalid discriminants are UB.
- **Returning `&str`/`String`/`Vec` by value to C** — no defined ABI.
- **Freeing Rust allocations with C `free` (or the reverse)** — allocators must match.
- **Double `destroy` or use-after-free of handles** — document and, where possible, design APIs that null out the caller's pointer.
- **Hand-maintained copies of large C headers** that drift from the library.
- **Declaring callbacks without considering panics** in Rust callbacks invoked by C.

## Stop Rules

- **Stop and add containment** if any exported `extern "C"` function can panic (including through called Rust code).
- **Stop and fix** if any pointer, length, string, or discriminant from C is used without validation.
- **Stop and clarify ownership** if it is unclear which side allocates or frees a pointer; do not guess.
- **Stop and check the target ABI** before assuming sizes or signedness of C types on non-mainstream targets.
- **Stop and report `Not run`** if bindgen/cbindgen or a C compiler is unavailable for verification.

## References

- [references/c-ffi-boundary-checklist.md](references/c-ffi-boundary-checklist.md) — Boundary checklist: types, layout, null/length/encoding validation, ownership, panics, callbacks, threading.
- [references/bindgen-and-cbindgen-hygiene.md](references/bindgen-and-cbindgen-hygiene.md) — Build-script setup and review hygiene for bindgen and cbindgen, plus edition 2021/2024 syntax notes.
