# Panic-Free Paths and Fixed-Capacity Collections

## Replacing Panicking Operations

| Panicking Code | Panic-Free Replacement |
| --- | --- |
| `slice[i]` | `slice.get(i).ok_or(Error::OutOfBounds)?` |
| `slice[a..b]` | `slice.get(a..b).ok_or(Error::InvalidRange)?` |
| `a + b` / `a - b` (debug overflow) | `a.checked_add(b)` / `a.saturating_sub(b)` |
| `a / b` (divide by zero) | `a.checked_div(b)` |
| `opt.unwrap()` / `res.expect(...)` | Propagate with `?` or handle explicitly |

## Fixed-Capacity Collections (`heapless`)

When a library cannot require `alloc`, accept caller-owned slices (`&mut [T]`) or use `heapless` types with compile-time capacity `N`:
- `heapless::Vec<T, N>` — stack/static vector; `push` returns `Result<(), T>` when full.
- `heapless::String<N>` — fixed-capacity UTF-8 string.
- `heapless::spsc::Queue<T, N>` — lock-free single-producer single-consumer ring buffer for ISR-to-main communication.

## Panic Handlers (Binaries Only)

Libraries must **never** declare `#[panic_handler]`. Embedded binaries pick one strategy:
- `panic-halt` — infinite loop on panic (smallest footprint).
- `panic-probe` — logs panic location over RTT/defmt during development.
- `panic-reset` — resets the MCU in production deployments.
