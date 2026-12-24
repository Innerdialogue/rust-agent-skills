# Runtime Boundaries & Library Design

## Rules for Libraries vs Binaries

- **Binaries own the runtime.** Only `main.rs` (or an explicit top-level server runner) should construct a `tokio::runtime::Runtime` or use `#[tokio::main]`.
- **Libraries stay runtime-thin.**
  - Prefer returning futures or accepting caller-provided clients/channels over spawning hidden background tasks.
  - If a library truly needs a background driver task, either expose a `Future` the caller spawns, or document the Tokio dependency explicitly and provide a clean shutdown handle.
- **Avoid nested `block_on`.** Calling `Runtime::block_on` from inside a Tokio worker thread panics (`Cannot start a runtime from within a runtime`). If sync callers need a blocking wrapper, isolate it in a separate `blocking` module or feature flag that documents it must not run on an async worker thread.

## Trait Boundaries

- **Static dispatch first:** Prefer generic bounds (`T: MyService`) or Rust 1.75+ return-position `impl Trait` in traits (RPITIT) for internal/non-dyn traits.
- **`Send` bounds for spawned traits:** Plain `async fn` in a trait does not guarantee the returned future is `Send`. When callers must pass trait calls into `tokio::spawn`, use the `trait_variant::make` pattern or explicit `fn call(&self) -> impl Future<Output = T> + Send` (or `async_trait` where dynamic dispatch `dyn Trait` is required).
- **Keep domain traits synchronous:** Do not force `async` onto repository/formatter/validator traits unless the implementation genuinely performs async I/O.
