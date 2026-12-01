# Deployment: GitHub, Render, Vercel, and Supabase

Target: private GitHub repository `Punit1787/aurevia`, Render Node web service, Vercel Vite frontend, and the dedicated Supabase project `Aurevia`. Local credentials and customer test data are not deployment credentials or migration input.

## Database initialization (owner-only)

Use a dedicated empty database/project. Never point setup at an unrelated existing application. Provision `btree_gist` in `public` before the first migration; migration 001 expects its operator classes on that search path. If the extension already exists in another schema, inspect it before making changes. Apply the migration runner using the owner connection and TLS. A Supabase session pooler on port 5432 works from IPv4-only hosts; copy the actual host from the dashboard rather than deriving it from the region.

```sh
# Set owner PGHOST, PGPORT, PGDATABASE, PGUSER, PGPASSWORD and PGSSLMODE securely.
python3 scripts/migrate.py
# Only on the fresh fictional demonstration deployment:
psql -X -v ON_ERROR_STOP=1 -f database/seeds/002_cloud_catalog.sql
```

Create a separate runtime login with membership in `hotel_app`, `hotel_auth`, and `hotel_portal`, but without ownership, table access, CREATE privileges, or elevated PostgreSQL attributes. Use a newly generated password, never the local demo password. Provision a fresh administrator with the owner-only backend CLI. Keep the owner connection entirely outside the running API and frontend.

For a Supabase session pooler, use username `aurevia_api.<project-ref>` rather than the owner's `postgres.<project-ref>`. The database role itself is `aurevia_api`. Use TLS certificate verification (`sslmode=verify-full`); provide the provider's CA PEM through `DATABASE_SSL_CA` if necessary. The optional CA setting keeps certificate verification enabled.

The frontend talks only to NestJS. Do not expose the `hotel` schema through the Supabase Data API, and do not grant `anon` or `authenticated` raw table/function access. The final hardening migration moves `btree_gist` into the private `hotel_extensions` schema and pins internal helper search paths. The owner-only migration ledger has RLS enabled with no client policies; the corresponding informational advisor finding is intentional.

## Render

The root `render.yaml` defines a free Node service with:

- Root directory `backend`, build `npm ci --include=dev && npm run build`, start `npm start`.
- `HOST=0.0.0.0`; Render supplies `PORT`.
- `NODE_ENV=production`, `API_DOCS_ENABLED=false`, `DB_POOL_MAX=5`.
- Secret `DATABASE_URL` using the restricted database login.
- `CORS_ORIGINS` set to the exact deployed Vercel origin (no trailing slash or wildcard).
- `TRUST_PROXY_HOPS=1` for the platform proxy. Verify the deployed proxy path before changing this; local direct connections use 0.
- Health check `/api/v1/health/ready`.

Do not run owner migrations in the API startup command. A free service can sleep when idle, so the first request may need a retry while it wakes.

## Vercel

Import the same private repository, select root directory `frontend`, and use its Vite configuration. Set public build variable `VITE_API_BASE` to the actual Render HTTPS origin followed by `/api/v1`. Vercel builds reject a missing or malformed API URL. The `vercel.json` fallback serves client-side routes such as `/account/login` and `/staff/login` when opened directly.

Never put database credentials, staff passwords, service tokens, or owner secrets into any `VITE_*` variable. Add the final Vercel origin to Render's CORS allowlist. Additional preview domains require explicit configuration; production does not allow every Vercel preview origin automatically.

## Release checks

GitHub Actions runs backend/frontend checks, both HTTP suites, and the PostgreSQL transaction regression against disposable CI databases. Exclude `.local`, `.env`, private keys, build output, dependencies, and provider metadata from Git. Deploy only committed source.

Verify readiness, active hotel discovery, guest signup, individual booking/cancellation, staff sign-in, and corporate approval/activation against the actual URLs after deployment. Export a database backup before later schema changes. No cloud deployment is confirmed until the URLs and live API behavior have been checked.

Official references: [Render Node deployments](https://render.com/docs/deploy-node-express-app), [Vite on Vercel](https://vercel.com/docs/frameworks/frontend/vite), [Supabase PostgreSQL connections](https://supabase.com/docs/guides/database/connecting-to-postgres).
