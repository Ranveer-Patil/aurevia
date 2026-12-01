BEGIN;
SET search_path=hotel,public;

CREATE FUNCTION _authorize(p_actor bigint,p_hotel bigint,p_roles text[]) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM staff s JOIN staff_hotel_role r ON r.staff_id=s.id
 WHERE s.id=p_actor AND s.active AND r.hotel_id=p_hotel AND (r.role='admin' OR r.role=ANY(p_roles))) THEN
 RAISE EXCEPTION 'Not authorized for this hotel or operation' USING ERRCODE='42501'; END IF;
END $$;
CREATE FUNCTION _request(p_key text,p_operation text,p_payload jsonb) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE r request_log;
BEGIN
 IF p_key IS NULL OR length(p_key) NOT BETWEEN 8 AND 200 THEN RAISE EXCEPTION 'Request key must contain 8 to 200 characters'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_key,0));
 SELECT * INTO r FROM request_log WHERE request_key=p_key;
 IF FOUND THEN
 IF r.operation<>p_operation OR r.payload<>p_payload THEN RAISE EXCEPTION 'Request key reused with different input'; END IF;
 RETURN r.result_id;
 END IF;
 RETURN NULL;
END $$;
CREATE FUNCTION _finish(p_key text,p_op text,p_payload jsonb,p_id bigint,p_actor bigint,p_hotel bigint) RETURNS bigint
LANGUAGE plpgsql AS $$ BEGIN
 INSERT INTO request_log VALUES(p_key,p_op,p_payload,p_id,now());
 INSERT INTO audit_log(operation,actor_id,hotel_id,entity_id) VALUES(p_op,p_actor,p_hotel,p_id);
 RETURN p_id;
END $$;
CREATE FUNCTION _lock_booking(p_id bigint,p_actor bigint,p_roles text[]) RETURNS booking
LANGUAGE plpgsql AS $$ DECLARE b booking; BEGIN
 SELECT * INTO STRICT b FROM booking WHERE id=p_id;
 PERFORM _authorize(p_actor,b.hotel_id,p_roles);
 PERFORM 1 FROM folio WHERE id=b.folio_id FOR UPDATE;
 SELECT * INTO STRICT b FROM booking WHERE id=p_id FOR UPDATE;
 IF (SELECT status FROM folio WHERE id=b.folio_id)<>'open' THEN RAISE EXCEPTION 'Folio is not open'; END IF;
 RETURN b;
