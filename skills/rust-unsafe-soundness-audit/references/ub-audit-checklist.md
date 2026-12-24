# UB Audit Checklist

Walk this list for every unsafe operation in scope. Each item is a question; an unanswered "yes, because…" is a finding.

## 1. Scope and reachability

- [ ] Every `unsafe` item inventoried, including inside macros and generated code (build scripts, bindgen output).
- [ ] For each, is it reachable from safe code? If yes, the enclosing safe API carries the full proof burden.
- [ ] Is the encapsulating module/type boundary clear, with private fields and no leaked raw pointers?

## 2. Pointer validity

For any dereference, reference creation, `read`, `write`, or `copy`:

- [ ] Pointer is non-null (for zero-sized types, non-null and aligned is still required, though no bytes are accessed).
- [ ] Pointer is aligned to `align_of::<T>()`. Packed fields and byte buffers often are not: use `read_unaligned` and `&raw const`.
- [ ] The full `size_of::<T>()` range lies within a single live allocation.
- [ ] The memory is initialized with a **valid** `T` for reads.
- [ ] The access is permitted: not reading through a pointer whose provenance was lost, and writes only where mutation is allowed.

## 3. Aliasing and borrows

- [ ] No `&mut` overlaps any other live reference to the same memory.
- [ ] No intermediate `&mut` is created from the owner while raw pointers derived from it are still in use.
- [ ] Shared references are never used to mutate except via `UnsafeCell` (includes `Cell`, `RefCell`, atomics, locks).
- [ ] Raw pointers to the same allocation are derived from a common ancestor pointer rather than from separate reborrows.
- [ ] Checked under both Stacked Borrows and Tree Borrows in Miri.

## 4. Provenance

- [ ] No integer-to-pointer cast is used to regain access to memory (unless using exposed-provenance APIs deliberately, with justification).
- [ ] Address arithmetic that stays within one allocation uses `wrapping_add`/`add`/`map_addr` on the original pointer.
- [ ] Pointer tagging (low-bit flags) uses `map_addr` and clears tags before dereference.

## 5. Validity invariants by type

| Type | Valid when |
| --- | --- |
| `bool` | bit pattern 0 or 1 |
| `char` | Unicode scalar value (no surrogates, <= 0x10FFFF) |
| `&T`, `&mut T`, `Box<T>` | non-null, aligned, dereferenceable for the lifetime |
| `fn` pointers | non-null |
| `NonZero*`, `NonNull<T>` | not zero / not null |
| enums | discriminant is a declared variant; payload valid |
| `str` | valid UTF-8 |
| `#[repr(C)]` structs with such fields | every field valid |

- [ ] No `mem::zeroed`/`mem::uninitialized` producing invalid values.
- [ ] No bytes from FFI, files, or network reinterpreted as such types without validation.

## 6. Slices and strings

`slice::from_raw_parts(ptr, len)` / `from_raw_parts_mut`:

- [ ] `ptr` non-null and aligned, even when `len == 0`.
- [ ] `len` elements are initialized (for reads) and in one allocation.
- [ ] `len * size_of::<T>() <= isize::MAX`, with no overflow in the multiplication.
- [ ] For `&mut [T]`, no other access aliases the range for the lifetime.
- [ ] `str::from_utf8_unchecked` only after UTF-8 was validated or guaranteed by construction.

## 7. Collections and lengths

- [ ] `Vec::set_len(n)`: `n <= capacity` and elements `0..n` initialized.
- [ ] `Vec::from_raw_parts`: pointer from the same allocator, `capacity` exact, `len <= capacity`.
- [ ] `get_unchecked`/`get_unchecked_mut`: index in bounds.
- [ ] `split_at_unchecked`: split index `<= len`.

## 8. Transmute and layout

- [ ] Source and destination have equal size (compiler checks) **and** the bits are a valid destination value.
- [ ] Layout assumptions (`#[repr(C)]`, `#[repr(transparent)]`) are explicit, not assumed from default representation.
- [ ] Lifetime changes via transmute are avoided; lifetimes are re-expressed through safe APIs where possible.

## 9. Drop and panic safety

- [ ] Every initialized value is dropped exactly once, including on panic paths.
- [ ] Partially moved-out buffers track which elements remain initialized.
- [ ] User code (`Clone`, `Drop`, closures, `Ord`, hashing) that may panic cannot leave broken invariants observable by safe code.
- [ ] `ManuallyDrop`, `ptr::drop_in_place`, and `forget` are paired correctly (no double drop, no leak of resources that must be released — leaks are safe but may be bugs).

## 10. Concurrency

- [ ] Data races are absent: shared mutable state uses atomics or locks with correct ordering.
- [ ] Manual `Send`/`Sync` impls are justified (see [maybeuninit-and-send-sync.md](maybeuninit-and-send-sync.md)).
- [ ] No reference outlives the data when ownership moves across threads.

## 11. FFI

- [ ] Pointers and lengths from C are validated (null, length, UTF-8, encoding).
- [ ] Ownership of allocations crossing the boundary is explicit and matched (who allocates, who frees, with which allocator).
- [ ] No panic unwinds across `extern "C"` (aborts on current toolchains; still a logic bug — catch it).
- [ ] Layout matches the C declaration (`#[repr(C)]`, correct `c_*` types).

## Reporting

For each finding record: location, operation, unmet precondition, a safe input or scenario that triggers it, and the minimal fix (check, safer API, narrower unsafe, or `unsafe fn` with documented contract).
