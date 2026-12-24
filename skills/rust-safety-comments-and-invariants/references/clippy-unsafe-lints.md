# Clippy Lints for Unsafe Documentation

## The three lints

| Lint | Flags | Default level |
| --- | --- | --- |
| `clippy::missing_safety_doc` | Public `unsafe fn` without a `# Safety` section | warn |
| `clippy::undocumented_unsafe_blocks` | `unsafe` blocks and `unsafe impl`s without a `// SAFETY:` comment | allow |
| `clippy::multiple_unsafe_ops_per_block` | `unsafe` block containing more than one unsafe operation | allow |

Because two are allow-by-default, a clean `cargo clippy` run does **not** imply unsafe code is documented. Enable them explicitly.

## Enabling

Crate root:

```rust
#![warn(clippy::missing_safety_doc)]
#![warn(clippy::undocumented_unsafe_blocks)]
#![warn(clippy::multiple_unsafe_ops_per_block)]
```

Use `#![deny(...)]` once the crate is clean and you want regressions to fail the build.

Command line / CI:

```bash
cargo clippy --all-targets --all-features -- \
  -W clippy::missing_safety_doc \
  -W clippy::undocumented_unsafe_blocks \
  -W clippy::multiple_unsafe_ops_per_block
```

Workspace lint table (`Cargo.toml`, Cargo 1.74+):

```toml
[workspace.lints.clippy]
missing_safety_doc = "warn"
undocumented_unsafe_blocks = "warn"
multiple_unsafe_ops_per_block = "warn"
```

Each member opts in:

```toml
[lints]
workspace = true
```

## Configuration (`clippy.toml`)

```toml
# Also require `# Safety` on private unsafe fns.
check-private-items = true

# Accept block comments: /* SAFETY: ... */
accept-comment-above-statement = true
```

Check the clippy docs for your toolchain for the exact option names and defaults; they have evolved between releases.

## What counts as a comment

- The `// SAFETY:` comment must be directly associated with the block: immediately above it, or on the same line.
- Case matters for the conventional prefix; write `SAFETY:` in capitals followed by a colon.
- An `unsafe impl` follows the same rule.

## Handling `multiple_unsafe_ops_per_block`

Split the block so each unsafe operation is isolated:

```rust
// Before
unsafe {
    let x = *ptr;
    std::ptr::copy_nonoverlapping(src, dst, n);
}

// After
// SAFETY: [why `ptr` is valid for reads]
let x = unsafe { *ptr };
// SAFETY: [why `src`/`dst` are valid for `n` elements and do not overlap]
unsafe { std::ptr::copy_nonoverlapping(src, dst, n) };
```

If a compound expression genuinely needs several operations together (e.g. inside a macro expansion), document why and allow locally:

```rust
#[allow(clippy::multiple_unsafe_ops_per_block)]
// SAFETY: [justification covering every operation in this block]
unsafe { /* ... */ }
```

## Justified exceptions

- Generated code (bindgen output): exclude via generator settings or `#[allow]` on the generated module, and document that the module is generated.
- Macros that expand to unsafe blocks: put the `// SAFETY:` comment at the macro invocation or inside the macro definition, whichever the lint sees; verify after expansion.

Never silence these lints crate-wide to make CI green.

## Limits

These lints check **presence and granularity** of comments, not correctness. A `// SAFETY:` comment can be present and wrong. Pair them with soundness review (`rust-unsafe-soundness-audit`) and Miri (`rust-miri-ub-checking`).