END $$;
CREATE FUNCTION _add_charge(p_booking bigint,p_kind text,p_source bigint,p_description text,p_qty numeric,p_price numeric,p_tax numeric DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql AS $$ DECLARE b booking; v_id bigint; BEGIN
 SELECT * INTO STRICT b FROM booking WHERE id=p_booking;
 INSERT INTO charge(hotel_id,folio_id,booking_id,kind,description,quantity,unit_price,tax_rate,sign,
 allocation_id,event_allocation_id,package_booking_id,service_usage_id,event_catering_id,order_item_id,upgrade_id,cancellation_id,reversal_of)
 VALUES(b.hotel_id,b.folio_id,b.id,p_kind,p_description,p_qty,p_price,coalesce(p_tax,b.tax_rate),
 CASE WHEN p_kind='reversal' THEN -1 ELSE 1 END,
 CASE WHEN p_kind='room' THEN p_source END,CASE WHEN p_kind='event' THEN p_source END,
 CASE WHEN p_kind='package' THEN p_source END,CASE WHEN p_kind='service' THEN p_source END,
 CASE WHEN p_kind='catering' THEN p_source END,CASE WHEN p_kind='product' THEN p_source END,
 CASE WHEN p_kind='upgrade' THEN p_source END,CASE WHEN p_kind='cancellation' THEN p_source END,
 CASE WHEN p_kind='reversal' THEN p_source END) RETURNING id INTO v_id;
 RETURN v_id;
END $$;
CREATE FUNCTION _reverse_charge(p_charge bigint) RETURNS bigint LANGUAGE plpgsql AS $$ DECLARE c charge; BEGIN
 SELECT * INTO STRICT c FROM charge WHERE id=p_charge;
 RETURN _add_charge(c.booking_id,'reversal',c.id,'Reversal: '||c.description,c.quantity,c.unit_price,c.tax_rate);
END $$;
CREATE FUNCTION _immutable() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
 RAISE EXCEPTION '% records are immutable; use an explicit compensating operation',TG_TABLE_NAME;
END $$;
CREATE FUNCTION _charge_guard() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE c charge; BEGIN
 PERFORM 1 FROM folio WHERE id=NEW.folio_id AND status='open' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Charges require an open folio'; END IF;
 IF NEW.kind='reversal' THEN
 SELECT * INTO STRICT c FROM charge WHERE id=NEW.reversal_of;
 IF c.kind='reversal' OR c.booking_id<>NEW.booking_id OR c.folio_id<>NEW.folio_id OR
 c.quantity<>NEW.quantity OR c.unit_price<>NEW.unit_price OR c.tax_rate<>NEW.tax_rate THEN
 RAISE EXCEPTION 'Reversal must exactly reverse an original charge in the same booking'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER charge_insert_guard BEFORE INSERT ON charge FOR EACH ROW EXECUTE FUNCTION _charge_guard();
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['charge','payment','refund','invoice','stock_movement','room_upgrade','cancellation','audit_log','request_log','package_booking','package_entitlement','service_usage','event_catering','order_item'] LOOP
 EXECUTE format('CREATE TRIGGER immutable_record BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION _immutable()',t);
 END LOOP;
END $$;
CREATE VIEW folio_balance AS
 SELECT f.id AS folio_id,f.hotel_id,f.customer_id,f.currency,f.status,
 coalesce(c.net,0)::numeric(16,2) AS net_amount,coalesce(c.tax,0)::numeric(16,2) AS tax_amount,
 coalesce(c.total,0)::numeric(16,2) AS total_amount,coalesce(p.paid,0)::numeric(16,2) AS paid_amount,
 coalesce(r.refunded,0)::numeric(16,2) AS refunded_amount,
 (coalesce(c.total,0)-coalesce(p.paid,0)+coalesce(r.refunded,0))::numeric(16,2) AS balance_due
 FROM folio f
 LEFT JOIN LATERAL(SELECT sum(net_amount) net,sum(tax_amount) tax,sum(net_amount+tax_amount) total FROM charge WHERE folio_id=f.id)c ON true
 LEFT JOIN LATERAL(SELECT sum(amount) paid FROM payment WHERE folio_id=f.id)p ON true
 LEFT JOIN LATERAL(SELECT sum(r.amount) refunded FROM refund r JOIN payment p ON p.id=r.payment_id WHERE p.folio_id=f.id)r ON true;
CREATE VIEW low_stock AS SELECT i.*,p.name FROM inventory i JOIN product p ON p.id=i.product_id WHERE i.active AND i.quantity<=i.reorder_level;
CREATE VIEW inventory_reconciliation AS SELECT i.hotel_id,i.product_id,i.quantity,coalesce(sum(m.delta),0) ledger_quantity,
 i.quantity-coalesce(sum(m.delta),0) difference FROM inventory i LEFT JOIN stock_movement m USING(hotel_id,product_id) GROUP BY i.hotel_id,i.product_id;

CREATE FUNCTION open_folio(p_actor bigint,p_key text,p_hotel bigint,p_customer bigint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_customer); v bigint; h hotel;
BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing']);
 v:=_request(p_key,'open_folio',j); IF v IS NOT NULL THEN RETURN v; END IF;
 SELECT * INTO STRICT h FROM hotel WHERE id=p_hotel AND active FOR SHARE;
 PERFORM 1 FROM customer WHERE id=p_customer AND active FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Customer is inactive or missing'; END IF;
 INSERT INTO folio(hotel_id,customer_id,currency) VALUES(p_hotel,p_customer,h.currency) RETURNING id INTO v;
 RETURN _finish(p_key,'open_folio',j,v,p_actor,p_hotel);
END $$;

CREATE FUNCTION reserve_rooms(p_actor bigint,p_key text,p_folio bigint,p_rooms bigint[],p_in date,p_out date,p_occupants integer DEFAULT 1,p_package bigint DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_folio,p_rooms,p_in,p_out,p_occupants,p_package);
 f folio; h hotel; v bigint; room_id bigint; a bigint; rt room_type; r room; pkg accommodation_package; pb bigint;
BEGIN
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio;
 PERFORM _authorize(p_actor,f.hotel_id,ARRAY['frontdesk']);
 v:=_request(p_key,'reserve_rooms',j); IF v IS NOT NULL THEN RETURN v; END IF;
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio FOR UPDATE;
 SELECT * INTO STRICT h FROM hotel WHERE id=f.hotel_id AND active FOR SHARE;
 IF f.status<>'open' THEN RAISE EXCEPTION 'Folio is not open'; END IF;
 IF p_in IS NULL OR p_out IS NULL OR p_out<=p_in OR NOT isfinite(p_in) OR NOT isfinite(p_out)
 OR p_in<(now() AT TIME ZONE h.timezone)::date THEN RAISE EXCEPTION 'Invalid stay dates'; END IF;
 IF coalesce(cardinality(p_rooms),0)=0 OR array_position(p_rooms,NULL) IS NOT NULL OR
 (SELECT count(DISTINCT x) FROM unnest(p_rooms)x)<>cardinality(p_rooms) OR p_occupants IS NULL OR p_occupants<1 THEN RAISE EXCEPTION 'Invalid rooms or occupants'; END IF;
 IF p_package IS NOT NULL THEN
 SELECT * INTO STRICT pkg FROM accommodation_package WHERE id=p_package AND hotel_id=f.hotel_id AND active FOR SHARE;
 IF cardinality(p_rooms)<>1 OR p_out-p_in<>pkg.nights THEN RAISE EXCEPTION 'Package requires one room and its exact number of nights'; END IF;
 END IF;
 INSERT INTO booking(hotel_id,customer_id,folio_id,kind,tax_rate,cancellation_rate,created_by)
 VALUES(f.hotel_id,f.customer_id,f.id,'stay',h.tax_rate,h.cancellation_rate,p_actor) RETURNING id INTO v;
 INSERT INTO reservation(booking_id,check_in,check_out) VALUES(v,p_in,p_out);
 FOR room_id IN SELECT x FROM unnest(p_rooms)x ORDER BY x LOOP
 SELECT * INTO STRICT r FROM room WHERE id=room_id AND hotel_id=f.hotel_id AND active FOR SHARE;
 SELECT * INTO STRICT rt FROM room_type WHERE id=r.room_type_id AND active FOR SHARE;
 IF p_occupants>rt.capacity THEN RAISE EXCEPTION 'Room capacity exceeded'; END IF;
 IF p_package IS NOT NULL AND pkg.room_type_id<>rt.id THEN RAISE EXCEPTION 'Package does not cover this room type'; END IF;
 INSERT INTO room_allocation(hotel_id,room_id,booking_id,check_in,check_out,purpose,occupants,nightly_rate)
 VALUES(f.hotel_id,r.id,v,p_in,p_out,'stay',p_occupants,rt.nightly_rate) RETURNING id INTO a;
 IF p_package IS NULL THEN PERFORM _add_charge(v,'room',a,'Room '||r.room_number||' accommodation',p_out-p_in,rt.nightly_rate); END IF;
 END LOOP;
 IF p_package IS NOT NULL THEN
 INSERT INTO package_booking(booking_id,hotel_id,package_id,name_snapshot,nights,price)
 VALUES(v,f.hotel_id,pkg.id,pkg.name,pkg.nights,pkg.price) RETURNING id INTO pb;
 INSERT INTO package_entitlement SELECT pb,service_id,quantity FROM package_service WHERE package_id=pkg.id;
 PERFORM _add_charge(v,'package',pb,pkg.name,1,pkg.price);
 END IF;
 RETURN _finish(p_key,'reserve_rooms',j,v,p_actor,f.hotel_id);
END $$;

CREATE FUNCTION reserve_event(p_actor bigint,p_key text,p_folio bigint,p_space bigint,p_name text,p_start timestamptz,p_end timestamptz,p_attendees integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_folio,p_space,p_name,extract(epoch FROM p_start),extract(epoch FROM p_end),p_attendees); f folio; h hotel; s event_space; v bigint; a bigint;
BEGIN
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio; PERFORM _authorize(p_actor,f.hotel_id,ARRAY['frontdesk']);
 v:=_request(p_key,'reserve_event',j); IF v IS NOT NULL THEN RETURN v; END IF;
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio FOR UPDATE;
 SELECT * INTO STRICT h FROM hotel WHERE id=f.hotel_id AND active FOR SHARE;
 SELECT * INTO STRICT s FROM event_space WHERE id=p_space AND hotel_id=f.hotel_id AND active FOR SHARE;
 IF f.status<>'open' OR p_start IS NULL OR p_end IS NULL OR p_start<now() OR p_end<=p_start OR NOT isfinite(p_start) OR NOT isfinite(p_end) THEN RAISE EXCEPTION 'Invalid event dates or folio'; END IF;
 IF p_attendees IS NULL OR p_attendees<1 OR p_attendees>s.capacity OR p_name IS NULL OR btrim(p_name)='' THEN RAISE EXCEPTION 'Invalid event name or attendee count'; END IF;
 INSERT INTO booking(hotel_id,customer_id,folio_id,kind,tax_rate,cancellation_rate,created_by)
 VALUES(f.hotel_id,f.customer_id,f.id,'event',h.tax_rate,h.cancellation_rate,p_actor) RETURNING id INTO v;
 INSERT INTO event_reservation(booking_id,name,attendees) VALUES(v,p_name,p_attendees);
 INSERT INTO event_allocation(hotel_id,event_space_id,booking_id,starts_at,ends_at,purpose,hourly_rate)
 VALUES(f.hotel_id,s.id,v,p_start,p_end,'event',s.hourly_rate) RETURNING id INTO a;
 PERFORM _add_charge(v,'event',a,p_name||' / '||s.name,1,round(extract(epoch FROM p_end-p_start)*s.hourly_rate/3600,2));
 RETURN _finish(p_key,'reserve_event',j,v,p_actor,f.hotel_id);
END $$;

CREATE FUNCTION add_catering(p_actor bigint,p_key text,p_booking bigint,p_package bigint,p_plates integer,p_serving timestamptz)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_booking,p_package,p_plates,extract(epoch FROM p_serving)); b booking; c catering_package; a event_allocation; v bigint;
BEGIN
 SELECT * INTO STRICT b FROM booking WHERE id=p_booking; PERFORM _authorize(p_actor,b.hotel_id,ARRAY['frontdesk']);
 v:=_request(p_key,'add_catering',j); IF v IS NOT NULL THEN RETURN v; END IF;
 b:=_lock_booking(p_booking,p_actor,ARRAY['frontdesk']);
 IF b.kind<>'event' OR b.status<>'confirmed' THEN RAISE EXCEPTION 'Catering requires a confirmed event'; END IF;
 SELECT * INTO STRICT a FROM event_allocation WHERE booking_id=b.id AND state='active';
 IF now()>=a.starts_at OR p_serving IS NULL OR NOT a.during @> p_serving THEN RAISE EXCEPTION 'Catering must be ordered before the event for a time within it'; END IF;
 IF p_plates IS NULL OR p_plates<1 OR p_plates>(SELECT attendees FROM event_reservation WHERE booking_id=b.id) THEN RAISE EXCEPTION 'Invalid plate count'; END IF;
 SELECT * INTO STRICT c FROM catering_package WHERE id=p_package AND hotel_id=b.hotel_id AND active FOR SHARE;
 INSERT INTO event_catering(booking_id,hotel_id,catering_package_id,plates,unit_price,serving_time)
 VALUES(b.id,b.hotel_id,c.id,p_plates,c.price_per_plate,p_serving) RETURNING id INTO v;
 PERFORM _add_charge(b.id,'catering',v,c.name,p_plates,c.price_per_plate);
 RETURN _finish(p_key,'add_catering',j,v,p_actor,b.hotel_id);
