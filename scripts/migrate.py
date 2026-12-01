#!/usr/bin/env python3
"""Apply checked-in SQL migrations atomically with SHA-256 drift checks. Requires psql."""
import hashlib, os, pathlib, subprocess, sys
root=pathlib.Path(__file__).resolve().parents[1]
if not os.environ.get('PGDATABASE'):
    sys.exit('Set PGDATABASE explicitly. This script never creates or drops databases.')
sql=["\\set ON_ERROR_STOP on", "BEGIN;", "SELECT pg_advisory_xact_lock(1809274321);",
     "CREATE TABLE IF NOT EXISTS public.hotel_schema_migration(version text PRIMARY KEY, sha256 text NOT NULL, applied_at timestamptz NOT NULL DEFAULT now());"]
for path in sorted((root/'database'/'migrations').glob('*.sql')):
    content=path.read_text(); digest=hashlib.sha256(content.encode()).hexdigest()
    body=content.strip()
    if not body.startswith('BEGIN;') or not body.endswith('COMMIT;'):
        sys.exit(f'Migration {path.name} must have BEGIN/COMMIT wrappers.')
    body=body[len('BEGIN;'):-len('COMMIT;')]
    version=path.name.replace("'", "''")
    sql += [f"SELECT EXISTS(SELECT 1 FROM public.hotel_schema_migration WHERE version='{version}') AS applied \\gset",
            "\\if :applied",
            f"DO $$ BEGIN IF (SELECT sha256 FROM public.hotel_schema_migration WHERE version='{version}') <> '{digest}' THEN RAISE EXCEPTION 'Migration checksum changed: {version}'; END IF; END $$;",
            "\\else",body,
            f"INSERT INTO public.hotel_schema_migration(version,sha256) VALUES('{version}','{digest}');", "\\endif"]
sql+=['COMMIT;']
result=subprocess.run(['psql','-X','-q','-v','ON_ERROR_STOP=1'],input='\n'.join(sql),text=True)
if result.returncode: sys.exit(result.returncode)
print('Migrations applied; recorded checksums verified.')
