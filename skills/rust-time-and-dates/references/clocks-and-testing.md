# Clocks and Deterministic Time Tests

## Two clocks in std

| Property | `Instant` | `SystemTime` |
|---|---|---|
| Monotonic | Yes (non-decreasing) | No, can jump forwards or backwards |
| Meaningful epoch | No | Yes (system-defined, usually Unix epoch via conversion) |
| Safe to persist or send | No | Yes, as a timestamp |
| Use for | Durations, deadlines, timeouts | Timestamps, file times, exchange with other systems |

```rust
use std::time::{Duration, Instant};

pub struct Deadline {
    at: Instant,
}

impl Deadline {
    pub fn after(timeout: Duration) -> Self {
        Deadline { at: Instant::now() + timeout }
    }

    pub fn is_reached(&self) -> bool {
        Instant::now() >= self.at
    }

    pub fn remaining(&self) -> Duration {
        self.at.saturating_duration_since(Instant::now())
    }
}
```

`Instant + Duration` panics on overflow; for timeouts derived from untrusted input, clamp the duration or use `checked_add`.

```rust
use std::time::{Duration, Instant};

pub fn deadline_from(timeout: Duration) -> Option<Instant> {
    Instant::now().checked_add(timeout)
}
```

## Reading the wall clock safely

```rust
use std::time::{SystemTime, UNIX_EPOCH};

/// Seconds since the Unix epoch, or `None` if the clock is before 1970.
pub fn unix_seconds(t: SystemTime) -> Option<u64> {
    t.duration_since(UNIX_EPOCH).ok().map(|d| d.as_secs())
}
```

Never `unwrap()` `duration_since`: the argument may be later than `self` if the system clock changed.

## Injecting a clock

Keep "now" out of domain logic. Pass it as a value when the function needs only one reading, or as a clock when it reads time repeatedly.

```rust
use std::time::{Duration, SystemTime};

pub fn is_expired(expires_at: SystemTime, now: SystemTime) -> bool {
    now >= expires_at
}

pub trait Clock: Send + Sync {
    fn now(&self) -> SystemTime;
}

pub struct TokenCache<C: Clock> {
    clock: C,
    ttl: Duration,
}

impl<C: Clock> TokenCache<C> {
    pub fn expiry(&self) -> SystemTime {
        self.clock.now() + self.ttl
    }
}
```

Passing `now` as a parameter is the simplest option and needs no trait. Use a trait or closure when the component reads the clock at several points or runs in the background.

## A fake clock that can advance

```rust
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime};

#[derive(Clone)]
pub struct FakeClock {
    now: Arc<Mutex<SystemTime>>,
}

impl FakeClock {
    pub fn new(start: SystemTime) -> Self {
        FakeClock { now: Arc::new(Mutex::new(start)) }
    }

    pub fn advance(&self, by: Duration) {
        let mut now = self.now.lock().unwrap();
        *now += by;
    }

    pub fn now(&self) -> SystemTime {
        *self.now.lock().unwrap()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn token_expires_after_ttl() {
        let clock = FakeClock::new(SystemTime::UNIX_EPOCH);
        let expires_at = clock.now() + Duration::from_secs(60);
        clock.advance(Duration::from_secs(59));
        assert!(clock.now() < expires_at);
        clock.advance(Duration::from_secs(1));
        assert!(clock.now() >= expires_at);
    }
}
```

`unwrap()` on the mutex is acceptable in test helpers; in production code, decide how poisoning is handled.

For monotonic logic, the same pattern works with an `Instant` base plus an offset:

```rust
use std::sync::Mutex;
use std::time::{Duration, Instant};

pub struct FakeMonotonic {
    base: Instant,
    offset: Mutex<Duration>,
}

impl FakeMonotonic {
    pub fn new() -> Self {
        FakeMonotonic { base: Instant::now(), offset: Mutex::new(Duration::ZERO) }
    }

    pub fn advance(&self, by: Duration) {
        *self.offset.lock().unwrap() += by;
    }

    pub fn now(&self) -> Instant {
        self.base + *self.offset.lock().unwrap()
    }
}
```

## Async time in Tokio

Tokio's timers use `tokio::time::Instant`. In tests, enable paused time so sleeps complete immediately in virtual time:

```rust
#[tokio::test(start_paused = true)]
async fn retry_waits_between_attempts() {
    let start = tokio::time::Instant::now();
    tokio::time::sleep(std::time::Duration::from_secs(30)).await;
    assert_eq!(start.elapsed(), std::time::Duration::from_secs(30));
}
```

Paused time requires Tokio's `test-util` feature. It only controls Tokio timers, not `std::time::Instant::now()` or `SystemTime::now()`, so code under test must use Tokio's time functions or an injected clock.

## Test cases worth adding

- Exactly at the expiry boundary, one tick before, and one tick after.
- A timeout of zero.
- Wall-clock input that is earlier than expected (simulated clock rollback) when using `SystemTime`.
- Dates at midnight, month ends, leap days (29 February), and year boundaries.
