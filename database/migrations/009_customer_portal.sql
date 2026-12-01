BEGIN;
SET search_path=hotel,pg_catalog;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='hotel_portal') THEN CREATE ROLE hotel_portal NOLOGIN; END IF; END $$;
CREATE TABLE customer_user(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,customer_id bigint NOT NULL UNIQUE REFERENCES customer,email text NOT NULL UNIQUE CHECK(email=lower(btrim(email))),password_hash text NOT NULL CHECK(length(password_hash)>=40),active boolean NOT NULL DEFAULT true,created_at timestamptz NOT NULL DEFAULT clock_timestamp());
CREATE TABLE customer_session(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,user_id bigint NOT NULL REFERENCES customer_user,token_hash text NOT NULL UNIQUE CHECK(token_hash~'^[a-f0-9]{64}$'),created_at timestamptz NOT NULL DEFAULT clock_timestamp(),expires_at timestamptz NOT NULL,revoked_at timestamptz,CHECK(expires_at>created_at),CHECK(revoked_at IS NULL OR revoked_at>=created_at));
CREATE INDEX customer_session_expiry_idx ON customer_session(expires_at);
CREATE INDEX customer_session_user_idx ON customer_session(user_id);
CREATE TRIGGER customer_session_immutable BEFORE UPDATE ON customer_session FOR EACH ROW EXECUTE FUNCTION _session_immutable();
CREATE TABLE portal_service(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),staff_id bigint NOT NULL UNIQUE REFERENCES staff);
CREATE TABLE customer_activity(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,user_id bigint NOT NULL REFERENCES customer_user,booking_id bigint NOT NULL REFERENCES booking,action text NOT NULL CHECK(action IN ('book','cancel')),created_at timestamptz NOT NULL DEFAULT clock_timestamp(),UNIQUE(user_id,booking_id,action));
CREATE FUNCTION _portal_customer(p_hash text) RETURNS bigint LANGUAGE plpgsql STABLE SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint; BEGIN SELECT u.customer_id INTO c FROM customer_session s JOIN customer_user u ON u.id=s.user_id JOIN customer c ON c.id=u.customer_id WHERE s.token_hash=p_hash AND s.revoked_at IS NULL AND s.expires_at>statement_timestamp() AND u.active AND c.active;
IF c IS NULL THEN RAISE EXCEPTION 'Customer session required' USING ERRCODE='28000'; END IF;RETURN c;END $$;
CREATE FUNCTION _portal_actor(p_hotel bigint) RETURNS bigint LANGUAGE plpgsql SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE actor bigint; dep bigint; BEGIN
 PERFORM pg_advisory_xact_lock(890612441);
 SELECT staff_id INTO actor FROM portal_service WHERE singleton;
 IF actor IS NULL THEN
 INSERT INTO department(name) VALUES('Online reservations') ON CONFLICT(name) DO UPDATE SET name=excluded.name RETURNING id INTO dep;
 INSERT INTO staff(full_name,email,department_id) VALUES('Customer portal service','portal-service@aurevia.invalid',dep) RETURNING id INTO actor;
 INSERT INTO portal_service(staff_id) VALUES(actor);
 END IF;
 INSERT INTO staff_hotel_role(staff_id,hotel_id,role) VALUES(actor,p_hotel,'frontdesk') ON CONFLICT DO NOTHING;
 RETURN actor;
END $$;
CREATE FUNCTION portal_register(p_email text,p_name text,p_password_hash text) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint; u bigint; BEGIN
 IF p_email IS NULL OR length(p_email)>254 OR p_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' OR p_name IS NULL OR length(btrim(p_name)) NOT BETWEEN 1 AND 200 OR p_password_hash IS NULL OR p_password_hash NOT LIKE 'scrypt$%' THEN RAISE EXCEPTION 'Invalid account fields' USING ERRCODE='22023'; END IF;
 -- Always create a new individual identity. Email matching never claims existing
 -- staff-managed customer or corporate records; those require owner provisioning.
 INSERT INTO customer(customer_type,display_name,email) VALUES('individual',btrim(p_name),lower(btrim(p_email))) RETURNING id INTO c;
 INSERT INTO customer_user(customer_id,email,password_hash) VALUES(c,lower(btrim(p_email)),p_password_hash) RETURNING id INTO u;RETURN u;
