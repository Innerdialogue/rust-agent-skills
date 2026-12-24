---
name: rust-state-machines-and-workflows
description: Model multi-step workflows, protocol states, and job lifecycles in Rust with explicit enums whose variants carry state-specific data, transitions implemented as methods that consume or check the current state, and exhaustive matching instead of boolean flags or loosely related Option fields. Use when structs have is_x flags plus optional fields that are only valid sometimes, when invalid transitions or partial updates slip through, when workflow state is persisted or driven by runtime events, or when a status string decides behaviour.
---

# Rust State Machines and Workflows

## Overview

A workflow such as an order, a job, an upload, or a protocol handshake has a finite set of states, and each state allows only certain operations and holds only certain data. When that is encoded as booleans plus optional fields, every combination is representable, including impossible ones, and every caller must remember which combinations are valid. An enum with one variant per state makes impossible combinations unrepresentable, and transition methods make the allowed moves explicit.

**Core principle:** represent workflow state as one enum, put state-specific data on the variant that owns it, and change state only through transition functions that reject invalid moves.

## When to Use

- Structs with fields like `is_paid: bool`, `is_shipped: bool`, `paid_at: Option<...>`, `tracking: Option<...>` that must agree with each other.
- Runtime checks such as "cannot ship before payment" scattered across handlers.
- Status stored as strings or integers in a database or message.
- Partial updates that leave an entity half-transitioned after an error.
- Protocol handling (handshakes, framing, streaming uploads) where the next valid message depends on the current state.

**When NOT to use:** when the state is known statically along a control-flow path and misuse should be a compile error (builders, connection handles), a typestate design may fit better; see the typestate skill. For one or two states with no data differences, a boolean is fine.

## Rules

1. **Use one enum for the lifecycle**, not several booleans. Each variant is exactly one state.
2. **Put state-specific data on the variant.** A tracking number belongs on `Shipped`, not as `Option<String>` on the whole struct.
3. **Keep data shared by all states** (IDs, creation time) in a wrapper struct beside the state enum.
4. **Implement transitions as methods** that take the current state and return the next state or a typed error. Prefer consuming `self` when the old state must not be reused.
5. **Match exhaustively on states.** Avoid `_` catch-alls so adding a state forces every transition and rendering site to be reviewed.
6. **Return errors for invalid transitions**; do not silently ignore them or leave the state unchanged without telling the caller.
7. **Apply transitions atomically.** Compute the next state first, then replace the stored state, so a failed transition never leaves partial changes.
8. **Validate persisted or received state on load.** Convert stored status plus columns into the enum with `TryFrom`, rejecting inconsistent rows.
9. **Make terminal states explicit** and reject transitions out of them.

## Before: flags and optional fields

```rust
pub struct Order {
    pub id: u64,
    pub is_paid: bool,
    pub is_shipped: bool,
    pub is_cancelled: bool,
    pub tracking: Option<String>,
}

// is_shipped && is_cancelled, or is_shipped && tracking.is_none(), are all representable.
```

## After: enum with state-specific data

```rust
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum OrderState {
    Draft,
    Paid { payment_ref: String },
    Shipped { payment_ref: String, tracking: String },
    Cancelled { reason: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Order {
    pub id: u64,
    pub state: OrderState,
}

#[derive(Debug, PartialEq, Eq)]
pub enum TransitionError {
    InvalidTransition { from: &'static str, action: &'static str },
    EmptyTracking,
}

impl OrderState {
    pub fn name(&self) -> &'static str {
        match self {
            OrderState::Draft => "draft",
            OrderState::Paid { .. } => "paid",
            OrderState::Shipped { .. } => "shipped",
            OrderState::Cancelled { .. } => "cancelled",
        }
    }

    pub fn pay(self, payment_ref: String) -> Result<OrderState, TransitionError> {
        match self {
            OrderState::Draft => Ok(OrderState::Paid { payment_ref }),
            other => Err(TransitionError::InvalidTransition { from: other.name(), action: "pay" }),
        }
    }

    pub fn ship(self, tracking: String) -> Result<OrderState, TransitionError> {
        if tracking.is_empty() {
            return Err(TransitionError::EmptyTracking);
        }
        match self {
            OrderState::Paid { payment_ref } => Ok(OrderState::Shipped { payment_ref, tracking }),
            other => Err(TransitionError::InvalidTransition { from: other.name(), action: "ship" }),
        }
    }

    pub fn cancel(self, reason: String) -> Result<OrderState, TransitionError> {
        match self {
            OrderState::Draft | OrderState::Paid { .. } => Ok(OrderState::Cancelled { reason }),
            other => Err(TransitionError::InvalidTransition { from: other.name(), action: "cancel" }),
        }
    }
}
```

