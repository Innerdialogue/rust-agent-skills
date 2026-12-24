# CAS Loops & When to Choose a Mutex Instead

## Choosing Between CAS Methods

- **`fetch_update(set_order, fetch_order, f)`:** Cleanest option for transforming a value with a condition (`Option<T>`). Handles the retry loop internally using `compare_exchange_weak`.
- **`compare_exchange_weak(current, new, success, failure)`:** Allowed to fail spuriously on LL/SC CPUs (ARM/RISC-V), which avoids an inner loop in machine code. Always use inside a retry loop.
- **`compare_exchange(current, new, success, failure)`:** Never fails spuriously. Use for single-attempt transitions (e.g. `IDLE -> RUNNING`).

## Failure Ordering Rule

In `compare_exchange(cur, new, success, failure)`:
- `failure` can only be `Relaxed`, `Acquire`, or `SeqCst` (never `Release` or `AcqRel`, because a failed CAS does not store).
- Typically `failure` is `Ordering::Relaxed` (if you immediately retry) or `Ordering::Acquire` (if you inspect guarded state on failure).

## When to Stop Using Atomics and Use a `Mutex`

Switch to `std::sync::Mutex` (or `OnceLock` / channels) when:
- Correctness requires updating **two or more variables together**.
- Threads need to **wait** for a condition rather than spin.
- You are considering `AtomicPtr` (exposes ABA bugs and manual memory reclamation hazards).
- A `Mutex` on uncontended state takes ~15–25 ns and eliminates an entire class of subtle concurrency bugs.
