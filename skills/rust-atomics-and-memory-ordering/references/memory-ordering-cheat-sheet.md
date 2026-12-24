# Rust Atomic Memory Ordering Cheat Sheet

| Ordering | Valid On | Guarantee | Common Use |
| --- | --- | --- | --- |
| `Relaxed` | Load, Store, RMW | Atomicity & per-variable modification order only; **no** cross-variable ordering | Metrics counters, ID generators, independent stop flags |
| `Acquire` | Load, RMW | No subsequent reads/writes can be reordered **before** this load | Observing a `Release` flag/lock/pointer before reading guarded data |
| `Release` | Store, RMW | No prior reads/writes can be reordered **after** this store | Publishing initialized data or releasing a lock |
| `AcqRel` | RMW only | Both `Acquire` (for the load part) and `Release` (for the store part) | Reference-count decrements, CAS state transitions publishing/consuming data |
| `SeqCst` | Load, Store, RMW | `Acquire`/`Release`/`AcqRel` **plus** a single global total order across all `SeqCst` ops | Multi-variable lock-free protocols (rare; prefer `Mutex` unless proven needed) |

## Key Rule: Orderings Work in Pairs

A `Release` store on Thread A synchronizes with an `Acquire` load on Thread B **only when Thread B reads the value written by Thread A's store** (or a later value in the release sequence). Mixing `Release` with `Relaxed` breaks the happens-before edge.

## Architecture Warning

x86-64 has a strong memory model (TSO) that masks missing `Acquire`/`Release` bugs during local testing. Those same bugs fail intermittently on ARM64 (Apple Silicon, Graviton) and RISC-V. Always prove the ordering on paper or verify with `loom` / `miri`.
