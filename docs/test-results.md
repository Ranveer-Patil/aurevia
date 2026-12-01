# Database verification results

**97 passed; 0 failed.**

Executed: `2026-09-26T09:13:52.591940+00:00`

Engine: `PostgreSQL 17.11 (Homebrew) on aarch64-apple-darwin25.6.0, compiled by Apple clang version 21.0.0 (clang-2100.1.1.101), 64-bit`

## Test conditions

The suite was rerun after migrations 001–008 using a fresh isolated local PostgreSQL database with fictional seed data (`aurevia_regression_test`). Application operations ran as the restricted `hotel_app` role; owner-only assertions inspected invariants. No external hotel database or payment provider was contacted.

Five concurrency tests used two independent database sessions. The first held an uncommitted operation, and the second had to wait before succeeding idempotently or being rejected. This is execution evidence, not a proposed test plan.

## Results

| # | Test | Result |
|---|---|---|
| 1 | Seed contains expected inventory | passed |
| 2 | Demo inventory starts reconciled | passed |
| 3 | Application cannot write raw tables | passed |
| 4 | Application cannot read all hotel records | passed |
| 5 | Application cannot call internal money helper | passed |
| 6 | Hotel access is checked | passed |
| 7 | Inventory staff cannot take payments | passed |
| 8 | Idempotent folio creation | passed |
| 9 | Changed idempotency payload rejected | passed |
| 10 | Two nights charged at snapshotted room rate | passed |
| 11 | Overlapping room booking rejected | passed |
| 12 | Cross-hotel room rejected | passed |
| 13 | Zero-length stay rejected | passed |
| 14 | Null date rejected | passed |
| 15 | Room overcapacity rejected | passed |
| 16 | Duplicate rooms rejected | passed |
| 17 | Adjacent stays are allowed | passed |
| 18 | Multi-room failure rolls back earlier allocations | passed |
| 19 | Failed booking leaves no partial rows | passed |
| 20 | Availability query excludes booked room | passed |
| 21 | Catalog price change preserves old charges | passed |
| 22 | Upgrade preserves old period and new room | passed |
| 23 | Room downgrade rejected | passed |
| 24 | Upgrade premium is added once | passed |
| 25 | Stay and event consolidate in one folio | passed |
| 26 | Event overlap rejected | passed |
| 27 | Event capacity enforced | passed |
| 28 | Event supports multiple catering selections | passed |
| 29 | Catering outside event rejected | passed |
| 30 | Cross-hotel catering rejected | passed |
| 31 | Premature invoice rejected | passed |
| 32 | Sale reduces stock | passed |
| 33 | Multi-item oversell rolls back entire order | passed |
| 34 | Failed order restores earlier stock update | passed |
| 35 | Negative order quantity rejected | passed |
| 36 | Return replenishes stock | passed |
| 37 | Double return rejected | passed |
| 38 | Stock ledger still reconciles | passed |
| 39 | Service cannot be consumed before check-in | passed |
| 40 | Guest registration respects occupancy | passed |
| 41 | Repeated service usage preserves separate records | passed |
| 42 | Package allowance charged only once | passed |
| 43 | Package terms retain original snapshot | passed |
| 44 | Wrong package duration rejected | passed |
| 45 | Checked-in stay cannot use pre-arrival cancellation | passed |
| 46 | Early checkout outside chosen scope rejected | passed |
| 47 | Deposit works before final invoice | passed |
| 48 | Payment retry creates no duplicate | passed |
| 49 | External payment reference is unique | passed |
| 50 | Nonfinite payment rejected | passed |
| 51 | Sub-cent payment rejected | passed |
| 52 | Cancellation keeps 10 percent fee and releases room | passed |
| 53 | Refund cannot exceed folio credit | passed |
| 54 | Partial refunds reconcile to fee | passed |
| 55 | Invoice snapshots customer identity | passed |
| 56 | Closed folio rejects new payments | passed |
| 57 | Financial records cannot be overwritten | passed |
| 58 | Maintenance blocks room sales | passed |
| 59 | Released maintenance restores availability | passed |
| 60 | Inactive room cannot be newly booked | passed |
| 61 | Deactivation retains booking history | passed |
| 62 | Admin can add catalog entries without DDL | passed |
| 63 | Admin can change price and deactivate | passed |
| 64 | Front desk cannot alter catalog prices | passed |
| 65 | Catalog cross-hotel update rejected | passed |
| 66 | Catalog identifiers cannot be injected | passed |
| 67 | Catalog cannot mutate ownership | passed |
| 68 | Used room cannot silently change type | passed |
| 69 | Used room category capacity cannot change | passed |
| 70 | New product and stock onboarding reconcile | passed |
| 71 | Package edits do not change sold allowances | passed |
| 72 | Corporate customer creation respects subtype | passed |
| 73 | Corporate customer needs company name | passed |
| 74 | Staying guests remain distinct from customers | passed |
| 75 | Read operation enforces hotel access | passed |
| 76 | Inactive staff cannot reuse an authorized operation | passed |
| 77 | Conflicting upgrade rolls back | passed |
| 78 | Failed upgrade preserves original room and charges | passed |
| 79 | Explicit caller rollback removes transaction and request key | passed |
| 80 | Event cancellation reverses space and catering with fee | passed |
| 81 | Event cancellation releases time slot | passed |
| 82 | Checkout completes a checked-in stay at departure | passed |
| 83 | Invoice includes rounded tax | passed |
| 84 | Unpaid folio cannot close | passed |
| 85 | Completed stay can invoice, settle, and close | passed |
| 86 | Ended event can complete | passed |
| 87 | Completed booking cannot accept more orders | passed |
| 88 | Concurrent room overlap: exactly one booking succeeds | passed (waited 1.205 s) |
| 89 | Concurrent event overlap: exactly one event succeeds | passed (waited 1.209 s) |
| 90 | Concurrent last-unit sale: stock never goes negative | passed (waited 1.208 s) |
| 91 | Concurrent duplicate payment returns the same payment | passed (waited 1.207 s) |
| 92 | Concurrent refunds cannot exceed payment or credit | passed (waited 1.209 s) |
| 93 | Final inventory reconciliation | passed |
| 94 | No active room overlaps remain | passed |
| 95 | No active event overlaps remain | passed |
| 96 | Original payment refund limits hold | passed |
| 97 | All issued invoice totals reconcile | passed |

## Additional verification

- Fresh migration completed successfully.
- An unchanged migration rerun completed successfully without reapplying the schema.
- The repeatable demonstration completed under the application role and rolled back cleanly.
- All queries in `database/reporting.sql` executed successfully.
- Current schema metadata export produced 40 table definitions, 41 hotel_app function signatures, and four hotel_auth function signatures after migrations 001–008.

## Limits

No production-scale load benchmark, crash/power-loss simulation, backup restoration, gateway integration, or browser UI test is claimed. Backend authentication and HTTP workflow checks are documented separately in [backend verification](backend-verification.md). The UI has not been implemented. The tests establish correctness for the documented v1 rules and exercised cases; they do not prove the absence of all possible defects.