END $$;

CREATE FUNCTION record_service(p_actor bigint,p_key text,p_booking bigint,p_service bigint,p_quantity integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_booking,p_service,p_quantity); b booking; s service; v bigint; included integer:=0; allowance integer;
BEGIN
 SELECT * INTO STRICT b FROM booking WHERE id=p_booking; PERFORM _authorize(p_actor,b.hotel_id,ARRAY['frontdesk']);
 v:=_request(p_key,'record_service',j); IF v IS NOT NULL THEN RETURN v; END IF;
 b:=_lock_booking(p_booking,p_actor,ARRAY['frontdesk']);
 IF p_quantity IS NULL OR p_quantity<1 OR
 (b.kind='stay' AND (b.status<>'checked_in' OR (SELECT check_out FROM reservation WHERE booking_id=b.id)<=(now() AT TIME ZONE (SELECT timezone FROM hotel WHERE id=b.hotel_id))::date)) OR
 (b.kind='event' AND (b.status<>'confirmed' OR NOT EXISTS(SELECT 1 FROM event_allocation WHERE booking_id=b.id AND during @> now())))
 THEN RAISE EXCEPTION 'Service usage requires a current checked-in stay or an event in progress'; END IF;
 SELECT * INTO STRICT s FROM service WHERE id=p_service AND hotel_id=b.hotel_id FOR SHARE;
 SELECT e.quantity INTO allowance FROM package_entitlement e JOIN package_booking p ON p.id=e.package_booking_id WHERE p.booking_id=b.id AND e.service_id=s.id;
 included:=least(p_quantity,greatest(0,coalesce(allowance,0)-(SELECT coalesce(sum(included_quantity),0)::integer FROM service_usage WHERE booking_id=b.id AND service_id=s.id)));
 IF NOT s.active AND included<p_quantity THEN RAISE EXCEPTION 'Inactive service can only fulfill existing package allowances'; END IF;
 INSERT INTO service_usage(booking_id,hotel_id,service_id,quantity,included_quantity,unit_price)
 VALUES(b.id,b.hotel_id,s.id,p_quantity,included,s.unit_price) RETURNING id INTO v;
 -- A zero-priced source charge is kept when usage is fully included.
 PERFORM _add_charge(b.id,'service',v,s.name,CASE WHEN included=p_quantity THEN p_quantity ELSE p_quantity-included END,CASE WHEN included=p_quantity THEN 0 ELSE s.unit_price END);
 RETURN _finish(p_key,'record_service',j,v,p_actor,b.hotel_id);
