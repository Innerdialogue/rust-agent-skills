# Workflow Transitions

## Atomic updates

A transition should either fully happen or not happen at all. Compute the next state in a local variable, perform validation before mutating, then assign once.

Before (partial update on error):

```rust
pub struct Subscription {
    pub active: bool,
    pub plan: Option<String>,
    pub cancelled_reason: Option<String>,
}

pub fn cancel(sub: &mut Subscription, reason: &str) -> Result<(), &'static str> {
    sub.active = false; // mutated before validation
    if reason.is_empty() {
        return Err("reason required"); // active is now false, but nothing recorded why
    }
    sub.cancelled_reason = Some(reason.to_string());
    sub.plan = None;
    Ok(())
}
```

After:

```rust
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Subscription {
    Active { plan: String },
    Cancelled { previous_plan: String, reason: String },
}

pub fn cancel(sub: &mut Subscription, reason: &str) -> Result<(), &'static str> {
    if reason.is_empty() {
        return Err("reason required");
    }
    let previous_plan = match sub {
        Subscription::Active { plan } => plan.clone(),
        Subscription::Cancelled { .. } => return Err("already cancelled"),
    };
    *sub = Subscription::Cancelled { previous_plan, reason: reason.to_string() };
    Ok(())
}
```

All validation happens before the single assignment.

## Transitions with side effects

Workflows often trigger payments, emails, or messages. Keep the decision (is this transition allowed?) separate from the side effect, and perform side effects only after the state change is committed.

Recommended order for persisted workflows:

1. Load the current state.
2. Compute the next state; reject invalid transitions.
3. Persist the new state (with a concurrency check, see the database transactions skill).
4. Perform side effects, ideally through an outbox or retryable job so a crash after step 3 does not lose them.

## Duplicate and out-of-order events

Messages can be delivered more than once or late. Decide for each event whether a repeat is:

- **Idempotent:** applying it again in the target state is a no-op success.
- **Rejected:** applying it again is an error the sender should know about.

```rust
#[derive(Debug, PartialEq, Eq)]
pub enum Invoice {
    Draft,
    Sent,
    Paid,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Outcome {
    Changed,
    AlreadyApplied,
}

pub fn mark_paid(invoice: &mut Invoice) -> Result<Outcome, &'static str> {
    match invoice {
        Invoice::Sent => {
            *invoice = Invoice::Paid;
            Ok(Outcome::Changed)
        }
        Invoice::Paid => Ok(Outcome::AlreadyApplied),
        Invoice::Draft => Err("cannot pay a draft invoice"),
    }
}
```

## Testing transitions

Test the transition function as a table: every allowed `(state, action)` pair and representative disallowed pairs, including all terminal states.

```rust
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Door {
    Locked,
    Closed,
    Open,
}

pub fn open(door: Door) -> Result<Door, Door> {
    match door {
        Door::Closed => Ok(Door::Open),
        other => Err(other),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn open_only_from_closed() {
        assert_eq!(open(Door::Closed), Ok(Door::Open));
        assert_eq!(open(Door::Locked), Err(Door::Locked));
        assert_eq!(open(Door::Open), Err(Door::Open));
    }
}
```

Also test that failed transitions leave stored state unchanged, and that loading persisted rows with inconsistent columns fails.
