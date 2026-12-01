# Backend read contract

Migration `006_read_api.sql` provides the scoped PostgreSQL read surface for the NestJS backend. Application connections receive EXECUTE privileges on the twelve listed public functions; they receive no SELECT privileges on tables or views. Helpers remain private. Functions use `SECURITY DEFINER`, `STABLE`, and a fixed `hotel,pg_temp` search path. Each public read shares the calling SQL statement snapshot, keeping balances and their detail records consistent during concurrent writes.

The authenticated session supplies the staff actor ID. The browser must never be permitted to select an arbitrary actor ID. Every hotel-specific function calls `_authorize` with the applicable roles. The administrator role is accepted for every operation. Deactivated staff fail authorization. A selected hotel must be one of the actor's permitted hotels.

## JSON conventions

- All identifiers originating from BIGINT columns are JSON strings, including nested source identifiers.
- Monetary amounts, rates, fractional quantities, and exact numeric report aggregates are strings. Integer capacities, stock quantities, pagination counts, and other ordinary counts are JSON numbers.
- SQL dates use `YYYY-MM-DD`. Timestamps are PostgreSQL JSON ISO timestamps with an offset.
- Optional singleton relationships are `null`; collections with no records are `[]`.
- Paginated functions return `{items, total, limit, offset}`. Catalog lists add `kind`.
- Limits must be 1–100 and offsets 0–100000, including direct SQL callers. NULL bounds are rejected. Invalid parameters use SQLSTATE `22023`.
- All catalog lists include active and inactive entries, preserving historical selection context. Frontend controls should filter inactive entries when offering new transactions.

## Functions and permission matrix

`A` means admin, `F` frontdesk, `B` billing, and `I` inventory.

| Function | Arguments | Roles | Result |
|---|---|---|---|
| `api_hotels` | actor bigint | Active staff | `{items}` containing assigned hotels and each assignment's roles |
| `api_dashboard` | actor bigint, hotel bigint | A/F/B/I | Hotel-local date, operational counts; balances and open-folio counts omitted for inventory-only staff |
| `api_bookings` | actor bigint, hotel bigint, kind text = NULL, status text = NULL, limit integer = 25, offset integer = 0 | A/F/B/I | Paginated summaries; financial metadata omitted for inventory-only staff |
| `api_booking` | actor bigint, hotel bigint, booking bigint | A/F/B/I | Booking details; inventory-only staff receive summary and product orders with no prices |
| `api_folios` | actor bigint, hotel bigint, limit integer = 25, offset integer = 0 | A/F/B | Paginated balances and customer display names |
| `api_folio_detail` | actor bigint, hotel bigint, folio bigint | A/F/B | Customer, balances, bookings, charge sources, payments, refunds, and immutable invoice snapshot |
| `api_catalog` | actor bigint, hotel bigint, kind text, limit integer = 25, offset integer = 0 | A/F/B; I for inventory/product | Paginated explicit catalog fields; packages include current service inclusions |
| `api_customers` | actor bigint, hotel bigint, limit integer = 25, offset integer = 0 | A/F/B | Shared chain customer identity directory; related booking counts limited to selected hotel |
| `api_guests` | actor bigint, hotel bigint, limit integer = 25, offset integer = 0 | A/F | Shared chain guest identity directory; related booking counts limited to selected hotel |
| `api_stock_movements` | actor bigint, hotel bigint, limit integer = 25, offset integer = 0 | A/I | Product, movement delta/reason, source order item, actor name, timestamp |
| `api_reports` | actor bigint, hotel bigint, kind text | See below | `{kind, items, total, limit:1000, truncated}` |
| `api_event_availability` | actor bigint, hotel bigint, start timestamptz, end timestamptz | A/F | `{items, starts_at, ends_at}` for active spaces in an active hotel without conflicting allocations |

An actor holding several roles receives the union of those permissions. Read functions do not expose passwords, sessions, request logs, or audit payloads.

## Allowlists and sort order

Booking kinds: `stay`, `event`. Booking statuses: `confirmed`, `checked_in`, `completed`, `cancelled`. NULL means no filter. Booking, folio, customer, guest, and movement lists sort by numeric ID descending. Catalogs sort by numeric ID ascending.

Catalog kinds: `room_type`, `room`, `facility`, `service`, `accommodation_package`, `event_space`, `catering_package`, `inventory`, `product`. Products are a shared chain directory; inventory and all other listed catalogs are hotel-specific. Each dynamic query is a fixed string selected by CASE. Input values use SQL parameters, and arbitrary table names or columns are never accepted.

