# Finalized business rules — version 1

These are implementation decisions made under the user's authorization to proceed. They reconcile the original report, ER diagram, and correction notes. They are academic project policies, not claims about the policies of a real hotel.

## 1. Chain, people, and access

1. Hotels share one database. Physical rooms and event spaces belong to exactly one hotel.
2. Room types, services, accommodation packages, catering packages, and amenities are hotel-specific. Product identities are shared, while sale price, active status, stock, and reorder level are per hotel/product.
3. A customer is either an individual or a company. A corporate customer requires a company name and can optionally store a tax identifier. The contact name remains separate from the company name. Individual customers cannot carry company-only attributes.
4. A customer is the booking and billing party. A guest is a person staying at the hotel. Companies are never used as occupant records. Booking-to-guest registration is separate from customer identity.
5. Staff have one department in v1 and may hold several roles at several hotels. The roles are admin, frontdesk, billing, and inventory. An active hotel admin can perform all operations at that hotel.
6. The private application database role cannot read or mutate base tables directly. Authorized functions check an active staff member's hotel assignment. Staff identity is supplied by the authenticated backend, not by a browser request body. This is trusted-server authorization, not per-person PostgreSQL login authentication.
7. Global hotel, department, staff, role assignment, and login-account setup is a database-owner responsibility during this phase. Hotel staff can add/update/deactivate the supported hotel catalogs through `save_catalog` without DDL. Product onboarding and hotel inventory configuration have their own authorized functions.

## 2. Reservation and room allocation

8. A booking has exactly one subtype: stay or event. A deferred trigger rejects a newly inserted booking without its subtype and physical allocation.
9. Every booking belongs to one hotel, one customer, and one folio. Composite foreign keys enforce agreement between those identities.
10. A stay has one arrival date and one departure date, with departure strictly later than arrival. Arrival cannot be in the past when creating a booking. Dates use the hotel's local calendar.
11. A confirmed stay immediately allocates one or more specific rooms. No unassigned room-type bookings, temporary holds, or waitlists in v1.
12. For multi-room booking, the requested occupant count applies to each selected room. It must fit each room's capacity. Total registered guests cannot exceed the booked occupancy. At least one named guest must be registered before check-in; exhaustive guest identity collection belongs to the later UI policy.
13. Allocations use half-open periods `[arrival, departure)`. A departure on the next arrival date does not overlap. Physical cleaning turnaround is not a separate scheduling resource in v1.
14. A room cannot have overlapping active allocations, regardless of whether those allocations represent a stay or maintenance. PostgreSQL exclusion constraints enforce this independently of availability queries.
15. Room active status controls new sales. Availability is derived from dates and calendar allocations, never a stored available/unavailable label.
16. Arrival-day check-in changes confirmed to checked_in. Stay completion requires checked_in status and the departure date having arrived. Early check-in, early-checkout repricing, and no-show processing are outside v1.
17. Completed allocations remain in the historical calendar. Cancelled/future superseded allocations are released. This preserves past occupancy while releasing cancelled capacity.

## 3. Upgrades and packages

18. An upgrade moves an allocation to a higher-ranked room type at the same hotel, with sufficient capacity and a nightly rate at least as high as the prior contracted rate. Downgrades are rejected.
19. The effective date is within the original allocation and cannot be in the past. The old period is shortened or released; the new allocation covers the remaining period. All changes and the charge are one transaction.
20. The premium is `(target current nightly rate - old allocation nightly rate) × remaining nights`. Original room/package charges remain intact. The upgrade links both allocations and records its effective date and premium.
21. An accommodation package covers exactly one room of its configured type for an exact number of nights. The package price replaces that room's ordinary accommodation charge.
22. Package name, price, duration, and included service quantities are copied at sale time. Editing the catalog cannot change an existing customer's agreement.
23. Package services are usage allowances per booked package, not per person or per night. Actual consumption uses those allowances first; excess usage is charged at the service price at consumption time.
24. Packages may be upgraded using the same room-rate premium rule. That explicit policy avoids attempting to derive a nightly room component from a bundled package price.
25. Service usage requires a currently checked-in stay before departure, or an event actually in progress. Repeated use produces separate rows. An inactive service may fulfill an existing package allowance, but cannot generate new paid usage.

## 4. Events, catering, and facilities

26. Each event booking uses one physical event space. Attendee count must be positive and within capacity. The reservation is immediately confirmed by authorized staff; there is no separate approval queue.
27. Event intervals use timezone-aware instants and half-open boundaries. Active events and maintenance cannot overlap in the same space.
28. Event price is prorated from the space's hourly rate using elapsed seconds, then rounded once to two decimal places. It is posted as one session charge. The allocation retains the original hourly rate.
29. An event may select multiple catering packages and multiple serving times, including repeat selections of a package. Each selection stores plates, agreed price per plate, and serving time.
30. Catering must be ordered before the event starts. Serving time must fall inside the event. Each selection's plate count cannot exceed the attendee count; repeated meals are allowed.
31. Event completion requires its end time to have passed.
32. Facilities are descriptive, non-bookable amenities such as a pool or gym. Timed rentable facilities are represented as event spaces; consumable services use service usage records. This removes the draft's ambiguous generic facility-booking path.

