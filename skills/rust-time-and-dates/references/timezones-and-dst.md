# Time Zones, DST, and RFC 3339

## Three different concepts

| Concept | Example | Model with |
|---|---|---|
| Instant (point on the timeline) | `2026-12-24T20:01:00Z` | UTC timestamp (`jiff::Timestamp`, `chrono::DateTime<Utc>`, `SystemTime`) |
| Civil datetime (calendar + clock, no zone) | `2026-12-24 20:01:00` | `jiff::civil::DateTime`, `chrono::NaiveDateTime` |
| Zoned datetime (instant + zone rules) | `2026-12-24 20:01:00 Europe/London` | `jiff::ZonedDateTime`, `chrono::DateTime<Tz>` with `chrono-tz` |

A civil datetime alone does not identify an instant. Converting it to an instant requires a time zone, and the conversion can be ambiguous.

## Store UTC, display local

- Persist instants in UTC (for example `timestamptz` in PostgreSQL or RFC 3339 strings with `Z`).
- Convert to the user's zone at the presentation edge.
- For recurring local schedules, store the civil time and the IANA zone ID, and compute each occurrence's instant separately, because the UTC offset changes with DST.

## RFC 3339 at boundaries

Accept and emit timestamps with an explicit offset. Normalize to UTC internally.

```rust
use chrono::{DateTime, Utc};

pub fn parse_api_time(input: &str) -> Result<DateTime<Utc>, chrono::ParseError> {
    DateTime::parse_from_rfc3339(input).map(|dt| dt.with_timezone(&Utc))
}
```

```rust
use jiff::Timestamp;

pub fn parse_instant(input: &str) -> Result<Timestamp, jiff::Error> {
    input.parse()
}
```

`jiff::Timestamp` displays as RFC 3339 with `Z`. A `ZonedDateTime` displays with its offset and bracketed zone, for example `2024-08-10T23:14:00-04:00[America/New_York]`; use `.timestamp().to_string()` when the API expects a plain RFC 3339 instant.

Avoid time zone abbreviations such as `CST` in stored or exchanged data; they are ambiguous. Prefer IANA identifiers.

## DST gaps and folds

- **Gap:** clocks jump forward, so some local times never occur (for example 02:30 on 2024-03-10 in New York).
- **Fold:** clocks jump back, so some local times occur twice (for example 01:30 on 2024-11-03 in New York).

`jiff` applies the "compatible" strategy by default: later in a gap, earlier in a fold. For explicit control, inspect the ambiguous result:

```rust
use jiff::{civil::date, tz};

let tz = tz::TimeZone::get("America/New_York")?;
let ambiguous = tz.to_ambiguous_zoned_datetime(date(2024, 11, 3).at(1, 30, 0, 0));
let earlier = ambiguous.clone().compatible()?;
let rejected = ambiguous.unambiguous();
assert!(rejected.is_err()); // ambiguous fold is rejected by unambiguous()
println!("{earlier}");
```

`chrono` returns a three-way result from `TimeZone::from_local_datetime`:

```rust
use chrono::{LocalResult, NaiveDate, TimeZone, Utc};

let local = NaiveDate::from_ymd_opt(2026, 6, 1).unwrap().and_hms_opt(12, 0, 0).unwrap();
let utc = match Utc.from_local_datetime(&local) {
    LocalResult::Single(dt) => dt,
    LocalResult::Ambiguous(earliest, _) => earliest,
    LocalResult::None => unreachable!("UTC has no gaps"),
};
println!("{utc}");
```

Choose the policy per use case: billing cut-offs and legal deadlines often need the stricter "reject ambiguous input and ask" behaviour, while display code can accept the default.

## Calendar arithmetic

- Adding 24 hours to a zoned datetime is not the same as adding one calendar day across a DST change.
- Adding one month to 31 January has no single obvious answer; libraries define a rule (for example clamping to the last day of the month). Confirm it matches the domain.
- Use the library's calendar-aware addition (`checked_add` with spans or months) for "same time tomorrow" or "next month" semantics, and fixed durations for elapsed time.

```rust
use jiff::{civil::date, ToSpan};

let start = date(2024, 3, 9).at(12, 0, 0, 0).in_tz("America/New_York")?;
let next_day = start.checked_add(1.day())?;      // same clock time next day
let plus_24h = start.checked_add(24.hours())?;   // 24 elapsed hours
assert_ne!(next_day.datetime(), plus_24h.datetime());
```

## jiff version note

jiff 1.0 renamed `Zoned` to `ZonedDateTime` (and related ambiguous types likewise). Check the crate version in `Cargo.lock` before applying snippets.
