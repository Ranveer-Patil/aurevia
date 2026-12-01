BEGIN;
SET search_path=hotel,public;

-- Read contracts expose explicit columns only. No table grants are added.
-- BIGINT identifiers and NUMERIC values are strings in JSON to preserve precision.
CREATE FUNCTION _api_page(p_limit integer,p_offset integer) RETURNS void
LANGUAGE plpgsql SET search_path=hotel,pg_temp AS $$ BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 100000 THEN
 RAISE EXCEPTION 'Limit must be 1..100 and offset must be 0..100000' USING ERRCODE='22023'; END IF;
END $$;

CREATE FUNCTION _api_booking_summary(p_booking bigint,p_financial boolean) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=hotel,pg_temp AS $$
 SELECT jsonb_build_object('id',b.id::text,'hotel_id',b.hotel_id::text,'customer_id',b.customer_id::text,
 'kind',b.kind,'status',b.status,'created_at',b.created_at,
 'customer',jsonb_build_object('id',c.id::text,'display_name',c.display_name,'customer_type',c.customer_type),
 'stay',CASE WHEN r.booking_id IS NOT NULL THEN jsonb_build_object('check_in',r.check_in,'check_out',r.check_out) END,
 'event',CASE WHEN e.booking_id IS NOT NULL THEN jsonb_build_object('name',e.name,'attendees',e.attendees,
 'starts_at',a.starts_at,'ends_at',a.ends_at,'event_space_id',a.event_space_id::text,'space_name',s.name) END)
 || CASE WHEN p_financial THEN jsonb_build_object('folio_id',b.folio_id::text,'tax_rate',b.tax_rate::text,'cancellation_rate',b.cancellation_rate::text) ELSE '{}'::jsonb END
 FROM booking b JOIN customer c ON c.id=b.customer_id LEFT JOIN reservation r ON r.booking_id=b.id
 LEFT JOIN event_reservation e ON e.booking_id=b.id LEFT JOIN event_allocation a ON a.booking_id=b.id
 LEFT JOIN event_space s ON s.id=a.event_space_id WHERE b.id=p_booking
$$;

CREATE FUNCTION api_hotels(p_actor bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE result jsonb; BEGIN
 IF NOT EXISTS(SELECT 1 FROM staff WHERE id=p_actor AND active) THEN
 RAISE EXCEPTION 'Not authorized' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.id),'[]'::jsonb) INTO result FROM (
 SELECT h.id::text id,h.name,h.city,h.country,h.timezone,h.currency,h.active,
 (SELECT jsonb_agg(r.role ORDER BY r.role) FROM staff_hotel_role r WHERE r.hotel_id=h.id AND r.staff_id=p_actor) roles
 FROM hotel h WHERE EXISTS(SELECT 1 FROM staff_hotel_role r WHERE r.hotel_id=h.id AND r.staff_id=p_actor)) x;
 RETURN jsonb_build_object('items',result);
END $$;