END $$;

CREATE FUNCTION adjust_stock(p_actor bigint,p_key text,p_hotel bigint,p_product bigint,p_delta integer,p_reason text DEFAULT 'restock')
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_product,p_delta,p_reason); v bigint;
BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['inventory']);
 v:=_request(p_key,'adjust_stock',j); IF v IS NOT NULL THEN RETURN v; END IF;
 IF p_delta IS NULL OR p_delta=0 OR p_reason IS NULL OR p_reason NOT IN ('restock','adjustment') OR (p_reason='restock' AND p_delta<0) THEN RAISE EXCEPTION 'Invalid stock adjustment'; END IF;
 UPDATE inventory SET quantity=quantity+p_delta WHERE hotel_id=p_hotel AND product_id=p_product AND quantity+p_delta>=0;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing inventory or insufficient stock'; END IF;
 INSERT INTO stock_movement(hotel_id,product_id,delta,reason,actor_id) VALUES(p_hotel,p_product,p_delta,p_reason,p_actor) RETURNING id INTO v;
 RETURN _finish(p_key,'adjust_stock',j,v,p_actor,p_hotel);
END $$;

CREATE FUNCTION place_order(p_actor bigint,p_key text,p_booking bigint,p_items jsonb)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_booking,p_items); b booking; v bigint; i record; inv inventory; line_id bigint; product_name text;
BEGIN
 SELECT * INTO STRICT b FROM booking WHERE id=p_booking; PERFORM _authorize(p_actor,b.hotel_id,ARRAY['frontdesk','inventory']);
 v:=_request(p_key,'place_order',j); IF v IS NOT NULL THEN RETURN v; END IF;
 b:=_lock_booking(p_booking,p_actor,ARRAY['frontdesk','inventory']);
 IF b.status NOT IN ('confirmed','checked_in') THEN RAISE EXCEPTION 'Booking cannot accept orders'; END IF;
 IF p_items IS NULL OR jsonb_typeof(p_items)<>'array' THEN RAISE EXCEPTION 'Items must be an array'; END IF;
 IF jsonb_array_length(p_items)=0 THEN RAISE EXCEPTION 'Order needs items'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_items)e WHERE jsonb_typeof(e)<>'object' OR NOT(e ? 'product_id' AND e ? 'quantity') OR (e->>'product_id') !~ '^[1-9][0-9]*$' OR (e->>'quantity') !~ '^[1-9][0-9]*$' OR e->>'product_id' IS NULL OR e->>'quantity' IS NULL) THEN RAISE EXCEPTION 'Invalid order item'; END IF;
 IF (SELECT count(DISTINCT e->>'product_id') FROM jsonb_array_elements(p_items)e)<>jsonb_array_length(p_items) THEN RAISE EXCEPTION 'Duplicate product in order'; END IF;
 INSERT INTO product_order(booking_id,hotel_id) VALUES(b.id,b.hotel_id) RETURNING id INTO v;
 FOR i IN SELECT (e->>'product_id')::bigint pid,(e->>'quantity')::integer qty FROM jsonb_array_elements(p_items)e ORDER BY 1 LOOP
 SELECT name INTO STRICT product_name FROM product WHERE id=i.pid AND active FOR SHARE;
 SELECT * INTO STRICT inv FROM inventory WHERE hotel_id=b.hotel_id AND product_id=i.pid AND active FOR UPDATE;
 IF inv.quantity<i.qty THEN RAISE EXCEPTION 'Insufficient stock'; END IF;
 UPDATE inventory SET quantity=quantity-i.qty WHERE hotel_id=b.hotel_id AND product_id=i.pid;
 INSERT INTO order_item(order_id,booking_id,hotel_id,product_id,quantity,unit_price) VALUES(v,b.id,b.hotel_id,i.pid,i.qty,inv.unit_price) RETURNING id INTO line_id;
 INSERT INTO stock_movement(hotel_id,product_id,delta,reason,order_item_id,actor_id) VALUES(b.hotel_id,i.pid,-i.qty,'sale',line_id,p_actor);
 PERFORM _add_charge(b.id,'product',line_id,product_name,i.qty,inv.unit_price);
 END LOOP;
 RETURN _finish(p_key,'place_order',j,v,p_actor,b.hotel_id);
