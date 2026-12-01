# Verified corporate self-service

Corporate access uses the same customer sign-in page as individual accounts. Account type, company identity, and verification status come from PostgreSQL, not a user-selected signup field.

## Staff workflow

1. Sign in as a property administrator and open **Corporate access**.
2. Choose **Verify a company**. Enter the registered company, authorized representative, a work email without an existing portal login, optional phone/tax identifier, and a verification reference.
3. Independently check the company identity and the representative's authority. The required acknowledgment records that review; the app does not automatically validate government documents or email ownership.
4. Approval atomically creates a new corporate customer and approval record. The UI then issues an invitation. If invitation delivery fails, the approved account remains listed and the administrator can issue another code.
5. Share the activation page and single-use code through the verified contact channel. No email is sent by the application. Codes expire after 48 hours; replacing one revokes its predecessor.

The representative opens `/account/activate`, supplies the verified email and code, and chooses their own password. They subsequently use `/account/login`. The portal shows **Verified corporate account**, the company name, and its reservations and billing. Booking review explicitly names the company that will be billed. Individual accounts show **Personal account**.

An administrator can suspend or resume accounts approved by their property. Suspension revokes active sessions and unused invitations without cancelling reservations or changing bills. Resuming an activated account requires fresh sign-in; an unactivated account needs a new invitation. Other property administrators cannot manage the enrollment merely by substituting IDs.

## Database and API

Migration 010 adds `corporate_access`, `corporate_invitation`, and append-only `corporate_access_event` (47 domain tables total). Invitations store only SHA-256 hashes of 256-bit random codes. Account locks serialize activation, replacement, and suspension. Activation can create only one login per corporate customer. Email locks prevent a normal signup from claiming a reserved corporate invitation email. Public signup cannot assign corporate status.

Four administrator functions are granted to `hotel_app`; one activation function is granted to `hotel_portal`. Runtime service roles have no raw-table access. Corporate approval, invitation, activation, suspension, and resumption have retained audit events; guest booking activity is also append-only. Existing transactional booking/cancellation rules and company invoice snapshots are reused.

The scope is one approved representative per company account, with chain-wide stays and bills under that customer identity. Creating an enrollment makes a new billing identity. Existing customer records and personal logins are never automatically converted or merged by email or company name. Employee subaccounts, negotiated rates, corporate credit limits, and automated document verification are not implemented.

## Verification

`TEST_SUITE=corporate HOTEL_TEST_DB=<fresh_name_ending_in_test> npm run test:e2e --prefix backend` runs ten corporate workflow subtests, including admin-only approval, required verification, idempotency, property isolation, replacement, wrong-email/expired/reused codes, concurrent activation, company billing, suspension, and resumed access. All ten passed. Existing staff/customer HTTP tests also passed after migration 010 (35 subtests), together with eleven privilege/session checks. See `corporate-e2e.tap` and `backend-e2e.tap`.

Browser verification (2026-09-27): administrator sign-in, company approval with a verification reference, invitation issuance, bound-email activation, and the verified company portal were completed against the local API. The browser reported no JavaScript errors. The full database regression passed 97 checks after migration 010.
