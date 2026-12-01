BEGIN;
SET search_path=hotel,pg_catalog;

-- A new corporate billing identity is enrolled by a property administrator.
-- Existing customer records are never claimed by matching an email or company name.
CREATE TABLE corporate_access (
 customer_id bigint PRIMARY KEY REFERENCES customer,
 managing_hotel_id bigint NOT NULL REFERENCES hotel.hotel,
 representative_email text NOT NULL UNIQUE CHECK(representative_email=lower(btrim(representative_email))),
 verified_by bigint NOT NULL REFERENCES staff,
 verification_reference text NOT NULL CHECK(length(btrim(verification_reference)) BETWEEN 5 AND 1000),
 verified_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 enabled boolean NOT NULL DEFAULT true
);
CREATE INDEX corporate_access_hotel_idx ON corporate_access(managing_hotel_id,customer_id);
CREATE TABLE corporate_invitation (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 customer_id bigint NOT NULL REFERENCES corporate_access,
 token_hash text NOT NULL UNIQUE CHECK(token_hash~'^[a-f0-9]{64}$'),
 issued_by bigint NOT NULL REFERENCES staff,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 expires_at timestamptz NOT NULL CHECK(expires_at>created_at),
 revoked_at timestamptz,
 accepted_at timestamptz,
 CHECK(revoked_at IS NULL OR revoked_at>=created_at),
 CHECK(accepted_at IS NULL OR accepted_at>=created_at),
 CHECK(NOT(revoked_at IS NOT NULL AND accepted_at IS NOT NULL))
);
CREATE UNIQUE INDEX corporate_invitation_pending_idx ON corporate_invitation(customer_id) WHERE revoked_at IS NULL AND accepted_at IS NULL;
CREATE TABLE corporate_access_event (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 customer_id bigint NOT NULL REFERENCES corporate_access,
 staff_id bigint REFERENCES staff,
 user_id bigint REFERENCES customer_user,
 action text NOT NULL CHECK(action IN ('verified','invited','activated','suspended','resumed')),
 note text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((action='activated' AND user_id IS NOT NULL AND staff_id IS NULL) OR (action<>'activated' AND staff_id IS NOT NULL AND user_id IS NULL))
);
CREATE INDEX corporate_access_event_customer_idx ON corporate_access_event(customer_id,id);
CREATE TRIGGER immutable_record BEFORE UPDATE OR DELETE ON corporate_access_event FOR EACH ROW EXECUTE FUNCTION _immutable();
CREATE TRIGGER immutable_record BEFORE UPDATE OR DELETE ON customer_activity FOR EACH ROW EXECUTE FUNCTION _immutable();

CREATE FUNCTION staff_create_corporate(p_actor bigint,p_key text,p_hotel bigint,p_company text,p_contact text,p_email text,p_phone text,p_tax text,p_verification text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint; v_email text:=lower(btrim(p_email)); payload jsonb:=jsonb_build_array(p_actor,p_hotel,p_company,p_contact,p_email,p_phone,p_tax,p_verification);
BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['admin']);
 c:=_request(p_key,'staff_create_corporate',payload);IF c IS NOT NULL THEN RETURN c;END IF;
 IF p_company IS NULL OR length(btrim(p_company)) NOT BETWEEN 1 AND 200 OR p_contact IS NULL OR length(btrim(p_contact)) NOT BETWEEN 1 AND 200 OR v_email IS NULL OR length(v_email)>254 OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' OR p_verification IS NULL OR length(btrim(p_verification)) NOT BETWEEN 5 AND 1000 THEN RAISE EXCEPTION 'Invalid corporate verification fields' USING ERRCODE='22023';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('portal-email:'||v_email,0));
 IF EXISTS(SELECT 1 FROM customer_user WHERE customer_user.email=v_email) OR EXISTS(SELECT 1 FROM corporate_access WHERE representative_email=v_email) THEN RAISE EXCEPTION 'Email already has portal access' USING ERRCODE='23505';END IF;
 c:=create_customer(p_actor,p_key||':customer',p_hotel,'corporate',btrim(p_contact),v_email,p_phone,btrim(p_company),p_tax);
 INSERT INTO corporate_access(customer_id,managing_hotel_id,representative_email,verified_by,verification_reference) VALUES(c,p_hotel,v_email,p_actor,btrim(p_verification));
 INSERT INTO corporate_access_event(customer_id,staff_id,action,note) VALUES(c,p_actor,'verified',btrim(p_verification));
 RETURN _finish(p_key,'staff_create_corporate',payload,c,p_actor,p_hotel);
END $$;

