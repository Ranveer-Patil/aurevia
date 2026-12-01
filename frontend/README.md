# Aurevia website

React 19, TypeScript, Vite, and React Router. Public pages emphasize discovering and booking stays. Staff access is a small footer link and a direct `/staff/login` route.

## Routes

| Route | Experience |
|---|---|
| `/` | Luxury landing page, original property imagery, scroll reveals |
| `/stays` | Property selection, date search, room categories, booking review |
| `/account/register` and `/account/login` | Separate guest registration and sign-in |
| `/account/stays` | Guest's own reservations |
| `/account/stays/:id` | Stay details, recorded bill, eligible cancellation |
| `/account/activate` | Activate an administrator-approved corporate invitation |
| `/app/corporate` | Property administrator company approval and access management |
| `/staff/login` | Staff sign-in |
| `/app` | Authorized property operations |

`/login` redirects to guest sign-in. Staff APIs still enforce authentication, hotel scope, and roles regardless of whether links are visible.

## Local setup

From the project root, with PostgreSQL running and owner PGHOST/PGPORT/PGUSER configured:

```sh
npm ci --prefix backend
npm ci --prefix frontend
npm run build --prefix backend
node scripts/setup-local-demo.cjs
node scripts/start-local.cjs
```

The setup creates the fictional `aurevia_local_demo` database once and stores randomly generated staff access in `.local/demo-access.json`. Keep that file private; it is excluded from archives and version control. Existing installations should apply outstanding migrations using `PGDATABASE=aurevia_local_demo python3 scripts/migrate.py` and grant `hotel_portal` to their restricted runtime login. Do not reseed an existing database.

Open http://127.0.0.1:5173/. Create a guest account using the website, or use the private generated staff credentials at `/staff/login`. The API listens on loopback port 3000; Vite proxies `/api` to it.

## Verification and behavior

```sh
npm test --prefix frontend
npm run build --prefix frontend
```

Tests cover exact large monetary values, calendar arithmetic, property timezone conversion, and idempotent retry behavior. Browser checks cover guest registration, property selection, booking, cancellation, and staff entry.

Sessions are held in memory and sign out on a full reload. An uncertain write can be retried with the same key while its form remains mounted; after closing or reloading, check the recorded reservations or ledger before resubmitting. Production hosting, email verification/recovery, payment gateways, and persistent browser sessions are outside this local academic build.

The warm ivory/charcoal/brass palette uses Bodoni Moda headings and Manrope controls, with local serif/sans fallbacks when Google Fonts is unavailable. Six original generated images depict fictional Aurevia spaces. Scroll reveals and page transitions respect reduced-motion preferences.

For the Render/Vercel/Supabase configuration, see [deployment](../docs/deployment.md).