## Reports

| Kind | Roles | Meaning |
|---|---|---|
| `balances` | A/B | Folio balances, including credits, with no aggregation across unrelated hotels |
| `low_stock` | A/I | Active inventory at or below its reorder threshold |
| `inventory_reconciliation` | A/I | Stored stock versus summed movements; includes both matching and mismatching products |
| `occupied_rooms` | A/F | Active allocations occupied by checked-in bookings on the hotel's local date |
| `booked_room_nights` | A/F | Committed active stay room nights in the next 30 local calendar days; this is not an occupancy rate |
| `charges` | A/B | Posted net/tax/total charges by booking kind, including compensating reversals; this is not recognized accounting revenue |
| `upcoming_events` | A/F | Confirmed active events starting at or after now |
| `payment_reconciliation` | A/B | Original paid amount, cumulative refunds, and net received for each payment |

Reports return at most 1000 rows and explicitly signal truncation. They are operational summaries; a complete export should be implemented separately if needed. Dates use the property's stored timezone. Availability uses half-open intervals `[start,end)`; back-to-back events are allowed. Invalid, empty, reversed, or infinite intervals are rejected. Availability is advisory; the booking write operation's exclusion constraint remains authoritative if another request books after the read.

## Detail isolation and redaction

`api_booking` and `api_folio_detail` authorize the selected hotel first, then search for the resource under that hotel. A missing resource and a resource belonging to another hotel both produce SQLSTATE `P0002` with the same message. Unauthorized hotel access produces `42501`.

Inventory-only booking readers receive customer ID/type/display name, booking kind/status/date context, and fulfilled/returned order records and item quantities. They do not receive folio IDs, rates, cancellation fees, guest contacts, charges, payments, or refunds. Catalog inventory unit prices remain visible to inventory staff because managing inventory pricing is an explicitly permitted operation. Financial readers receive allocations, registered guests, usage, package entitlement snapshots, catering, upgrades, cancellation records, and product-order prices. Detailed ledger information is served by the folio function.

The schema intentionally stores chain-wide customer and guest identities. Customer/guest list access is therefore shared identity access after authorization for the selected hotel; it is not evidence of permission to read another hotel's reservations or finances.

## Verification checklist for the integration runner

1. Apply migrations as owner, then call every function through the application login.
2. Exercise each catalog and report CASE branch with valid arguments.
3. Assert all returned identifiers and monetary values are strings, including nested allocation/order/charge source records and large BIGINT identifiers.
4. Verify an assigned actor can access their hotel, an actor without assignment fails `42501`, and a deactivated staff member fails.
5. Verify cross-hotel and nonexistent detail IDs both fail `P0002` after authorization for the URL hotel.
6. Verify inventory-only booking/dashboard output omits financial fields; folios, guest lists, financial reports, and room catalogs deny inventory-only access.
7. Reject unknown enums and report/catalog kinds, NULL pagination, out-of-range pagination, and invalid availability intervals.
8. Verify no direct table SELECT, private helper EXECUTE, or authentication-function privilege was accidentally granted by this migration.
9. Verify event conflicts include maintenance and respect interval boundaries.

This document records the implemented interface and intended checks. It does not itself assert that runtime integration tests have passed; the backend's test-results artifact records executed checks.

## Allocation calendar added in migration 008

`api_calendar(actor, hotel, start_date, end_date, purpose = NULL, limit = 25, offset = 0)` is available to admin/frontdesk/billing. The interval must be finite, positive, and at most 366 days. Dates describe a half-open interval in the hotel timezone. It returns both active and released room/event allocations overlapping that interval, without rates or guest contacts. `purpose` can be stay, event, or maintenance. Each item has string `id`, `hotel_id`, `resource_id`, nullable string `booking_id`, `kind` (room/event), `resource_name`, `purpose`, `state`, `check_in`, `check_out`, `starts_at`, `ends_at`, and `note`. Event rows have null check_in/check_out. Pagination sorts by starts_at, kind, and numeric allocation id; use kind plus id as the frontend row identity. Response metadata includes total, limit, offset, timezone, start_date, and end_date. Maintenance rows expose the IDs needed by the release command. The function uses STABLE and a fixed pg_catalog,hotel,pg_temp search path.