END $$;

CREATE FUNCTION return_order(p_actor bigint,p_key text,p_order bigint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_order); o product_order; b booking; v bigint; i order_item;
BEGIN
 SELECT * INTO STRICT o FROM product_order WHERE id=p_order; PERFORM _authorize(p_actor,o.hotel_id,ARRAY['inventory']);
 v:=_request(p_key,'return_order',j); IF v IS NOT NULL THEN RETURN v; END IF;
 b:=_lock_booking(o.booking_id,p_actor,ARRAY['inventory']);
 SELECT * INTO STRICT o FROM product_order WHERE id=p_order FOR UPDATE;
 IF o.status<>'fulfilled' THEN RAISE EXCEPTION 'Order already returned'; END IF;
 FOR i IN SELECT * FROM order_item WHERE order_id=o.id ORDER BY product_id LOOP
 UPDATE inventory SET quantity=quantity+i.quantity WHERE hotel_id=o.hotel_id AND product_id=i.product_id;
 INSERT INTO stock_movement(hotel_id,product_id,delta,reason,order_item_id,actor_id) VALUES(o.hotel_id,i.product_id,i.quantity,'return',i.id,p_actor);
 PERFORM _reverse_charge((SELECT id FROM charge WHERE order_item_id=i.id));
 END LOOP;
 UPDATE product_order SET status='returned' WHERE id=o.id;
 RETURN _finish(p_key,'return_order',j,o.id,p_actor,o.hotel_id);
END $$;

CREATE FUNCTION upgrade_room(p_actor bigint,p_key text,p_allocation bigint,p_target bigint,p_effective date)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_allocation,p_target,p_effective); old room_allocation; b booking; target room; rt room_type; old_rank integer; v bigint; new_id bigint; premium numeric(14,2); finish_date date;
BEGIN
 SELECT * INTO STRICT old FROM room_allocation WHERE id=p_allocation; PERFORM _authorize(p_actor,old.hotel_id,ARRAY['frontdesk']);
 v:=_request(p_key,'upgrade_room',j); IF v IS NOT NULL THEN RETURN v; END IF;
 b:=_lock_booking(old.booking_id,p_actor,ARRAY['frontdesk']);
 SELECT * INTO STRICT old FROM room_allocation WHERE id=p_allocation FOR UPDATE;
 IF b.status NOT IN ('confirmed','checked_in') OR old.state<>'active' OR p_effective IS NULL OR
 p_effective<old.check_in OR p_effective>=old.check_out OR p_effective<(now() AT TIME ZONE (SELECT timezone FROM hotel WHERE id=b.hotel_id))::date THEN RAISE EXCEPTION 'Invalid upgrade period or booking'; END IF;
 SELECT * INTO STRICT target FROM room WHERE id=p_target AND hotel_id=b.hotel_id AND active FOR SHARE;
 SELECT * INTO STRICT rt FROM room_type WHERE id=target.room_type_id AND active FOR SHARE;
 SELECT t.upgrade_rank INTO old_rank FROM room r JOIN room_type t ON t.id=r.room_type_id WHERE r.id=old.room_id;
 IF rt.upgrade_rank<=old_rank OR rt.nightly_rate<old.nightly_rate OR rt.capacity<old.occupants THEN RAISE EXCEPTION 'Target must be a higher room category with sufficient capacity and no lower rate'; END IF;
 finish_date:=old.check_out; premium:=(rt.nightly_rate-old.nightly_rate)*(finish_date-p_effective);
 IF p_effective=old.check_in THEN UPDATE room_allocation SET state='released' WHERE id=old.id;
 ELSE UPDATE room_allocation SET check_out=p_effective WHERE id=old.id; END IF;
 INSERT INTO room_allocation(hotel_id,room_id,booking_id,check_in,check_out,purpose,occupants,nightly_rate)
 VALUES(b.hotel_id,target.id,b.id,p_effective,finish_date,'stay',old.occupants,rt.nightly_rate) RETURNING id INTO new_id;
 INSERT INTO room_upgrade(booking_id,old_allocation_id,new_allocation_id,effective_date,amount)
 VALUES(b.id,old.id,new_id,p_effective,premium) RETURNING id INTO v;
 PERFORM _add_charge(b.id,'upgrade',v,'Upgrade to room '||target.room_number,1,premium);
 RETURN _finish(p_key,'upgrade_room',j,v,p_actor,b.hotel_id);
