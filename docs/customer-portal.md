# Customer portal design and verification

The public experience is customer-first. Header navigation leads to Explore stays, My stays, and guest sign-in. Staff access is in the footer and at `/staff/login`; the operations desk stays behind staff authentication and assigned property roles.

## Database boundary

Migration 009 adds `customer_user`, `customer_session`, `portal_service`, and `customer_activity`. Migration 010 adds three corporate access tables (47 domain tables total). The `hotel_portal` NOLOGIN role can only execute twelve explicit portal functions. It cannot read or change raw tables or execute private helpers. The trusted API runtime inherits `hotel_app`, `hotel_auth`, and `hotel_portal`; browser clients receive no PostgreSQL credentials.

Each portal user maps to exactly one customer. Public signup creates an individual; migration 010 adds administrator-approved corporate activation. See [corporate access](corporate-access.md). Registration always creates a new identity, so an email match cannot claim an existing front-desk or corporate customer. Scrypt passwords and hashed, revocable eight-hour bearer sessions mirror staff authentication while remaining separate. Every protected database function resolves the current customer from the guest session. Foreign customer bookings return the same 404 as missing bookings.

A guest selects a hotel, dates, occupancy, and room category. PostgreSQL locks an available room, creates the folio, books that physical room, posts charges, and records guest activity in one transaction. Temporal exclusions prevent overlapping active allocations, including competition with the staff desk. Failed work rolls back. Retry keys are scoped by customer and return the original committed result for an identical request.

Guest cancellation uses the existing booking cancellation transaction: only confirmed stays before arrival day, applicable charge reversals, snapshotted cancellation fee, and inventory release. It does not issue a payment refund. A technical staff identity invokes established operations, while `customer_activity` identifies the actual guest account responsible.

## Implemented scope

Self-registration/sign-in/logout, active property discovery, authenticated availability, one-room booking, owned stay lists/details, recorded bill totals and charge lines, and eligible cancellation. Staff operations remain available at `/app` with existing permissions. No online payment, email verification, password recovery, automated linking of existing reservations, or public deployment is included. Browser sessions currently reset on full reload.

## Executed evidence (2026-09-26)

- HTTP suite: 35 workflow subtests passed (27 staff, 8 customer), with 11 additional runtime privilege/session checks.
- Customer checks: authentication, strict inputs, actor injection rejection, booking retries, changed-payload rejection, ownership isolation, idempotent cancellation, and logout revocation.
- Database regression after migration 009: 97 passed, including five concurrency scenarios.
- Backend unit checks: 8 passed. Frontend helper checks: 5 passed. Both TypeScript builds passed.
- Local browser: fictional guest registration, room search, suite booking, bill display, and cancellation verified against the live local API. A ₹18,000 stay became a ₹1,800 cancellation balance under the seeded 10% policy.

Desktop and 390-pixel mobile layouts were inspected with no horizontal overflow on the homepage; below-the-fold reveals activated on scroll, and the footer reached the separate staff sign-in page.

Raw automated evidence is in `backend-e2e.tap`, `backend-boundary-tests.json`, and `test-results.json`. These checks validate the tested academic flows; they are not a claim of production certification.
