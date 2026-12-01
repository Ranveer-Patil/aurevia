# Backend verification — Aurevia Operations v0.1.0

The staff backend milestone is implemented and verified against real PostgreSQL and real HTTP requests. It includes 26 mutation operations, 14 read operations, three authentication operations, and two health checks. The OpenAPI contract contains 45 operations across 41 paths. UI implementation and production deployment remain separate work.

## Executed checks

| Suite | Result | Evidence |
|---|---|---|
| Original database regression | 97 passed, 0 failed, including five two-session concurrency checks | [JSON results](test-results.json), [readable report](test-results.md) |
| Validation and API-contract tests | 8 passed, 0 failed | `backend/test/validation.test.cjs`; rerun with `npm test` |
| Real HTTP workflows | 27 subtests passed, 0 failed | [TAP output](backend-e2e.tap) |
| Runtime privileges and session lifecycle | 11 checks passed | [JSON results](backend-boundary-tests.json) |
| TypeScript compilation | Passed | `npm run build`, also included in `npm test` |
| Migration rerun | Passed, recorded checksums verified | Reran `scripts/migrate.py` on the fully migrated regression database |
| Schema/contract generation | Passed | [schema metadata](schema-metadata.json), [OpenAPI](openapi.json) |

The Node TAP total is 28 because it also counts the enclosing HTTP test. The 27 workflow subtests are the useful count; the parent is not an additional workflow. Suites ran on 26 September 2026 using Node.js 25.9.0, npm 11.12.1, and PostgreSQL 17.11 on local macOS. Supported Node LTS compatibility is declared by the package but was not separately executed on another Node version.

## What the workflow tests exercise

Real staff login, opaque bearer sessions, logout, wrong credentials, rate limiting, hotel assignment, role permissions, inventory financial redaction, strict input validation, SQL punctuation as literal data, precision-preserving money and IDs, idempotency and changed-payload rejection, multi-room reservation rollback, dates and references, cross-hotel URL checks, multi-item stock rollback, sales/returns, payments, cancellations, partial refunds, invoice closure, upgrades, package stays, check-in, service usage, event offsets and catering, maintenance, and large exact amounts.

Concurrent HTTP requests exercise conflicting reservations, duplicate payments, last-unit stock sales, and competing refunds. The original SQL suite additionally forces lock contention using independent sessions and verifies waiting and final invariants. Every catalog/report branch is exercised through HTTP. Calendar tests cover date bounds, hotel isolation, permissions, pagination, released-block rediscovery, room/event maintenance, and half-open interval boundaries.

The runtime checks establish that the service login cannot read password tables, hotel_app cannot execute authentication functions, and startup rejects direct table grants, column grants, private-helper execution, and ordinary table ownership. Session checks cover a well-formed unknown token, an active session, expired sessions, disabled users, and disabled staff. Owner-only fixtures produce past expiration timestamps; there is no HTTP clock override or authentication bypass.

## Test isolation

The HTTP suite created `aurevia_backend_final_test`; the database suite used a separate `aurevia_regression_test`. Both were freshly migrated and seeded with fictional data. The API ran with a restricted login inheriting hotel_app and hotel_auth. Provisioning generated random test passwords; credentials and bearer tokens were not written into these artifacts. HTTP requests used localhost only. The test API was stopped after execution. No external payment provider, hotel system, or hosted service was contacted.

Migrations 001–004 remain the original database implementation. Migrations 005–008 add session storage, authorized read models, resource scope checks, and the allocation calendar. The current schema has 40 tables, 41 hotel_app functions (including reads and the scope helper), and four separately authorized hotel_auth functions.

## Practical boundaries

The backend is ready for local frontend integration. Payment/refund commands record manual receipts and do not call a gateway. Staff/hotel/account provisioning is owner-controlled. Reports cap output at 1000 rows and signal truncation. The initial deployment target is one API process with process-local rate limits. HTTPS hosting, operational monitoring, backups, session cleanup, password recovery, MFA, email, and production load testing are not configured or claimed. Current tests provide evidence for the exercised behavior; they do not prove that every possible defect is absent.

Start with [backend setup](../backend/README.md). Use [read contracts](backend-read-contract.md) with [OpenAPI](openapi.json) for frontend integration.
