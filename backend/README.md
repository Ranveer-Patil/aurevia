# Aurevia Operations API

NestJS + TypeScript backend for **Aurevia Hotels & Resorts**. The database remains the authority for booking, money, inventory, and lifecycle rules. React is not required to run or test this API.

## What is implemented

- Staff username/password login, opaque Bearer sessions, current-user lookup, and logout/revocation.
- Hotel assignment and role checks; actor identity comes from the session, never a request body.
- All business mutation operations exposed through validated REST endpoints.
- Scoped dashboards, booking details, catalogs, billing accounts, guests/customers, stock movements, reports, and availability.
- Exact BIGINT IDs and NUMERIC amounts retained as strings across HTTP.
- Idempotent transaction commands with retry keys scoped to staff, hotel, and operation.
- PostgreSQL transactions, bounded deadlock/serialization retries, and sanitized error responses.
- OpenAPI documentation and a local Swagger UI.

## Requirements

Use Node.js 22.12+ (an active supported LTS is preferred), npm, PostgreSQL 17, Python 3, and `psql`. Dependencies are locked in `package-lock.json`. The API has no ORM-generated schema or second copy of the transactional business rules.

From this directory:

```sh
npm ci --ignore-scripts
npm run build
```

## Database setup

Apply all migrations with the **database owner**, using the parent project's setup instructions:

```sh
cd ..
export PGDATABASE=hotel_demo
python3 scripts/migrate.py
# Run the seed only for a fresh database:
psql -X -v ON_ERROR_STOP=1 -f database/seeds/001_demo.sql
```

Migration 009 adds the customer portal. Migrations 005–008 add session storage, authorized read functions, URL/resource hotel checks, and a bounded allocation calendar. Existing numbered migrations remain unchanged. The seed property names are now Aurevia Pune and Aurevia Mumbai; existing databases retain their current property names unless an owner explicitly updates them.

Create a separate service login using an owner `psql` session:

```sql
CREATE ROLE aurevia_api LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE
  NOREPLICATION NOBYPASSRLS IN ROLE hotel_app, hotel_auth, hotel_portal;
GRANT CONNECT ON DATABASE hotel_demo TO aurevia_api;
\password aurevia_api
```

This role executes approved functions but has no direct domain-table access. The API refuses startup with a superuser, role-management account, or database-creation account. It also rejects hotel schema/object owners, direct table or column access, and access to private helper functions. Keep schema-owner credentials out of the API environment. `hotel_auth` permits the trusted service to look up password hashes and manage sessions through private functions; React must never receive the service credentials or database connection string.

## Create a staff login

The demo contains staff records but no usable passwords. Run the provisioning CLI with owner connection credentials and a password supplied through `HOTEL_USER_PASSWORD` or noninteractive standard input. A staff id from the seeded roles is required; there is no public staff sign-up endpoint. Guests register separately through `/api/v1/portal/register`.

```sh
cd backend
# Set PG* values to the database OWNER for this one command.
# Supply HOTEL_USER_PASSWORD in the environment, not as a command argument.
npm run create-user -- --staff-id 1 --username admin
```

After provisioning, configure the API with the **restricted service login**, not the owner. Copy `.env.example` to `.env` locally and fill in the database connection. Real `.env` files are ignored by git.

```sh
npm start
```

Default address: `http://127.0.0.1:3000`.

- `GET /api/v1/health/live` — process health.
- `GET /api/v1/health/ready` — database connectivity.
- `/docs` — interactive API documentation in development.
- `/openapi.json` — machine-readable contract when documentation is enabled.

`API_DOCS_ENABLED=false` disables live documentation. In production it is disabled unless explicitly enabled. `CORS_ORIGINS` is an exact comma-separated allowlist. Default origins are the local Vite development addresses.

## Authentication and transaction requests

Login:

```http
POST /api/v1/auth/login
Content-Type: application/json

{"username":"admin","password":"your-provisioned-password"}
```

Use the returned token in `Authorization: Bearer <token>`. Tokens expire after eight hours and logout revokes the active token. The database stores only token hashes. The server checks current account/staff state on each authenticated request.

