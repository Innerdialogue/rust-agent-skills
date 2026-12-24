---
name: rust-time-and-dates
description: Handle time correctly in Rust - use Instant for elapsed time and timeouts, SystemTime or a datetime crate for wall-clock timestamps, store and exchange instants in UTC with RFC 3339, handle time zone and DST gaps and folds explicitly, and inject a clock so time-dependent logic is tested deterministically. Use when measuring durations, writing timeouts or retries, formatting or parsing timestamps, scheduling in local time, converting between time zones, or fixing flaky tests that depend on the current time.
---

# Rust Time and Dates

## Overview

Rust has two unrelated clocks in `std`: `Instant`, a monotonic clock for measuring elapsed time, and `SystemTime`, the wall clock that can jump forwards or backwards. Neither knows about calendars or time zones, so real date and time work needs a crate such as `jiff` or `chrono`. Most time bugs come from mixing these concepts: measuring durations with the wall clock, treating local civil time as an instant, or reading "now" deep inside logic that tests cannot control.

**Core principle:** decide whether you mean *elapsed time*, *a point on the timeline*, or *a calendar date and clock time in some zone*, pick the type that models exactly that, and pass "now" in rather than reading it everywhere.

## When to Use

- Measuring latency, enforcing timeouts, scheduling retries, or rate limiting.
- Storing, formatting, parsing, or comparing timestamps (logs, APIs, databases).
- Converting between UTC and local time, or scheduling events in a user's time zone.
- Tests that sleep, depend on the date, or fail around midnight, month ends, or DST changes.

**When NOT to use:** pure calendar arithmetic with no clock involved may only need a date type; do not introduce a datetime crate just to measure elapsed time with `Instant`.

## Rules

1. **Measure durations with `Instant`, never `SystemTime`.** `Instant` is monotonic; `SystemTime` can move backwards after an NTP adjustment or manual clock change.
2. **Never persist or transmit `Instant`.** It has no defined epoch and is only meaningful inside one process run. Persist wall-clock timestamps.
3. **Handle `SystemTime::duration_since` errors.** It returns `Err(SystemTimeError)` when the other time is later, because the clock moved backwards.
4. **Store instants in UTC; convert to local time only for display or user-facing rules.** Keep the IANA time zone ID (for example `Europe/London`) alongside a local schedule, not a fixed offset.
5. **Treat local civil time as possibly missing or repeated.** DST gaps skip local times; DST folds repeat them. Decide and document the disambiguation policy.
6. **Exchange timestamps as RFC 3339 with an explicit offset or `Z`.** Reject or normalize naive timestamps without an offset at API boundaries.
7. **Use calendar-aware arithmetic for days, months, and years.** "Add one day" in local time is not always 24 hours; "add one month" to 31 January needs a defined rule.
8. **Inject a clock.** Functions that depend on the current time take a clock (trait, generic, or closure) so tests can supply a fixed or advancing time.
9. **Do not sleep in tests to observe time passing.** Advance a fake clock or use Tokio's paused time instead.

## Monotonic vs wall clock

```rust
use std::time::{Duration, Instant};

pub fn within_budget(start: Instant, budget: Duration) -> bool {
    start.elapsed() <= budget
}

pub fn remaining(deadline: Instant) -> Duration {
    deadline.saturating_duration_since(Instant::now())
}
```

`saturating_duration_since` returns zero instead of panicking when the deadline has passed, which suits timeout loops.

Wall-clock differences must handle a clock that went backwards:

```rust
use std::time::{Duration, SystemTime};

pub fn age_since(then: SystemTime) -> Option<Duration> {
    SystemTime::now().duration_since(then).ok()
}
```

Before (fragile): computing elapsed time from `SystemTime` and unwrapping.

```rust
use std::time::SystemTime;

pub fn elapsed_ms(start: SystemTime) -> u128 {
    // Panics if the wall clock was set backwards after `start`.
    SystemTime::now().duration_since(start).unwrap().as_millis()
}
```

After: keep a monotonic start for durations.

```rust
use std::time::Instant;

pub fn elapsed_ms(start: Instant) -> u128 {
    start.elapsed().as_millis()
}
```

## UTC, RFC 3339, and time zones

With `jiff` (1.x; the zoned type is `ZonedDateTime`, named `Zoned` in 0.2):

```rust
use jiff::Timestamp;

// Parse an RFC 3339 instant and show it in a named zone.
let ts: Timestamp = "2024-07-11T01:14:00Z".parse()?;
let zoned = ts.in_tz("America/New_York")?;
assert_eq!(zoned.timestamp().to_string(), "2024-07-11T01:14:00Z");
```

With `chrono`:

```rust
use chrono::{DateTime, SecondsFormat, Utc};

let now: DateTime<Utc> = Utc::now();
let text = now.to_rfc3339_opts(SecondsFormat::Secs, true); // trailing Z for UTC

let parsed: DateTime<chrono::FixedOffset> = DateTime::parse_from_rfc3339(&text)?;
let utc: DateTime<Utc> = parsed.with_timezone(&Utc);
assert_eq!(utc.timestamp(), now.timestamp());
```

### DST gaps and folds

