# Aurevia Hotels & Resorts

A customer-focused hotel website with a separate staff operations desk. PostgreSQL owns the business transactions, NestJS/TypeScript validates and authorizes the API, and React/TypeScript/Vite provides the guest and staff interfaces. Start with [running the website](frontend/README.md) and [customer portal design](docs/customer-portal.md).

For the backend, start with [setup and usage](backend/README.md), [verification evidence](docs/backend-verification.md), and [OpenAPI](docs/openapi.json). The current schema contains 47 tables, 45 functions available to hotel_app, four hotel_auth functions, and twelve hotel_portal functions.

Start with [business rules](docs/business-rules.md), the [ER model](docs/erd.md), and the [transaction design](docs/transactions.md). See [test results](docs/test-results.md) for actual execution evidence.

Corporate representatives now activate staff-approved invitations and use the regular customer sign-in. See [corporate access](docs/corporate-access.md) and [cloud deployment](docs/deployment.md).

## Requirements

- PostgreSQL **17**, with the bundled `btree_gist` extension; verified on 17.11.
- `psql`, `createdb`, and Python 3.10+ on PATH. Python scripts use only the standard library.
- A database owner/setup account allowed to install the extension and create the NOLOGIN roles `hotel_app`, `hotel_auth`, and `hotel_portal`. An administrator may pre-create those roles if CREATE ROLE is unavailable.

Database-only setup and tests need no Node packages. The backend additionally needs Node.js 22.12+ and npm; see its setup guide. No cloud account or payment gateway is required.

## Create a demo database

Use your existing local PostgreSQL server. Never point setup or tests at a real hotel database. The scripts do not drop databases.

```sh
export PGHOST=localhost
export PGPORT=5432
export PGUSER=your_local_postgres_user
createdb hotel_demo
export PGDATABASE=hotel_demo
python3 scripts/migrate.py
psql -X -v ON_ERROR_STOP=1 -f database/seeds/001_demo.sql
```

If your server uses a Unix socket, set `PGHOST` to its socket directory. Authentication follows your PostgreSQL configuration; no passwords are committed. The example names, addresses, and email addresses are fictional. The seed script is for a fresh database and is **not** a rerunnable upsert.

`migrate.py` applies all outstanding migrations in one transaction under an advisory lock, records SHA-256 checksums, skips unchanged migrations, and rejects edits to recorded migrations. After the project starts being shared, make new numbered migrations instead of editing existing ones.

## Run a demonstration

```sh
psql -X -v ON_ERROR_STOP=1 -f database/demo.sql
```

The demonstration runs as `hotel_app`, books a stay, records a deposit, cancels, refunds the remaining credit, invoices the cancellation fee, and closes the account. It ends with ROLLBACK so it can be repeated. Dates are relative to the execution date.

## Run the tests

Create another **fresh** database with a name ending in `_test`:

```sh
createdb hotel_test
export PGDATABASE=hotel_test
python3 scripts/migrate.py
psql -X -v ON_ERROR_STOP=1 -f database/seeds/001_demo.sql
python3 database/tests/run_tests.py
```

Tests intentionally modify their disposable database. Use a newly created, migrated, and seeded test database for a new full run. They refuse a database name without the `_test` suffix. They need an owner connection because they use `SET ROLE hotel_app` for application operations and owner-only reads/fixtures for assertions. Do not run them against the demo database or business data.

The tests launch independent `psql` processes for concurrency checks and verify both blocking and outcomes. The report is written to `docs/test-results.json`. A historical owner-only fixture exercises checkout and event completion without adding a production test-clock bypass.

## Structure

| Path | Purpose |
|---|---|
| `database/migrations/001_schema.sql` | Entities, keys, checks, temporal exclusions, indexes |
| `database/migrations/002_operations.sql` | Transaction operations, ledgers, balances, idempotency |
| `database/migrations/003_integrity_and_access.sql` | Cross-table guards, deferred subtype check, application privileges |
| `database/migrations/004_catalog_operations.sql` | Authorized catalog, customer, guest, product, and inventory configuration |
| `database/migrations/005_auth.sql` | Revocable hashed sessions and isolated authentication privileges |
| `database/migrations/006_read_api.sql` | Authorized JSON read models and reports |
| `database/migrations/007_resource_scope.sql` | URL/entity hotel consistency checks |
| `database/migrations/008_allocation_calendar.sql` | Bounded room/event/maintenance calendar |
| `database/migrations/009_customer_portal.sql` | Guest identities, sessions, owned bookings, and transactional self-service |
| `database/migrations/010_verified_corporate_access.sql` | Administrator-verified company access, invitations, suspension, and audit history |
| `database/migrations/20260927112944_harden_private_helpers.sql` | Fixed internal search paths, private index extension, owner-only migration ledger |
| `frontend/` | Customer website and role-aware staff desk |
| `backend/` | NestJS API, provisioning CLI, HTTP tests, dependency lockfile |
| `docs/openapi.json` | Exported HTTP contract for frontend integration |
| `database/seeds/001_demo.sql` | Two fictional hotels, staff roles, rooms, packages, products |
| `database/tests/run_tests.py` | Functional, rejection, rollback, permission, and concurrency tests |
| `database/demo.sql` | Repeatable DBMS viva/demo script |
| `database/reporting.sql` | Owner/reporting queries with explicit definitions |
| `docs/data-dictionary.md` | Columns and constraints exported from the actual database |
| `docs/function-reference.md` | Actual public operation signatures |
| `docs/erd.md` | Corrected conceptual ER model, split into modules |
| `docs/schema-relationships.mmd` | All implemented foreign-key relationships |
| `docs/design-review.md` | Changes from the original 37-table draft and normalization analysis |
| `docs/transactions.md` | ACID, locks, retry behavior, permissions, and backend integration contract |

## Operational boundaries

This is a tested academic database implementation, not a production hotel deployment. Payments are manually recorded successful receipts/refunds; no gateway is contacted. Tax rates are demo configuration, not a jurisdiction-specific tax implementation. Hotel/staff/account provisioning is owner-controlled setup; the backend handles password hashing, revocable login sessions, and the trusted staff identity passed to database functions. Runtime service credentials cannot read domain tables directly. Provision staff accounts with the owner-only CLI.

One folio belongs to one customer, hotel, and currency. It can combine several stays and events. No cross-hotel or cross-currency invoices, waitlists, partial product returns, early checkout repricing, or post-invoice credit notes are implemented in v1. These boundaries are explicit in the business rules.