Example reservation, after opening a folio:

```http
POST /api/v1/hotels/1/reservations
Authorization: Bearer <token>
Idempotency-Key: reservation-example-001
Content-Type: application/json

{
  "folioId": "1",
  "roomIds": ["1"],
  "checkIn": "2027-01-10",
  "checkOut": "2027-01-12",
  "occupantsPerRoom": 2
}
```

IDs must be positive decimal **strings**. Money must be a decimal **string** with at most two fractional digits, for example `"5000.00"`. Dates use `YYYY-MM-DD`; event timestamps require an explicit UTC offset or `Z` and at most three fractional second digits. Integer counts remain JSON numbers. Requests reject unrecognized fields, including attempted `actorId` injection.

Most mutations require an `Idempotency-Key` header of 8–128 permitted characters. Retry a request with the same key and payload after an uncertain network result. A changed payload with that key is rejected. Deterministic state operations such as check-in, completion, invoice issuance, and closure do not require a key because their database operations already handle repeated state transitions.

Responses use HTTP 200 consistently for successful commands and successful retries. Created ids are returned as `{"id":"123"}`; void operations return `{"ok":true}`. Read-model field names follow their PostgreSQL contracts (snake_case); request bodies use the documented API names. Catalog create/patch bodies retain their documented catalog field names.

Errors are returned as:

```json
{"error":{"code":"RESOURCE_CONFLICT","message":"The selected room or event space is no longer available for that period.","requestId":"..."}}
```

Validation errors can additionally include `details` with field paths. Every response includes `X-Request-Id`. The API does not return raw SQL, table constraint details, password hashes, or arbitrary PostgreSQL error messages.

## Tests

```sh
npm test
```

The HTTP integration runner creates a disposable database, applies migrations and seed data, provisions random-password staff accounts, starts the real HTTP server with a restricted database login, and runs workflows through HTTP:

```sh
# Supply the local PostgreSQL OWNER connection in PGHOST/PGPORT/PGUSER/PGPASSWORD.
# PGDATABASE is not the target: the runner chooses HOTEL_TEST_DB.
HOTEL_TEST_DB=aurevia_backend_test npm run test:e2e
```

The database name must end in `_test`. If that exact test database already exists, the runner refuses to replace it unless `HOTEL_TEST_RESET=1` is explicitly set. This option drops only the validated named disposable database. A reserved `aurevia_api_test` role is used for the API and its test-only password is regenerated. The test API process is stopped after the run; database fixtures remain for inspection. `TEST_API_PORT` defaults to 4317. Results are saved in `../docs/backend-e2e.tap`.

Original database regression tests remain in `../database/tests/run_tests.py` and should run against their own freshly seeded `_test` database. Do not run the database and HTTP suites against the same fixture database.

To regenerate the static API contract:

```sh
npm run export:openapi
```

## Deployment boundary

This is a tested academic backend, not a completed production deployment. Payments/refunds record successful manual receipts; no bank or card gateway is contacted. Email delivery, password recovery, MFA, public sign-up, multi-instance shared rate-limit storage, background session cleanup, HTTPS termination, backups, and operational monitoring are not configured here. Deploy initially as one process behind trusted HTTPS infrastructure; rate limiting is currently process-local and arbitrary proxy headers are not trusted.

Keep browser tokens in application memory during the frontend integration; a persistent-cookie design requires a separate CSRF/cookie security decision. Changing a database password/account requires owner tooling. Frontend design and implementation remain separate work.

## Allocation calendar

`GET /api/v1/hotels/{hotelId}/calendar?startDate=2027-01-01&endDate=2027-02-01&purpose=maintenance` lists blocks and allocations overlapping the half-open hotel-local date interval. Frontdesk and billing staff (and admins) may read it. Omit `purpose` for all allocations. The interval is limited to 366 days; `limit`/`offset` pagination applies. Each row returns its allocation `id`, `kind` (`room` or `event`), resource, state, dates/times, and optional booking id. Maintenance can be rediscovered here and released through the documented command route. Released allocations remain visible for history.