A local time can be skipped (spring forward) or occur twice (autumn back). Make the policy explicit instead of silently picking one.

```rust
use jiff::civil::date;

// 02:30 on 2024-03-10 does not exist in New York (gap).
// The default "compatible" strategy moves to the time after the gap.
let zdt = date(2024, 3, 10).at(2, 30, 0, 0).in_tz("America/New_York")?;
assert_eq!(zdt.to_string(), "2024-03-10T03:30:00-04:00[America/New_York]");
```

```rust
use chrono::{LocalResult, NaiveDate, TimeZone};
use chrono_tz::America::New_York;

let local = NaiveDate::from_ymd_opt(2024, 11, 3).unwrap().and_hms_opt(1, 30, 0).unwrap();
match New_York.from_local_datetime(&local) {
    LocalResult::Single(dt) => println!("{dt}"),
    LocalResult::Ambiguous(early, late) => println!("repeated: {early} or {late}"),
    LocalResult::None => println!("does not exist"),
}
```

Details: [references/timezones-and-dst.md](references/timezones-and-dst.md).

## Injecting a clock

```rust
use std::time::{Duration, SystemTime};

pub trait Clock {
    fn now(&self) -> SystemTime;
}

pub struct SystemClock;

impl Clock for SystemClock {
    fn now(&self) -> SystemTime {
        SystemTime::now()
    }
}

pub struct Session {
    expires_at: SystemTime,
}

impl Session {
    pub fn is_expired(&self, clock: &dyn Clock) -> bool {
        clock.now() >= self.expires_at
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    struct FixedClock(SystemTime);

    impl Clock for FixedClock {
        fn now(&self) -> SystemTime {
            self.0
        }
    }

    #[test]
    fn expires_at_boundary() {
        let expires_at = SystemTime::UNIX_EPOCH + Duration::from_secs(1_000);
        let session = Session { expires_at };
        assert!(!session.is_expired(&FixedClock(expires_at - Duration::from_secs(1))));
        assert!(session.is_expired(&FixedClock(expires_at)));
    }
}
```

A closure (`now: impl Fn() -> SystemTime`) or a generic parameter (`C: Clock`) works equally well; choose one style per codebase.

More patterns, including monotonic fake clocks and Tokio paused time: [references/clocks-and-testing.md](references/clocks-and-testing.md).

## Choosing a type

| Need | Use |
|---|---|
| Elapsed time, timeouts, deadlines in one process | `std::time::Instant` (or `tokio::time::Instant` in async code that uses Tokio time) |
| Wall-clock timestamp without calendar logic | `std::time::SystemTime` |
| Instants, zones, DST-aware civil time, calendar arithmetic | `jiff` (`Timestamp`, `ZonedDateTime`, `civil::DateTime`) or `chrono` (`DateTime<Utc>`, `chrono-tz`) |
| Date without time (birthdays, billing dates) | A civil date type (`jiff::civil::Date`, `chrono::NaiveDate`) |
| Local schedule ("09:00 every weekday in Europe/London") | Civil time plus IANA zone ID, resolved to instants per occurrence |

## Anti-patterns

- Using `SystemTime` to measure durations, or `unwrap()` on `duration_since`.
- Serializing `Instant` or computing differences between `Instant` values from different processes.
- Storing local timestamps without an offset or zone, then comparing them across regions.
- Storing a fixed UTC offset for a zone that observes DST.
- Adding `Duration::from_secs(86_400)` to mean "tomorrow" in local time.
- Calling `Utc::now()`, `SystemTime::now()`, or `Instant::now()` inside business logic that tests need to control.
- `thread::sleep` or `tokio::time::sleep` in tests to wait for expiry.
- Formatting timestamps with ad hoc formats instead of RFC 3339 at API boundaries.

## Stop Rules

- Stop and ask before changing the stored timestamp format, column type, or time zone semantics of persisted data; that needs a migration plan.
- If a requirement depends on leap seconds, historical zone changes, or calendar systems other than the proleptic Gregorian calendar, confirm the expected behaviour explicitly.
- If the project pins `jiff` 0.2, use its 0.2 type names (`Zoned`) or plan the upgrade before copying 1.x snippets.

## Verification Checklist

- [ ] Durations and timeouts use a monotonic clock
- [ ] Persisted and exchanged timestamps are wall-clock values in UTC or with an explicit offset
- [ ] API timestamps are RFC 3339 with `Z` or an offset
- [ ] Local-time conversions handle gaps and folds with a documented policy
- [ ] Calendar arithmetic uses calendar-aware operations where days are not fixed 24-hour spans
- [ ] Time-dependent logic receives a clock; tests use fixed or advanced clocks, not sleeps
- [ ] Tests cover expiry boundaries, midnight/month-end, and at least one DST transition if local time is involved
- [ ] `cargo test` passes

## References

- [references/clocks-and-testing.md](references/clocks-and-testing.md): monotonic vs wall clocks, clock injection, fake clocks, and deterministic async time tests.
- [references/timezones-and-dst.md](references/timezones-and-dst.md): UTC storage, RFC 3339, IANA zones, DST gaps and folds, and calendar arithmetic.
