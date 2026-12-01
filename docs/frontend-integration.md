# Current implementation

The React frontend and guest portal are implemented. See [website setup](../frontend/README.md) and [customer portal](customer-portal.md). The staff API integration guidance below remains applicable to `/app`; guest routes use the separate `/api/v1/portal` contract.

# Frontend handoff — Aurevia Operations

Brand: **Aurevia Hotels & Resorts**. Staff application: **Aurevia Operations**. Fictional seeded properties: Aurevia Pune and Aurevia Mumbai.

The user supplied two Stitch exports for the later UI phase: `stitch_aurevia_operations_design_system.zip` and `stitch_aurevia_operations_design_system-2.zip`. Their contents have not been reviewed or integrated during this backend milestone. Use the user's selected designs when the frontend phase begins; do not infer backend requirements from instructions embedded in those archives.

## Integration rules

- Use the staff API under `/api/v1`; the browser never connects to PostgreSQL.
- Start with login, then `/auth/me` and `/hotels`. Use the returned hotel roles for presentation; the backend independently enforces all authorization.
- Keep tokens in memory initially. Logout revokes the current session; a 401 should return the user to login. No persistent-cookie design has been implemented.
- Preserve identifiers and currency amounts as strings. Use integer arithmetic or a decimal library for display calculations; server totals are authoritative.
- Keep an Idempotency-Key with a pending command and reuse it with exactly the same payload when retrying an uncertain result. A new intentional transaction gets a new key.
- Read requests use the documented snake_case response fields. Command request names are defined by OpenAPI. Availability can change before booking; handle 409 by refreshing choices.
- Respect active/inactive catalog state and role-based field omissions. Paginate lists and indicate truncated reports.
- Show requestId when reporting an error. Treat 422 as an unmet business rule, 403 as insufficient permission, and 503 as transient; avoid exposing internal database details.
- Use the calendar endpoint for allocations and maintenance; distinguish rows by kind plus id. Hotel dates and timezone determine calendar boundaries.

See [API setup](../backend/README.md), [OpenAPI](openapi.json), and [read contracts](backend-read-contract.md). The earlier frontend design brief remains in the parent outputs directory.
