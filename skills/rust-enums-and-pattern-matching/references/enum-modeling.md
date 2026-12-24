# Enum Modelling

## Make invalid states unrepresentable

```rust
// Before: status and payload can disagree.
struct ResponseFlags {
    ok: bool,
    body: Option<String>,
    error_code: Option<u16>,
}

// After: each variant holds exactly what it needs.
enum Response {
    Ok { body: String },
    Err { code: u16, message: String },
}
```

## Commands and messages

```rust
enum Command {
    Connect { host: String, port: u16 },
    Send(Vec<u8>),
    Ping,
    Disconnect,
}

fn handle(cmd: Command) {
    match cmd {
        Command::Connect { host, port } => println!("connect {host}:{port}"),
        Command::Send(bytes) => println!("send {} bytes", bytes.len()),
        Command::Ping => println!("ping"),
        Command::Disconnect => println!("disconnect"),
    }
}
```

## Recursive enums

Recursive variants need indirection:

```rust
enum Expr {
    Num(i64),
    Add(Box<Expr>, Box<Expr>),
    Neg(Box<Expr>),
}

fn eval(e: &Expr) -> i64 {
    match e {
        Expr::Num(n) => *n,
        Expr::Add(a, b) => eval(a) + eval(b),
        Expr::Neg(a) => -eval(a),
    }
}
```

## Parsing into enums once

```rust
#[derive(Debug, PartialEq, Eq)]
enum Level { Debug, Info, Warn, Error }

impl std::str::FromStr for Level {
    type Err = String;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.to_ascii_lowercase().as_str() {
            "debug" => Ok(Level::Debug),
            "info" => Ok(Level::Info),
            "warn" => Ok(Level::Warn),
            "error" => Ok(Level::Error),
            other => Err(format!("unknown level {other}")),
        }
    }
}
```

After parsing, the rest of the code matches on `Level` instead of comparing strings.

## non_exhaustive

```rust
#[non_exhaustive]
pub enum ApiVersion { V1, V2 }
```

- Downstream crates must use a wildcard when matching.
- Downstream crates cannot construct non-exhaustive struct variants with struct literal syntax.
- Adding a variant to a `#[non_exhaustive]` public enum is not a breaking change for downstream matches.

## Enums vs trait objects

| Need | Enum | Trait object |
|---|---|---|
| Closed set of variants | Yes | No |
| Exhaustive handling | Yes | No |
| Downstream extensions | No | Yes |
| Allocation | Not required | Usually boxed |