`Shipped` and `Cancelled` are terminal: no transition leaves them.

## Applying transitions atomically

When the state lives behind `&mut self`, take ownership of the old state with `std::mem::replace`, compute the result, and write back either the new state or the original one.

```rust
#[derive(Debug, PartialEq, Eq)]
pub enum Job {
    Queued,
    Running { attempt: u32 },
    Done,
}

impl Job {
    pub fn start(&mut self) -> Result<(), &'static str> {
        let current = std::mem::replace(self, Job::Queued);
        match current {
            Job::Queued => {
                *self = Job::Running { attempt: 1 };
                Ok(())
            }
            other => {
                *self = other; // restore unchanged state
                Err("job is not queued")
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn failed_transition_keeps_state() {
        let mut job = Job::Done;
        assert!(job.start().is_err());
        assert_eq!(job, Job::Done);
    }
}
```

If computing the transition can panic, the placeholder left by `mem::replace` would remain; keep transition logic panic-free or use a consuming API.

## Event-driven transitions

Protocol handlers often receive events. Model events as an enum too, and define the transition as a function of `(state, event)`.

```rust
#[derive(Debug, PartialEq, Eq)]
pub enum Upload {
    Waiting,
    Receiving { received: usize, expected: usize },
    Complete { bytes: usize },
}

#[derive(Debug)]
pub enum UploadEvent {
    Start { expected: usize },
    Chunk { len: usize },
    Abort,
}

impl Upload {
    pub fn apply(self, event: UploadEvent) -> Result<Upload, &'static str> {
        match (self, event) {
            (Upload::Waiting, UploadEvent::Start { expected }) => {
                Ok(Upload::Receiving { received: 0, expected })
            }
            (Upload::Receiving { received, expected }, UploadEvent::Chunk { len }) => {
                let received = received.checked_add(len).ok_or("size overflow")?;
                if received > expected {
                    return Err("received more than expected");
                }
                if received == expected {
                    Ok(Upload::Complete { bytes: received })
                } else {
                    Ok(Upload::Receiving { received, expected })
                }
            }
            (Upload::Receiving { .. }, UploadEvent::Abort) => Ok(Upload::Waiting),
            (_, _) => Err("event not allowed in current state"),
        }
    }
}
```

The final `(_, _)` arm is acceptable only because every allowed pair is listed above it; when adding states or events, review this arm explicitly. Listing disallowed pairs individually is safer for protocols where silently rejecting a new event would hide a bug.

More patterns, including persisted state and transition tables: [references/enum-state-machines.md](references/enum-state-machines.md) and [references/workflow-transitions.md](references/workflow-transitions.md).

## Enum vs typestate

| Question | Enum state machine | Typestate |
|---|---|---|
| State loaded from a database, message, or user input? | Yes | Awkward |
| Mixed states stored in one collection? | Yes | Awkward |
| Invalid transition should fail to compile? | No, returns an error | Yes |
| Many states and events? | One enum, one transition function | Many types and impls |

## Anti-patterns

- Multiple boolean flags encoding one lifecycle.
- `Option` fields that are only meaningful in some states, with comments explaining when.
- Status stored as `String` and compared with string literals.
- Transition logic duplicated across handlers instead of one method.
- `_ =>` arms that swallow new states or events.
- Mutating several fields in sequence so an early return leaves a partial transition.
- Allowing transitions out of terminal states by omission.

## Stop Rules

- Stop and ask before changing persisted status values or the stored representation of workflow state; that requires a data migration.
- If external systems (queues, webhooks, other services) depend on the set of states, confirm compatibility before adding, removing, or renaming states.
- If transitions have side effects (payments, emails), confirm how retries and duplicate events are handled before changing transition code.

## Verification Checklist

- [ ] Lifecycle represented by one enum; state-specific data on variants
- [ ] Impossible flag/Option combinations cannot be constructed
- [ ] Every transition goes through a method that returns an error for invalid moves
- [ ] Failed transitions leave the previous state unchanged
- [ ] Terminal states reject further transitions
- [ ] Matches on state are exhaustive, and catch-all arms are reviewed when states change
- [ ] Persisted or received state is validated when converted into the enum
- [ ] Tests cover each allowed transition and representative invalid ones
- [ ] `cargo test` passes

## References

- [references/enum-state-machines.md](references/enum-state-machines.md): variant data, shared data wrappers, transition tables, and validating persisted state.
- [references/workflow-transitions.md](references/workflow-transitions.md): atomic updates, side effects, idempotent events, and testing transitions.
