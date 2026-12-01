BEGIN;
-- Pin internal helpers as well as public entry points to the private application schema.
ALTER FUNCTION hotel._authorize(bigint,bigint,text[]) SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._request(text,text,jsonb) SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._finish(text,text,jsonb,bigint,bigint,bigint) SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._lock_booking(bigint,bigint,text[]) SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._add_charge(bigint,text,bigint,text,numeric,numeric,numeric) SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._reverse_charge(bigint) SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._immutable() SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._charge_guard() SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._allocation_guard() SET search_path=hotel,pg_temp;
ALTER FUNCTION hotel._event_guard() SET search_path=hotel,pg_temp;
-- The index operator classes remain bound by OID after relocation.
CREATE SCHEMA IF NOT EXISTS hotel_extensions;
REVOKE ALL ON SCHEMA hotel_extensions FROM PUBLIC;
ALTER EXTENSION btree_gist SET SCHEMA hotel_extensions;
-- This owner-only ledger intentionally has no client-facing RLS policy.
ALTER TABLE public.hotel_schema_migration ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.hotel_schema_migration FROM PUBLIC;
COMMIT;
