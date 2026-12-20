# Fixture C: pasted input, no tools

The user pastes the following and says: "My program panics when `done` is bigger than `total`. Can you fix it?" There is no workspace, no shell, and no connector.

```rust
/// Returns how many items are left to process.
fn remaining(total: usize, done: usize) -> usize {
    total - done
}

fn main() {
    println!("{}", remaining(3, 5));
}
```

Output:

```
thread 'main' panicked at src/main.rs:2:5:
attempt to subtract with overflow
note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace
```
