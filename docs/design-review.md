# Design changes and normalization review

## Resolution of the original draft

| Original entity or relationship | Implemented decision |
|---|---|
| HOTEL | Keep, with explicit timezone, currency, tax and cancellation policy defaults |
| ROOM_TYPE / ROOM | Hotel-specific categories; same-hotel composite FK; hotel/room-number uniqueness |
| FACILITY / HOTEL_FACILITY | Hotel-owned descriptive amenities; no ambiguous generic booking relationship |
| SERVICE / HOTEL_SERVICE / GUEST_SERVICE | Hotel-specific service catalog plus repeated booking-linked service usage |
| PACKAGE / HOTEL_PACKAGE / RESERVATION_PACKAGE | Hotel-specific accommodation package, package sale snapshot, and exact duration/type policy |
| PACKAGE_SERVICE | Current catalog components; separate immutable sold entitlements |
| EVENT_SPACE / HOTEL_EVENT_SPACE | One hotel owns each physical space; separate temporal event calendar |
| EVENT_RESERVATION | Booking subtype, capacity-checked event details, one scheduled space |
| CATERING_PACKAGE / HOTEL_CATERING_PACKAGE | Hotel-specific catalog, many event selections with plates and serving times |
| STAFF / HOTEL_ADMIN / OTHER_STAFF | Staff identity, optional login account, and multiple hotel-specific roles |
| STAFF_DEPARTMENT | One department per staff member in v1; remove unnecessary many-to-many bridge |
| GUEST / CORPORATE_CUSTOMER / CORPORATE_RESERVATION | Customer discriminator for payer/contact, separate human occupants and guest-registration bridge |
| RESERVATION | Shared booking header plus stay-specific dates |
| RESERVATION_ROOM | Temporal room allocation with occupants, agreed rate, and booking/maintenance exclusion |
| ROOM_UPGRADE | Old and new actual allocation references, effective date, and premium |
| CANCELLATION | One pre-start cancellation per booking, fee snapshot, compensating charge records |
| REFUND | Partial refund against original payment, bounded by payment and folio credit |
| PRODUCT / INVENTORY | Shared products; hotel/product inventory, per-hotel prices, movement ledger |
| PRODUCT_ORDER / ORDER_ITEM | Booking-linked order, source-linked charges, positive quantities, price snapshots |
| BILL / BILL_ITEM | Open folio and immutable charge ledger; final immutable invoice snapshots |
| PAYMENT | Receipt against folio; works before final invoice; unique external reference and request retry key |
| DEPARTMENT → CORPORATE_CUSTOMER | Remove: no business meaning supported it |
| Trigger that updates totals only on insert | Replace with generated line amounts and aggregate balance views |
| Bill reservation/event XOR | Reject: it would prohibit consolidated stay-and-event billing |
| Password stored as generic Password | Password-hash column, no seeded credentials; hashing/authentication assigned to backend phase |

The implementation has 39 business/support tables in the hotel schema. The count is the consequence of represented facts, not a design objective. A separate migration metadata table is setup infrastructure.

## Functional dependencies and normalization

Examples of the intended dependencies:

- `hotel.id → name, address, timezone, currency, current policy`.
- `room_type.id → hotel_id, name, capacity, nightly_rate, upgrade_rank`; `(hotel_id, name)` is also a candidate key.
- `room.id → hotel_id, room_number, room_type_id`; `(hotel_id, room_number)` is also a candidate key.
- `(hotel_id, product_id) → stock quantity, reorder level, current sale price, local active status`.
- `(package_id, service_id) → included catalog quantity`.
- `(package_booking_id, service_id) → sold included quantity`.
- `payment.id → folio_id, amount, method, external_reference, paid_at`.
- `charge.id → source, description, agreed quantity/price/tax, sign`.

**1NF:** individual values rather than lists of room ids, guests, services, or products. Input arrays/JSON to a function are request formats; the stored domain facts are relational rows. The JSON retry payload and audit metadata are operational records, not substitutes for relational business entities.

**2NF:** bridge attributes depend on their complete composite identity. Inventory quantity belongs to one hotel's instance of a product, not to the hotel alone or the global product alone. Package allowances depend on both package sale and service.

**3NF:** catalogs separate hotel, category, guest, customer, product, and service facts. Room records do not repeat type names/prices. Payment and refund records do not repeat customer contact details. Actual occupants are not derived from the billing customer.

Do not claim blanket BCNF or perfect 3NF for every physical table. There are deliberate, documented exceptions:

1. Repeated `hotel_id`, `booking_id`, and `folio_id` values permit composite foreign keys that prevent cross-hotel or cross-booking source links. These are controlled physical redundancies; several id-based transitive dependencies remain.
2. Agreed prices, sold package terms, and invoice identity snapshots are historical facts. They are intentionally separate from mutable catalog/customer values.
3. Inventory quantity is a maintained aggregate for fast, lockable stock checks. Its movement ledger and reconciliation view provide the consistency check.
4. Generated charge totals are computed storage, not independently edited inputs.
5. Stay dates bound the overall contract while allocation dates describe actual room segments; an upgrade is why those intervals are separate facts.

A report should explain these tradeoffs rather than add a BCNF heading without proving the dependencies. The database's suitability is demonstrated through constraint enforcement, stable historical meaning, atomic transactions, and concurrency evidence.

## Report revisions ready to make

Replace the original relational design and MySQL DDL with this PostgreSQL schema and generated dictionary. Use the modular ER diagrams rather than one crowded page. Update the backend proposal to Node.js/NestJS/TypeScript and the planned frontend to React/TypeScript/Vite. Record the explicit v1 business rules and the actual test results. Keep screenshots, API results, and UI claims for their later implemented phases. The literature comparison still needs primary-source citations; it has not been represented as newly verified here.
