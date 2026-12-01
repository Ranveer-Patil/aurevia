BEGIN;
SET search_path=hotel,public;
-- Whitelisted fields only; identifiers are quoted and all values stay parameters.
CREATE FUNCTION save_catalog(p_actor bigint,p_key text,p_hotel bigint,p_kind text,p_id bigint,p_values jsonb)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_kind,p_id,p_values); v bigint; allowed text[]; cols text; assignments text; exists_here boolean; data jsonb;
BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY[]::text[]);
 v:=_request(p_key,'save_catalog',j); IF v IS NOT NULL THEN RETURN v; END IF;
 CASE p_kind
 WHEN 'room_type' THEN allowed:=ARRAY['name','capacity','nightly_rate','upgrade_rank','active'];
 WHEN 'room' THEN allowed:=ARRAY['room_type_id','room_number','active'];
 WHEN 'facility' THEN allowed:=ARRAY['name','description','active'];
 WHEN 'service' THEN allowed:=ARRAY['name','unit_price','active'];
 WHEN 'accommodation_package' THEN allowed:=ARRAY['room_type_id','name','nights','price','active'];
 WHEN 'event_space' THEN allowed:=ARRAY['name','capacity','hourly_rate','active'];
 WHEN 'catering_package' THEN allowed:=ARRAY['name','price_per_plate','active'];
 ELSE RAISE EXCEPTION 'Unknown catalog'; END CASE;
 IF p_values IS NULL OR jsonb_typeof(p_values)<>'object' OR p_values='{}'::jsonb THEN RAISE EXCEPTION 'Catalog values must be a nonempty object'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(p_values) k WHERE NOT k=ANY(allowed)) THEN RAISE EXCEPTION 'Unrecognized or immutable catalog field'; END IF;
 IF p_id IS NOT NULL THEN
 EXECUTE format('SELECT true FROM hotel.%I WHERE id=$1 AND hotel_id=$2 FOR UPDATE',p_kind) INTO exists_here USING p_id,p_hotel;
 IF exists_here IS DISTINCT FROM true THEN RAISE EXCEPTION 'Catalog record does not belong to this hotel'; END IF;
 IF p_kind='room' AND p_values ? 'room_type_id' AND EXISTS(SELECT 1 FROM room_allocation WHERE room_id=p_id) AND (p_values->>'room_type_id')::bigint<>(SELECT room_type_id FROM room WHERE id=p_id) THEN RAISE EXCEPTION 'A room with allocation history cannot change type'; END IF;
 IF p_kind='room_type' AND EXISTS(SELECT 1 FROM room_allocation a JOIN room r ON r.id=a.room_id WHERE r.room_type_id=p_id) THEN
 IF (p_values ? 'capacity' AND (p_values->>'capacity')::integer<>(SELECT capacity FROM room_type WHERE id=p_id)) OR (p_values ? 'upgrade_rank' AND (p_values->>'upgrade_rank')::integer<>(SELECT upgrade_rank FROM room_type WHERE id=p_id)) THEN RAISE EXCEPTION 'Used room-type capacity and rank are immutable; create a new category'; END IF;
 END IF;
 IF p_kind='event_space' AND p_values ? 'capacity' AND (p_values->>'capacity')::integer<(SELECT max(e.attendees) FROM event_reservation e JOIN event_allocation a ON a.booking_id=e.booking_id WHERE a.event_space_id=p_id) THEN RAISE EXCEPTION 'Capacity cannot contradict existing event records'; END IF;
 SELECT string_agg(format('%I = r.%I',k,k),',') INTO assignments FROM jsonb_object_keys(p_values)k;
 EXECUTE format('UPDATE hotel.%I t SET %s FROM jsonb_populate_record(NULL::hotel.%I,$1) r WHERE t.id=$2 AND t.hotel_id=$3 RETURNING t.id',p_kind,assignments,p_kind) INTO v USING p_values,p_id,p_hotel;
 ELSE
 data:=p_values||jsonb_build_object('hotel_id',p_hotel);
 SELECT string_agg(format('%I',k),',') INTO cols FROM jsonb_object_keys(data)k;
 EXECUTE format('INSERT INTO hotel.%I (%s) SELECT %s FROM jsonb_populate_record(NULL::hotel.%I,$1) RETURNING id',p_kind,cols,cols,p_kind) INTO v USING data;
 END IF;
 RETURN _finish(p_key,'save_catalog',j,v,p_actor,p_hotel);