CREATE FUNCTION staff_corporate_accounts(p_actor bigint,p_hotel bigint,p_limit integer DEFAULT 25,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE result jsonb;BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['admin']); PERFORM _api_page(p_limit,p_offset);
 SELECT jsonb_build_object('items',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'sort_id' ORDER BY x.sort_id DESC),'[]'::jsonb) FROM(
 SELECT c.id::text id,c.id sort_id,c.company_name,c.display_name contact_name,a.representative_email email,c.tax_identifier,a.verification_reference,a.verified_at,
 CASE WHEN NOT a.enabled THEN 'suspended' WHEN u.id IS NOT NULL THEN 'active' ELSE 'awaiting_activation' END status,
 (SELECT i.expires_at FROM corporate_invitation i WHERE i.customer_id=c.id AND i.revoked_at IS NULL AND i.accepted_at IS NULL) invitation_expires_at,
 (SELECT coalesce(jsonb_agg(jsonb_build_object('action',e.action,'at',e.created_at,'note',e.note,'staff_id',e.staff_id::text,'user_id',e.user_id::text) ORDER BY e.id DESC),'[]'::jsonb) FROM (SELECT * FROM corporate_access_event WHERE customer_id=c.id ORDER BY id DESC LIMIT 20)e) history
 FROM corporate_access a JOIN customer c ON c.id=a.customer_id LEFT JOIN customer_user u ON u.customer_id=c.id
 WHERE a.managing_hotel_id=p_hotel ORDER BY c.id DESC LIMIT p_limit OFFSET p_offset)x),
 'total',(SELECT count(*) FROM corporate_access WHERE managing_hotel_id=p_hotel),'limit',p_limit,'offset',p_offset) INTO result;
 RETURN result;
END $$;

CREATE FUNCTION staff_invite_corporate(p_actor bigint,p_hotel bigint,p_customer bigint,p_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE a corporate_access; invitation bigint; expiry timestamptz:=clock_timestamp()+interval '48 hours';BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['admin']);
 SELECT * INTO a FROM corporate_access WHERE customer_id=p_customer AND managing_hotel_id=p_hotel FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Corporate account not found' USING ERRCODE='P0002';END IF;
 IF NOT a.enabled OR EXISTS(SELECT 1 FROM customer_user WHERE customer_id=p_customer) THEN RAISE EXCEPTION 'Corporate account cannot be invited';END IF;
 UPDATE corporate_invitation SET revoked_at=clock_timestamp() WHERE customer_id=p_customer AND revoked_at IS NULL AND accepted_at IS NULL;
 INSERT INTO corporate_invitation(customer_id,token_hash,issued_by,expires_at) VALUES(p_customer,p_hash,p_actor,expiry) RETURNING id INTO invitation;
 INSERT INTO corporate_access_event(customer_id,staff_id,action) VALUES(p_customer,p_actor,'invited');
 RETURN jsonb_build_object('id',invitation::text,'expiresAt',expiry,'email',a.representative_email);
END $$;