## 5. Products and inventory

33. Inventory is one row per `(hotel_id, product_id)`. Initial quantity is zero. Restocks, adjustments, sales, and returns create immutable stock movements.
34. Product orders are attached to active bookings, fulfilled immediately, and charged to the booking's folio. Standalone retail without a booking is outside v1.
35. An order has one line per product and a positive integer quantity. Each line snapshots its unit price.
36. Multi-item sales either complete entirely or leave no changes. Stock rows are locked in ascending product order. Stock cannot become negative.
37. Full-order returns restore stock and reverse the original charges exactly once while the folio is open. Partial returns and post-invoice returns are outside v1.
38. `inventory.quantity` is a maintained balance; `stock_movement` is its ledger. A reconciliation view compares the two.

## 6. Billing, payments, cancellation, and refunds

39. The folio is the central billing account. It belongs to one customer, hotel, and currency, and can combine multiple stays and events. No exclusive reservation/event parent constraint is used.
40. Booking prices and configured tax/cancellation rates are snapshotted. Monetary columns use exact NUMERIC values; NaN/infinite monetary values are rejected.
41. A charge has a typed, foreign-key-backed source: allocation, package sale, service usage, catering selection, order item, upgrade, cancellation, or original reversed charge. It never relies on an unenforced generic source-id pair.
42. Charge amount and tax are generated from snapshotted quantity, unit price, tax rate, and sign. Tax is rounded per charge. Folio totals and balance are derived from independent aggregates, avoiding join multiplication and stale total-update triggers.
43. Demo tax rate is 0%. The schema supports a configurable percentage and tests a nonzero rate. No legal tax rate or invoice-compliance claim is made.
44. An open folio accepts deposits before a final invoice. Payments represent successful, manually recorded receipts. Non-cash receipts require a unique external reference. No card credentials are stored.
45. Request keys make mutating operations idempotent. The same operation and exact payload returns its original result; a different payload using that key is rejected. Non-cash references also prevent duplicate recording with different request keys.
46. Cancellation is permitted only for a confirmed stay before arrival day, or a confirmed event before its start instant. Checked-in stays cannot use pre-arrival cancellation.
47. Cancellation reverses room, event, package, upgrade, and catering charges, then adds a fee of the snapshotted cancellation percentage (demo: 10%) of their pretax total. Fulfilled product orders remain payable unless explicitly returned. Consumed services are not reversed.
48. Cancelling and refunding are distinct actions. Cancellation releases resources and changes charges; a refund records money returned against an original payment.
49. Total refunds against a payment cannot exceed that payment. A refund also cannot exceed the folio's current credit. Partial refunds are supported and serialized under the folio lock.
50. Issuing the final invoice requires every attached booking to be completed or cancelled. Invoice identity, hotel details, currency, and totals are snapshots. Its line set is the now-frozen charge ledger linked through the folio.
51. Invoicing prevents further charge additions, reversals, or new bookings. Payments and appropriate refunds can still settle the account. Closing requires an invoice and exactly zero outstanding balance or customer credit.
52. Financial and audit records cannot be edited/deleted. Corrections use defined reversal/return/refund operations. Post-invoice corrections and formal credit notes are future scope; destructive cascades are not used.

## 7. Deliberate limits

No external booking channels, payment gateway, loyalty system, payroll, therapist/vehicle scheduling, stock transfers, multi-currency settlement, discount engine, split invoices, tax-law automation, or production authentication is part of this database milestone. These boundaries keep the demonstrable relational and OLTP behavior coherent. They are not claims that those capabilities have been implemented.

## Backend milestone update

The staff backend is now implemented. It uses scrypt password hashes, eight-hour opaque sessions stored as SHA-256 hashes, current account/staff checks, and logout revocation. The service has separate hotel_app, hotel_auth, and hotel_portal privileges. Staff account provisioning remains owner-controlled. The HTTP boundary requires string IDs and amounts, explicit timestamp offsets with at most three fractional second digits, and scoped retry keys. See backend-verification.md for executed checks; production deployment capabilities remain outside this milestone.

## Customer portal update

Guests may self-register, book one available room per reservation, view their own stays and folio totals, and cancel confirmed stays before arrival day. Each booking creates a new folio atomically. The existing cancellation policy and inventory exclusions remain authoritative. Guest sessions are separate from staff sessions; customer identity is resolved in the database, never accepted from request bodies. Registering with an existing contact email does not claim staff-managed or corporate reservations. See [customer portal design](customer-portal.md) for security and scope.

## Verified corporate portal update

Property administrators may approve a new corporate customer after documenting company identity and representative-authority checks. A bound work email and single-use 48-hour invitation activate one representative login. Account type is database-controlled. Corporate representatives use the customer sign-in, book and manage company stays, and view company billing. Suspension revokes sessions and invitations while preserving reservations. Existing individual accounts and historical corporate records are not silently merged. Full workflow and limits: [corporate access](corporate-access.md).
