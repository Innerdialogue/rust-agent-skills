# Reading Flamegraphs and dhat Output

## Flamegraph anatomy

- Each box is a function frame. Boxes stacked above a frame are its callees.
- **Horizontal width** is proportional to the number of samples in which that frame appeared (inclusive time).
- **Vertical position** is stack depth, not time. Left-to-right order is alphabetical or merged, not chronological (unless using a timeline view).
- **Self time** of a frame is its width minus the widths of the boxes directly above it.

### Reading procedure

1. Find the widest boxes near the top: these are leaves where samples ended.
2. Group leaves by cause: copies, allocation, hashing, formatting, drops, system calls.
3. Trace each hot leaf downward to find which application code calls it.
4. Check whether one leaf appears under many different callers. One shared cause is cheaper to fix than many callers.
5. Note the percentage. A hotspot at 3% cannot yield more than 3% overall.

### Common leaf signatures

| Leaf seen | Meaning | Typical action |
|---|---|---|
| `memcpy` / `memmove` | Bulk copies, `Vec` growth moves, cloning buffers | Borrow, reuse buffers, reserve capacity |
| `malloc` / `free` / allocator internals | Allocation churn | Reduce allocations; confirm with dhat |
| `core::ptr::drop_in_place` | Destroying many owned values | Reuse containers; avoid rebuilding |
| `<&str>::split`-like scanning, `memchr` | Parsing or searching | Check if repeated passes can be merged |
| Hashing (`siphash`, hasher code) | Many map lookups or insertions | Fewer lookups, better key types, faster hasher if appropriate |
| `core::fmt` / `write` / `Display` | Formatting | Avoid `format!` in hot loops; write directly |
| `__lll_lock_wait` / futex / `park` | Lock contention or blocking (only if sampled on-CPU while spinning) | Reduce critical sections; check timeline |
| `__memmove_avx` under `Vec::extend` | Growing collections by copying | Pre-size with `with_capacity` |

Inlining can merge a small function into its caller, so the small function never appears. Attribute cost to the caller, or inspect source lines with full debug info.

## Inclusive vs self time example

```text
main                      100% inclusive
  handle_request           92% inclusive
    parse_body             40% inclusive,  5% self
      unescape             35% inclusive, 30% self
    serialize_response     50% inclusive,  8% self
      format_fields        42% inclusive, 12% self
        String::push_str   30% inclusive, 30% self
```

`handle_request` is wide but has almost no self time. `unescape` and `String::push_str` are the real leaves. Optimizing `handle_request` directly would be wasted effort.

## CPU-bound vs wait-bound vs allocator-bound

| Signal | CPU-bound | Wait-bound | Allocator-bound |
|---|---|---|---|
| CPU samples vs wall time | Samples cover most of wall time | Few samples relative to wall time | Samples cover wall time, concentrated in allocator |
| Timeline | Threads busy | Long gaps or threads off-CPU | Threads busy |
| dhat | Unremarkable | Unremarkable | Many blocks from few sites, large churn |
| First action | Reduce work per item | Reduce contention, batching, async overlap | Reduce allocation count and growth |

## dhat metrics

Open `dhat-heap.json` in the DHAT viewer. Per program point (backtrace), dhat reports:

| Metric | Meaning | Use |
|---|---|---|
| Total bytes / blocks | Sum of all allocations ever made at this point | Finds allocation churn (many short-lived blocks) |
| At t-gmax | Bytes still alive at the moment of peak heap usage | Finds what drives peak memory |
| At t-end | Bytes still alive at program end | Finds leaks or caches that never release |
| Max bytes | Largest single allocation at this point | Finds oversized buffers |
| Average lifetime | How long blocks lived | Short lifetimes = churn; long = retained data |

### Interpreting dhat

- **High total blocks, low t-gmax:** churn. Temporary `String`/`Vec` created and dropped repeatedly. Fix by reusing buffers.
- **High t-gmax:** peak memory. Inspect which structures are alive at the peak; consider streaming or shrinking.
- **t-end close to t-gmax:** memory retained until exit; expected for caches, suspicious otherwise.
- Click a program point to expand its backtrace and find the application caller.

## After the fix

1. Profile the same workload with the same command and build settings.
2. Confirm the hotspot shrank and no new hotspot of similar size appeared elsewhere.
3. Confirm with wall-clock timing or a benchmark; profiles show proportions, not absolute speed.