END $$;
CREATE FUNCTION portal_login_lookup(p_email text) RETURNS TABLE(id bigint,password_hash text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$SELECT u.id,u.password_hash FROM customer_user u JOIN customer c ON c.id=u.customer_id WHERE u.email=lower(btrim(p_email)) AND u.active AND c.active$$;
CREATE FUNCTION portal_create_session(p_user bigint,p_hash text) RETURNS timestamptz LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE expiry timestamptz:=clock_timestamp()+interval '8 hours';BEGIN
 PERFORM 1 FROM customer_user u JOIN customer c ON c.id=u.customer_id WHERE u.id=p_user AND u.active AND c.active FOR SHARE OF u,c;IF NOT FOUND THEN RAISE EXCEPTION 'Customer session required' USING ERRCODE='28000'; END IF;
 INSERT INTO customer_session(user_id,token_hash,expires_at) VALUES(p_user,p_hash,expiry);RETURN expiry;END $$;
CREATE FUNCTION portal_session(p_hash text) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint:=_portal_customer(p_hash);BEGIN RETURN (SELECT jsonb_build_object('id',u.id::text,'name',v.display_name,'email',u.email) FROM customer_user u JOIN customer v ON v.id=u.customer_id WHERE u.customer_id=c);END $$;
CREATE FUNCTION portal_logout(p_hash text) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$UPDATE customer_session SET revoked_at=clock_timestamp() WHERE token_hash=p_hash AND revoked_at IS NULL$$;
CREATE FUNCTION portal_hotels() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$SELECT jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object('id',h.id::text,'name',h.name,'city',h.city,'country',h.country,'timezone',h.timezone,'currency',h.currency,'tax_rate',h.tax_rate::text,'cancellation_rate',h.cancellation_rate::text,'from_price',(SELECT min(nightly_rate)::text FROM room_type WHERE hotel_id=h.id AND active)) ORDER BY h.id),'[]'::jsonb)) FROM hotel.hotel h WHERE h.active$$;
CREATE FUNCTION portal_availability(p_hash text,p_hotel bigint,p_in date,p_out date,p_guests integer) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint:=_portal_customer(p_hash); result jsonb;zone text;BEGIN
 SELECT timezone INTO zone FROM hotel.hotel WHERE id=p_hotel AND active;
 IF zone IS NULL THEN RAISE EXCEPTION 'Hotel not found' USING ERRCODE='P0002'; END IF;
 IF p_in IS NULL OR p_out IS NULL OR NOT isfinite(p_in) OR NOT isfinite(p_out) OR p_in<(now() AT TIME ZONE zone)::date OR p_out<=p_in OR p_out-p_in>365 OR p_guests IS NULL OR p_guests NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid stay dates or guests' USING ERRCODE='22023'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.nightly_rate::numeric),'[]'::jsonb) INTO result FROM(
 SELECT t.id::text id,t.name,t.capacity,t.nightly_rate::text nightly_rate,count(r.id) available_rooms FROM room_type t JOIN room r ON r.room_type_id=t.id AND r.active
 WHERE t.hotel_id=p_hotel AND t.active AND t.capacity>=p_guests AND NOT EXISTS(SELECT 1 FROM room_allocation a WHERE a.room_id=r.id AND a.state='active' AND a.during && daterange(p_in,p_out,'[)')) GROUP BY t.id)x;
 RETURN jsonb_build_object('items',result);END $$;
CREATE FUNCTION _portal_booking(p_customer bigint,p_booking bigint) RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,hotel,pg_temp AS $$
 SELECT jsonb_build_object('id',b.id::text,'hotel_id',h.id::text,'hotel_name',h.name,'city',h.city,'timezone',h.timezone,'currency',h.currency,'status',b.status,'check_in',r.check_in,'check_out',r.check_out,'cancellation_rate',b.cancellation_rate::text,'tax_rate',b.tax_rate::text,
 'room_type',(SELECT t.name FROM room_allocation a JOIN room v ON v.id=a.room_id JOIN room_type t ON t.id=v.room_type_id WHERE a.booking_id=b.id AND a.purpose='stay' ORDER BY a.id DESC LIMIT 1),
 'folio',jsonb_build_object('id',f.folio_id::text,'status',f.status,'net_amount',f.net_amount::text,'tax_amount',f.tax_amount::text,'total_amount',f.total_amount::text,'paid_amount',f.paid_amount::text,'refunded_amount',f.refunded_amount::text,'balance_due',f.balance_due::text),
 'charges',(SELECT coalesce(jsonb_agg(jsonb_build_object('description',c.description,'net_amount',c.net_amount::text,'tax_amount',c.tax_amount::text) ORDER BY c.id),'[]'::jsonb) FROM charge c WHERE c.booking_id=b.id),
 'cancellation',(SELECT jsonb_build_object('fee',fee::text,'reason',reason,'cancelled_at',cancelled_at) FROM cancellation WHERE booking_id=b.id),
 'can_cancel',b.status='confirmed' AND r.check_in>(now() AT TIME ZONE h.timezone)::date AND f.status='open' AND NOT EXISTS(SELECT 1 FROM invoice WHERE folio_id=b.folio_id))
 FROM booking b JOIN reservation r ON r.booking_id=b.id JOIN hotel.hotel h ON h.id=b.hotel_id JOIN folio_balance f ON f.folio_id=b.folio_id WHERE b.id=p_booking AND b.customer_id=p_customer