CREATE FUNCTION api_dashboard(p_actor bigint,p_hotel bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE local_day date; result jsonb; financial boolean; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing','inventory']);
 SELECT (now() AT TIME ZONE timezone)::date INTO STRICT local_day FROM hotel WHERE id=p_hotel;
 SELECT EXISTS(SELECT 1 FROM staff_hotel_role WHERE staff_id=p_actor AND hotel_id=p_hotel AND role IN ('admin','frontdesk','billing')) INTO financial;
 result:=jsonb_build_object('hotel_id',p_hotel::text,'local_date',local_day,
 'active_rooms',(SELECT count(*) FROM room WHERE hotel_id=p_hotel AND active),
 'arrivals_today',(SELECT count(*) FROM booking b JOIN reservation r ON r.booking_id=b.id WHERE b.hotel_id=p_hotel AND b.status='confirmed' AND r.check_in=local_day),
 'departures_today',(SELECT count(*) FROM booking b JOIN reservation r ON r.booking_id=b.id WHERE b.hotel_id=p_hotel AND b.status='checked_in' AND r.check_out=local_day),
 'occupied_rooms',(SELECT count(DISTINCT a.room_id) FROM room_allocation a JOIN booking b ON b.id=a.booking_id WHERE a.hotel_id=p_hotel AND a.state='active' AND b.status='checked_in' AND a.during @> local_day),
 'events_today',(SELECT count(*) FROM event_allocation a JOIN booking b ON b.id=a.booking_id JOIN hotel h ON h.id=a.hotel_id WHERE a.hotel_id=p_hotel AND a.state='active' AND b.status='confirmed' AND a.during && tstzrange(local_day::timestamp AT TIME ZONE h.timezone,(local_day+1)::timestamp AT TIME ZONE h.timezone,'[)')),
 'low_stock_products',(SELECT count(*) FROM low_stock WHERE hotel_id=p_hotel));
 IF financial THEN
 result:=result||jsonb_build_object('open_folios',(SELECT count(*) FROM folio WHERE hotel_id=p_hotel AND status='open'),
 'outstanding_balance',(SELECT coalesce(sum(balance_due) FILTER(WHERE balance_due>0),0)::text FROM folio_balance WHERE hotel_id=p_hotel),
 'customer_credit',(SELECT coalesce(-sum(balance_due) FILTER(WHERE balance_due<0),0)::text FROM folio_balance WHERE hotel_id=p_hotel));
 END IF;
 RETURN result;
END $$;

CREATE FUNCTION api_bookings(p_actor bigint,p_hotel bigint,p_kind text DEFAULT NULL,p_status text DEFAULT NULL,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE items jsonb; total bigint; financial boolean; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing','inventory']); PERFORM _api_page(p_limit,p_offset);
 IF p_kind IS NOT NULL AND p_kind NOT IN ('stay','event') THEN RAISE EXCEPTION 'Unknown booking kind' USING ERRCODE='22023'; END IF;
 IF p_status IS NOT NULL AND p_status NOT IN ('confirmed','checked_in','completed','cancelled') THEN RAISE EXCEPTION 'Unknown booking status' USING ERRCODE='22023'; END IF;
 SELECT EXISTS(SELECT 1 FROM staff_hotel_role WHERE staff_id=p_actor AND hotel_id=p_hotel AND role IN ('admin','frontdesk','billing')) INTO financial;
 SELECT count(*) INTO total FROM booking WHERE hotel_id=p_hotel AND (p_kind IS NULL OR kind=p_kind) AND (p_status IS NULL OR status=p_status);
 SELECT coalesce(jsonb_agg(_api_booking_summary(x.id,financial) ORDER BY x.id DESC),'[]'::jsonb) INTO items FROM
 (SELECT id FROM booking WHERE hotel_id=p_hotel AND (p_kind IS NULL OR kind=p_kind) AND (p_status IS NULL OR status=p_status) ORDER BY id DESC LIMIT p_limit OFFSET p_offset)x;
 RETURN jsonb_build_object('items',items,'total',total,'limit',p_limit,'offset',p_offset);
END $$;

CREATE FUNCTION api_booking(p_actor bigint,p_hotel bigint,p_booking bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE result jsonb; financial boolean; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing','inventory']);
 IF NOT EXISTS(SELECT 1 FROM booking WHERE id=p_booking AND hotel_id=p_hotel) THEN RAISE EXCEPTION 'Booking not found' USING ERRCODE='P0002'; END IF;
 SELECT EXISTS(SELECT 1 FROM staff_hotel_role WHERE staff_id=p_actor AND hotel_id=p_hotel AND role IN ('admin','frontdesk','billing')) INTO financial;
 result:=_api_booking_summary(p_booking,financial);
 result:=result||jsonb_build_object('orders',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',o.id::text,'status',o.status,'ordered_at',o.ordered_at,
 'items',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id::text,'product_id',i.product_id::text,'product_name',p.name,'quantity',i.quantity)
 || CASE WHEN financial THEN jsonb_build_object('unit_price',i.unit_price::text) ELSE '{}'::jsonb END ORDER BY i.id),'[]'::jsonb)
 FROM order_item i JOIN product p ON p.id=i.product_id WHERE i.order_id=o.id)) ORDER BY o.id),'[]'::jsonb) FROM product_order o WHERE o.booking_id=p_booking));
 -- Inventory staff see the booking context needed for orders, without accommodation
 -- prices, guest contacts, cancellation fees, or folio identifiers.
 IF NOT financial THEN RETURN result; END IF;
 result:=result||jsonb_build_object(
 'room_allocations',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'sort_id' ORDER BY x.sort_id),'[]'::jsonb) FROM (
 SELECT a.id::text id,a.room_id::text room_id,r.room_number,t.id::text room_type_id,t.name room_type,a.check_in,a.check_out,a.state,a.occupants,a.nightly_rate::text nightly_rate,a.note,a.id sort_id
 FROM room_allocation a JOIN room r ON r.id=a.room_id JOIN room_type t ON t.id=r.room_type_id WHERE a.booking_id=p_booking)x),
 'event_allocation',(SELECT jsonb_build_object('id',a.id::text,'event_space_id',a.event_space_id::text,'space_name',s.name,'starts_at',a.starts_at,'ends_at',a.ends_at,'state',a.state,'hourly_rate',a.hourly_rate::text,'note',a.note) FROM event_allocation a JOIN event_space s ON s.id=a.event_space_id WHERE a.booking_id=p_booking),
 'guests',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',g.id::text,'full_name',g.full_name,'email',g.email,'phone',g.phone) ORDER BY g.id),'[]'::jsonb) FROM reservation_guest r JOIN guest g ON g.id=r.guest_id WHERE r.booking_id=p_booking),
 'services',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',u.id::text,'service_id',u.service_id::text,'name',s.name,'quantity',u.quantity,'included_quantity',u.included_quantity,'unit_price',u.unit_price::text,'used_at',u.used_at) ORDER BY u.id),'[]'::jsonb) FROM service_usage u JOIN service s ON s.id=u.service_id WHERE u.booking_id=p_booking),
 'package',(SELECT jsonb_build_object('id',p.id::text,'package_id',p.package_id::text,'name',p.name_snapshot,'nights',p.nights,'price',p.price::text,
 'entitlements',(SELECT coalesce(jsonb_agg(jsonb_build_object('service_id',e.service_id::text,'name',s.name,'quantity',e.quantity) ORDER BY e.service_id),'[]'::jsonb) FROM package_entitlement e JOIN service s ON s.id=e.service_id WHERE e.package_booking_id=p.id)) FROM package_booking p WHERE p.booking_id=p_booking),
 'catering',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',e.id::text,'catering_package_id',e.catering_package_id::text,'name',c.name,'plates',e.plates,'unit_price',e.unit_price::text,'serving_time',e.serving_time) ORDER BY e.id),'[]'::jsonb) FROM event_catering e JOIN catering_package c ON c.id=e.catering_package_id WHERE e.booking_id=p_booking),
 'upgrades',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',u.id::text,'old_allocation_id',u.old_allocation_id::text,'new_allocation_id',u.new_allocation_id::text,'effective_date',u.effective_date,'amount',u.amount::text) ORDER BY u.id),'[]'::jsonb) FROM room_upgrade u WHERE u.booking_id=p_booking),
 'cancellation',(SELECT jsonb_build_object('id',c.id::text,'reason',c.reason,'fee',c.fee::text,'actor_id',c.actor_id::text,'cancelled_at',c.cancelled_at) FROM cancellation c WHERE c.booking_id=p_booking));
 RETURN result;
