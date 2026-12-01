BEGIN;
SET search_path=hotel,public;
CREATE FUNCTION backend_assert_scope(p_actor bigint,p_hotel bigint,p_kind text,p_id bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=hotel,pg_temp AS $$
DECLARE actual_hotel bigint;
BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing','inventory']);
 CASE p_kind
 WHEN 'booking' THEN SELECT hotel_id INTO actual_hotel FROM booking WHERE id=p_id;
 WHEN 'folio' THEN SELECT hotel_id INTO actual_hotel FROM folio WHERE id=p_id;
 WHEN 'payment' THEN SELECT f.hotel_id INTO actual_hotel FROM payment p JOIN folio f ON f.id=p.folio_id WHERE p.id=p_id;
 WHEN 'order' THEN SELECT hotel_id INTO actual_hotel FROM product_order WHERE id=p_id;
 WHEN 'allocation' THEN SELECT hotel_id INTO actual_hotel FROM room_allocation WHERE id=p_id AND purpose='stay';
 WHEN 'room_block' THEN SELECT hotel_id INTO actual_hotel FROM room_allocation WHERE id=p_id AND purpose='maintenance';
 WHEN 'event_block' THEN SELECT hotel_id INTO actual_hotel FROM event_allocation WHERE id=p_id AND purpose='maintenance';
 ELSE RAISE EXCEPTION 'Unknown scope type' USING ERRCODE='22023';
 END CASE;
 IF actual_hotel IS DISTINCT FROM p_hotel THEN RAISE EXCEPTION 'Resource not found in hotel' USING ERRCODE='P0002'; END IF;
END $$;
REVOKE ALL ON FUNCTION backend_assert_scope(bigint,bigint,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION backend_assert_scope(bigint,bigint,text,bigint) TO hotel_app;
COMMIT;
