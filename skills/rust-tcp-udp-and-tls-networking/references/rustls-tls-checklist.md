# Safe `rustls` TLS Configuration Checklist

## Client Configuration Rules

1. **Load trusted root certificates explicitly:**
   - Use `rustls-native-certs` (OS trust store, respects corporate/system CAs) or `webpki-roots` (bundled Mozilla roots for static binaries).
2. **Pass the verified `ServerName` (SNI + hostname check):**
   - `ServerName::try_from(host.to_owned())?` ensures both SNI extension and certificate SAN verification match the target host.
3. **Never ship a no-op `ServerCertVerifier`:**
   - For local integration tests, generate an ephemeral self-signed CA (e.g. `rcgen`) and add **only that test CA** to the test client's `RootCertStore`.
4. **Set ALPN protocols explicitly** when negotiating HTTP/2 or custom protocols (`config.alpn_protocols = vec![b"h2".to_vec(), b"http/1.1".to_vec()]`).

## Server Configuration Rules

- Load full certificate chains (leaf + intermediates) and private keys at startup; fail fast if unreadable or mismatched.
- Prefer `rustls` default modern cipher suites and TLS 1.2/1.3—do not downgrade protocol versions unless an explicit legacy requirement exists and is documented.
- Wrap TLS handshakes in a timeout so slowloris peers cannot exhaust file descriptors.