END $$;

CREATE FUNCTION cancel_booking(p_actor bigint,p_key text,p_booking bigint,p_reason text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_booking,p_reason); b booking; v bigint; c charge; fee numeric(14,2); base numeric(16,2);
BEGIN
 SELECT * INTO STRICT b FROM booking WHERE id=p_booking; PERFORM _authorize(p_actor,b.hotel_id,ARRAY['frontdesk']);
 v:=_request(p_key,'cancel_booking',j); IF v IS NOT NULL THEN RETURN v; END IF;
 b:=_lock_booking(p_booking,p_actor,ARRAY['frontdesk']);
 IF b.status<>'confirmed' THEN RAISE EXCEPTION 'Only confirmed bookings can be cancelled'; END IF;
 IF (b.kind='stay' AND (SELECT check_in FROM reservation WHERE booking_id=b.id)<=(now() AT TIME ZONE (SELECT timezone FROM hotel WHERE id=b.hotel_id))::date)
 OR (b.kind='event' AND (SELECT starts_at FROM event_allocation WHERE booking_id=b.id)<=now()) THEN RAISE EXCEPTION 'Cancellation is permitted only before the start date/time'; END IF;
 SELECT coalesce(sum(net_amount),0) INTO base FROM charge WHERE booking_id=b.id AND kind IN ('room','event','package','upgrade','catering');
 fee:=round(base*b.cancellation_rate,2);
 INSERT INTO cancellation(booking_id,reason,fee,actor_id) VALUES(b.id,p_reason,fee,p_actor) RETURNING id INTO v;
 FOR c IN SELECT * FROM charge WHERE booking_id=b.id AND kind IN ('room','event','package','upgrade','catering') LOOP PERFORM _reverse_charge(c.id); END LOOP;
 PERFORM _add_charge(b.id,'cancellation',v,'Cancellation fee',1,fee);
 UPDATE room_allocation SET state='released' WHERE booking_id=b.id;
 UPDATE event_allocation SET state='released' WHERE booking_id=b.id;
 UPDATE booking SET status='cancelled' WHERE id=b.id;
 RETURN _finish(p_key,'cancel_booking',j,v,p_actor,b.hotel_id);
END $$;

CREATE FUNCTION record_payment(p_actor bigint,p_key text,p_folio bigint,p_amount numeric,p_method text,p_reference text DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_folio,p_amount,p_method,p_reference); f folio; v bigint;
BEGIN
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio; PERFORM _authorize(p_actor,f.hotel_id,ARRAY['billing']);
 v:=_request(p_key,'record_payment',j); IF v IS NOT NULL THEN RETURN v; END IF;
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio FOR UPDATE;
 IF f.status='closed' OR p_amount IS NULL OR p_amount<=0 OR p_amount<>round(p_amount,2) THEN RAISE EXCEPTION 'Invalid payment amount or closed folio'; END IF;
 INSERT INTO payment(folio_id,amount,method,external_reference,actor_id) VALUES(f.id,p_amount,p_method,p_reference,p_actor) RETURNING id INTO v;
 RETURN _finish(p_key,'record_payment',j,v,p_actor,f.hotel_id);
END $$;
CREATE FUNCTION refund_payment(p_actor bigint,p_key text,p_payment bigint,p_amount numeric,p_reason text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_payment,p_amount,p_reason); p payment; f folio; v bigint; available numeric; credit numeric;
BEGIN
 SELECT * INTO STRICT p FROM payment WHERE id=p_payment;
 SELECT * INTO STRICT f FROM folio WHERE id=p.folio_id; PERFORM _authorize(p_actor,f.hotel_id,ARRAY['billing']);
 v:=_request(p_key,'refund_payment',j); IF v IS NOT NULL THEN RETURN v; END IF;
 SELECT * INTO STRICT f FROM folio WHERE id=p.folio_id FOR UPDATE;
 SELECT * INTO STRICT p FROM payment WHERE id=p_payment FOR UPDATE;
 SELECT p.amount-coalesce(sum(amount),0) INTO available FROM refund WHERE payment_id=p.id;
 SELECT -balance_due INTO credit FROM folio_balance WHERE folio_id=f.id;
 IF f.status='closed' OR p_amount IS NULL OR p_amount<=0 OR p_amount<>round(p_amount,2) OR p_amount>available OR p_amount>credit THEN RAISE EXCEPTION 'Refund exceeds original payment or available folio credit, or folio is closed'; END IF;
 INSERT INTO refund(payment_id,amount,reason,actor_id) VALUES(p.id,p_amount,p_reason,p_actor) RETURNING id INTO v;
 RETURN _finish(p_key,'refund_payment',j,v,p_actor,f.hotel_id);