END $$;
CREATE FUNCTION set_package_service(p_actor bigint,p_key text,p_hotel bigint,p_package bigint,p_service bigint,p_quantity integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_package,p_service,p_quantity); v bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY[]::text[]);
 v:=_request(p_key,'set_package_service',j); IF v IS NOT NULL THEN RETURN v; END IF;
 PERFORM 1 FROM accommodation_package WHERE id=p_package AND hotel_id=p_hotel FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Package does not belong to hotel'; END IF;
 IF p_quantity IS NULL OR p_quantity<0 THEN RAISE EXCEPTION 'Invalid package service quantity'; END IF;
 IF p_quantity=0 THEN DELETE FROM package_service WHERE package_id=p_package AND service_id=p_service AND hotel_id=p_hotel;
 ELSE INSERT INTO package_service VALUES(p_package,p_service,p_hotel,p_quantity)
 ON CONFLICT(package_id,service_id) DO UPDATE SET quantity=EXCLUDED.quantity; END IF;
 RETURN _finish(p_key,'set_package_service',j,p_package,p_actor,p_hotel);
END $$;
CREATE FUNCTION create_customer(p_actor bigint,p_key text,p_hotel bigint,p_type text,p_name text,p_email text DEFAULT NULL,p_phone text DEFAULT NULL,p_company text DEFAULT NULL,p_tax_id text DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_type,p_name,p_email,p_phone,p_company,p_tax_id); v bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk']);
 v:=_request(p_key,'create_customer',j); IF v IS NOT NULL THEN RETURN v; END IF;
 INSERT INTO customer(customer_type,display_name,email,phone,company_name,tax_identifier) VALUES(p_type,p_name,p_email,p_phone,p_company,p_tax_id) RETURNING id INTO v;
 RETURN _finish(p_key,'create_customer',j,v,p_actor,p_hotel);
END $$;
CREATE FUNCTION create_guest(p_actor bigint,p_key text,p_hotel bigint,p_name text,p_email text DEFAULT NULL,p_phone text DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_name,p_email,p_phone); v bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk']);
 v:=_request(p_key,'create_guest',j); IF v IS NOT NULL THEN RETURN v; END IF;
 INSERT INTO guest(full_name,email,phone) VALUES(p_name,p_email,p_phone) RETURNING id INTO v;
 RETURN _finish(p_key,'create_guest',j,v,p_actor,p_hotel);
END $$;
CREATE FUNCTION create_product(p_actor bigint,p_key text,p_hotel bigint,p_name text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_name); v bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['inventory']);
 v:=_request(p_key,'create_product',j); IF v IS NOT NULL THEN RETURN v; END IF;
 IF p_name IS NULL OR btrim(p_name)='' THEN RAISE EXCEPTION 'Product name required'; END IF;
 INSERT INTO product(name) VALUES(p_name) RETURNING id INTO v;
 RETURN _finish(p_key,'create_product',j,v,p_actor,p_hotel);
END $$;
CREATE FUNCTION configure_inventory(p_actor bigint,p_key text,p_hotel bigint,p_product bigint,p_price numeric,p_reorder integer,p_active boolean DEFAULT true) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_product,p_price,p_reorder,p_active); v bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['inventory']);
 v:=_request(p_key,'configure_inventory',j); IF v IS NOT NULL THEN RETURN v; END IF;
 INSERT INTO inventory(hotel_id,product_id,unit_price,reorder_level,active) VALUES(p_hotel,p_product,p_price,p_reorder,p_active)
 ON CONFLICT(hotel_id,product_id) DO UPDATE SET unit_price=EXCLUDED.unit_price,reorder_level=EXCLUDED.reorder_level,active=EXCLUDED.active;
 RETURN _finish(p_key,'configure_inventory',j,p_product,p_actor,p_hotel);
END $$;
-- New functions remain private until granted; helper/trigger functions never qualify.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA hotel FROM PUBLIC;
DO $$ DECLARE f record; BEGIN
 FOR f IN SELECT p.oid::regprocedure signature FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='hotel' AND p.prosecdef AND left(p.proname,1)<>'_' LOOP
 EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO hotel_app',f.signature);
 END LOOP;
END $$;
COMMIT;
