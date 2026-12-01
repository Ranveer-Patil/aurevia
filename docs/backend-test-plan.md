# Backend verification plan

This plan extends the existing database checks across the real HTTP, authentication, validation, and PostgreSQL boundaries. A listed scenario is a requirement, not an assertion that it has already passed. Execution evidence belongs in the backend test results.

## Contract and test environment

- Exercise the compiled NestJS server over HTTP using a dedicated disposable PostgreSQL database whose name ends in `_test`.
- Migrate and seed a fresh database. Provision separate owner and restricted runtime connections; only fixtures and assertions use the owner connection. The runtime must inherit `hotel_app` and the narrowly scoped authentication role, without direct table access.
- Log in through the API for the main tests. Fixtures include hotel 1 admin, hotel 2 admin, a two-hotel admin, and hotel 1 frontdesk, billing, and inventory staff. Create disabled accounts/staff and expired sessions for rejection cases.
- Keep PostgreSQL `BIGINT` identifiers and `NUMERIC` amounts as JSON strings. Counts and bounded `INTEGER` quantities may be JSON numbers. Stay dates are `YYYY-MM-DD`; event instants have explicit offsets.
- Fixtures use dates relative to the hotel's current local date. Only owner-created historical fixtures test completed stays/events; there is no production test-clock endpoint.
- Capture HTTP status, safe error code, resulting ledger/balance assertions, and test duration. Never save real passwords, bearer tokens, or connection secrets in the report.

## Mandatory boundary tests

| Boundary | Required checks |
|---|---|
| Authentication | Missing, malformed, unknown, expired, and revoked bearer tokens reject protected routes. Wrong username/password produce the same public response. Disabled staff/account rejects login and existing-session use. Logout immediately invalidates the token. Sessions survive a server restart if persistence is part of the contract. |
| Actor identity | Bodies/query strings containing `actor`, `actor_id`, `staff_id`, role claims, or unexpected nested properties fail strict validation. Database audit entries contain the authenticated staff member, never caller-supplied identity. |
| Hotel scope | Every detail and mutation route compares its path hotel with the actual resource hotel. Test both a single-hotel employee and a two-hotel admin using a valid hotel 2 entity under a hotel 1 URL. Check folios, bookings, payments/refunds, product orders/returns, room allocations/upgrades, and maintenance blocks/releases. |
| Related resources | Reject cross-hotel rooms, event spaces, packages, services, catering, and catalog references. Confirm global customers, guests, and product identities follow the explicitly documented chain-wide policy rather than an accidental unscoped read. |
| Role scope | Frontdesk cannot take/refund payments or edit catalogs; billing cannot reserve rooms or alter stock; inventory cannot cancel bookings or read unrelated financial detail. A hotel admin has the supported permissions only for assigned hotels. |
| Database privileges | Runtime login cannot SELECT/INSERT/UPDATE/DELETE base tables, read password hashes, call private helpers, or change function definitions. Application operations and required auth functions remain usable. |
| Strict input types | Reject unknown fields, arrays in place of objects, null required values, numeric identifiers, invalid booleans, fractional integer quantities, overlong text, duplicate rooms/products, zero/negative quantities, and empty arrays/patches. |
| Precision | Round-trip an ID above `Number.MAX_SAFE_INTEGER` exactly, including nested read-model JSON. Accept a supported large decimal amount without rounding; reject exponent notation, sub-cent amounts, NaN, infinity, excess digits, and numeric JSON money if the contract requires strings. |
| Dates | Reject impossible calendar dates, reversed/empty intervals, and timestamps without a timezone. Equivalent event instants with different offsets produce the same stored instants and prices. Adjacent intervals do not overlap. Stay dates remain unchanged by server timezone. |
| Idempotency | Missing/invalid mutation key rejects where required; identical key/payload returns one ID; changed payload conflicts; failed operation does not consume its key. Actor and hotel key namespaces do not collide. Retries after a lost response remain safe. |
| Error hygiene | Expected SQL failures use stable HTTP codes; responses omit raw query, PostgreSQL detail/hint/constraint, stack traces, credentials, and other-hotel data. Unexpected errors are generic externally. |
| Resource bounds | Oversized body, excessive page size, broad/unbounded calendar requests, overly large order/room arrays, and login bursts fail predictably. Database lock/statement deadlines return promptly and leave the pool reusable. |

## Core workflow tests