END $$;

CREATE FUNCTION register_guest(p_actor bigint,p_booking bigint,p_guest bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ DECLARE b booking; cap integer; BEGIN
 b:=_lock_booking(p_booking,p_actor,ARRAY['frontdesk']);
 IF b.kind<>'stay' OR b.status NOT IN ('confirmed','checked_in') THEN RAISE EXCEPTION 'Guest registration requires an active stay'; END IF;
 IF EXISTS(SELECT 1 FROM reservation_guest WHERE booking_id=b.id AND guest_id=p_guest) THEN RETURN; END IF;
 SELECT coalesce(sum(occupants),0) INTO cap FROM room_allocation WHERE booking_id=b.id AND state='active' AND check_in=(SELECT min(check_in) FROM room_allocation WHERE booking_id=b.id AND state='active');
 IF (SELECT count(*) FROM reservation_guest WHERE booking_id=b.id)>=cap THEN RAISE EXCEPTION 'Guest count exceeds reserved occupancy'; END IF;
 INSERT INTO reservation_guest VALUES(b.id,p_guest);
 INSERT INTO audit_log(operation,actor_id,hotel_id,entity_id,details) VALUES('register_guest',p_actor,b.hotel_id,b.id,jsonb_build_object('guest_id',p_guest));
END $$;
CREATE FUNCTION check_in(p_actor bigint,p_booking bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ DECLARE b booking; r reservation; today date; BEGIN
 b:=_lock_booking(p_booking,p_actor,ARRAY['frontdesk']);
 IF b.status='checked_in' THEN RETURN; END IF;
 SELECT * INTO STRICT r FROM reservation WHERE booking_id=b.id;
 today:=(now() AT TIME ZONE (SELECT timezone FROM hotel WHERE id=b.hotel_id))::date;
 IF b.status<>'confirmed' OR today<>r.check_in OR NOT EXISTS(SELECT 1 FROM reservation_guest WHERE booking_id=b.id) THEN RAISE EXCEPTION 'Check-in requires arrival day, a confirmed stay, and a registered guest'; END IF;
 UPDATE booking SET status='checked_in' WHERE id=b.id;
 INSERT INTO audit_log(operation,actor_id,hotel_id,entity_id) VALUES('check_in',p_actor,b.hotel_id,b.id);
END $$;
CREATE FUNCTION complete_booking(p_actor bigint,p_booking bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ DECLARE b booking; BEGIN
 b:=_lock_booking(p_booking,p_actor,ARRAY['frontdesk']);
 IF b.status='completed' THEN RETURN; END IF;
 IF b.kind='stay' THEN
 IF b.status<>'checked_in' OR (SELECT check_out FROM reservation WHERE booking_id=b.id)>(now() AT TIME ZONE (SELECT timezone FROM hotel WHERE id=b.hotel_id))::date THEN RAISE EXCEPTION 'Stay completion requires check-in and departure date'; END IF;
 ELSE
 IF b.status<>'confirmed' OR (SELECT ends_at FROM event_allocation WHERE booking_id=b.id)>now() THEN RAISE EXCEPTION 'Event has not ended'; END IF;
 END IF;
 UPDATE booking SET status='completed' WHERE id=b.id;
 -- Historical allocations remain active: past occupancy must not be overwritten.
 INSERT INTO audit_log(operation,actor_id,hotel_id,entity_id) VALUES('complete_booking',p_actor,b.hotel_id,b.id);
END $$;
CREATE FUNCTION issue_invoice(p_actor bigint,p_folio bigint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ DECLARE f folio; v bigint; BEGIN
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio; PERFORM _authorize(p_actor,f.hotel_id,ARRAY['billing']);
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio FOR UPDATE;
 SELECT id INTO v FROM invoice WHERE folio_id=f.id; IF FOUND THEN RETURN v; END IF;
 IF f.status<>'open' OR NOT EXISTS(SELECT 1 FROM booking WHERE folio_id=f.id) OR EXISTS(SELECT 1 FROM booking WHERE folio_id=f.id AND status NOT IN ('completed','cancelled')) THEN RAISE EXCEPTION 'All bookings must finish or be cancelled before invoicing'; END IF;
 INSERT INTO invoice(folio_id,customer_name,company_name,tax_identifier,hotel_name,hotel_address,currency,net_amount,tax_amount,total_amount)
 SELECT f.id,c.display_name,c.company_name,c.tax_identifier,h.name,h.address,f.currency,b.net_amount,b.tax_amount,b.total_amount
 FROM customer c,hotel h,folio_balance b WHERE c.id=f.customer_id AND h.id=f.hotel_id AND b.folio_id=f.id RETURNING id INTO v;
 UPDATE folio SET status='invoiced' WHERE id=f.id;
 INSERT INTO audit_log(operation,actor_id,hotel_id,entity_id) VALUES('issue_invoice',p_actor,f.hotel_id,v);
 RETURN v;
END $$;
CREATE FUNCTION close_folio(p_actor bigint,p_folio bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ DECLARE f folio; BEGIN
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio; PERFORM _authorize(p_actor,f.hotel_id,ARRAY['billing']);
 SELECT * INTO STRICT f FROM folio WHERE id=p_folio FOR UPDATE;
 IF f.status='closed' THEN RETURN; END IF;
 IF f.status<>'invoiced' OR (SELECT balance_due FROM folio_balance WHERE folio_id=f.id)<>0 THEN RAISE EXCEPTION 'Closing requires an invoice and a zero balance'; END IF;
 UPDATE folio SET status='closed' WHERE id=f.id;
 INSERT INTO audit_log(operation,actor_id,hotel_id,entity_id) VALUES('close_folio',p_actor,f.hotel_id,f.id);
END $$;
CREATE FUNCTION get_folio(p_actor bigint,p_folio bigint) RETURNS SETOF folio_balance
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ DECLARE h bigint; BEGIN
 SELECT hotel_id INTO STRICT h FROM folio WHERE id=p_folio; PERFORM _authorize(p_actor,h,ARRAY['frontdesk','billing']);
 RETURN QUERY SELECT * FROM folio_balance WHERE folio_id=p_folio;
END $$;
CREATE FUNCTION available_rooms(p_actor bigint,p_hotel bigint,p_in date,p_out date) RETURNS TABLE(room_id bigint,room_number text,room_type text,nightly_rate numeric,capacity integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk']);
 IF p_in IS NULL OR p_out IS NULL OR p_out<=p_in OR NOT isfinite(p_in) OR NOT isfinite(p_out) THEN RAISE EXCEPTION 'Invalid availability interval'; END IF;
 RETURN QUERY SELECT r.id,r.room_number,t.name,t.nightly_rate,t.capacity FROM room r JOIN room_type t ON t.id=r.room_type_id JOIN hotel h ON h.id=r.hotel_id
 WHERE r.hotel_id=p_hotel AND h.active AND r.active AND t.active AND NOT EXISTS(SELECT 1 FROM room_allocation a WHERE a.room_id=r.id AND a.state='active' AND a.during && daterange(p_in,p_out,'[)')) ORDER BY r.room_number;
END $$;
CREATE FUNCTION block_resource(p_actor bigint,p_key text,p_hotel bigint,p_kind text,p_resource bigint,p_start timestamptz,p_end timestamptz,p_note text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE j jsonb:=jsonb_build_array(p_actor,p_hotel,p_kind,p_resource,extract(epoch FROM p_start),extract(epoch FROM p_end),p_note); v bigint; tz text; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY[]::text[]);
 v:=_request(p_key,'block_resource',j); IF v IS NOT NULL THEN RETURN v; END IF;
 SELECT timezone INTO STRICT tz FROM hotel WHERE id=p_hotel;
 IF p_start IS NULL OR p_end IS NULL OR p_end<=p_start OR NOT isfinite(p_start) OR NOT isfinite(p_end) OR p_kind IS NULL THEN RAISE EXCEPTION 'Invalid maintenance interval'; END IF;
 IF p_kind='room' THEN
 INSERT INTO room_allocation(hotel_id,room_id,check_in,check_out,purpose,note)
 VALUES(p_hotel,p_resource,(p_start AT TIME ZONE tz)::date,(p_end AT TIME ZONE tz)::date,'maintenance',p_note) RETURNING id INTO v;
 ELSIF p_kind='event' THEN
 INSERT INTO event_allocation(hotel_id,event_space_id,starts_at,ends_at,purpose,note)
 VALUES(p_hotel,p_resource,p_start,p_end,'maintenance',p_note) RETURNING id INTO v;
 ELSE RAISE EXCEPTION 'Unknown resource kind'; END IF;
 RETURN _finish(p_key,'block_resource',j,v,p_actor,p_hotel);
END $$;
CREATE FUNCTION release_block(p_actor bigint,p_kind text,p_id bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$ DECLARE h bigint; BEGIN
 IF p_kind='room' THEN
 SELECT hotel_id INTO STRICT h FROM room_allocation WHERE id=p_id AND purpose='maintenance'; PERFORM _authorize(p_actor,h,ARRAY[]::text[]);
 UPDATE room_allocation SET state='released' WHERE id=p_id;
 ELSIF p_kind='event' THEN
 SELECT hotel_id INTO STRICT h FROM event_allocation WHERE id=p_id AND purpose='maintenance'; PERFORM _authorize(p_actor,h,ARRAY[]::text[]);
 UPDATE event_allocation SET state='released' WHERE id=p_id;
 ELSE RAISE EXCEPTION 'Unknown resource kind'; END IF;
 INSERT INTO audit_log(operation,actor_id,hotel_id,entity_id,details) VALUES('release_block',p_actor,h,p_id,jsonb_build_object('kind',p_kind));
END $$;
COMMIT;
