# Keeping Secrets Out of Config Files and Logs

## Safe Secret Sources

- **Environment variables** (`MYAPP_DB_PASSWORD`) for containers and PaaS deployments.
- **Secret files** (`MYAPP_DB_PASSWORD_FILE=/run/secrets/db_password`) for Docker/Kubernetes/systemd; trim only trailing `\r\n` and check permissions if appropriate.
- **Never** require secrets in committed config files or CLI flags (which appear in `ps` and shell history).

## Redacting Secrets in Rust

- Either use the `secrecy` crate (`secrecy::SecretString` + `ExposeSecret`) or a minimal newtype wrapper with manual `Debug` (prints `[REDACTED]`) and no `Display` or `Serialize` impl.
- Write a unit test asserting `!format!("{config:?}").contains("super-secret-value")`.

## Error Message Hygiene

- When a secret fails validation (empty, malformed), report only the variable/field name:
  - **Good:** `MYAPP_API_TOKEN is required and must be non-empty`
  - **Bad:** `MYAPP_API_TOKEN 'sk_live_...' has invalid length`
