BEGIN;
SET search_path=hotel,pg_catalog;
CREATE FUNCTION api_calendar(p_actor bigint,p_hotel bigint,p_start date,p_end date,p_purpose text DEFAULT NULL,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE result jsonb; zone text; BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['frontdesk','billing']);
 PERFORM _api_page(p_limit,p_offset);
 IF p_start IS NULL OR p_end IS NULL OR NOT isfinite(p_start) OR NOT isfinite(p_end) OR p_end<=p_start OR p_end-p_start>366 THEN
  RAISE EXCEPTION 'Choose a positive finite interval of at most 366 days' USING ERRCODE='22023'; END IF;
 IF p_purpose IS NOT NULL AND p_purpose NOT IN ('stay','event','maintenance') THEN
  RAISE EXCEPTION 'Unknown allocation purpose' USING ERRCODE='22023'; END IF;
 SELECT timezone INTO zone FROM hotel.hotel WHERE id=p_hotel;
 WITH allocations AS (
  SELECT a.id sort_id,'room'::text kind,a.id::text id,a.hotel_id::text hotel_id,a.room_id::text resource_id,r.room_number resource_name,
   a.booking_id::text booking_id,a.purpose,a.state,a.check_in,a.check_out,
   (a.check_in::timestamp AT TIME ZONE zone) starts_at,(a.check_out::timestamp AT TIME ZONE zone) ends_at,a.note
  FROM room_allocation a JOIN room r ON r.id=a.room_id
  WHERE a.hotel_id=p_hotel AND a.during && daterange(p_start,p_end,'[)') AND (p_purpose IS NULL OR a.purpose=p_purpose)
  UNION ALL
  SELECT a.id,'event',a.id::text,a.hotel_id::text,a.event_space_id::text,s.name,a.booking_id::text,a.purpose,a.state,NULL::date,NULL::date,a.starts_at,a.ends_at,a.note
  FROM event_allocation a JOIN event_space s ON s.id=a.event_space_id
  WHERE a.hotel_id=p_hotel AND a.during && tstzrange(p_start::timestamp AT TIME ZONE zone,p_end::timestamp AT TIME ZONE zone,'[)') AND (p_purpose IS NULL OR a.purpose=p_purpose)
 ), page AS (SELECT * FROM allocations ORDER BY starts_at,kind,sort_id LIMIT p_limit OFFSET p_offset)
 SELECT jsonb_build_object('items',(SELECT coalesce(jsonb_agg(to_jsonb(p)-'sort_id' ORDER BY starts_at,kind,sort_id),'[]'::jsonb) FROM page p),
  'total',(SELECT count(*) FROM allocations),'limit',p_limit,'offset',p_offset,'timezone',zone,'start_date',p_start,'end_date',p_end) INTO result;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION api_calendar(bigint,bigint,date,date,text,integer,integer) FROM PUBLIC,hotel_auth;
GRANT EXECUTE ON FUNCTION api_calendar(bigint,bigint,date,date,text,integer,integer) TO hotel_app;
COMMIT;