END $$;

CREATE FUNCTION api_folios(p_actor bigint,p_hotel bigint,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE items jsonb; total bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing']); PERFORM _api_page(p_limit,p_offset);
 SELECT count(*) INTO total FROM folio WHERE hotel_id=p_hotel;
 SELECT coalesce(jsonb_agg(to_jsonb(x)-'sort_id' ORDER BY x.sort_id DESC),'[]'::jsonb) INTO items FROM (
 SELECT f.folio_id::text id,f.hotel_id::text hotel_id,f.customer_id::text customer_id,c.display_name customer_name,f.currency,f.status,
 f.net_amount::text net_amount,f.tax_amount::text tax_amount,f.total_amount::text total_amount,f.paid_amount::text paid_amount,f.refunded_amount::text refunded_amount,f.balance_due::text balance_due,f.folio_id sort_id
 FROM folio_balance f JOIN customer c ON c.id=f.customer_id WHERE f.hotel_id=p_hotel ORDER BY f.folio_id DESC LIMIT p_limit OFFSET p_offset)x;
 RETURN jsonb_build_object('items',items,'total',total,'limit',p_limit,'offset',p_offset);
END $$;

CREATE FUNCTION api_folio_detail(p_actor bigint,p_hotel bigint,p_folio bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE result jsonb; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing']);
 SELECT jsonb_build_object('id',f.folio_id::text,'hotel_id',f.hotel_id::text,'customer_id',f.customer_id::text,'currency',f.currency,'status',f.status,
 'net_amount',f.net_amount::text,'tax_amount',f.tax_amount::text,'total_amount',f.total_amount::text,'paid_amount',f.paid_amount::text,'refunded_amount',f.refunded_amount::text,'balance_due',f.balance_due::text,
 'customer',jsonb_build_object('id',c.id::text,'display_name',c.display_name,'customer_type',c.customer_type,'company_name',c.company_name,'tax_identifier',c.tax_identifier,'email',c.email,'phone',c.phone))
 INTO result FROM folio_balance f JOIN customer c ON c.id=f.customer_id WHERE f.folio_id=p_folio AND f.hotel_id=p_hotel;
 IF NOT FOUND THEN RAISE EXCEPTION 'Folio not found' USING ERRCODE='P0002'; END IF;
 RETURN result||jsonb_build_object(
 'bookings',(SELECT coalesce(jsonb_agg(_api_booking_summary(b.id,true) ORDER BY b.id),'[]'::jsonb) FROM booking b WHERE b.folio_id=p_folio),
 'charges',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',c.id::text,'booking_id',c.booking_id::text,'kind',c.kind,'description',c.description,'quantity',c.quantity::text,'unit_price',c.unit_price::text,'tax_rate',c.tax_rate::text,'sign',c.sign,'net_amount',c.net_amount::text,'tax_amount',c.tax_amount::text,'reversal_of',c.reversal_of::text,'recorded_at',c.recorded_at,
 'source',jsonb_build_object('allocation_id',c.allocation_id::text,'event_allocation_id',c.event_allocation_id::text,'package_booking_id',c.package_booking_id::text,'service_usage_id',c.service_usage_id::text,'event_catering_id',c.event_catering_id::text,'order_item_id',c.order_item_id::text,'upgrade_id',c.upgrade_id::text,'cancellation_id',c.cancellation_id::text)) ORDER BY c.id),'[]'::jsonb) FROM charge c WHERE c.folio_id=p_folio),
 'payments',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',p.id::text,'amount',p.amount::text,'method',p.method,'external_reference',p.external_reference,'actor_id',p.actor_id::text,'paid_at',p.paid_at,'refunded_amount',(SELECT coalesce(sum(amount),0)::text FROM refund WHERE payment_id=p.id)) ORDER BY p.id),'[]'::jsonb) FROM payment p WHERE p.folio_id=p_folio),
 'refunds',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',r.id::text,'payment_id',r.payment_id::text,'amount',r.amount::text,'reason',r.reason,'actor_id',r.actor_id::text,'refunded_at',r.refunded_at) ORDER BY r.id),'[]'::jsonb) FROM refund r JOIN payment p ON p.id=r.payment_id WHERE p.folio_id=p_folio),
 'invoice',(SELECT jsonb_build_object('id',i.id::text,'customer_name',i.customer_name,'company_name',i.company_name,'tax_identifier',i.tax_identifier,'hotel_name',i.hotel_name,'hotel_address',i.hotel_address,'currency',i.currency,'net_amount',i.net_amount::text,'tax_amount',i.tax_amount::text,'total_amount',i.total_amount::text,'issued_at',i.issued_at) FROM invoice i WHERE i.folio_id=p_folio));
