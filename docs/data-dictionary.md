# Data dictionary

Generated from the implemented database: **47 tables** in the `hotel` schema. Migration bookkeeping is separate. No customer data is exported.

Identity columns are database-generated surrogate keys. All constraints below are actual PostgreSQL definitions, not proposed rules. Cross-row lifecycle rules additionally use transaction functions and triggers.

## accommodation_package

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `room_type_id` | `bigint` | yes | `—` |
| `name` | `text` | yes | `—` |
| `nights` | `integer` | yes | `—` |
| `price` | `numeric(14,2)` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `accommodation_package_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `accommodation_package_hotel_id_name_key`: `UNIQUE (hotel_id, name)`
- `accommodation_package_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `accommodation_package_nights_check`: `CHECK ((nights > 0))`
- `accommodation_package_pkey`: `PRIMARY KEY (id)`
- `accommodation_package_price_check`: `CHECK ((price >= (0)::numeric))`
- `accommodation_package_room_type_id_hotel_id_fkey`: `FOREIGN KEY (room_type_id, hotel_id) REFERENCES hotel.room_type(id, hotel_id)`
- `price_finite`: `CHECK ((price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## app_session

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `user_id` | `bigint` | yes | `—` |
| `token_hash` | `text` | yes | `—` |
| `created_at` | `timestamp with time zone` | yes | `clock_timestamp()` |
| `expires_at` | `timestamp with time zone` | yes | `—` |
| `revoked_at` | `timestamp with time zone` | no | `—` |

Constraints:

- `app_session_check`: `CHECK ((expires_at > created_at))`
- `app_session_check1`: `CHECK (((revoked_at IS NULL) OR (revoked_at >= created_at)))`
- `app_session_pkey`: `PRIMARY KEY (id)`
- `app_session_token_hash_check`: `CHECK ((token_hash ~ '^[a-f0-9]{64}$'::text))`
- `app_session_token_hash_key`: `UNIQUE (token_hash)`
- `app_session_user_id_fkey`: `FOREIGN KEY (user_id) REFERENCES hotel.app_user(id)`

## app_user

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `staff_id` | `bigint` | yes | `—` |
| `username` | `text` | yes | `—` |
| `password_hash` | `text` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `app_user_password_hash_check`: `CHECK ((length(password_hash) >= 40))`
- `app_user_pkey`: `PRIMARY KEY (id)`
- `app_user_staff_id_fkey`: `FOREIGN KEY (staff_id) REFERENCES hotel.staff(id)`
- `app_user_staff_id_key`: `UNIQUE (staff_id)`
- `app_user_username_key`: `UNIQUE (username)`

## audit_log

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `operation` | `text` | yes | `—` |
| `actor_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `entity_id` | `bigint` | yes | `—` |
| `details` | `jsonb` | yes | `'{}'::jsonb` |
| `recorded_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `audit_log_actor_id_fkey`: `FOREIGN KEY (actor_id) REFERENCES hotel.staff(id)`
- `audit_log_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `audit_log_pkey`: `PRIMARY KEY (id)`

## booking

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `customer_id` | `bigint` | yes | `—` |
| `folio_id` | `bigint` | yes | `—` |
| `kind` | `text` | yes | `—` |
| `status` | `text` | yes | `'confirmed'::text` |
| `tax_rate` | `numeric(7,6)` | yes | `—` |
| `cancellation_rate` | `numeric(7,6)` | yes | `—` |
| `created_at` | `timestamp with time zone` | yes | `now()` |
| `created_by` | `bigint` | yes | `—` |

Constraints:

