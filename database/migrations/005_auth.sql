BEGIN;
SET search_path = hotel, pg_catalog;

-- Authentication is a separate server-only privilege from hotel operations.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hotel_auth') THEN
    CREATE ROLE hotel_auth NOLOGIN;
  END IF;
END $$;

CREATE TABLE hotel.app_session (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id bigint NOT NULL REFERENCES hotel.app_user(id),
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[a-f0-9]{64}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  CHECK (expires_at > created_at),
  CHECK (revoked_at IS NULL OR revoked_at >= created_at)
);
CREATE INDEX app_session_user_idx ON hotel.app_session(user_id);
CREATE INDEX app_session_expiry_idx ON hotel.app_session(expires_at);

CREATE FUNCTION hotel._session_immutable() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, hotel, pg_temp AS $$
BEGIN
  IF ROW(NEW.id, NEW.user_id, NEW.token_hash, NEW.created_at, NEW.expires_at)
     IS DISTINCT FROM ROW(OLD.id, OLD.user_id, OLD.token_hash, OLD.created_at, OLD.expires_at) THEN
    RAISE EXCEPTION 'Session identity and lifetime are immutable';
  END IF;
  IF OLD.revoked_at IS NOT NULL AND NEW.revoked_at IS DISTINCT FROM OLD.revoked_at THEN
    RAISE EXCEPTION 'A revoked session cannot be restored or changed';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER session_immutable BEFORE UPDATE ON hotel.app_session
FOR EACH ROW EXECUTE FUNCTION hotel._session_immutable();

CREATE FUNCTION hotel.backend_auth_lookup(p_username text)
RETURNS TABLE (id bigint, staff_id bigint, password_hash text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, hotel, pg_temp AS $$
  SELECT u.id, u.staff_id, u.password_hash
  FROM hotel.app_user u JOIN hotel.staff s ON s.id = u.staff_id
  WHERE u.username = p_username AND u.active AND s.active;
$$;

-- The client cannot choose a user, expiration, or identity through HTTP.
-- Only the trusted authentication server calls this after password verification.
CREATE FUNCTION hotel.backend_create_session(p_user_id bigint, p_token_hash text)
RETURNS timestamptz
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, hotel, pg_temp AS $$
DECLARE v_now timestamptz := clock_timestamp(); v_expires timestamptz;
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[a-f0-9]{64}$' THEN
    RAISE EXCEPTION 'Invalid session token hash';
  END IF;
  PERFORM 1 FROM hotel.app_user u JOIN hotel.staff s ON s.id = u.staff_id
  WHERE u.id = p_user_id AND u.active AND s.active FOR SHARE OF u, s;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_expires := v_now + interval '8 hours';
  INSERT INTO hotel.app_session(user_id, token_hash, created_at, expires_at)
  VALUES (p_user_id, p_token_hash, v_now, v_expires);
  RETURN v_expires;
END $$;

CREATE FUNCTION hotel.backend_session(p_token_hash text)
RETURNS TABLE (id bigint, staff_id bigint, username text, staff_name text, hotel_roles jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, hotel, pg_temp AS $$
  SELECT u.id, u.staff_id, u.username, s.full_name,
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'hotelId', h.id::text, 'hotelName', h.name, 'role', r.role
      ) ORDER BY h.id, r.role)
      FROM hotel.staff_hotel_role r JOIN hotel.hotel h ON h.id = r.hotel_id
      WHERE r.staff_id = s.id AND h.active
    ), '[]'::jsonb)
  FROM hotel.app_session session
  JOIN hotel.app_user u ON u.id = session.user_id
  JOIN hotel.staff s ON s.id = u.staff_id
  WHERE session.token_hash = p_token_hash AND session.revoked_at IS NULL
    AND session.expires_at > statement_timestamp() AND u.active AND s.active;
$$;

CREATE FUNCTION hotel.backend_revoke_session(p_token_hash text)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, hotel, pg_temp AS $$
  UPDATE hotel.app_session SET revoked_at = clock_timestamp()
  WHERE token_hash = p_token_hash AND revoked_at IS NULL;
$$;

REVOKE ALL ON hotel.app_session FROM PUBLIC, hotel_app, hotel_auth;
REVOKE ALL ON SEQUENCE hotel.app_session_id_seq FROM PUBLIC, hotel_app, hotel_auth;
REVOKE ALL ON FUNCTION hotel._session_immutable() FROM PUBLIC, hotel_app, hotel_auth;
REVOKE ALL ON FUNCTION hotel.backend_auth_lookup(text) FROM PUBLIC, hotel_app, hotel_auth;
REVOKE ALL ON FUNCTION hotel.backend_create_session(bigint,text) FROM PUBLIC, hotel_app, hotel_auth;
REVOKE ALL ON FUNCTION hotel.backend_session(text) FROM PUBLIC, hotel_app, hotel_auth;
REVOKE ALL ON FUNCTION hotel.backend_revoke_session(text) FROM PUBLIC, hotel_app, hotel_auth;
GRANT USAGE ON SCHEMA hotel TO hotel_auth;
GRANT EXECUTE ON FUNCTION hotel.backend_auth_lookup(text) TO hotel_auth;
GRANT EXECUTE ON FUNCTION hotel.backend_create_session(bigint,text) TO hotel_auth;
GRANT EXECUTE ON FUNCTION hotel.backend_session(text) TO hotel_auth;
GRANT EXECUTE ON FUNCTION hotel.backend_revoke_session(text) TO hotel_auth;
COMMIT;