1. **Stay lifecycle:** create customer and folio; book multiple rooms; verify allocations and snapshotted charges; register guests; check in on arrival day; record a service; complete an owner-seeded historical checked-in stay. Reject missing guest, overcapacity, early check-in/completion, duplicate room, and inactive room.
2. **Upgrade:** move a booked allocation to a higher category for the remaining period; verify old/new allocations and exactly one premium charge. A conflicting target must restore the original allocation and leave no upgrade/charge/request residue.
3. **Package:** book one room for the exact package duration; consume the included allowance and excess usage; edit catalog price/allowance and verify the existing purchase is unchanged. Reject wrong duration/type and paid use of an inactive service.
4. **Event:** reserve an offset-aware interval, add repeated catering selections, and record service during an owner-seeded current event. Reject capacity excess, serving at the exclusive end boundary, ordering catering after start, and early completion.
5. **Inventory:** create a product; configure hotel inventory; restock; sell multiple products; fully return; verify stock ledger equals the balance. A later insufficient line must roll back all earlier stock, item, charge, request, and audit changes.
6. **Billing:** place stay and event charges in one folio; record deposit before invoice; cancel a future booking; verify exact reversals and fee; refund original payment within the credit; invoice after all bookings finish; settle and close. Reject duplicate non-cash reference, over-refund, invoice with active bookings, and charge/payment operations forbidden by folio state.
7. **Catalogs:** create and patch all seven supported kinds; reject wrong schema for kind, unknown keys, object/array field values, foreign-hotel references, blank names, invalid price/capacity, used room-type changes, and type change of an allocated room.
8. **Maintenance:** room and event blocks share booking exclusions; release the correct block and confirm restored availability. Reject using a booking allocation as a block ID and wrong-hotel release.
9. **Reads:** hotel list contains only assigned hotels; calendar/list/detail/report data obey role and hotel scope; pagination is bounded and stable; IDs and money remain strings even inside JSON aggregates; list filters use parameters and accept literal punctuation safely.

## Concurrent HTTP tests

Run competing requests on distinct client connections and verify both HTTP outcomes and owner-side database state. Merely seeing one failure is insufficient: assert no duplicate or partial records remain.

| Race | Required outcome |
|---|---|
| Same room, overlapping stay periods, separate folios | Exactly one success, one conflict, one committed booking/allocation set. |
| Same event space, overlapping instants | Exactly one success; adjacent intervals both succeed. |
| Two sales for the last product unit | Exactly one sale; quantity zero; stock ledger reconciles. |
| Same payment key and payload | Both receive the same ID; one receipt and one mutation audit entry. |
| Same key with different payload | One success and one idempotency conflict; no second mutation. |
| Two refunds competing for one credit | Total refunds never exceed payment or current credit. |
| Invoice versus charge/booking operation | Charge is fully included before freeze or rejected after freeze; no stale invoice total. |
| Locked folio past deadline | Bounded timeout; rollback releases connection; a subsequent independent request succeeds. |

For deterministic lock testing, an owner fixture can acquire a lock, start the HTTP request, wait until PostgreSQL reports the waiting query, and release/hold the lock according to the case. Test-only owners must never become application connections.

## SQLSTATE policy

The HTTP contract should name stable application error codes. Suggested mapping:

| SQLSTATE | Meaning | Suggested HTTP handling |
|---|---|---|
| `42501` | Permission rejected | 403, generic authorization message |
| `P0002` | Required row missing | 404, generic resource-not-found message |
| `23P01` | Exclusion conflict | 409, room/event resource conflict |
| `23505` | Unique conflict | 409, safe duplicate/idempotency/reference message |
| `23503`, `23514`, `23502`, class `22` | Bad relation/value/shape | 400 or 422, consistently documented |
| `P0001` | Explicit operation rule rejection | 409 or 422; only approved business text, no arbitrary raw database message |
| `40P01`, `40001` | Deadlock/serialization failure | Roll back and bounded retry of the complete transaction, preserving key; return safe retryable error when exhausted |
| `55P03`, `57014` | Lock/statement deadline | Safe retryable 503; do not claim the operation failed if commit outcome is uncertain |
| Connection failure | Database unavailable/unknown result | Safe 503; preserve retry key so caller can recover uncertain outcomes |

The backend must return success only after COMMIT completes, including deferred constraints. If a query fails inside a transaction, issue ROLLBACK on the same checked-out client before returning it to the pool. Destroy a client whose connection state is broken or uncertain.

## Integration risks found in the existing SQL

- Entity-based operations authorize the entity's hotel; they do not receive the REST path hotel. Add an authorized scope assertion before calling them. The two-hotel-admin test catches mismatches that a one-hotel-role test misses.
- Request keys are global in `request_log`. Actor is already part of stored payload, but unnamespaced browser keys still collide across actors. Namespace or hash actor, path hotel, and client key to a bounded deterministic database key. Keep operation names in payload matching so an accidental reuse across different operations conflicts.
- PostgreSQL JSON builders can convert bigint/numeric to JSON numbers even when `pg` preserves ordinary columns as strings. Cast precision-sensitive JSON values to text in read functions, or implement a tested lossless JSON boundary.
- `save_catalog` delegates conversion to `jsonb_populate_record`; the API must enforce per-kind create/patch types and exact money precision before PostgreSQL can coerce/round them.
- `block_resource` receives timestamps but converts room maintenance into hotel-local dates. Document this clearly or expose distinct room-date and event-instant forms. A room block beginning and ending on the same local date is invalid.
- Customers, guests, and products are global identities in v1. Read permissions must explicitly reflect this policy; hotel-scoped ledgers and assignments must not accidentally become chain-wide through joins.

## Completion evidence

The backend milestone requires a clean build, executed automated HTTP integration tests under the restricted runtime login, documented endpoint/input/error contracts, migration/provisioning instructions, and a captured results file. Existing database test counts alone cannot demonstrate backend correctness. Production load, external payment gateways, public deployment, and a frontend remain separate work.
