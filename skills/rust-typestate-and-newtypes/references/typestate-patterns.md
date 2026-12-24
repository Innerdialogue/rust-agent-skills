# Typestate Patterns

## Builder with required fields

Typestate builders make missing required fields a compile error instead of a runtime panic.

```rust
use std::marker::PhantomData;

pub struct Missing;
pub struct Present;

pub struct RequestBuilder<U> {
    url: Option<String>,
    timeout_ms: u64,
    _url: PhantomData<U>,
}

impl RequestBuilder<Missing> {
    pub fn new() -> Self {
        RequestBuilder { url: None, timeout_ms: 5_000, _url: PhantomData }
    }

    pub fn url(self, url: impl Into<String>) -> RequestBuilder<Present> {
        RequestBuilder { url: Some(url.into()), timeout_ms: self.timeout_ms, _url: PhantomData }
    }
}

impl<U> RequestBuilder<U> {
    pub fn timeout_ms(mut self, ms: u64) -> Self {
        self.timeout_ms = ms;
        self
    }
}

pub struct Request { pub url: String, pub timeout_ms: u64 }

impl RequestBuilder<Present> {
    pub fn build(self) -> Request {
        Request { url: self.url.unwrap_or_default(), timeout_ms: self.timeout_ms }
    }
}

impl Default for RequestBuilder<Missing> {
    fn default() -> Self { Self::new() }
}
```

`RequestBuilder::new().build()` fails with `E0599` because `build` is implemented only for `RequestBuilder<Present>`. Optional settings live on the generic `impl<U>` block so they work in any state.

## Proving misuse fails to compile

A doctest marked `compile_fail` passes only when the example fails to compile. Add the expected error code to make it stricter:

````markdown
```rust
/// ```compile_fail,E0599
/// use my_crate::RequestBuilder;
/// let _ = RequestBuilder::new().build();
/// ```
pub struct RequestBuilder;
```
````

Without the error code, a `compile_fail` doctest also passes if the example fails for an unrelated reason such as a typo. Check that the crate name in the doctest matches the library crate name.

## Protocol states

```rust
use std::marker::PhantomData;

pub struct Unauthenticated;
pub struct Authenticated { user: String }

pub struct Session<S> {
    id: u64,
    state: S,
    _marker: PhantomData<()>,
}

impl Session<Unauthenticated> {
    pub fn new(id: u64) -> Self {
        Session { id, state: Unauthenticated, _marker: PhantomData }
    }

    pub fn login(self, user: String, password: &str) -> Result<Session<Authenticated>, Session<Unauthenticated>> {
        if password.is_empty() {
            return Err(self);
        }
        Ok(Session { id: self.id, state: Authenticated { user }, _marker: PhantomData })
    }
}

impl Session<Authenticated> {
    pub fn user(&self) -> &str { &self.state.user }
}
```

Storing state-specific data in the state value (here `Authenticated { user }`) avoids `Option` fields that are only valid in some states.

## Costs and limits

- Each state adds a type and impl blocks; method names can proliferate.
- Values of different states cannot share a `Vec` without an enum wrapper or trait objects.
- Serialization and persistence usually need a runtime representation; convert at the boundary.
- Error messages for invalid transitions (`E0599`) are less descriptive than a custom runtime error, so document the allowed transitions.

## When to choose an enum instead

```rust
pub enum JobState {
    Queued,
    Running { started_at: u64 },
    Finished { output: String },
    Failed { reason: String },
}
```

Choose the enum when jobs in different states live in one collection, when state is loaded from storage, or when transitions are decided by runtime events.