CREATE FUNCTION staff_set_corporate_access(p_actor bigint,p_key text,p_hotel bigint,p_customer bigint,p_enabled boolean,p_reason text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE result bigint;payload jsonb:=jsonb_build_array(p_actor,p_hotel,p_customer,p_enabled,p_reason);BEGIN
 PERFORM _authorize(p_actor,p_hotel,ARRAY['admin']);
 PERFORM 1 FROM corporate_access WHERE customer_id=p_customer AND managing_hotel_id=p_hotel FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Corporate account not found' USING ERRCODE='P0002';END IF;
 result:=_request(p_key,'staff_set_corporate_access',payload);IF result IS NOT NULL THEN RETURN result;END IF;
 IF p_enabled IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Access change needs a reason' USING ERRCODE='22023';END IF;
 UPDATE corporate_access SET enabled=p_enabled WHERE customer_id=p_customer;
 UPDATE customer_user SET active=p_enabled WHERE customer_id=p_customer;
 IF NOT p_enabled THEN
  UPDATE customer_session SET revoked_at=clock_timestamp() WHERE user_id IN(SELECT id FROM customer_user WHERE customer_id=p_customer) AND revoked_at IS NULL;
  UPDATE corporate_invitation SET revoked_at=clock_timestamp() WHERE customer_id=p_customer AND revoked_at IS NULL AND accepted_at IS NULL;
 END IF;
 INSERT INTO corporate_access_event(customer_id,staff_id,action,note) VALUES(p_customer,p_actor,CASE WHEN p_enabled THEN 'resumed' ELSE 'suspended' END,btrim(p_reason));
 RETURN _finish(p_key,'staff_set_corporate_access',payload,p_customer,p_actor,p_hotel);
END $$;

CREATE FUNCTION portal_accept_corporate(p_hash text,p_email text,p_password_hash text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE invitation corporate_invitation;a corporate_access;u bigint;c bigint;BEGIN
 SELECT customer_id INTO c FROM corporate_invitation WHERE token_hash=p_hash;
 IF c IS NULL THEN RAISE EXCEPTION 'Invitation invalid or expired';END IF;
 -- All invitation changes lock the account first to serialize activation,
 -- reissuing and suspension with the same lock order.
 SELECT * INTO a FROM corporate_access WHERE customer_id=c FOR UPDATE;
 SELECT * INTO invitation FROM corporate_invitation WHERE token_hash=p_hash FOR UPDATE;
 IF NOT a.enabled OR invitation.accepted_at IS NOT NULL OR invitation.revoked_at IS NOT NULL OR invitation.expires_at<=clock_timestamp() OR p_email IS NULL OR lower(btrim(p_email))<>a.representative_email OR NOT EXISTS(SELECT 1 FROM customer WHERE id=c AND active AND customer_type='corporate') THEN RAISE EXCEPTION 'Invitation invalid or expired';END IF;
 IF p_password_hash IS NULL OR p_password_hash NOT LIKE 'scrypt$%' THEN RAISE EXCEPTION 'Invalid password hash' USING ERRCODE='22023';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('portal-email:'||a.representative_email,0));
 INSERT INTO customer_user(customer_id,email,password_hash) VALUES(c,a.representative_email,p_password_hash) RETURNING id INTO u;
 UPDATE corporate_invitation SET accepted_at=clock_timestamp() WHERE id=invitation.id;
 INSERT INTO corporate_access_event(customer_id,user_id,action) VALUES(c,u,'activated');
 RETURN u;
END $$;

CREATE OR REPLACE FUNCTION portal_register(p_email text,p_name text,p_password_hash text) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint; u bigint; v_email text:=lower(btrim(p_email));BEGIN
 IF v_email IS NULL OR length(v_email)>254 OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' OR p_name IS NULL OR length(btrim(p_name)) NOT BETWEEN 1 AND 200 OR p_password_hash IS NULL OR p_password_hash NOT LIKE 'scrypt$%' THEN RAISE EXCEPTION 'Invalid account fields' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('portal-email:'||v_email,0));
 IF EXISTS(SELECT 1 FROM corporate_access WHERE representative_email=v_email) THEN RAISE EXCEPTION 'Use your corporate invitation';END IF;
 INSERT INTO customer(customer_type,display_name,email) VALUES('individual',btrim(p_name),v_email) RETURNING id INTO c;
 INSERT INTO customer_user(customer_id,email,password_hash) VALUES(c,v_email,p_password_hash) RETURNING id INTO u;RETURN u;
END $$;
CREATE OR REPLACE FUNCTION _portal_customer(p_hash text) RETURNS bigint LANGUAGE plpgsql STABLE SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE result bigint; BEGIN SELECT u.customer_id INTO result FROM customer_session s JOIN customer_user u ON u.id=s.user_id JOIN customer c ON c.id=u.customer_id
 WHERE s.token_hash=p_hash AND s.revoked_at IS NULL AND s.expires_at>statement_timestamp() AND u.active AND c.active
 AND(c.customer_type='individual' OR EXISTS(SELECT 1 FROM corporate_access a WHERE a.customer_id=c.id AND a.enabled));
 IF result IS NULL THEN RAISE EXCEPTION 'Customer session required' USING ERRCODE='28000';END IF;RETURN result;END $$;
CREATE OR REPLACE FUNCTION portal_session(p_hash text) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$
DECLARE c bigint:=_portal_customer(p_hash);BEGIN RETURN (SELECT jsonb_build_object('id',u.id::text,'name',v.display_name,'email',u.email,'account_type',v.customer_type,'company_name',v.company_name,'corporate_verified',v.customer_type='corporate') FROM customer_user u JOIN customer v ON v.id=u.customer_id WHERE u.customer_id=c);END $$;
CREATE OR REPLACE FUNCTION portal_login_lookup(p_email text) RETURNS TABLE(id bigint,password_hash text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,hotel,pg_temp AS $$SELECT u.id,u.password_hash FROM customer_user u JOIN customer c ON c.id=u.customer_id WHERE u.email=lower(btrim(p_email)) AND u.active AND c.active AND(c.customer_type='individual' OR EXISTS(SELECT 1 FROM corporate_access a WHERE a.customer_id=c.id AND a.enabled))$$;

REVOKE ALL ON corporate_access,corporate_invitation,corporate_access_event FROM PUBLIC,hotel_app,hotel_auth,hotel_portal;
REVOKE ALL ON SEQUENCE corporate_invitation_id_seq,corporate_access_event_id_seq FROM PUBLIC,hotel_app,hotel_auth,hotel_portal;
REVOKE ALL ON FUNCTION staff_create_corporate(bigint,text,bigint,text,text,text,text,text,text),staff_corporate_accounts(bigint,bigint,integer,integer),staff_invite_corporate(bigint,bigint,bigint,text),staff_set_corporate_access(bigint,text,bigint,bigint,boolean,text),portal_accept_corporate(text,text,text) FROM PUBLIC,hotel_app,hotel_auth,hotel_portal;
GRANT EXECUTE ON FUNCTION staff_create_corporate(bigint,text,bigint,text,text,text,text,text,text),staff_corporate_accounts(bigint,bigint,integer,integer),staff_invite_corporate(bigint,bigint,bigint,text),staff_set_corporate_access(bigint,text,bigint,bigint,boolean,text) TO hotel_app;
GRANT EXECUTE ON FUNCTION portal_accept_corporate(text,text,text) TO hotel_portal;
COMMIT;
