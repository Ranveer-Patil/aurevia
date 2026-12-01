BEGIN;
SET search_path=hotel,public;
CREATE FUNCTION _allocation_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE b booking; r reservation; capacity_value integer; BEGIN
 IF NEW.purpose='stay' THEN
 SELECT * INTO STRICT b FROM booking WHERE id=NEW.booking_id;
 SELECT * INTO STRICT r FROM reservation WHERE booking_id=b.id;
 SELECT t.capacity INTO STRICT capacity_value FROM room x JOIN room_type t ON t.id=x.room_type_id WHERE x.id=NEW.room_id;
 IF NEW.check_in<r.check_in OR NEW.check_out>r.check_out OR NEW.occupants>capacity_value THEN RAISE EXCEPTION 'Allocation violates reservation dates or capacity'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER allocation_guard BEFORE INSERT OR UPDATE ON room_allocation FOR EACH ROW EXECUTE FUNCTION _allocation_guard();
CREATE FUNCTION _event_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE n integer; cap integer; BEGIN
 IF NEW.purpose='event' THEN
 SELECT attendees INTO STRICT n FROM event_reservation WHERE booking_id=NEW.booking_id;
 SELECT capacity INTO STRICT cap FROM event_space WHERE id=NEW.event_space_id;
 IF n>cap THEN RAISE EXCEPTION 'Event capacity exceeded'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER event_guard BEFORE INSERT OR UPDATE ON event_allocation FOR EACH ROW EXECUTE FUNCTION _event_guard();
CREATE FUNCTION _booking_complete_shape() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ BEGIN
 IF NEW.kind='stay' THEN
 IF NOT EXISTS(SELECT 1 FROM reservation WHERE booking_id=NEW.id) OR NOT EXISTS(SELECT 1 FROM room_allocation WHERE booking_id=NEW.id) THEN RAISE EXCEPTION 'Stay needs reservation details and an allocation'; END IF;
 ELSE
 IF NOT EXISTS(SELECT 1 FROM event_reservation WHERE booking_id=NEW.id) OR NOT EXISTS(SELECT 1 FROM event_allocation WHERE booking_id=NEW.id) THEN RAISE EXCEPTION 'Event needs details and an allocation'; END IF;
 END IF;
 RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER booking_complete_shape AFTER INSERT ON booking DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION _booking_complete_shape();
-- PostgreSQL numeric accepts NaN; monetary values and rates must be finite.
DO $$ DECLARE c record; BEGIN
 FOR c IN SELECT table_name,column_name FROM information_schema.columns
 WHERE table_schema='hotel' AND data_type='numeric' AND table_name IN (SELECT table_name FROM information_schema.tables WHERE table_schema='hotel' AND table_type='BASE TABLE') LOOP
 EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I CHECK (%I NOT IN (''NaN''::numeric,''Infinity''::numeric,''-Infinity''::numeric))',c.table_name,c.column_name||'_finite',c.column_name);
 END LOOP;
END $$;
-- Application connections execute audited operations; they cannot bypass the invariants.
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hotel_app') THEN CREATE ROLE hotel_app NOLOGIN; END IF; END $$;
REVOKE ALL ON SCHEMA hotel FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA hotel FROM PUBLIC,hotel_app;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA hotel FROM PUBLIC,hotel_app;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA hotel FROM PUBLIC,hotel_app;
GRANT USAGE ON SCHEMA hotel TO hotel_app;
DO $$ DECLARE f record; BEGIN
 FOR f IN SELECT p.oid::regprocedure signature FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='hotel' AND p.prosecdef AND left(p.proname,1)<>'_' LOOP
 EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO hotel_app',f.signature);
 END LOOP;
END $$;
ALTER DEFAULT PRIVILEGES IN SCHEMA hotel REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
COMMIT;
