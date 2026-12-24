# C FFI Boundary Checklist

Apply to each function, type, or callback that crosses the Rust/C boundary.

## Types and layout

- [ ] Integer parameters use `core::ffi::c_*` (`c_int`, `c_long`, `c_size_t`, `c_char`, …), not assumed Rust widths.
- [ ] Shared structs are `#[repr(C)]`; field order and types match the C declaration exactly, including padding-relevant types.
- [ ] Unions are `#[repr(C)]` and reads of a union field are justified by which field C actually wrote.
- [ ] Enums crossing the boundary have an explicit representation; values received from C are validated before becoming a Rust enum.
- [ ] No Rust-only types (`String`, `Vec<T>`, `&str`, `&[T]`, trait objects, closures) appear by value in exported signatures. Use pointer + length.
- [ ] `bool` is only passed where C uses `_Bool`/`bool`; otherwise use an integer.

## Pointers, lengths, and nulls

- [ ] Every pointer from C is checked for null before dereference, or the API documents and enforces non-null.
- [ ] Null + zero length is handled without calling `from_raw_parts` on null.
- [ ] Lengths are bounded (`len <= isize::MAX`, and realistic protocol limits) before allocation or slicing.
- [ ] Pointer/length pairs are consistent; do not trust a length larger than the buffer C owns.
- [ ] Out-parameters are checked for null before writing.

## Strings

- [ ] `CStr::from_ptr` is only used on pointers guaranteed NUL-terminated.
- [ ] UTF-8 is validated (`to_str()`) or the API explicitly handles arbitrary bytes.
- [ ] `CString::new` errors on interior NUL are propagated.
- [ ] `CString`/`CStr` owners outlive any pointer handed to C.
- [ ] Strings returned to C have a documented free function if ownership transfers.

## Ownership and lifetimes

- [ ] Each pointer crossing the boundary has one owner; the transfer is documented.
- [ ] Allocations are freed by the same allocator/side that created them (`Box::from_raw` for `Box::into_raw`).
- [ ] Opaque handles have paired create/destroy; destroy tolerates null; double destroy is prevented by API design or documented as caller error.
- [ ] Borrowed pointers returned to C do not outlive the Rust owner.
- [ ] References stored by C (e.g. callbacks retaining user data) keep the Rust allocation alive until C releases it.

## Panics and errors

- [ ] Every `extern "C"` export wraps its body in `catch_unwind` (or is provably panic-free, including all callees).
- [ ] Panics map to a documented error code / null return.
- [ ] Errors are reported via status codes or out-parameters, never by unwinding.
- [ ] Rust callbacks passed to C also catch panics before returning to C.
- [ ] `extern "C-unwind"` is used only deliberately, with both sides agreeing.

## Threading and reentrancy

- [ ] Thread-safety expectations of the C library are documented (thread-affine handles, global state, locks).
- [ ] Handles that are not thread-safe are not marked `Send`/`Sync`.
- [ ] Callbacks may be invoked reentrantly; shared state avoids borrow conflicts (`RefCell` panics are panics).

## Testing

- [ ] Tests cover null inputs, zero lengths, interior NULs, invalid UTF-8, and maximum lengths.
- [ ] Leak/ownership tests run create/destroy cycles under a leak checker where available.
- [ ] Miri for pure-Rust parts; sanitizers (ASan/UBSan) for the C side, since Miri cannot execute foreign functions.