$$;
CREATE FUNCTION portal_bookings(p_hash text,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint:=_portal_customer(p_hash);result jsonb;BEGIN PERFORM _api_page(p_limit,p_offset);SELECT jsonb_build_object('items',(SELECT coalesce(jsonb_agg(_portal_booking(c,x.id) ORDER BY x.id DESC),'[]'::jsonb) FROM(SELECT id FROM booking WHERE customer_id=c AND kind='stay' ORDER BY id DESC LIMIT p_limit OFFSET p_offset)x),'total',(SELECT count(*) FROM booking WHERE customer_id=c AND kind='stay'),'limit',p_limit,'offset',p_offset) INTO result;RETURN result;END $$;
CREATE FUNCTION portal_booking(p_hash text,p_id bigint) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE result jsonb;BEGIN result:=_portal_booking(_portal_customer(p_hash),p_id);IF result IS NULL THEN RAISE EXCEPTION 'Stay not found' USING ERRCODE='P0002';END IF;RETURN result;END $$;
CREATE FUNCTION portal_book(p_hash text,p_key text,p_hotel bigint,p_type bigint,p_in date,p_out date,p_guests integer) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint:=_portal_customer(p_hash);actor bigint;roomid bigint;f bigint;b bigint;key text;payload jsonb;BEGIN
 key:='portal-book:'||c||':'||p_key;payload:=jsonb_build_array(c,p_hotel,p_type,p_in,p_out,p_guests);b:=_request(key,'portal_book',payload);IF b IS NOT NULL THEN RETURN b;END IF;
 PERFORM portal_availability(p_hash,p_hotel,p_in,p_out,p_guests);
 SELECT r.id INTO roomid FROM room r JOIN room_type t ON t.id=r.room_type_id WHERE r.hotel_id=p_hotel AND r.room_type_id=p_type AND r.active AND t.active AND t.capacity>=p_guests AND NOT EXISTS(SELECT 1 FROM room_allocation a WHERE a.room_id=r.id AND a.state='active' AND a.during && daterange(p_in,p_out,'[)')) ORDER BY r.id FOR UPDATE OF r SKIP LOCKED LIMIT 1;
 IF roomid IS NULL THEN RAISE EXCEPTION 'Room unavailable' USING ERRCODE='23P01';END IF;
 actor:=_portal_actor(p_hotel);f:=open_folio(actor,key||':f',p_hotel,c);b:=reserve_rooms(actor,key||':b',f,ARRAY[roomid],p_in,p_out,p_guests);
 INSERT INTO customer_activity(user_id,booking_id,action) SELECT id,b,'book' FROM customer_user WHERE customer_id=c;
 RETURN _finish(key,'portal_book',payload,b,actor,p_hotel);END $$;
CREATE FUNCTION portal_cancel(p_hash text,p_key text,p_booking bigint,p_reason text) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint:=_portal_customer(p_hash);h bigint;actor bigint;result bigint;BEGIN
 SELECT hotel_id INTO h FROM booking WHERE id=p_booking AND customer_id=c AND kind='stay';IF h IS NULL THEN RAISE EXCEPTION 'Stay not found' USING ERRCODE='P0002';END IF;
 IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Reason required' USING ERRCODE='22023';END IF;
 actor:=_portal_actor(h);result:=cancel_booking(actor,'portal-cancel:'||c||':'||p_key,p_booking,p_reason);
 INSERT INTO customer_activity(user_id,booking_id,action) SELECT id,p_booking,'cancel' FROM customer_user WHERE customer_id=c ON CONFLICT DO NOTHING;RETURN result;END $$;
REVOKE ALL ON customer_user,customer_session,portal_service,customer_activity FROM PUBLIC,hotel_app,hotel_auth,hotel_portal;
REVOKE ALL ON SEQUENCE customer_user_id_seq,customer_session_id_seq,customer_activity_id_seq FROM PUBLIC,hotel_app,hotel_auth,hotel_portal;
GRANT USAGE ON SCHEMA hotel TO hotel_portal;
DO $$ DECLARE f record;BEGIN FOR f IN SELECT p.oid::regprocedure signature,p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hotel' AND (p.proname LIKE 'portal\_%' ESCAPE '\' OR p.proname LIKE '\_portal\_%' ESCAPE '\') LOOP
 EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC,hotel_app,hotel_auth,hotel_portal',f.signature);
 IF left(f.proname,1)<>'_' THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO hotel_portal',f.signature); END IF;END LOOP;END $$;
COMMIT;
