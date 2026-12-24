# Pinning in Async Code

## Why futures need pinning

An `async` block compiles into a state machine that stores local variables across `.await` points. If a local borrows another local stored in the same state machine, the state machine holds a pointer into itself. Moving it after polling would invalidate that pointer, so futures are `!Unpin` and must be pinned before polling.

## .await pins for you

```rust
async fn inner() -> u32 { 1 }

async fn outer() -> u32 {
    inner().await + 1
}
```

Inside async code, `.await` handles pinning. You usually meet `Pin` only when implementing futures or polling them manually.

## The Future trait

```rust
use std::future::Future;
use std::pin::Pin;
use std::task::{Context, Poll};

struct Ready(u32);

impl Future for Ready {
    type Output = u32;
    fn poll(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<u32> {
        Poll::Ready(self.0)
    }
}
```

`Ready` is `Unpin`, so accessing fields through `self` works without projection.

## Wrapper that polls an inner future

```rust
use std::future::Future;
use std::pin::{pin, Pin};
use std::task::{Context, Poll};

struct Logged<F> { inner: F }

impl<F: Future + Unpin> Future for Logged<F> {
    type Output = F::Output;
    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<F::Output> {
        // inner is Unpin, so it can be polled through a plain mutable reference.
        Pin::new(&mut self.inner).poll(cx)
    }
}

struct Boxed<F> { inner: Pin<Box<F>> }

impl<F: Future> Future for Boxed<F> {
    type Output = F::Output;
    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<F::Output> {
        self.get_mut().inner.as_mut().poll(cx)
    }
}

async fn example() {
    let fut = pin!(async { 1 });
    let _ = fut;
}
```

Options for storing inner futures:

- Require `F: Unpin` (simple, but excludes most async futures unless boxed).
- Store `Pin<Box<F>>` (heap allocation, works for `!Unpin` futures).
- Store `F` inline and use pin projection (no allocation, needs careful pinning rules).

## Box::pin vs pin!

| | `Box::pin(fut)` | `std::pin::pin!(fut)` |
|---|---|---|
| Location | Heap | Stack |
| Result | `Pin<Box<F>>` | `Pin<&mut F>` |
| Can be returned or stored in structs | Yes | No (borrows the stack frame) |
| Allocation | Yes | No |

## Send futures

Multi-threaded runtimes require spawned futures to be `Send`. A future is not `Send` if it holds a non-`Send` value across an `.await`:

```rust
use std::future::Future;
use std::rc::Rc;

fn spawn<F: Future + Send + 'static>(_: F) {}

async fn task() {
    let rc = Rc::new(1);
    async {}.await;
    let _ = rc; // rc lives across the await, so the future is not Send
}

fn demo() {
    // spawn(task()); // error: future cannot be sent between threads safely
}
```

The fix is to drop the non-`Send` value before the await, reduce its scope, or use a `Send` alternative such as `Arc`. This is not a pinning problem, even though the error mentions the future.
