# Catalog of Blocking Hazards in Async Rust

| Hazard Inside `async fn` | Symptom | Remedy |
| --- | --- | --- |
| `std::thread::sleep` | Worker frozen for entire sleep duration | `tokio::time::sleep(...).await` |
| `std::fs::*` / `std::io::stdin/stdout` | Worker stalls on slow disk/NFS/pipe | `tokio::fs` or batch in `tokio::task::spawn_blocking` |
| Sync HTTP/DB clients (`reqwest::blocking`, `rusqlite`, `diesel`) | Worker stalls on network/DB latency | Native async client or bounded `spawn_blocking` pool |
| `std::net::ToSocketAddrs` | Blocking DNS lookup stalls worker | `tokio::net::lookup_host` |
| Heavy CPU (Argon2, bcrypt, zstd/gzip, regex on huge input, image encoding) | Tail latency spikes across unrelated requests | Dedicated `rayon` pool + `oneshot` (or bounded `spawn_blocking`) |
| Contended `std::sync::Mutex` or `std::sync::mpsc::Receiver::recv` | Worker blocks OS thread waiting for lock/message | Keep `std::sync::Mutex` microsecond-short; replace sync channels with `tokio::sync` |
| `Handle::block_on` / `futures::executor::block_on` | Panic or severe worker starvation | Stay async end-to-end or call from a non-Tokio thread |
