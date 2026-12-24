# Enum State Machines

## Separate shared data from state data

Fields that exist in every state belong outside the enum; fields that exist only in some states belong inside those variants.

```rust
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Ticket {
    pub id: u64,
    pub title: String,
    pub status: TicketStatus,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TicketStatus {
    Open,
    Assigned { agent: String },
    Resolved { agent: String, resolution: String },
    Closed { resolution: String },
}
```

`id` and `title` are always present. `agent` exists only once assigned, and `resolution` only once resolved.

## Transition table

Write the allowed transitions down before coding, then implement exactly those:

| From | Event | To |
|---|---|---|
| Open | assign(agent) | Assigned |
| Assigned | resolve(text) | Resolved |
| Resolved | close | Closed |
| Open, Assigned | close | not allowed |
| Closed | any | not allowed |

```rust
#[derive(Debug, PartialEq, Eq)]
pub enum TicketStatus {
    Open,
    Assigned { agent: String },
    Resolved { agent: String, resolution: String },
    Closed { resolution: String },
}

impl TicketStatus {
    pub fn assign(self, agent: String) -> Result<TicketStatus, TicketStatus> {
        match self {
            TicketStatus::Open => Ok(TicketStatus::Assigned { agent }),
            other => Err(other),
        }
    }

    pub fn resolve(self, resolution: String) -> Result<TicketStatus, TicketStatus> {
        match self {
            TicketStatus::Assigned { agent } => Ok(TicketStatus::Resolved { agent, resolution }),
            other => Err(other),
        }
    }

    pub fn close(self) -> Result<TicketStatus, TicketStatus> {
        match self {
            TicketStatus::Resolved { resolution, .. } => Ok(TicketStatus::Closed { resolution }),
            other => Err(other),
        }
    }
}
```

Returning the unchanged state in `Err` lets the caller keep using it, which is convenient when transitions consume `self`.

## Borrowing instead of consuming

If callers hold the state behind a shared reference or need to inspect it after a failed transition, a method can take `&mut self` and swap states, or compute the next state from `&self` and return it.

```rust
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Light {
    Red,
    Green,
    Yellow,
}

impl Light {
    pub fn next(&self) -> Light {
        match self {
            Light::Red => Light::Green,
            Light::Green => Light::Yellow,
            Light::Yellow => Light::Red,
        }
    }
}
```

## Validating persisted state

Databases usually store a status column plus nullable columns. Convert the raw row into the enum once, at the boundary, and reject inconsistent combinations.

```rust
#[derive(Debug, PartialEq, Eq)]
pub enum Payment {
    Pending,
    Captured { capture_id: String },
    Refunded { capture_id: String, refund_id: String },
}

#[derive(Debug, PartialEq, Eq)]
pub struct PaymentRow {
    pub status: String,
    pub capture_id: Option<String>,
    pub refund_id: Option<String>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum LoadError {
    UnknownStatus(String),
    MissingField(&'static str),
}

impl TryFrom<PaymentRow> for Payment {
    type Error = LoadError;

    fn try_from(row: PaymentRow) -> Result<Self, Self::Error> {
        match row.status.as_str() {
            "pending" => Ok(Payment::Pending),
            "captured" => row
                .capture_id
                .map(|capture_id| Payment::Captured { capture_id })
                .ok_or(LoadError::MissingField("capture_id")),
            "refunded" => {
                let capture_id = row.capture_id.ok_or(LoadError::MissingField("capture_id"))?;
                let refund_id = row.refund_id.ok_or(LoadError::MissingField("refund_id"))?;
                Ok(Payment::Refunded { capture_id, refund_id })
            }
            other => Err(LoadError::UnknownStatus(other.to_string())),
        }
    }
}
```

After loading, the rest of the code works with `Payment` and never re-checks column consistency.

## Exhaustiveness as a safety net

When a new variant is added, every `match` without a catch-all fails to compile with `E0004` (non-exhaustive patterns). That is the main advantage over string statuses. Keep catch-alls out of transition and rendering code.
