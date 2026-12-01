# Database operation reference

Generated from actual SECURITY DEFINER functions. Each entry names its authorized server role; hotel_auth functions are separate from hotel_app operations. None of these roles have direct table access. Helpers beginning with `_` remain private. Every function fixes its search path.

All functions run inside the caller’s transaction. Methods with `p_key` accept a unique retry key (8–200 characters). No internal COMMIT is issued.

## add_catering

Authorized roles: `hotel_app`.

```sql
hotel.add_catering(p_actor bigint, p_key text, p_booking bigint, p_package bigint, p_plates integer, p_serving timestamp with time zone)
-- returns bigint
```

## adjust_stock

Authorized roles: `hotel_app`.

```sql
hotel.adjust_stock(p_actor bigint, p_key text, p_hotel bigint, p_product bigint, p_delta integer, p_reason text DEFAULT 'restock'::text)
-- returns bigint
```

## api_booking

Authorized roles: `hotel_app`.

```sql
hotel.api_booking(p_actor bigint, p_hotel bigint, p_booking bigint)
-- returns jsonb
```

## api_bookings

Authorized roles: `hotel_app`.

```sql
hotel.api_bookings(p_actor bigint, p_hotel bigint, p_kind text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## api_calendar

Authorized roles: `hotel_app`.

```sql
hotel.api_calendar(p_actor bigint, p_hotel bigint, p_start date, p_end date, p_purpose text DEFAULT NULL::text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## api_catalog

Authorized roles: `hotel_app`.

```sql
hotel.api_catalog(p_actor bigint, p_hotel bigint, p_kind text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## api_customers

Authorized roles: `hotel_app`.

```sql
hotel.api_customers(p_actor bigint, p_hotel bigint, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## api_dashboard

Authorized roles: `hotel_app`.

```sql
hotel.api_dashboard(p_actor bigint, p_hotel bigint)
-- returns jsonb
```

## api_event_availability

Authorized roles: `hotel_app`.

```sql
hotel.api_event_availability(p_actor bigint, p_hotel bigint, p_start timestamp with time zone, p_end timestamp with time zone)
-- returns jsonb
```

## api_folio_detail

Authorized roles: `hotel_app`.

```sql
hotel.api_folio_detail(p_actor bigint, p_hotel bigint, p_folio bigint)
-- returns jsonb
```

## api_folios

Authorized roles: `hotel_app`.

```sql
hotel.api_folios(p_actor bigint, p_hotel bigint, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## api_guests

Authorized roles: `hotel_app`.

```sql
hotel.api_guests(p_actor bigint, p_hotel bigint, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## api_hotels

Authorized roles: `hotel_app`.

```sql
hotel.api_hotels(p_actor bigint)
-- returns jsonb
```

## api_reports

Authorized roles: `hotel_app`.

```sql
hotel.api_reports(p_actor bigint, p_hotel bigint, p_kind text)
-- returns jsonb
```

## api_stock_movements

Authorized roles: `hotel_app`.

```sql
hotel.api_stock_movements(p_actor bigint, p_hotel bigint, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## available_rooms

Authorized roles: `hotel_app`.

```sql
hotel.available_rooms(p_actor bigint, p_hotel bigint, p_in date, p_out date)
-- returns TABLE(room_id bigint, room_number text, room_type text, nightly_rate numeric, capacity integer)
```

## backend_assert_scope

Authorized roles: `hotel_app`.

```sql
hotel.backend_assert_scope(p_actor bigint, p_hotel bigint, p_kind text, p_id bigint)
-- returns void
```

## backend_auth_lookup

Authorized roles: `hotel_auth`.

```sql
hotel.backend_auth_lookup(p_username text)
-- returns TABLE(id bigint, staff_id bigint, password_hash text)
```

## backend_create_session

Authorized roles: `hotel_auth`.

```sql
hotel.backend_create_session(p_user_id bigint, p_token_hash text)
-- returns timestamp with time zone
```

## backend_revoke_session

Authorized roles: `hotel_auth`.

```sql
hotel.backend_revoke_session(p_token_hash text)
-- returns void
```

## backend_session

Authorized roles: `hotel_auth`.

```sql
hotel.backend_session(p_token_hash text)
-- returns TABLE(id bigint, staff_id bigint, username text, staff_name text, hotel_roles jsonb)
```

## block_resource

Authorized roles: `hotel_app`.

```sql
hotel.block_resource(p_actor bigint, p_key text, p_hotel bigint, p_kind text, p_resource bigint, p_start timestamp with time zone, p_end timestamp with time zone, p_note text)
-- returns bigint
```

## cancel_booking

Authorized roles: `hotel_app`.

```sql
hotel.cancel_booking(p_actor bigint, p_key text, p_booking bigint, p_reason text)
-- returns bigint
```

## check_in

Authorized roles: `hotel_app`.

```sql
hotel.check_in(p_actor bigint, p_booking bigint)
-- returns void
```

## close_folio

Authorized roles: `hotel_app`.

```sql
hotel.close_folio(p_actor bigint, p_folio bigint)
-- returns void
```

## complete_booking

Authorized roles: `hotel_app`.

```sql
hotel.complete_booking(p_actor bigint, p_booking bigint)
-- returns void
```

## configure_inventory

Authorized roles: `hotel_app`.

```sql
hotel.configure_inventory(p_actor bigint, p_key text, p_hotel bigint, p_product bigint, p_price numeric, p_reorder integer, p_active boolean DEFAULT true)
-- returns bigint
```

## create_customer

Authorized roles: `hotel_app`.

```sql
hotel.create_customer(p_actor bigint, p_key text, p_hotel bigint, p_type text, p_name text, p_email text DEFAULT NULL::text, p_phone text DEFAULT NULL::text, p_company text DEFAULT NULL::text, p_tax_id text DEFAULT NULL::text)
-- returns bigint
```

## create_guest

Authorized roles: `hotel_app`.

```sql
hotel.create_guest(p_actor bigint, p_key text, p_hotel bigint, p_name text, p_email text DEFAULT NULL::text, p_phone text DEFAULT NULL::text)
-- returns bigint
```

## create_product

Authorized roles: `hotel_app`.

```sql
hotel.create_product(p_actor bigint, p_key text, p_hotel bigint, p_name text)
-- returns bigint
```

## get_folio

Authorized roles: `hotel_app`.

```sql
hotel.get_folio(p_actor bigint, p_folio bigint)
-- returns SETOF hotel.folio_balance
```

## issue_invoice

Authorized roles: `hotel_app`.

```sql
hotel.issue_invoice(p_actor bigint, p_folio bigint)
-- returns bigint
```

## open_folio

Authorized roles: `hotel_app`.

```sql
hotel.open_folio(p_actor bigint, p_key text, p_hotel bigint, p_customer bigint)
-- returns bigint
```

## place_order

Authorized roles: `hotel_app`.

```sql
hotel.place_order(p_actor bigint, p_key text, p_booking bigint, p_items jsonb)
-- returns bigint
```

## portal_accept_corporate

Authorized roles: `hotel_portal`.

```sql
hotel.portal_accept_corporate(p_hash text, p_email text, p_password_hash text)
-- returns bigint
```

## portal_availability

Authorized roles: `hotel_portal`.

```sql
hotel.portal_availability(p_hash text, p_hotel bigint, p_in date, p_out date, p_guests integer)
-- returns jsonb
```

## portal_book

Authorized roles: `hotel_portal`.

```sql
hotel.portal_book(p_hash text, p_key text, p_hotel bigint, p_type bigint, p_in date, p_out date, p_guests integer)
-- returns bigint
```

## portal_booking

Authorized roles: `hotel_portal`.

```sql
hotel.portal_booking(p_hash text, p_id bigint)
-- returns jsonb
```

## portal_bookings

Authorized roles: `hotel_portal`.

```sql
hotel.portal_bookings(p_hash text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## portal_cancel

Authorized roles: `hotel_portal`.

```sql
hotel.portal_cancel(p_hash text, p_key text, p_booking bigint, p_reason text)
-- returns bigint
```

## portal_create_session

Authorized roles: `hotel_portal`.

```sql
hotel.portal_create_session(p_user bigint, p_hash text)
-- returns timestamp with time zone
```

## portal_hotels

Authorized roles: `hotel_portal`.

```sql
hotel.portal_hotels()
-- returns jsonb
```

## portal_login_lookup

Authorized roles: `hotel_portal`.

```sql
hotel.portal_login_lookup(p_email text)
-- returns TABLE(id bigint, password_hash text)
```

## portal_logout

Authorized roles: `hotel_portal`.

```sql
hotel.portal_logout(p_hash text)
-- returns void
```

## portal_register

Authorized roles: `hotel_portal`.

```sql
hotel.portal_register(p_email text, p_name text, p_password_hash text)
-- returns bigint
```

## portal_session

Authorized roles: `hotel_portal`.

```sql
hotel.portal_session(p_hash text)
-- returns jsonb
```

## record_payment

Authorized roles: `hotel_app`.

```sql
hotel.record_payment(p_actor bigint, p_key text, p_folio bigint, p_amount numeric, p_method text, p_reference text DEFAULT NULL::text)
-- returns bigint
```

## record_service

Authorized roles: `hotel_app`.

```sql
hotel.record_service(p_actor bigint, p_key text, p_booking bigint, p_service bigint, p_quantity integer)
-- returns bigint
```

## refund_payment

Authorized roles: `hotel_app`.

```sql
hotel.refund_payment(p_actor bigint, p_key text, p_payment bigint, p_amount numeric, p_reason text)
-- returns bigint
```

## register_guest

Authorized roles: `hotel_app`.

```sql
hotel.register_guest(p_actor bigint, p_booking bigint, p_guest bigint)
-- returns void
```

## release_block

Authorized roles: `hotel_app`.

```sql
hotel.release_block(p_actor bigint, p_kind text, p_id bigint)
-- returns void
```

## reserve_event

Authorized roles: `hotel_app`.

```sql
hotel.reserve_event(p_actor bigint, p_key text, p_folio bigint, p_space bigint, p_name text, p_start timestamp with time zone, p_end timestamp with time zone, p_attendees integer)
-- returns bigint
```

## reserve_rooms

Authorized roles: `hotel_app`.

```sql
hotel.reserve_rooms(p_actor bigint, p_key text, p_folio bigint, p_rooms bigint[], p_in date, p_out date, p_occupants integer DEFAULT 1, p_package bigint DEFAULT NULL::bigint)
-- returns bigint
```

## return_order

Authorized roles: `hotel_app`.

```sql
hotel.return_order(p_actor bigint, p_key text, p_order bigint)
-- returns bigint
```

## save_catalog

Authorized roles: `hotel_app`.

```sql
hotel.save_catalog(p_actor bigint, p_key text, p_hotel bigint, p_kind text, p_id bigint, p_values jsonb)
-- returns bigint
```

## set_package_service

Authorized roles: `hotel_app`.

```sql
hotel.set_package_service(p_actor bigint, p_key text, p_hotel bigint, p_package bigint, p_service bigint, p_quantity integer)
-- returns bigint
```

## staff_corporate_accounts

Authorized roles: `hotel_app`.

```sql
hotel.staff_corporate_accounts(p_actor bigint, p_hotel bigint, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
-- returns jsonb
```

## staff_create_corporate

Authorized roles: `hotel_app`.

```sql
hotel.staff_create_corporate(p_actor bigint, p_key text, p_hotel bigint, p_company text, p_contact text, p_email text, p_phone text, p_tax text, p_verification text)
-- returns bigint
```

## staff_invite_corporate

Authorized roles: `hotel_app`.

```sql
hotel.staff_invite_corporate(p_actor bigint, p_hotel bigint, p_customer bigint, p_hash text)
-- returns jsonb
```

## staff_set_corporate_access

Authorized roles: `hotel_app`.

```sql
hotel.staff_set_corporate_access(p_actor bigint, p_key text, p_hotel bigint, p_customer bigint, p_enabled boolean, p_reason text)
-- returns bigint
```

## upgrade_room

Authorized roles: `hotel_app`.

```sql
hotel.upgrade_room(p_actor bigint, p_key text, p_allocation bigint, p_target bigint, p_effective date)
-- returns bigint
```
