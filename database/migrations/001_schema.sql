BEGIN;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE SCHEMA hotel;
SET search_path = hotel, public;

CREATE TABLE hotel (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name text NOT NULL CHECK (btrim(name) <> ''),
 address text NOT NULL,
 city text NOT NULL,
 country text NOT NULL,
 postal_code text,
 phone text,
 timezone text NOT NULL DEFAULT 'Asia/Kolkata',
 currency char(3) NOT NULL DEFAULT 'INR' CHECK (currency ~ '^[A-Z]{3}$'),
 tax_rate numeric(7,6) NOT NULL DEFAULT 0 CHECK (tax_rate BETWEEN 0 AND 1),
 cancellation_rate numeric(7,6) NOT NULL DEFAULT 0.1 CHECK (cancellation_rate BETWEEN 0 AND 1),
 active boolean NOT NULL DEFAULT true
);
CREATE TABLE customer (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 customer_type text NOT NULL CHECK (customer_type IN ('individual','corporate')),
 display_name text NOT NULL CHECK (btrim(display_name) <> ''),
 email text,
 phone text,
 company_name text,
 tax_identifier text,
 active boolean NOT NULL DEFAULT true,
 CHECK ((customer_type='individual' AND company_name IS NULL AND tax_identifier IS NULL)
     OR (customer_type='corporate' AND company_name IS NOT NULL AND btrim(company_name)<>''))
);
CREATE TABLE guest (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 full_name text NOT NULL CHECK (btrim(full_name) <> ''),
 email text,
 phone text
);
CREATE TABLE department (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name text NOT NULL UNIQUE
);
CREATE TABLE staff (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 full_name text NOT NULL,
 email text NOT NULL UNIQUE,
 department_id bigint NOT NULL REFERENCES department,
 active boolean NOT NULL DEFAULT true
);
CREATE TABLE app_user (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 staff_id bigint NOT NULL UNIQUE REFERENCES staff,
 username text NOT NULL UNIQUE,
 password_hash text NOT NULL CHECK (length(password_hash) >= 40),
 active boolean NOT NULL DEFAULT true
);
CREATE TABLE staff_hotel_role (
 staff_id bigint NOT NULL REFERENCES staff,
 hotel_id bigint NOT NULL REFERENCES hotel,
 role text NOT NULL CHECK (role IN ('admin','frontdesk','billing','inventory')),
 PRIMARY KEY (staff_id,hotel_id,role)
);
CREATE TABLE room_type (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 name text NOT NULL,
 capacity integer NOT NULL CHECK (capacity>0),
 nightly_rate numeric(14,2) NOT NULL CHECK (nightly_rate>=0),
 upgrade_rank integer NOT NULL CHECK (upgrade_rank>=0),
 active boolean NOT NULL DEFAULT true,
 UNIQUE (hotel_id,name), UNIQUE (id,hotel_id)
);
CREATE TABLE room (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 room_type_id bigint NOT NULL,
 room_number text NOT NULL,
 active boolean NOT NULL DEFAULT true,
 UNIQUE (hotel_id,room_number), UNIQUE(id,hotel_id),
 FOREIGN KEY(room_type_id,hotel_id) REFERENCES room_type(id,hotel_id)
);
CREATE TABLE facility (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 name text NOT NULL,
 description text,
 active boolean NOT NULL DEFAULT true,
 UNIQUE(hotel_id,name)
);
CREATE TABLE service (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 name text NOT NULL,
 unit_price numeric(14,2) NOT NULL CHECK(unit_price>=0),
 active boolean NOT NULL DEFAULT true,
 UNIQUE(hotel_id,name), UNIQUE(id,hotel_id)
);
CREATE TABLE accommodation_package (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 room_type_id bigint NOT NULL,
 name text NOT NULL,
 nights integer NOT NULL CHECK(nights>0),
 price numeric(14,2) NOT NULL CHECK(price>=0),
 active boolean NOT NULL DEFAULT true,
 UNIQUE(hotel_id,name), UNIQUE(id,hotel_id),
 FOREIGN KEY(room_type_id,hotel_id) REFERENCES room_type(id,hotel_id)
);
CREATE TABLE package_service (
 package_id bigint NOT NULL,
 service_id bigint NOT NULL,
 hotel_id bigint NOT NULL,
 quantity integer NOT NULL CHECK(quantity>0),
 PRIMARY KEY(package_id,service_id),
 FOREIGN KEY(package_id,hotel_id) REFERENCES accommodation_package(id,hotel_id),
 FOREIGN KEY(service_id,hotel_id) REFERENCES service(id,hotel_id)
);
CREATE TABLE event_space (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 name text NOT NULL,
 capacity integer NOT NULL CHECK(capacity>0),
 hourly_rate numeric(14,2) NOT NULL CHECK(hourly_rate>=0),
 active boolean NOT NULL DEFAULT true,
 UNIQUE(hotel_id,name), UNIQUE(id,hotel_id)
);
CREATE TABLE catering_package (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 name text NOT NULL,
 price_per_plate numeric(14,2) NOT NULL CHECK(price_per_plate>=0),
 active boolean NOT NULL DEFAULT true,
 UNIQUE(hotel_id,name), UNIQUE(id,hotel_id)
);
CREATE TABLE product (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name text NOT NULL UNIQUE,
 active boolean NOT NULL DEFAULT true
);
CREATE TABLE inventory (
 hotel_id bigint NOT NULL REFERENCES hotel,
 product_id bigint NOT NULL REFERENCES product,
 quantity integer NOT NULL DEFAULT 0 CHECK(quantity>=0),
 reorder_level integer NOT NULL DEFAULT 0 CHECK(reorder_level>=0),
 unit_price numeric(14,2) NOT NULL CHECK(unit_price>=0),
 active boolean NOT NULL DEFAULT true,
 PRIMARY KEY(hotel_id,product_id)
);
CREATE TABLE folio (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 customer_id bigint NOT NULL REFERENCES customer,
 currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 status text NOT NULL DEFAULT 'open' CHECK(status IN ('open','invoiced','closed')),
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(id,hotel_id,customer_id), UNIQUE(id,hotel_id)
);
CREATE TABLE booking (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL REFERENCES hotel,
 customer_id bigint NOT NULL REFERENCES customer,
 folio_id bigint NOT NULL,
 kind text NOT NULL CHECK(kind IN ('stay','event')),
 status text NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','checked_in','completed','cancelled')),
 tax_rate numeric(7,6) NOT NULL CHECK(tax_rate BETWEEN 0 AND 1),
 cancellation_rate numeric(7,6) NOT NULL CHECK(cancellation_rate BETWEEN 0 AND 1),
 created_at timestamptz NOT NULL DEFAULT now(),
 created_by bigint NOT NULL REFERENCES staff,
 UNIQUE(id,hotel_id), UNIQUE(id,hotel_id,folio_id), UNIQUE(id,kind),
 FOREIGN KEY(folio_id,hotel_id,customer_id) REFERENCES folio(id,hotel_id,customer_id)
);
CREATE TABLE reservation (
 booking_id bigint PRIMARY KEY,
 kind text NOT NULL DEFAULT 'stay' CHECK(kind='stay'),
 check_in date NOT NULL,
 check_out date NOT NULL,
 CHECK(check_out>check_in AND isfinite(check_in) AND isfinite(check_out)),
 FOREIGN KEY(booking_id,kind) REFERENCES booking(id,kind)
);
-- Bookings and maintenance share a calendar, so the same exclusion covers both.
CREATE TABLE room_allocation (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL,
 room_id bigint NOT NULL,
 booking_id bigint,
 check_in date NOT NULL,
 check_out date NOT NULL,
 purpose text NOT NULL CHECK(purpose IN ('stay','maintenance')),
 state text NOT NULL DEFAULT 'active' CHECK(state IN ('active','released')),
 occupants integer,
 nightly_rate numeric(14,2),
 note text,
 during daterange GENERATED ALWAYS AS (daterange(check_in,check_out,'[)')) STORED,
 CHECK(check_out>check_in AND isfinite(check_in) AND isfinite(check_out)),
 CHECK((purpose='stay' AND booking_id IS NOT NULL AND occupants>0 AND occupants IS NOT NULL AND nightly_rate>=0 AND nightly_rate IS NOT NULL)
 OR (purpose='maintenance' AND booking_id IS NULL AND occupants IS NULL AND nightly_rate IS NULL)),
 UNIQUE(id,booking_id),
 FOREIGN KEY(room_id,hotel_id) REFERENCES room(id,hotel_id),
 FOREIGN KEY(booking_id,hotel_id) REFERENCES booking(id,hotel_id),
 EXCLUDE USING gist(room_id WITH =, during WITH &&) WHERE(state='active')
);
CREATE TABLE reservation_guest (
 booking_id bigint NOT NULL REFERENCES reservation,
 guest_id bigint NOT NULL REFERENCES guest,
 PRIMARY KEY(booking_id,guest_id)
);
CREATE TABLE event_reservation (
 booking_id bigint PRIMARY KEY,
 kind text NOT NULL DEFAULT 'event' CHECK(kind='event'),
 name text NOT NULL,
 attendees integer NOT NULL CHECK(attendees>0),
 FOREIGN KEY(booking_id,kind) REFERENCES booking(id,kind)
);
CREATE TABLE event_allocation (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL,
 event_space_id bigint NOT NULL,
 booking_id bigint UNIQUE,
 starts_at timestamptz NOT NULL,
 ends_at timestamptz NOT NULL,
 purpose text NOT NULL CHECK(purpose IN ('event','maintenance')),
 state text NOT NULL DEFAULT 'active' CHECK(state IN ('active','released')),
 hourly_rate numeric(14,2),
 note text,
 during tstzrange GENERATED ALWAYS AS(tstzrange(starts_at,ends_at,'[)')) STORED,
 CHECK(ends_at>starts_at AND isfinite(starts_at) AND isfinite(ends_at)),
 CHECK((purpose='event' AND booking_id IS NOT NULL AND hourly_rate IS NOT NULL AND hourly_rate>=0)
 OR (purpose='maintenance' AND booking_id IS NULL AND hourly_rate IS NULL)),
 UNIQUE(id,booking_id),
 FOREIGN KEY(event_space_id,hotel_id) REFERENCES event_space(id,hotel_id),
 FOREIGN KEY(booking_id,hotel_id) REFERENCES booking(id,hotel_id),
 EXCLUDE USING gist(event_space_id WITH =, during WITH &&) WHERE(state='active')
);
CREATE TABLE package_booking (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 booking_id bigint NOT NULL UNIQUE REFERENCES reservation,
 hotel_id bigint NOT NULL,
 package_id bigint NOT NULL,
 name_snapshot text NOT NULL,
 nights integer NOT NULL CHECK(nights>0),
 price numeric(14,2) NOT NULL CHECK(price>=0),
 UNIQUE(id,booking_id),
 FOREIGN KEY(booking_id,hotel_id) REFERENCES booking(id,hotel_id),
 FOREIGN KEY(package_id,hotel_id) REFERENCES accommodation_package(id,hotel_id)
);
CREATE TABLE package_entitlement (
 package_booking_id bigint NOT NULL REFERENCES package_booking,
 service_id bigint NOT NULL REFERENCES service,
 quantity integer NOT NULL CHECK(quantity>0),
 PRIMARY KEY(package_booking_id,service_id)
);
CREATE TABLE service_usage (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 booking_id bigint NOT NULL,
 hotel_id bigint NOT NULL,
 service_id bigint NOT NULL,
 quantity integer NOT NULL CHECK(quantity>0),
 included_quantity integer NOT NULL DEFAULT 0 CHECK(included_quantity BETWEEN 0 AND quantity),
 unit_price numeric(14,2) NOT NULL CHECK(unit_price>=0),
 used_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(id,booking_id),
 FOREIGN KEY(booking_id,hotel_id) REFERENCES booking(id,hotel_id),
 FOREIGN KEY(service_id,hotel_id) REFERENCES service(id,hotel_id)
);
CREATE TABLE event_catering (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 booking_id bigint NOT NULL REFERENCES event_reservation,
 hotel_id bigint NOT NULL,
 catering_package_id bigint NOT NULL,
 plates integer NOT NULL CHECK(plates>0),
 unit_price numeric(14,2) NOT NULL CHECK(unit_price>=0),
 serving_time timestamptz NOT NULL,
 UNIQUE(id,booking_id),
 FOREIGN KEY(booking_id,hotel_id) REFERENCES booking(id,hotel_id),
 FOREIGN KEY(catering_package_id,hotel_id) REFERENCES catering_package(id,hotel_id)
);
CREATE TABLE product_order (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 booking_id bigint NOT NULL,
 hotel_id bigint NOT NULL,
 status text NOT NULL DEFAULT 'fulfilled' CHECK(status IN ('fulfilled','returned')),
 ordered_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(id,booking_id), UNIQUE(id,hotel_id),
 FOREIGN KEY(booking_id,hotel_id) REFERENCES booking(id,hotel_id)
);
CREATE TABLE order_item (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 order_id bigint NOT NULL,
 booking_id bigint NOT NULL,
 hotel_id bigint NOT NULL,
 product_id bigint NOT NULL,
 quantity integer NOT NULL CHECK(quantity>0),
 unit_price numeric(14,2) NOT NULL CHECK(unit_price>=0),
 UNIQUE(order_id,product_id), UNIQUE(id,booking_id),
 FOREIGN KEY(order_id,booking_id) REFERENCES product_order(id,booking_id),
 FOREIGN KEY(order_id,hotel_id) REFERENCES product_order(id,hotel_id),
 FOREIGN KEY(hotel_id,product_id) REFERENCES inventory(hotel_id,product_id)
);
CREATE TABLE stock_movement (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL,
 product_id bigint NOT NULL,
 delta integer NOT NULL CHECK(delta<>0),
 reason text NOT NULL CHECK(reason IN ('restock','adjustment','sale','return')),
 order_item_id bigint REFERENCES order_item,
 actor_id bigint NOT NULL REFERENCES staff,
 recorded_at timestamptz NOT NULL DEFAULT now(),
 CHECK((reason IN ('sale','return')) = (order_item_id IS NOT NULL)),
 CHECK((reason<>'sale' OR delta<0) AND (reason NOT IN ('restock','return') OR delta>0)),
 UNIQUE(order_item_id,reason),
 FOREIGN KEY(hotel_id,product_id) REFERENCES inventory(hotel_id,product_id)
);
CREATE TABLE room_upgrade (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 booking_id bigint NOT NULL REFERENCES reservation,
 old_allocation_id bigint NOT NULL,
 new_allocation_id bigint NOT NULL,
 effective_date date NOT NULL,
 amount numeric(14,2) NOT NULL CHECK(amount>=0),
 UNIQUE(id,booking_id), UNIQUE(old_allocation_id),
 FOREIGN KEY(old_allocation_id,booking_id) REFERENCES room_allocation(id,booking_id),
 FOREIGN KEY(new_allocation_id,booking_id) REFERENCES room_allocation(id,booking_id)
);
CREATE TABLE cancellation (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 booking_id bigint NOT NULL UNIQUE REFERENCES booking,
 reason text NOT NULL CHECK(btrim(reason)<>''),
 fee numeric(14,2) NOT NULL CHECK(fee>=0),
 actor_id bigint NOT NULL REFERENCES staff,
 cancelled_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(id,booking_id)
);
CREATE TABLE charge (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 hotel_id bigint NOT NULL,
 folio_id bigint NOT NULL,
 booking_id bigint NOT NULL,
 kind text NOT NULL CHECK(kind IN ('room','event','package','service','catering','product','upgrade','cancellation','reversal')),
 description text NOT NULL,
 quantity numeric(14,4) NOT NULL CHECK(quantity>0),
 unit_price numeric(14,2) NOT NULL CHECK(unit_price>=0),
 tax_rate numeric(7,6) NOT NULL CHECK(tax_rate BETWEEN 0 AND 1),
 sign smallint NOT NULL DEFAULT 1 CHECK(sign IN (-1,1)),
 net_amount numeric(16,2) GENERATED ALWAYS AS(sign*round(quantity*unit_price,2)) STORED,
 tax_amount numeric(16,2) GENERATED ALWAYS AS(sign*round(round(quantity*unit_price,2)*tax_rate,2)) STORED,
 allocation_id bigint,
 event_allocation_id bigint,
 package_booking_id bigint,
 service_usage_id bigint,
 event_catering_id bigint,
 order_item_id bigint,
 upgrade_id bigint,
 cancellation_id bigint,
 reversal_of bigint UNIQUE REFERENCES charge,
 recorded_at timestamptz NOT NULL DEFAULT now(),
 CHECK(num_nonnulls(allocation_id,event_allocation_id,package_booking_id,service_usage_id,event_catering_id,order_item_id,upgrade_id,cancellation_id,reversal_of)=1),
 CHECK((kind='room' AND allocation_id IS NOT NULL) OR (kind='event' AND event_allocation_id IS NOT NULL)
 OR (kind='package' AND package_booking_id IS NOT NULL) OR (kind='service' AND service_usage_id IS NOT NULL)
 OR (kind='catering' AND event_catering_id IS NOT NULL) OR (kind='product' AND order_item_id IS NOT NULL)
 OR (kind='upgrade' AND upgrade_id IS NOT NULL) OR (kind='cancellation' AND cancellation_id IS NOT NULL)
 OR (kind='reversal' AND reversal_of IS NOT NULL)),
 CHECK((kind='reversal' AND sign=-1) OR (kind<>'reversal' AND sign=1)),
 FOREIGN KEY(booking_id,hotel_id,folio_id) REFERENCES booking(id,hotel_id,folio_id),
 FOREIGN KEY(allocation_id,booking_id) REFERENCES room_allocation(id,booking_id),
 FOREIGN KEY(event_allocation_id,booking_id) REFERENCES event_allocation(id,booking_id),
 FOREIGN KEY(package_booking_id,booking_id) REFERENCES package_booking(id,booking_id),
 FOREIGN KEY(service_usage_id,booking_id) REFERENCES service_usage(id,booking_id),
 FOREIGN KEY(event_catering_id,booking_id) REFERENCES event_catering(id,booking_id),
 FOREIGN KEY(order_item_id,booking_id) REFERENCES order_item(id,booking_id),
 FOREIGN KEY(upgrade_id,booking_id) REFERENCES room_upgrade(id,booking_id),
 FOREIGN KEY(cancellation_id,booking_id) REFERENCES cancellation(id,booking_id)
);
CREATE UNIQUE INDEX charge_source_room ON charge(allocation_id) WHERE allocation_id IS NOT NULL;
CREATE UNIQUE INDEX charge_source_event ON charge(event_allocation_id) WHERE event_allocation_id IS NOT NULL;
CREATE UNIQUE INDEX charge_source_package ON charge(package_booking_id) WHERE package_booking_id IS NOT NULL;
CREATE UNIQUE INDEX charge_source_service ON charge(service_usage_id) WHERE service_usage_id IS NOT NULL;
CREATE UNIQUE INDEX charge_source_catering ON charge(event_catering_id) WHERE event_catering_id IS NOT NULL;
CREATE UNIQUE INDEX charge_source_order ON charge(order_item_id) WHERE order_item_id IS NOT NULL;
CREATE UNIQUE INDEX charge_source_upgrade ON charge(upgrade_id) WHERE upgrade_id IS NOT NULL;
CREATE UNIQUE INDEX charge_source_cancel ON charge(cancellation_id) WHERE cancellation_id IS NOT NULL;
CREATE TABLE payment (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 folio_id bigint NOT NULL REFERENCES folio,
 amount numeric(14,2) NOT NULL CHECK(amount>0),
 method text NOT NULL CHECK(method IN ('cash','card','bank')),
 external_reference text UNIQUE,
 actor_id bigint NOT NULL REFERENCES staff,
 paid_at timestamptz NOT NULL DEFAULT now(),
 CHECK(method='cash' OR (external_reference IS NOT NULL AND btrim(external_reference)<>''))
);
CREATE TABLE refund (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 payment_id bigint NOT NULL REFERENCES payment,
 amount numeric(14,2) NOT NULL CHECK(amount>0),
 reason text NOT NULL CHECK(btrim(reason)<>''),
 actor_id bigint NOT NULL REFERENCES staff,
 refunded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE invoice (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 folio_id bigint NOT NULL UNIQUE REFERENCES folio,
 customer_name text NOT NULL,
 company_name text,
 tax_identifier text,
 hotel_name text NOT NULL,
 hotel_address text NOT NULL,
 currency char(3) NOT NULL,
 net_amount numeric(16,2) NOT NULL,
 tax_amount numeric(16,2) NOT NULL,
 total_amount numeric(16,2) NOT NULL,
 issued_at timestamptz NOT NULL DEFAULT now(),
 CHECK(total_amount=net_amount+tax_amount)
);
CREATE TABLE request_log (
 request_key text PRIMARY KEY CHECK(length(request_key) BETWEEN 8 AND 200),
 operation text NOT NULL,
 payload jsonb NOT NULL,
 result_id bigint NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE audit_log (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 operation text NOT NULL,
 actor_id bigint NOT NULL REFERENCES staff,
 hotel_id bigint NOT NULL REFERENCES hotel,
 entity_id bigint NOT NULL,
 details jsonb NOT NULL DEFAULT '{}',
 recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX booking_folio_idx ON booking(folio_id);
CREATE INDEX booking_customer_idx ON booking(customer_id,created_at);
CREATE INDEX booking_hotel_status_idx ON booking(hotel_id,status);
CREATE INDEX allocation_booking_idx ON room_allocation(booking_id);
CREATE INDEX charge_folio_idx ON charge(folio_id);
CREATE INDEX charge_booking_idx ON charge(booking_id);
CREATE INDEX payment_folio_idx ON payment(folio_id);
CREATE INDEX refund_payment_idx ON refund(payment_id);
CREATE INDEX service_usage_booking_idx ON service_usage(booking_id,service_id);
CREATE INDEX stock_movement_inventory_idx ON stock_movement(hotel_id,product_id);
CREATE INDEX audit_hotel_time_idx ON audit_log(hotel_id,recorded_at);
COMMIT;