END $$;

CREATE FUNCTION api_catalog(p_actor bigint,p_hotel bigint,p_kind text,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE query text; items jsonb; total bigint; BEGIN
 PERFORM _api_page(p_limit,p_offset);
 IF p_kind IN ('inventory','product') THEN PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing','inventory']);
 ELSE PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing']); END IF;
 -- Every branch is a fixed SQL statement; user input never becomes SQL text.
 CASE p_kind
 WHEN 'room_type' THEN query:='SELECT id::text id,hotel_id::text hotel_id,name,capacity,nightly_rate::text nightly_rate,upgrade_rank,active,id sort_id FROM room_type WHERE hotel_id=$1';
 WHEN 'room' THEN query:='SELECT r.id::text id,r.hotel_id::text hotel_id,r.room_type_id::text room_type_id,r.room_number,r.active,t.name room_type,t.capacity,t.nightly_rate::text nightly_rate,r.id sort_id FROM room r JOIN room_type t ON t.id=r.room_type_id WHERE r.hotel_id=$1';
 WHEN 'facility' THEN query:='SELECT id::text id,hotel_id::text hotel_id,name,description,active,id sort_id FROM facility WHERE hotel_id=$1';
 WHEN 'service' THEN query:='SELECT id::text id,hotel_id::text hotel_id,name,unit_price::text unit_price,active,id sort_id FROM service WHERE hotel_id=$1';
 WHEN 'accommodation_package' THEN query:='SELECT p.id::text id,p.hotel_id::text hotel_id,p.room_type_id::text room_type_id,p.name,p.nights,p.price::text price,p.active,p.id sort_id,(SELECT coalesce(jsonb_agg(jsonb_build_object(''service_id'',s.service_id::text,''name'',v.name,''quantity'',s.quantity) ORDER BY s.service_id),''[]''::jsonb) FROM package_service s JOIN service v ON v.id=s.service_id WHERE s.package_id=p.id) services FROM accommodation_package p WHERE p.hotel_id=$1';
 WHEN 'event_space' THEN query:='SELECT id::text id,hotel_id::text hotel_id,name,capacity,hourly_rate::text hourly_rate,active,id sort_id FROM event_space WHERE hotel_id=$1';
 WHEN 'catering_package' THEN query:='SELECT id::text id,hotel_id::text hotel_id,name,price_per_plate::text price_per_plate,active,id sort_id FROM catering_package WHERE hotel_id=$1';
 WHEN 'inventory' THEN query:='SELECT i.hotel_id::text hotel_id,i.product_id::text product_id,p.name product_name,i.quantity,i.reorder_level,i.unit_price::text unit_price,i.active,p.active product_active,(i.quantity<=i.reorder_level) low_stock,i.product_id sort_id FROM inventory i JOIN product p ON p.id=i.product_id WHERE i.hotel_id=$1';
 WHEN 'product' THEN query:='SELECT id::text id,name,active,id sort_id FROM product';
 ELSE RAISE EXCEPTION 'Unknown catalog' USING ERRCODE='22023'; END CASE;
 EXECUTE 'SELECT count(*) FROM ('||query||') q' INTO total USING p_hotel;
 EXECUTE 'SELECT coalesce(jsonb_agg(to_jsonb(x)-''sort_id'' ORDER BY x.sort_id),''[]''::jsonb) FROM ('||query||' ORDER BY sort_id LIMIT $2 OFFSET $3) x' INTO items USING p_hotel,p_limit,p_offset;
 RETURN jsonb_build_object('kind',p_kind,'items',items,'total',total,'limit',p_limit,'offset',p_offset);
END $$;

CREATE FUNCTION api_customers(p_actor bigint,p_hotel bigint,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE items jsonb; total bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing']); PERFORM _api_page(p_limit,p_offset);
 -- Customer identity is deliberately shared across the chain. Related booking
 -- counts and financial access remain limited to the selected hotel.
 SELECT count(*) INTO total FROM customer;
 SELECT coalesce(jsonb_agg(to_jsonb(x)-'sort_id' ORDER BY x.sort_id DESC),'[]'::jsonb) INTO items FROM (
 SELECT c.id::text id,c.customer_type,c.display_name,c.email,c.phone,c.company_name,c.tax_identifier,c.active,c.id sort_id,
 (SELECT count(*) FROM booking b WHERE b.customer_id=c.id AND b.hotel_id=p_hotel) hotel_booking_count
 FROM customer c ORDER BY c.id DESC LIMIT p_limit OFFSET p_offset)x;
 RETURN jsonb_build_object('items',items,'total',total,'limit',p_limit,'offset',p_offset);
END $$;

CREATE FUNCTION api_guests(p_actor bigint,p_hotel bigint,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE items jsonb; total bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk']); PERFORM _api_page(p_limit,p_offset);
 SELECT count(*) INTO total FROM guest;
 SELECT coalesce(jsonb_agg(to_jsonb(x)-'sort_id' ORDER BY x.sort_id DESC),'[]'::jsonb) INTO items FROM (
 SELECT g.id::text id,g.full_name,g.email,g.phone,g.id sort_id,
 (SELECT count(*) FROM reservation_guest r JOIN booking b ON b.id=r.booking_id WHERE r.guest_id=g.id AND b.hotel_id=p_hotel) hotel_booking_count
 FROM guest g ORDER BY g.id DESC LIMIT p_limit OFFSET p_offset)x;
 RETURN jsonb_build_object('items',items,'total',total,'limit',p_limit,'offset',p_offset);
END $$;

CREATE FUNCTION api_stock_movements(p_actor bigint,p_hotel bigint,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE items jsonb; total bigint; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['inventory']); PERFORM _api_page(p_limit,p_offset);
 SELECT count(*) INTO total FROM stock_movement WHERE hotel_id=p_hotel;
 SELECT coalesce(jsonb_agg(to_jsonb(x)-'sort_id' ORDER BY x.sort_id DESC),'[]'::jsonb) INTO items FROM (
 SELECT m.id::text id,m.hotel_id::text hotel_id,m.product_id::text product_id,p.name product_name,m.delta,m.reason,m.order_item_id::text order_item_id,m.actor_id::text actor_id,s.full_name actor_name,m.recorded_at,m.id sort_id
 FROM stock_movement m JOIN product p ON p.id=m.product_id JOIN staff s ON s.id=m.actor_id WHERE m.hotel_id=p_hotel ORDER BY m.id DESC LIMIT p_limit OFFSET p_offset)x;
 RETURN jsonb_build_object('items',items,'total',total,'limit',p_limit,'offset',p_offset);
END $$;

CREATE FUNCTION api_reports(p_actor bigint,p_hotel bigint,p_kind text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE query text; items jsonb; total bigint; BEGIN
 IF p_kind IN ('low_stock','inventory_reconciliation') THEN PERFORM _authorize(p_actor,p_hotel,ARRAY['inventory']);
 ELSIF p_kind IN ('occupied_rooms','booked_room_nights','upcoming_events') THEN PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk']);
 ELSE PERFORM _authorize(p_actor,p_hotel,ARRAY['billing']); END IF;
 CASE p_kind
 WHEN 'balances' THEN query:='SELECT f.folio_id::text folio_id,f.customer_id::text customer_id,c.display_name customer_name,f.currency,f.status,f.net_amount::text net_amount,f.tax_amount::text tax_amount,f.total_amount::text total_amount,f.paid_amount::text paid_amount,f.refunded_amount::text refunded_amount,f.balance_due::text balance_due,f.folio_id sort_id FROM folio_balance f JOIN customer c ON c.id=f.customer_id WHERE f.hotel_id=$1';
 WHEN 'low_stock' THEN query:='SELECT product_id::text product_id,name,quantity,reorder_level,unit_price::text unit_price,product_id sort_id FROM low_stock WHERE hotel_id=$1';
 WHEN 'inventory_reconciliation' THEN query:='SELECT r.product_id::text product_id,p.name,r.quantity,r.ledger_quantity::text ledger_quantity,r.difference::text difference,r.product_id sort_id FROM inventory_reconciliation r JOIN product p ON p.id=r.product_id WHERE r.hotel_id=$1';
 WHEN 'occupied_rooms' THEN query:='SELECT r.id::text room_id,r.room_number,b.id::text booking_id,a.occupants,a.id sort_id FROM room_allocation a JOIN room r ON r.id=a.room_id JOIN booking b ON b.id=a.booking_id JOIN hotel h ON h.id=a.hotel_id WHERE a.hotel_id=$1 AND a.state=''active'' AND b.status=''checked_in'' AND a.during @> (now() AT TIME ZONE h.timezone)::date';
 WHEN 'booked_room_nights' THEN query:='SELECT h.id::text hotel_id,(now() AT TIME ZONE h.timezone)::date period_start,(now() AT TIME ZONE h.timezone)::date+30 period_end,coalesce((SELECT sum(upper(a.during*w.period)-lower(a.during*w.period)) FROM room_allocation a CROSS JOIN LATERAL(SELECT daterange((now() AT TIME ZONE h.timezone)::date,(now() AT TIME ZONE h.timezone)::date+30,''[)'') period)w WHERE a.hotel_id=h.id AND a.purpose=''stay'' AND a.state=''active'' AND a.during && w.period),0)::text booked_room_nights,h.id sort_id FROM hotel h WHERE h.id=$1';
 WHEN 'charges' THEN query:='SELECT b.kind,sum(c.net_amount)::text net_charges,sum(c.tax_amount)::text tax,sum(c.net_amount+c.tax_amount)::text total_charges,b.kind sort_id FROM charge c JOIN booking b ON b.id=c.booking_id WHERE b.hotel_id=$1 GROUP BY b.kind';
 WHEN 'upcoming_events' THEN query:='SELECT e.booking_id::text booking_id,e.name,e.attendees,a.starts_at,a.ends_at,s.id::text event_space_id,s.name space,a.starts_at sort_id FROM event_reservation e JOIN booking b ON b.id=e.booking_id JOIN event_allocation a ON a.booking_id=e.booking_id JOIN event_space s ON s.id=a.event_space_id WHERE b.hotel_id=$1 AND b.status=''confirmed'' AND a.state=''active'' AND a.starts_at>=now()';
 WHEN 'payment_reconciliation' THEN query:='SELECT p.id::text payment_id,p.folio_id::text folio_id,p.amount::text amount,coalesce(sum(r.amount),0)::text refunded,(p.amount-coalesce(sum(r.amount),0))::text net_received,p.id sort_id FROM payment p LEFT JOIN refund r ON r.payment_id=p.id JOIN folio f ON f.id=p.folio_id WHERE f.hotel_id=$1 GROUP BY p.id';
 ELSE RAISE EXCEPTION 'Unknown report' USING ERRCODE='22023'; END CASE;
 EXECUTE 'SELECT count(*) FROM ('||query||') q' INTO total USING p_hotel;
 EXECUTE 'SELECT coalesce(jsonb_agg(to_jsonb(x)-''sort_id'' ORDER BY x.sort_id),''[]''::jsonb) FROM ('||query||' ORDER BY sort_id LIMIT 1000) x' INTO items USING p_hotel;
 RETURN jsonb_build_object('kind',p_kind,'items',items,'total',total,'limit',1000,'truncated',total>1000);
END $$;

CREATE FUNCTION api_event_availability(p_actor bigint,p_hotel bigint,p_start timestamptz,p_end timestamptz) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE items jsonb; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk']);
 IF p_start IS NULL OR p_end IS NULL OR p_end<=p_start OR NOT isfinite(p_start) OR NOT isfinite(p_end) THEN
 RAISE EXCEPTION 'A finite positive event interval is required' USING ERRCODE='22023'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',s.id::text,'hotel_id',s.hotel_id::text,'name',s.name,'capacity',s.capacity,'hourly_rate',s.hourly_rate::text) ORDER BY s.id),'[]'::jsonb)
 INTO items FROM event_space s JOIN hotel h ON h.id=s.hotel_id WHERE s.hotel_id=p_hotel AND s.active AND h.active
 AND NOT EXISTS(SELECT 1 FROM event_allocation a WHERE a.event_space_id=s.id AND a.state='active' AND a.during && tstzrange(p_start,p_end,'[)'));
 RETURN jsonb_build_object('items',items,'starts_at',p_start,'ends_at',p_end);
END $$;

-- Grant this migration's explicit public read surface only. Auth functions and
-- internal helpers created in other migrations must not acquire app privileges.
DO $$ DECLARE f record; BEGIN
 FOR f IN SELECT p.oid::regprocedure signature,p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='hotel' AND p.proname=ANY(ARRAY[
 '_api_page','_api_booking_summary','api_hotels','api_dashboard','api_bookings','api_booking','api_folios','api_folio_detail','api_catalog','api_customers','api_guests','api_stock_movements','api_reports','api_event_availability']) LOOP
 EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC,hotel_app',f.signature);
 IF left(f.proname,1)<>'_' THEN
 EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO hotel_app',f.signature); END IF;
 END LOOP;
END $$;
COMMIT;