- `booking_cancellation_rate_check`: `CHECK (((cancellation_rate >= (0)::numeric) AND (cancellation_rate <= (1)::numeric)))`
- `booking_complete_shape`: `TRIGGER DEFERRABLE INITIALLY DEFERRED`
- `booking_created_by_fkey`: `FOREIGN KEY (created_by) REFERENCES hotel.staff(id)`
- `booking_customer_id_fkey`: `FOREIGN KEY (customer_id) REFERENCES hotel.customer(id)`
- `booking_folio_id_hotel_id_customer_id_fkey`: `FOREIGN KEY (folio_id, hotel_id, customer_id) REFERENCES hotel.folio(id, hotel_id, customer_id)`
- `booking_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `booking_id_hotel_id_folio_id_key`: `UNIQUE (id, hotel_id, folio_id)`
- `booking_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `booking_id_kind_key`: `UNIQUE (id, kind)`
- `booking_kind_check`: `CHECK ((kind = ANY (ARRAY['stay'::text, 'event'::text])))`
- `booking_pkey`: `PRIMARY KEY (id)`
- `booking_status_check`: `CHECK ((status = ANY (ARRAY['confirmed'::text, 'checked_in'::text, 'completed'::text, 'cancelled'::text])))`
- `booking_tax_rate_check`: `CHECK (((tax_rate >= (0)::numeric) AND (tax_rate <= (1)::numeric)))`
- `cancellation_rate_finite`: `CHECK ((cancellation_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `tax_rate_finite`: `CHECK ((tax_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## cancellation

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `booking_id` | `bigint` | yes | `—` |
| `reason` | `text` | yes | `—` |
| `fee` | `numeric(14,2)` | yes | `—` |
| `actor_id` | `bigint` | yes | `—` |
| `cancelled_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `cancellation_actor_id_fkey`: `FOREIGN KEY (actor_id) REFERENCES hotel.staff(id)`
- `cancellation_booking_id_fkey`: `FOREIGN KEY (booking_id) REFERENCES hotel.booking(id)`
- `cancellation_booking_id_key`: `UNIQUE (booking_id)`
- `cancellation_fee_check`: `CHECK ((fee >= (0)::numeric))`
- `cancellation_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `cancellation_pkey`: `PRIMARY KEY (id)`
- `cancellation_reason_check`: `CHECK ((btrim(reason) <> ''::text))`
- `fee_finite`: `CHECK ((fee <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## catering_package

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `name` | `text` | yes | `—` |
| `price_per_plate` | `numeric(14,2)` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `catering_package_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `catering_package_hotel_id_name_key`: `UNIQUE (hotel_id, name)`
- `catering_package_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `catering_package_pkey`: `PRIMARY KEY (id)`
- `catering_package_price_per_plate_check`: `CHECK ((price_per_plate >= (0)::numeric))`
- `price_per_plate_finite`: `CHECK ((price_per_plate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## charge

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `folio_id` | `bigint` | yes | `—` |
| `booking_id` | `bigint` | yes | `—` |
| `kind` | `text` | yes | `—` |
| `description` | `text` | yes | `—` |
| `quantity` | `numeric(14,4)` | yes | `—` |
| `unit_price` | `numeric(14,2)` | yes | `—` |
| `tax_rate` | `numeric(7,6)` | yes | `—` |
| `sign` | `smallint` | yes | `1` |
| `net_amount` | `numeric(16,2)` | no | `generated: ((sign)::numeric * round((quantity * unit_price), 2))` |
| `tax_amount` | `numeric(16,2)` | no | `generated: ((sign)::numeric * round((round((quantity * unit_price), 2) * tax_rate), 2))` |
| `allocation_id` | `bigint` | no | `—` |
| `event_allocation_id` | `bigint` | no | `—` |
| `package_booking_id` | `bigint` | no | `—` |
| `service_usage_id` | `bigint` | no | `—` |
| `event_catering_id` | `bigint` | no | `—` |
| `order_item_id` | `bigint` | no | `—` |
| `upgrade_id` | `bigint` | no | `—` |
| `cancellation_id` | `bigint` | no | `—` |
| `reversal_of` | `bigint` | no | `—` |
| `recorded_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `charge_allocation_id_booking_id_fkey`: `FOREIGN KEY (allocation_id, booking_id) REFERENCES hotel.room_allocation(id, booking_id)`
- `charge_booking_id_hotel_id_folio_id_fkey`: `FOREIGN KEY (booking_id, hotel_id, folio_id) REFERENCES hotel.booking(id, hotel_id, folio_id)`
- `charge_cancellation_id_booking_id_fkey`: `FOREIGN KEY (cancellation_id, booking_id) REFERENCES hotel.cancellation(id, booking_id)`
- `charge_check`: `CHECK ((num_nonnulls(allocation_id, event_allocation_id, package_booking_id, service_usage_id, event_catering_id, order_item_id, upgrade_id, cancellation_id, reversal_of) = 1))`
- `charge_check1`: `CHECK ((((kind = 'room'::text) AND (allocation_id IS NOT NULL)) OR ((kind = 'event'::text) AND (event_allocation_id IS NOT NULL)) OR ((kind = 'package'::text) AND (package_booking_id IS NOT NULL)) OR ((kind = 'service'::text) AND (service_usage_id IS NOT NULL)) OR ((kind = 'catering'::text) AND (event_catering_id IS NOT NULL)) OR ((kind = 'product'::text) AND (order_item_id IS NOT NULL)) OR ((kind = 'upgrade'::text) AND (upgrade_id IS NOT NULL)) OR ((kind = 'cancellation'::text) AND (cancellation_id IS NOT NULL)) OR ((kind = 'reversal'::text) AND (reversal_of IS NOT NULL))))`
- `charge_check2`: `CHECK ((((kind = 'reversal'::text) AND (sign = '-1'::integer)) OR ((kind <> 'reversal'::text) AND (sign = 1))))`
- `charge_event_allocation_id_booking_id_fkey`: `FOREIGN KEY (event_allocation_id, booking_id) REFERENCES hotel.event_allocation(id, booking_id)`
- `charge_event_catering_id_booking_id_fkey`: `FOREIGN KEY (event_catering_id, booking_id) REFERENCES hotel.event_catering(id, booking_id)`
- `charge_kind_check`: `CHECK ((kind = ANY (ARRAY['room'::text, 'event'::text, 'package'::text, 'service'::text, 'catering'::text, 'product'::text, 'upgrade'::text, 'cancellation'::text, 'reversal'::text])))`
- `charge_order_item_id_booking_id_fkey`: `FOREIGN KEY (order_item_id, booking_id) REFERENCES hotel.order_item(id, booking_id)`
- `charge_package_booking_id_booking_id_fkey`: `FOREIGN KEY (package_booking_id, booking_id) REFERENCES hotel.package_booking(id, booking_id)`
- `charge_pkey`: `PRIMARY KEY (id)`
- `charge_quantity_check`: `CHECK ((quantity > (0)::numeric))`
- `charge_reversal_of_fkey`: `FOREIGN KEY (reversal_of) REFERENCES hotel.charge(id)`
- `charge_reversal_of_key`: `UNIQUE (reversal_of)`
- `charge_service_usage_id_booking_id_fkey`: `FOREIGN KEY (service_usage_id, booking_id) REFERENCES hotel.service_usage(id, booking_id)`
- `charge_sign_check`: `CHECK ((sign = ANY (ARRAY['-1'::integer, 1])))`
- `charge_tax_rate_check`: `CHECK (((tax_rate >= (0)::numeric) AND (tax_rate <= (1)::numeric)))`
- `charge_unit_price_check`: `CHECK ((unit_price >= (0)::numeric))`
- `charge_upgrade_id_booking_id_fkey`: `FOREIGN KEY (upgrade_id, booking_id) REFERENCES hotel.room_upgrade(id, booking_id)`
- `net_amount_finite`: `CHECK ((net_amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `quantity_finite`: `CHECK ((quantity <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `tax_amount_finite`: `CHECK ((tax_amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `tax_rate_finite`: `CHECK ((tax_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `unit_price_finite`: `CHECK ((unit_price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## corporate_access

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `customer_id` | `bigint` | yes | `—` |
| `managing_hotel_id` | `bigint` | yes | `—` |
| `representative_email` | `text` | yes | `—` |
| `verified_by` | `bigint` | yes | `—` |
| `verification_reference` | `text` | yes | `—` |
| `verified_at` | `timestamp with time zone` | yes | `clock_timestamp()` |
| `enabled` | `boolean` | yes | `true` |

Constraints:

- `corporate_access_customer_id_fkey`: `FOREIGN KEY (customer_id) REFERENCES hotel.customer(id)`
- `corporate_access_managing_hotel_id_fkey`: `FOREIGN KEY (managing_hotel_id) REFERENCES hotel.hotel(id)`
- `corporate_access_pkey`: `PRIMARY KEY (customer_id)`
- `corporate_access_representative_email_check`: `CHECK ((representative_email = lower(btrim(representative_email))))`
- `corporate_access_representative_email_key`: `UNIQUE (representative_email)`
- `corporate_access_verification_reference_check`: `CHECK (((length(btrim(verification_reference)) >= 5) AND (length(btrim(verification_reference)) <= 1000)))`
- `corporate_access_verified_by_fkey`: `FOREIGN KEY (verified_by) REFERENCES hotel.staff(id)`

## corporate_access_event

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `customer_id` | `bigint` | yes | `—` |
| `staff_id` | `bigint` | no | `—` |
| `user_id` | `bigint` | no | `—` |
| `action` | `text` | yes | `—` |
| `note` | `text` | no | `—` |
| `created_at` | `timestamp with time zone` | yes | `clock_timestamp()` |

Constraints:

- `corporate_access_event_action_check`: `CHECK ((action = ANY (ARRAY['verified'::text, 'invited'::text, 'activated'::text, 'suspended'::text, 'resumed'::text])))`
- `corporate_access_event_check`: `CHECK ((((action = 'activated'::text) AND (user_id IS NOT NULL) AND (staff_id IS NULL)) OR ((action <> 'activated'::text) AND (staff_id IS NOT NULL) AND (user_id IS NULL))))`
- `corporate_access_event_customer_id_fkey`: `FOREIGN KEY (customer_id) REFERENCES hotel.corporate_access(customer_id)`
- `corporate_access_event_pkey`: `PRIMARY KEY (id)`
- `corporate_access_event_staff_id_fkey`: `FOREIGN KEY (staff_id) REFERENCES hotel.staff(id)`
- `corporate_access_event_user_id_fkey`: `FOREIGN KEY (user_id) REFERENCES hotel.customer_user(id)`

## corporate_invitation

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `customer_id` | `bigint` | yes | `—` |
| `token_hash` | `text` | yes | `—` |
| `issued_by` | `bigint` | yes | `—` |
| `created_at` | `timestamp with time zone` | yes | `clock_timestamp()` |
| `expires_at` | `timestamp with time zone` | yes | `—` |
| `revoked_at` | `timestamp with time zone` | no | `—` |
| `accepted_at` | `timestamp with time zone` | no | `—` |

Constraints:

- `corporate_invitation_check`: `CHECK ((expires_at > created_at))`
- `corporate_invitation_check1`: `CHECK (((revoked_at IS NULL) OR (revoked_at >= created_at)))`
- `corporate_invitation_check2`: `CHECK (((accepted_at IS NULL) OR (accepted_at >= created_at)))`
- `corporate_invitation_check3`: `CHECK ((NOT ((revoked_at IS NOT NULL) AND (accepted_at IS NOT NULL))))`
- `corporate_invitation_customer_id_fkey`: `FOREIGN KEY (customer_id) REFERENCES hotel.corporate_access(customer_id)`
- `corporate_invitation_issued_by_fkey`: `FOREIGN KEY (issued_by) REFERENCES hotel.staff(id)`
- `corporate_invitation_pkey`: `PRIMARY KEY (id)`
- `corporate_invitation_token_hash_check`: `CHECK ((token_hash ~ '^[a-f0-9]{64}$'::text))`
- `corporate_invitation_token_hash_key`: `UNIQUE (token_hash)`

## customer

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `customer_type` | `text` | yes | `—` |
| `display_name` | `text` | yes | `—` |
| `email` | `text` | no | `—` |
| `phone` | `text` | no | `—` |
| `company_name` | `text` | no | `—` |
| `tax_identifier` | `text` | no | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `customer_check`: `CHECK ((((customer_type = 'individual'::text) AND (company_name IS NULL) AND (tax_identifier IS NULL)) OR ((customer_type = 'corporate'::text) AND (company_name IS NOT NULL) AND (btrim(company_name) <> ''::text))))`
- `customer_customer_type_check`: `CHECK ((customer_type = ANY (ARRAY['individual'::text, 'corporate'::text])))`
- `customer_display_name_check`: `CHECK ((btrim(display_name) <> ''::text))`
- `customer_pkey`: `PRIMARY KEY (id)`

## customer_activity

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `user_id` | `bigint` | yes | `—` |
| `booking_id` | `bigint` | yes | `—` |
| `action` | `text` | yes | `—` |
| `created_at` | `timestamp with time zone` | yes | `clock_timestamp()` |

Constraints:

- `customer_activity_action_check`: `CHECK ((action = ANY (ARRAY['book'::text, 'cancel'::text])))`
- `customer_activity_booking_id_fkey`: `FOREIGN KEY (booking_id) REFERENCES hotel.booking(id)`
- `customer_activity_pkey`: `PRIMARY KEY (id)`
- `customer_activity_user_id_booking_id_action_key`: `UNIQUE (user_id, booking_id, action)`
- `customer_activity_user_id_fkey`: `FOREIGN KEY (user_id) REFERENCES hotel.customer_user(id)`

## customer_session

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `user_id` | `bigint` | yes | `—` |
| `token_hash` | `text` | yes | `—` |
| `created_at` | `timestamp with time zone` | yes | `clock_timestamp()` |
| `expires_at` | `timestamp with time zone` | yes | `—` |
| `revoked_at` | `timestamp with time zone` | no | `—` |

Constraints:

- `customer_session_check`: `CHECK ((expires_at > created_at))`
- `customer_session_check1`: `CHECK (((revoked_at IS NULL) OR (revoked_at >= created_at)))`
- `customer_session_pkey`: `PRIMARY KEY (id)`
- `customer_session_token_hash_check`: `CHECK ((token_hash ~ '^[a-f0-9]{64}$'::text))`
- `customer_session_token_hash_key`: `UNIQUE (token_hash)`
- `customer_session_user_id_fkey`: `FOREIGN KEY (user_id) REFERENCES hotel.customer_user(id)`

## customer_user

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `customer_id` | `bigint` | yes | `—` |
| `email` | `text` | yes | `—` |
| `password_hash` | `text` | yes | `—` |
| `active` | `boolean` | yes | `true` |
| `created_at` | `timestamp with time zone` | yes | `clock_timestamp()` |

Constraints:

- `customer_user_customer_id_fkey`: `FOREIGN KEY (customer_id) REFERENCES hotel.customer(id)`
- `customer_user_customer_id_key`: `UNIQUE (customer_id)`
- `customer_user_email_check`: `CHECK ((email = lower(btrim(email))))`
- `customer_user_email_key`: `UNIQUE (email)`
- `customer_user_password_hash_check`: `CHECK ((length(password_hash) >= 40))`
- `customer_user_pkey`: `PRIMARY KEY (id)`

## department

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `name` | `text` | yes | `—` |

Constraints:

- `department_name_key`: `UNIQUE (name)`
- `department_pkey`: `PRIMARY KEY (id)`

## event_allocation

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `event_space_id` | `bigint` | yes | `—` |
| `booking_id` | `bigint` | no | `—` |
| `starts_at` | `timestamp with time zone` | yes | `—` |
| `ends_at` | `timestamp with time zone` | yes | `—` |
| `purpose` | `text` | yes | `—` |
| `state` | `text` | yes | `'active'::text` |
| `hourly_rate` | `numeric(14,2)` | no | `—` |
| `note` | `text` | no | `—` |
| `during` | `tstzrange` | no | `generated: tstzrange(starts_at, ends_at, '[)'::text)` |

Constraints:

- `event_allocation_booking_id_hotel_id_fkey`: `FOREIGN KEY (booking_id, hotel_id) REFERENCES hotel.booking(id, hotel_id)`
- `event_allocation_booking_id_key`: `UNIQUE (booking_id)`
- `event_allocation_check`: `CHECK (((ends_at > starts_at) AND isfinite(starts_at) AND isfinite(ends_at)))`
- `event_allocation_check1`: `CHECK ((((purpose = 'event'::text) AND (booking_id IS NOT NULL) AND (hourly_rate IS NOT NULL) AND (hourly_rate >= (0)::numeric)) OR ((purpose = 'maintenance'::text) AND (booking_id IS NULL) AND (hourly_rate IS NULL))))`
- `event_allocation_event_space_id_during_excl`: `EXCLUDE USING gist (event_space_id WITH =, during WITH &&) WHERE ((state = 'active'::text))`
- `event_allocation_event_space_id_hotel_id_fkey`: `FOREIGN KEY (event_space_id, hotel_id) REFERENCES hotel.event_space(id, hotel_id)`
- `event_allocation_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `event_allocation_pkey`: `PRIMARY KEY (id)`
- `event_allocation_purpose_check`: `CHECK ((purpose = ANY (ARRAY['event'::text, 'maintenance'::text])))`
- `event_allocation_state_check`: `CHECK ((state = ANY (ARRAY['active'::text, 'released'::text])))`
- `hourly_rate_finite`: `CHECK ((hourly_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## event_catering

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `booking_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `catering_package_id` | `bigint` | yes | `—` |
| `plates` | `integer` | yes | `—` |
| `unit_price` | `numeric(14,2)` | yes | `—` |
| `serving_time` | `timestamp with time zone` | yes | `—` |

Constraints:

- `event_catering_booking_id_fkey`: `FOREIGN KEY (booking_id) REFERENCES hotel.event_reservation(booking_id)`
- `event_catering_booking_id_hotel_id_fkey`: `FOREIGN KEY (booking_id, hotel_id) REFERENCES hotel.booking(id, hotel_id)`
- `event_catering_catering_package_id_hotel_id_fkey`: `FOREIGN KEY (catering_package_id, hotel_id) REFERENCES hotel.catering_package(id, hotel_id)`
- `event_catering_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `event_catering_pkey`: `PRIMARY KEY (id)`
- `event_catering_plates_check`: `CHECK ((plates > 0))`
- `event_catering_unit_price_check`: `CHECK ((unit_price >= (0)::numeric))`
- `unit_price_finite`: `CHECK ((unit_price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## event_reservation

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `booking_id` | `bigint` | yes | `—` |
| `kind` | `text` | yes | `'event'::text` |
| `name` | `text` | yes | `—` |
| `attendees` | `integer` | yes | `—` |

Constraints:

- `event_reservation_attendees_check`: `CHECK ((attendees > 0))`
- `event_reservation_booking_id_kind_fkey`: `FOREIGN KEY (booking_id, kind) REFERENCES hotel.booking(id, kind)`
- `event_reservation_kind_check`: `CHECK ((kind = 'event'::text))`
- `event_reservation_pkey`: `PRIMARY KEY (booking_id)`

## event_space

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `name` | `text` | yes | `—` |
| `capacity` | `integer` | yes | `—` |
| `hourly_rate` | `numeric(14,2)` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `event_space_capacity_check`: `CHECK ((capacity > 0))`
- `event_space_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `event_space_hotel_id_name_key`: `UNIQUE (hotel_id, name)`
- `event_space_hourly_rate_check`: `CHECK ((hourly_rate >= (0)::numeric))`
- `event_space_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `event_space_pkey`: `PRIMARY KEY (id)`
- `hourly_rate_finite`: `CHECK ((hourly_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## facility

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `name` | `text` | yes | `—` |
| `description` | `text` | no | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `facility_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `facility_hotel_id_name_key`: `UNIQUE (hotel_id, name)`
- `facility_pkey`: `PRIMARY KEY (id)`

## folio

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `customer_id` | `bigint` | yes | `—` |
| `currency` | `character(3)` | yes | `—` |
| `status` | `text` | yes | `'open'::text` |
| `created_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `folio_currency_check`: `CHECK ((currency ~ '^[A-Z]{3}$'::text))`
- `folio_customer_id_fkey`: `FOREIGN KEY (customer_id) REFERENCES hotel.customer(id)`
- `folio_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `folio_id_hotel_id_customer_id_key`: `UNIQUE (id, hotel_id, customer_id)`
- `folio_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `folio_pkey`: `PRIMARY KEY (id)`
- `folio_status_check`: `CHECK ((status = ANY (ARRAY['open'::text, 'invoiced'::text, 'closed'::text])))`

## guest

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `full_name` | `text` | yes | `—` |
| `email` | `text` | no | `—` |
| `phone` | `text` | no | `—` |

Constraints:

- `guest_full_name_check`: `CHECK ((btrim(full_name) <> ''::text))`
- `guest_pkey`: `PRIMARY KEY (id)`

## hotel

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `name` | `text` | yes | `—` |
| `address` | `text` | yes | `—` |
| `city` | `text` | yes | `—` |
| `country` | `text` | yes | `—` |
| `postal_code` | `text` | no | `—` |
| `phone` | `text` | no | `—` |
| `timezone` | `text` | yes | `'Asia/Kolkata'::text` |
| `currency` | `character(3)` | yes | `'INR'::bpchar` |
| `tax_rate` | `numeric(7,6)` | yes | `0` |
| `cancellation_rate` | `numeric(7,6)` | yes | `0.1` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `cancellation_rate_finite`: `CHECK ((cancellation_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `hotel_cancellation_rate_check`: `CHECK (((cancellation_rate >= (0)::numeric) AND (cancellation_rate <= (1)::numeric)))`
- `hotel_currency_check`: `CHECK ((currency ~ '^[A-Z]{3}$'::text))`
- `hotel_name_check`: `CHECK ((btrim(name) <> ''::text))`
- `hotel_pkey`: `PRIMARY KEY (id)`
- `hotel_tax_rate_check`: `CHECK (((tax_rate >= (0)::numeric) AND (tax_rate <= (1)::numeric)))`
- `tax_rate_finite`: `CHECK ((tax_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## inventory

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `hotel_id` | `bigint` | yes | `—` |
| `product_id` | `bigint` | yes | `—` |
| `quantity` | `integer` | yes | `0` |
| `reorder_level` | `integer` | yes | `0` |
| `unit_price` | `numeric(14,2)` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `inventory_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `inventory_pkey`: `PRIMARY KEY (hotel_id, product_id)`
- `inventory_product_id_fkey`: `FOREIGN KEY (product_id) REFERENCES hotel.product(id)`
- `inventory_quantity_check`: `CHECK ((quantity >= 0))`
- `inventory_reorder_level_check`: `CHECK ((reorder_level >= 0))`
- `inventory_unit_price_check`: `CHECK ((unit_price >= (0)::numeric))`
- `unit_price_finite`: `CHECK ((unit_price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## invoice

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `folio_id` | `bigint` | yes | `—` |
| `customer_name` | `text` | yes | `—` |
| `company_name` | `text` | no | `—` |
| `tax_identifier` | `text` | no | `—` |
| `hotel_name` | `text` | yes | `—` |
| `hotel_address` | `text` | yes | `—` |
| `currency` | `character(3)` | yes | `—` |
| `net_amount` | `numeric(16,2)` | yes | `—` |
| `tax_amount` | `numeric(16,2)` | yes | `—` |
| `total_amount` | `numeric(16,2)` | yes | `—` |
| `issued_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `invoice_check`: `CHECK ((total_amount = (net_amount + tax_amount)))`
- `invoice_folio_id_fkey`: `FOREIGN KEY (folio_id) REFERENCES hotel.folio(id)`
- `invoice_folio_id_key`: `UNIQUE (folio_id)`
- `invoice_pkey`: `PRIMARY KEY (id)`
- `net_amount_finite`: `CHECK ((net_amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `tax_amount_finite`: `CHECK ((tax_amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `total_amount_finite`: `CHECK ((total_amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## order_item

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `order_id` | `bigint` | yes | `—` |
| `booking_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `product_id` | `bigint` | yes | `—` |
| `quantity` | `integer` | yes | `—` |
| `unit_price` | `numeric(14,2)` | yes | `—` |

Constraints:

- `order_item_hotel_id_product_id_fkey`: `FOREIGN KEY (hotel_id, product_id) REFERENCES hotel.inventory(hotel_id, product_id)`
- `order_item_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `order_item_order_id_booking_id_fkey`: `FOREIGN KEY (order_id, booking_id) REFERENCES hotel.product_order(id, booking_id)`
- `order_item_order_id_hotel_id_fkey`: `FOREIGN KEY (order_id, hotel_id) REFERENCES hotel.product_order(id, hotel_id)`
- `order_item_order_id_product_id_key`: `UNIQUE (order_id, product_id)`
- `order_item_pkey`: `PRIMARY KEY (id)`
- `order_item_quantity_check`: `CHECK ((quantity > 0))`
- `order_item_unit_price_check`: `CHECK ((unit_price >= (0)::numeric))`
- `unit_price_finite`: `CHECK ((unit_price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## package_booking

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `booking_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `package_id` | `bigint` | yes | `—` |
| `name_snapshot` | `text` | yes | `—` |
| `nights` | `integer` | yes | `—` |
| `price` | `numeric(14,2)` | yes | `—` |

Constraints:

- `package_booking_booking_id_fkey`: `FOREIGN KEY (booking_id) REFERENCES hotel.reservation(booking_id)`
- `package_booking_booking_id_hotel_id_fkey`: `FOREIGN KEY (booking_id, hotel_id) REFERENCES hotel.booking(id, hotel_id)`
- `package_booking_booking_id_key`: `UNIQUE (booking_id)`
- `package_booking_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `package_booking_nights_check`: `CHECK ((nights > 0))`
- `package_booking_package_id_hotel_id_fkey`: `FOREIGN KEY (package_id, hotel_id) REFERENCES hotel.accommodation_package(id, hotel_id)`
- `package_booking_pkey`: `PRIMARY KEY (id)`
- `package_booking_price_check`: `CHECK ((price >= (0)::numeric))`
- `price_finite`: `CHECK ((price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## package_entitlement

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `package_booking_id` | `bigint` | yes | `—` |
| `service_id` | `bigint` | yes | `—` |
| `quantity` | `integer` | yes | `—` |

Constraints:

- `package_entitlement_package_booking_id_fkey`: `FOREIGN KEY (package_booking_id) REFERENCES hotel.package_booking(id)`
- `package_entitlement_pkey`: `PRIMARY KEY (package_booking_id, service_id)`
- `package_entitlement_quantity_check`: `CHECK ((quantity > 0))`
- `package_entitlement_service_id_fkey`: `FOREIGN KEY (service_id) REFERENCES hotel.service(id)`

## package_service

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `package_id` | `bigint` | yes | `—` |
| `service_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `quantity` | `integer` | yes | `—` |

Constraints:

- `package_service_package_id_hotel_id_fkey`: `FOREIGN KEY (package_id, hotel_id) REFERENCES hotel.accommodation_package(id, hotel_id)`
- `package_service_pkey`: `PRIMARY KEY (package_id, service_id)`
- `package_service_quantity_check`: `CHECK ((quantity > 0))`
- `package_service_service_id_hotel_id_fkey`: `FOREIGN KEY (service_id, hotel_id) REFERENCES hotel.service(id, hotel_id)`

## payment

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `folio_id` | `bigint` | yes | `—` |
| `amount` | `numeric(14,2)` | yes | `—` |
| `method` | `text` | yes | `—` |
| `external_reference` | `text` | no | `—` |
| `actor_id` | `bigint` | yes | `—` |
| `paid_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `amount_finite`: `CHECK ((amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `payment_actor_id_fkey`: `FOREIGN KEY (actor_id) REFERENCES hotel.staff(id)`
- `payment_amount_check`: `CHECK ((amount > (0)::numeric))`
- `payment_check`: `CHECK (((method = 'cash'::text) OR ((external_reference IS NOT NULL) AND (btrim(external_reference) <> ''::text))))`
- `payment_external_reference_key`: `UNIQUE (external_reference)`
- `payment_folio_id_fkey`: `FOREIGN KEY (folio_id) REFERENCES hotel.folio(id)`
- `payment_method_check`: `CHECK ((method = ANY (ARRAY['cash'::text, 'card'::text, 'bank'::text])))`
- `payment_pkey`: `PRIMARY KEY (id)`

## portal_service

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `singleton` | `boolean` | yes | `true` |
| `staff_id` | `bigint` | yes | `—` |

Constraints:

- `portal_service_pkey`: `PRIMARY KEY (singleton)`
- `portal_service_singleton_check`: `CHECK (singleton)`
- `portal_service_staff_id_fkey`: `FOREIGN KEY (staff_id) REFERENCES hotel.staff(id)`
- `portal_service_staff_id_key`: `UNIQUE (staff_id)`

## product

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `name` | `text` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `product_name_key`: `UNIQUE (name)`
- `product_pkey`: `PRIMARY KEY (id)`

## product_order

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `booking_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `status` | `text` | yes | `'fulfilled'::text` |
| `ordered_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `product_order_booking_id_hotel_id_fkey`: `FOREIGN KEY (booking_id, hotel_id) REFERENCES hotel.booking(id, hotel_id)`
- `product_order_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `product_order_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `product_order_pkey`: `PRIMARY KEY (id)`
- `product_order_status_check`: `CHECK ((status = ANY (ARRAY['fulfilled'::text, 'returned'::text])))`

## refund

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `payment_id` | `bigint` | yes | `—` |
| `amount` | `numeric(14,2)` | yes | `—` |
| `reason` | `text` | yes | `—` |
| `actor_id` | `bigint` | yes | `—` |
| `refunded_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `amount_finite`: `CHECK ((amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `refund_actor_id_fkey`: `FOREIGN KEY (actor_id) REFERENCES hotel.staff(id)`
- `refund_amount_check`: `CHECK ((amount > (0)::numeric))`
- `refund_payment_id_fkey`: `FOREIGN KEY (payment_id) REFERENCES hotel.payment(id)`
- `refund_pkey`: `PRIMARY KEY (id)`
- `refund_reason_check`: `CHECK ((btrim(reason) <> ''::text))`

## request_log

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `request_key` | `text` | yes | `—` |
| `operation` | `text` | yes | `—` |
| `payload` | `jsonb` | yes | `—` |
| `result_id` | `bigint` | yes | `—` |
| `recorded_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `request_log_pkey`: `PRIMARY KEY (request_key)`
- `request_log_request_key_check`: `CHECK (((length(request_key) >= 8) AND (length(request_key) <= 200)))`

## reservation

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `booking_id` | `bigint` | yes | `—` |
| `kind` | `text` | yes | `'stay'::text` |
| `check_in` | `date` | yes | `—` |
| `check_out` | `date` | yes | `—` |

Constraints:

- `reservation_booking_id_kind_fkey`: `FOREIGN KEY (booking_id, kind) REFERENCES hotel.booking(id, kind)`
- `reservation_check`: `CHECK (((check_out > check_in) AND isfinite(check_in) AND isfinite(check_out)))`
- `reservation_kind_check`: `CHECK ((kind = 'stay'::text))`
- `reservation_pkey`: `PRIMARY KEY (booking_id)`

## reservation_guest

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `booking_id` | `bigint` | yes | `—` |
| `guest_id` | `bigint` | yes | `—` |

Constraints:

- `reservation_guest_booking_id_fkey`: `FOREIGN KEY (booking_id) REFERENCES hotel.reservation(booking_id)`
- `reservation_guest_guest_id_fkey`: `FOREIGN KEY (guest_id) REFERENCES hotel.guest(id)`
- `reservation_guest_pkey`: `PRIMARY KEY (booking_id, guest_id)`

## room

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `room_type_id` | `bigint` | yes | `—` |
| `room_number` | `text` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `room_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `room_hotel_id_room_number_key`: `UNIQUE (hotel_id, room_number)`
- `room_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `room_pkey`: `PRIMARY KEY (id)`
- `room_room_type_id_hotel_id_fkey`: `FOREIGN KEY (room_type_id, hotel_id) REFERENCES hotel.room_type(id, hotel_id)`

## room_allocation

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `room_id` | `bigint` | yes | `—` |
| `booking_id` | `bigint` | no | `—` |
| `check_in` | `date` | yes | `—` |
| `check_out` | `date` | yes | `—` |
| `purpose` | `text` | yes | `—` |
| `state` | `text` | yes | `'active'::text` |
| `occupants` | `integer` | no | `—` |
| `nightly_rate` | `numeric(14,2)` | no | `—` |
| `note` | `text` | no | `—` |
| `during` | `daterange` | no | `generated: daterange(check_in, check_out, '[)'::text)` |

Constraints:

- `nightly_rate_finite`: `CHECK ((nightly_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `room_allocation_booking_id_hotel_id_fkey`: `FOREIGN KEY (booking_id, hotel_id) REFERENCES hotel.booking(id, hotel_id)`
- `room_allocation_check`: `CHECK (((check_out > check_in) AND isfinite(check_in) AND isfinite(check_out)))`
- `room_allocation_check1`: `CHECK ((((purpose = 'stay'::text) AND (booking_id IS NOT NULL) AND (occupants > 0) AND (occupants IS NOT NULL) AND (nightly_rate >= (0)::numeric) AND (nightly_rate IS NOT NULL)) OR ((purpose = 'maintenance'::text) AND (booking_id IS NULL) AND (occupants IS NULL) AND (nightly_rate IS NULL))))`
- `room_allocation_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `room_allocation_pkey`: `PRIMARY KEY (id)`
- `room_allocation_purpose_check`: `CHECK ((purpose = ANY (ARRAY['stay'::text, 'maintenance'::text])))`
- `room_allocation_room_id_during_excl`: `EXCLUDE USING gist (room_id WITH =, during WITH &&) WHERE ((state = 'active'::text))`
- `room_allocation_room_id_hotel_id_fkey`: `FOREIGN KEY (room_id, hotel_id) REFERENCES hotel.room(id, hotel_id)`
- `room_allocation_state_check`: `CHECK ((state = ANY (ARRAY['active'::text, 'released'::text])))`

## room_type

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `name` | `text` | yes | `—` |
| `capacity` | `integer` | yes | `—` |
| `nightly_rate` | `numeric(14,2)` | yes | `—` |
| `upgrade_rank` | `integer` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `nightly_rate_finite`: `CHECK ((nightly_rate <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `room_type_capacity_check`: `CHECK ((capacity > 0))`
- `room_type_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `room_type_hotel_id_name_key`: `UNIQUE (hotel_id, name)`
- `room_type_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `room_type_nightly_rate_check`: `CHECK ((nightly_rate >= (0)::numeric))`
- `room_type_pkey`: `PRIMARY KEY (id)`
- `room_type_upgrade_rank_check`: `CHECK ((upgrade_rank >= 0))`

## room_upgrade

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `booking_id` | `bigint` | yes | `—` |
| `old_allocation_id` | `bigint` | yes | `—` |
| `new_allocation_id` | `bigint` | yes | `—` |
| `effective_date` | `date` | yes | `—` |
| `amount` | `numeric(14,2)` | yes | `—` |

Constraints:

- `amount_finite`: `CHECK ((amount <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`
- `room_upgrade_amount_check`: `CHECK ((amount >= (0)::numeric))`
- `room_upgrade_booking_id_fkey`: `FOREIGN KEY (booking_id) REFERENCES hotel.reservation(booking_id)`
- `room_upgrade_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `room_upgrade_new_allocation_id_booking_id_fkey`: `FOREIGN KEY (new_allocation_id, booking_id) REFERENCES hotel.room_allocation(id, booking_id)`
- `room_upgrade_old_allocation_id_booking_id_fkey`: `FOREIGN KEY (old_allocation_id, booking_id) REFERENCES hotel.room_allocation(id, booking_id)`
- `room_upgrade_old_allocation_id_key`: `UNIQUE (old_allocation_id)`
- `room_upgrade_pkey`: `PRIMARY KEY (id)`

## service

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `name` | `text` | yes | `—` |
| `unit_price` | `numeric(14,2)` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `service_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `service_hotel_id_name_key`: `UNIQUE (hotel_id, name)`
- `service_id_hotel_id_key`: `UNIQUE (id, hotel_id)`
- `service_pkey`: `PRIMARY KEY (id)`
- `service_unit_price_check`: `CHECK ((unit_price >= (0)::numeric))`
- `unit_price_finite`: `CHECK ((unit_price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## service_usage

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `booking_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `service_id` | `bigint` | yes | `—` |
| `quantity` | `integer` | yes | `—` |
| `included_quantity` | `integer` | yes | `0` |
| `unit_price` | `numeric(14,2)` | yes | `—` |
| `used_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `service_usage_booking_id_hotel_id_fkey`: `FOREIGN KEY (booking_id, hotel_id) REFERENCES hotel.booking(id, hotel_id)`
- `service_usage_check`: `CHECK (((included_quantity >= 0) AND (included_quantity <= quantity)))`
- `service_usage_id_booking_id_key`: `UNIQUE (id, booking_id)`
- `service_usage_pkey`: `PRIMARY KEY (id)`
- `service_usage_quantity_check`: `CHECK ((quantity > 0))`
- `service_usage_service_id_hotel_id_fkey`: `FOREIGN KEY (service_id, hotel_id) REFERENCES hotel.service(id, hotel_id)`
- `service_usage_unit_price_check`: `CHECK ((unit_price >= (0)::numeric))`
- `unit_price_finite`: `CHECK ((unit_price <> ALL (ARRAY['NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric])))`

## staff

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `full_name` | `text` | yes | `—` |
| `email` | `text` | yes | `—` |
| `department_id` | `bigint` | yes | `—` |
| `active` | `boolean` | yes | `true` |

Constraints:

- `staff_department_id_fkey`: `FOREIGN KEY (department_id) REFERENCES hotel.department(id)`
- `staff_email_key`: `UNIQUE (email)`
- `staff_pkey`: `PRIMARY KEY (id)`

## staff_hotel_role

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `staff_id` | `bigint` | yes | `—` |
| `hotel_id` | `bigint` | yes | `—` |
| `role` | `text` | yes | `—` |

Constraints:

- `staff_hotel_role_hotel_id_fkey`: `FOREIGN KEY (hotel_id) REFERENCES hotel.hotel(id)`
- `staff_hotel_role_pkey`: `PRIMARY KEY (staff_id, hotel_id, role)`
- `staff_hotel_role_role_check`: `CHECK ((role = ANY (ARRAY['admin'::text, 'frontdesk'::text, 'billing'::text, 'inventory'::text])))`
- `staff_hotel_role_staff_id_fkey`: `FOREIGN KEY (staff_id) REFERENCES hotel.staff(id)`

## stock_movement

| Column | Type | Required | Default / generation |
|---|---|---|---|
| `id` | `bigint` | yes | `identity` |
| `hotel_id` | `bigint` | yes | `—` |
| `product_id` | `bigint` | yes | `—` |
| `delta` | `integer` | yes | `—` |
| `reason` | `text` | yes | `—` |
| `order_item_id` | `bigint` | no | `—` |
| `actor_id` | `bigint` | yes | `—` |
| `recorded_at` | `timestamp with time zone` | yes | `now()` |

Constraints:

- `stock_movement_actor_id_fkey`: `FOREIGN KEY (actor_id) REFERENCES hotel.staff(id)`
- `stock_movement_check`: `CHECK (((reason = ANY (ARRAY['sale'::text, 'return'::text])) = (order_item_id IS NOT NULL)))`
- `stock_movement_check1`: `CHECK ((((reason <> 'sale'::text) OR (delta < 0)) AND ((reason <> ALL (ARRAY['restock'::text, 'return'::text])) OR (delta > 0))))`
- `stock_movement_delta_check`: `CHECK ((delta <> 0))`
- `stock_movement_hotel_id_product_id_fkey`: `FOREIGN KEY (hotel_id, product_id) REFERENCES hotel.inventory(hotel_id, product_id)`
- `stock_movement_order_item_id_fkey`: `FOREIGN KEY (order_item_id) REFERENCES hotel.order_item(id)`
- `stock_movement_order_item_id_reason_key`: `UNIQUE (order_item_id, reason)`
- `stock_movement_pkey`: `PRIMARY KEY (id)`
- `stock_movement_reason_check`: `CHECK ((reason = ANY (ARRAY['restock'::text, 'adjustment'::text, 'sale'::text, 'return'::text])))`
