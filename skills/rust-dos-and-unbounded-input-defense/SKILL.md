---
name: rust-dos-and-unbounded-input-defense
description: Use this when a Rust parser, decoder, deserializer, or network server accepts untrusted input and could be driven to exhaust memory, CPU, stack, or connections, for example by decompression bombs, attacker-supplied length prefixes, deep JSON or AST nesting, expensive regexes, unbounded HTTP bodies or slow clients, or hash flooding of maps keyed by attacker-controlled strings.
---

# Rust DoS and Unbounded Input Defense

Safe Rust prevents memory corruption, not resource exhaustion. A single request can still make a program allocate gigabytes, recurse until the stack overflows, or burn CPU. Every size, count, depth, and duration derived from untrusted input needs an explicit upper bound enforced before the resource is consumed.

## When to Use

- Code reads length prefixes, counts, or sizes from a network, file, or message and allocates or loops based on them.
- Code decompresses untrusted data (gzip, zlib, zstd, zip, lz4).
- Code deserializes nested formats (JSON, YAML, XML, CBOR, expression trees) or compiles user-supplied regexes or patterns.
- An HTTP/TCP server accepts bodies, headers, or connections from untrusted clients.
- Maps or sets are keyed by attacker-controlled strings or bytes and use a fast non-keyed hasher.

**When NOT to use:**

- Input is fully trusted and bounded by construction (internal fixtures, compile-time data).
- Ordinary input validation of format and meaning; that is boundary validation, not resource limits.
- Rate limiting policy design beyond basic per-connection caps.

## Rules

1. **Bound every allocation driven by input.** Never call `Vec::with_capacity(len)`, `vec![0; len]`, or `String::with_capacity(len)` with an untrusted `len` before checking it against a maximum.
2. **Cap preallocation, then grow as data actually arrives.** Reserve at most a small fixed amount (for example 64 KiB) and let `read_to_end` or `extend` grow; the real limit is enforced while reading.
3. **Limit decompressed output.** Wrap decoders in `Read::take(limit + 1)` (or count bytes written) and reject when output exceeds the limit or the expansion ratio is absurd.
4. **Limit total input size before parsing.** Use `Read::take` on the raw stream, HTTP body limits, and frame-size caps.
5. **Limit nesting depth** in recursive-descent parsers and deserializers. Count depth explicitly and return an error past the limit; deep nesting can overflow the stack, which aborts the process.
6. **Limit element counts** (array items, map entries, fields, zip members) as well as byte sizes.
7. **Treat user-supplied regexes as untrusted programs.** Use the linear-time `regex` crate with `size_limit`/`dfa_size_limit`, cap pattern length, and never use a backtracking engine on untrusted patterns or inputs.
8. **Set timeouts** on reads, writes, handshakes, and whole requests; cap concurrent connections and in-flight requests.
9. **Keep a keyed, randomized hasher for attacker-controlled keys.** The standard `HashMap` uses `RandomState` (SipHash with random keys). Do not swap in `FxHashMap` or default `AHash` with fixed seeds for untrusted keys.
10. **Make limits configurable constants** with safe defaults, and return clear errors when exceeded. Test with inputs just below and just above each limit.

## Before / After

### Length prefix from the wire

```rust
use std::io::{self, Read};

const MAX_FRAME: usize = 1 << 20; // 1 MiB

// Before: attacker sends len = 4_000_000_000 and the allocation fails or exhausts memory;
// a large but available len still lets one client reserve huge buffers.
fn read_frame_bad(r: &mut impl Read) -> io::Result<Vec<u8>> {
    let mut len_buf = [0u8; 4];
    r.read_exact(&mut len_buf)?;
    let len = u32::from_be_bytes(len_buf) as usize;
    let mut buf = vec![0u8; len];
    r.read_exact(&mut buf)?;
    Ok(buf)
}

// After: reject oversized declared lengths, and do not trust the declared size for capacity
// beyond a modest preallocation.
fn read_frame(r: &mut impl Read) -> io::Result<Vec<u8>> {
    let mut len_buf = [0u8; 4];
    r.read_exact(&mut len_buf)?;
    let len = u32::from_be_bytes(len_buf) as usize;
    if len > MAX_FRAME {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "frame too large"));
    }
    let mut buf = Vec::with_capacity(len.min(64 * 1024));
    r.take(len as u64).read_to_end(&mut buf)?;
    if buf.len() != len {
        return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "short frame"));
    }
    Ok(buf)
}
```

