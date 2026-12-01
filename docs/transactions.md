# Transactions, integrity, and backend contract

## Enforcement layers

- **Declarative database constraints:** required columns, positive quantities/capacities, valid dates, finite amounts, unique room numbers, source uniqueness, foreign keys, and range exclusions.
- **Triggers:** allocation range/capacity checks, event capacity checks, exact reversal checks, charge-folio locking, immutable ledgers, and the deferred booking-subtype completeness check.
- **Authorized functions:** lifecycle transitions, active resources, permissions, stock balance maintenance, package consumption, refund limits, invoice freezing, and idempotency.
- **Future backend:** authentication, trusted actor identity, input parsing, endpoint permissions, connection management, SQLSTATE handling, and retries. It must not bypass the database operations.

The database owner can intentionally change the system and is not the runtime security boundary. Raw application-table DML is revoked. Foreign keys and exclusion constraints still protect direct owner inserts unless the owner deliberately disables/drops them.

## Atomic units

| Operation | Atomic effects | Primary concurrency protection |
|---|---|---|
| Reserve rooms | booking, stay details, all room allocations, package snapshots or room charges, retry record, audit | folio row lock; resource reads; range exclusion |
| Reserve event | booking, event details, calendar allocation, event charge | folio lock; event range exclusion |
| Add catering | catering selection plus source-linked charge | folio then booking lock |
| Record service | usage, included allowance consumption, charge | folio then booking lock |
| Upgrade room | shorten/release original allocation, allocate target, upgrade history, premium charge | folio/booking/allocation locks; range exclusion |
| Cancel | cancellation record, exact charge reversals, fee, released calendar rows, booking state | folio then booking lock |
| Product sale | order, every item, stock balances, stock movements, charges | folio lock; inventory locks sorted by product |
| Full return | restored stock, return movements, charge reversals, order state | folio lock; sorted stock locks |
| Stock adjustment | balance update, ledger movement | atomic row update; nonnegative CHECK |
| Payment | successful receipt, retry record, audit | request advisory lock; folio row lock; unique external reference |
| Refund | original payment link, validated amount, retry record, audit | folio then payment lock |
| Invoice | copied identity/totals plus folio freeze | folio lock shared by every charge operation |
| Close | zero-balance check plus final state | folio lock shared by receipts/refunds |

All functions execute inside the caller's transaction. A failed SQL statement rolls back its changes. A later error in an explicit transaction requires ROLLBACK before reuse. No function independently commits part of a workflow.

The default target isolation is PostgreSQL READ COMMITTED. Explicit locks serialize aggregate validations; exclusion constraints enforce resource scheduling. At stricter isolation levels, serialization failures must be retried as complete transactions. PostgreSQL can detect deadlocks; the future backend must roll back and retry SQLSTATE `40P01` and `40001` with a bounded retry policy and the same request key.

## Lock order and retry identity

Mutating retry-aware calls acquire an advisory transaction lock derived from the request key. A committed matching request returns its stored result. A failed transaction rolls back the request-log insertion, so a corrected retry is not falsely marked as completed. A hash collision only serializes unrelated keys: exact text keys and JSON payloads are still compared.

Booking-related operations lock the folio before the booking. Inventory operations visit product ids in ascending order. Refunds lock the folio before the original payment. Every path that posts a charge or payment participates in the folio lock; this prevents a refund limit or invoice total being checked against a concurrently changing ledger.

Room and event schedules have GiST exclusion constraints combining physical resource identity and a half-open date/time range. Booking and maintenance use the same calendar table, so maintenance is protected by the same exclusion. An availability read is informative; a successful insert under these constraints is the reservation guarantee.

Date/time request payloads store event instants as epoch values so the same instant is not a different retry merely because the connection uses another timezone. Different explicit request payloads (including reordered room arrays) are treated as different input.

## Ledgers and calculations

`charge` is append-only. Source-specific foreign keys preserve traceability. An exact reversal refers to one original charge and can occur at most once. Money rows never depend on the current catalog price.

`folio_balance` aggregates charges, payments, and refunds separately and then combines those aggregates. This avoids the multiplication error that results from joining several one-to-many ledgers before summing. It also avoids maintaining totals with incomplete insert-only triggers.

`stock_movement` is append-only. `inventory.quantity` is the efficiently locked current balance, updated in the same transaction. `inventory_reconciliation` proves it equals the movement sum for the tested data.

The invoice copies bill-to and hotel identity, currency, and totals. It does not duplicate a mutable set of invoice items: the complete immutable folio charge set is frozen at issue time. This means post-invoice correction must become a separately designed credit-note workflow in a later version, not an UPDATE to a bill line.

## Application connection contract

The backend will use a dedicated LOGIN role which inherits `hotel_app`, never the migration owner. Creating that login and supplying its secret belongs to environment setup, not a committed seed file. `hotel_app` is NOLOGIN and has no base-table permissions. Its callable functions all fix `search_path`; private helper and trigger functions are not callable by the application.

The backend authenticates a staff account and passes its trusted staff id to database operations. Because one service connection can assert different staff ids, SQL credential access is equivalent to service-level trust. These credentials must never reach React. The current database does not implement login sessions, password generation, or an authenticated per-person PostgreSQL identity.

Example future `pg` call (illustrative only; no backend has been scaffolded):

```ts
const result = await client.query(
  'SELECT hotel.reserve_rooms($1,$2,$3,$4::bigint[],$5::date,$6::date,$7,$8) AS id',
  [authenticatedStaffId, requestKey, folioId, roomIds, checkIn, checkOut, occupantsPerRoom, packageId]
);
```

Use parameterized queries. Preserve PostgreSQL BIGINT ids and NUMERIC money as strings or explicit decimal types in JavaScript; do not blindly convert them to floating-point numbers. Use one checked-out `pg` client for BEGIN/COMMIT/ROLLBACK operations. Set the application connection timezone explicitly, normally UTC; stay-date validation uses the hotel's timezone.

The backend must map expected SQLSTATEs to clear errors: `23P01` resource conflict, `23505` duplicate key, `23503` bad reference, `23514` violated check, `42501` permission rejection, and routine validation exceptions. Log technical errors privately and return human-readable messages. Do not promise an external payment succeeded merely because a database receipt was written.

## ACID claims and limits

- **Atomicity:** tested multi-room and multi-product failures, failed upgrades, and explicit rollback.
- **Consistency:** constraints, source links, guarded lifecycle rules, and reconciliation assertions.
- **Isolation:** tested independent sessions racing bookings, sales, payments, and refunds.
- **Durability:** provided by PostgreSQL's normal WAL/commit behavior; no fsync/synchronous_commit setting was weakened. Power-loss recovery and backup restoration were not simulated in this milestone.

No production-scale load benchmark, penetration test, payment integration, or application authentication test is claimed.

References: [PostgreSQL range/exclusion constraints](https://www.postgresql.org/docs/17/rangetypes.html), [constraints](https://www.postgresql.org/docs/17/ddl-constraints.html), and [function security/search-path guidance](https://www.postgresql.org/docs/17/sql-createfunction.html).
