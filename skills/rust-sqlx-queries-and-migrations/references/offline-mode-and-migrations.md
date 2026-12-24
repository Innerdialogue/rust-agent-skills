# Offline `.sqlx` Mode & Zero-Downtime Migrations Reference

## 1. Compile-Time Offline Mode Workflow

SQLx's `query!` and `query_as!` macros verify SQL syntax, column names, nullability, and Rust types at compile time.

1. Run migrations against your local dev database:
   ```sh
   sqlx database create
   sqlx migrate run
   ```
2. Generate offline query metadata (workspace-wide):
   ```sh
   cargo sqlx prepare --workspace -- --all-targets
   ```
3. Commit the generated `.sqlx/` directory to git.
4. In CI and Docker builds (no live DB required), enforce offline verification:
   ```sh
   SQLX_OFFLINE=true cargo check --all-targets
   ```
5. Add a CI drift check (when a test DB is available) to catch stale `.sqlx/` files:
   ```sh
   cargo sqlx prepare --check --workspace -- --all-targets
   ```

---

## 2. Forward-Only Expand-Contract Migrations

Rolling deploys run **old code and new code simultaneously** against the same database schema. Never break the currently running release.

### Pattern: Renaming or Changing a Column

| Phase | Database Migration | Application Code |
|---|---|---|
| **1. Expand** | Add new nullable column `full_name TEXT` (no lock, instant metadata change) | Deploy code that writes to **both** `name` and `full_name`, reads `COALESCE(full_name, name)` |
| **2. Backfill** | Batched background job copies `name -> full_name` in chunks (e.g., 5,000 rows/tx) | No change |
| **3. Verify & Constrain** | Add `CHECK (full_name IS NOT NULL) NOT VALID`, then `VALIDATE CONSTRAINT` (avoids long `ACCESS EXCLUSIVE` lock) | Deploy code reading/writing only `full_name` |
| **4. Contract** | Drop old column `name` in a later release once no running replica references it | Old column removed from structs/queries |

### PostgreSQL Live-Table Lock Hazards

- **`CREATE INDEX`:** blocks writes. Always use `CREATE INDEX CONCURRENTLY` (note: add `-- no-transaction` at the top of the SQLx migration file because `CONCURRENTLY` cannot run inside a transaction block).
- **`ALTER TABLE ... ADD COLUMN ... NOT NULL DEFAULT ...`:** fast in PostgreSQL 11+ when the default is a non-volatile constant, but volatile defaults (`random()`, `uuid_generate_v4()`) rewrite the entire table under an `ACCESS EXCLUSIVE` lock.
- **`ALTER TABLE ... ADD CONSTRAINT ... NOT NULL`:** use `NOT VALID` + `VALIDATE CONSTRAINT` to avoid blocking reads/writes while scanning large tables.
- **Startup migrations:** running `sqlx::migrate!("./migrations").run(&pool).await?` on every replica boot can race under autoscaling; prefer a dedicated release/init job or acquire a Postgres advisory lock before running migrations.