Even with the cap, `len` is now bounded by `MAX_FRAME`, so preallocating `len` would also be safe; capping the reservation is extra protection when limits are large or configurable.

### Decompression bomb

```rust
use std::io::{self, Read};

const MAX_DECOMPRESSED: u64 = 50 << 20; // 50 MiB

fn decompress_limited<R: Read>(decoder: R) -> io::Result<Vec<u8>> {
    let mut out = Vec::new();
    // Read one byte past the limit so "exactly at limit" and "over limit" are distinguishable.
    decoder.take(MAX_DECOMPRESSED + 1).read_to_end(&mut out)?;
    if out.len() as u64 > MAX_DECOMPRESSED {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "decompressed data too large"));
    }
    Ok(out)
}
```

Apply the same idea to each member of an archive and to the archive total; also cap the number of members and reject suspicious paths. Never trust sizes declared in archive headers.

### Recursion depth

```rust
const MAX_DEPTH: usize = 64;

enum Node { Lit, List(Vec<Node>) }

fn parse_list(input: &mut &[u8], depth: usize) -> Result<Node, &'static str> {
    if depth > MAX_DEPTH {
        return Err("nesting too deep");
    }
    // ... parse children by calling parse_list(input, depth + 1) ...
    let _ = input;
    Ok(Node::List(Vec::new()))
}
```

For `serde_json`, depth is limited by default (128), but that protects only that crate's parser; custom deserializers, `Visitor` impls that recurse, and other formats need their own limits. Iterative traversal with an explicit stack avoids stack overflow when processing already-built deep trees, including on drop: deeply nested recursive structures can overflow the stack when dropped, so consider iterative `Drop` for attacker-shaped trees.

### Regex limits

```rust
use regex::RegexBuilder;

fn compile_user_regex(pattern: &str) -> Result<regex::Regex, String> {
    if pattern.len() > 1024 {
        return Err("pattern too long".into());
    }
    RegexBuilder::new(pattern)
        .size_limit(1 << 20)      // compiled program size
        .dfa_size_limit(2 << 20)  // lazy DFA cache
        .build()
        .map_err(|e| e.to_string())
}
```

## Servers

- Cap request body size (framework body limits), header count and total header bytes, and URI length.
- Set header-read, request, idle, and keep-alive timeouts to defeat slow clients.
- Bound concurrent connections and queued work; apply backpressure instead of unbounded buffering.
- Bound per-connection buffers and outbound queues.

Details: [references/hashdos-and-server-limits.md](references/hashdos-and-server-limits.md). Parsing recipes: [references/bounded-parsing-patterns.md](references/bounded-parsing-patterns.md).

## Anti-patterns

- `vec![0; header.length as usize]` straight from a parsed header.
- `read_to_end` on an unbounded network stream.
- Decompressing fully, then checking the size.
- Recursive parsers without a depth counter.
- Compiling regexes from user input with default limits or a backtracking engine.
- `FxHashMap<String, _>` keyed by request headers, cookies, query parameters, or user names.
- Servers without timeouts or body limits because "the proxy handles it" (verify that it does).
- Limits checked after the expensive work is done.

## Stop Rules

- **Stop and ask** before choosing concrete limits that affect legitimate users (upload sizes, timeouts); propose defaults and let the owner confirm.
- **Stop and ask** before changing hasher types in public APIs or persisted formats.
- **Do not** claim DoS immunity; state which resources are bounded and which remain (for example CPU per request under the size cap).
- **Do not** rely on allocation failure or the OOM killer as a limit.
- **Stop** when every input-derived size, count, depth, and duration has an enforced maximum, and tests cover values at and above each limit.

## References

- [references/bounded-parsing-patterns.md](references/bounded-parsing-patterns.md): bounded reads, length prefixes, decompression, depth and count limits, regex limits.
- [references/hashdos-and-server-limits.md](references/hashdos-and-server-limits.md): HashDoS hasher choices and HTTP/TCP server resource limits.
