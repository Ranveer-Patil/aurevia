-- Fresh hosted demonstration catalog. IDs are resolved from INSERT ... RETURNING.
-- No local customer data, bookings, passwords, or sessions are copied.
BEGIN;
DO $$
DECLARE
 pune bigint; mumbai bigint; operations bigint; finance bigint; stores bigint;
 admin_id bigint; mumbai_admin bigint; frontdesk bigint; billing bigint; inventory_staff bigint;
 deluxe bigint; suite bigint; mumbai_deluxe bigint; spa bigint; retreat bigint;
 mug bigint; kit bigint; robe bigint;
BEGIN
 IF EXISTS(SELECT 1 FROM hotel.hotel) THEN
  RAISE EXCEPTION 'Cloud catalog requires an empty hotel catalog; existing data is preserved';
 END IF;
 INSERT INTO hotel.hotel(name,address,city,country,postal_code) VALUES('Aurevia Pune','Demo address, Pune','Pune','India','411001') RETURNING id INTO pune;
 INSERT INTO hotel.hotel(name,address,city,country,postal_code) VALUES('Aurevia Mumbai','Demo address, Mumbai','Mumbai','India','400001') RETURNING id INTO mumbai;
 INSERT INTO hotel.department(name) VALUES('Operations') RETURNING id INTO operations;
 INSERT INTO hotel.department(name) VALUES('Finance') RETURNING id INTO finance;
 INSERT INTO hotel.department(name) VALUES('Stores') RETURNING id INTO stores;
 INSERT INTO hotel.staff(full_name,email,department_id) VALUES('Aurevia Administrator','admin@example.test',operations) RETURNING id INTO admin_id;
 INSERT INTO hotel.staff(full_name,email,department_id) VALUES('Mumbai Admin','mumbai.admin@example.test',operations) RETURNING id INTO mumbai_admin;
 INSERT INTO hotel.staff(full_name,email,department_id) VALUES('Pune Front Desk','frontdesk@example.test',operations) RETURNING id INTO frontdesk;
 INSERT INTO hotel.staff(full_name,email,department_id) VALUES('Pune Billing','billing@example.test',finance) RETURNING id INTO billing;
 INSERT INTO hotel.staff(full_name,email,department_id) VALUES('Pune Inventory','inventory@example.test',stores) RETURNING id INTO inventory_staff;
 INSERT INTO hotel.staff_hotel_role VALUES(admin_id,pune,'admin'),(admin_id,mumbai,'admin'),(mumbai_admin,mumbai,'admin'),(frontdesk,pune,'frontdesk'),(billing,pune,'billing'),(inventory_staff,pune,'inventory');
 INSERT INTO hotel.room_type(hotel_id,name,capacity,nightly_rate,upgrade_rank) VALUES(pune,'Deluxe',2,5000,1) RETURNING id INTO deluxe;
 INSERT INTO hotel.room_type(hotel_id,name,capacity,nightly_rate,upgrade_rank) VALUES(pune,'Suite',4,9000,2) RETURNING id INTO suite;
 INSERT INTO hotel.room_type(hotel_id,name,capacity,nightly_rate,upgrade_rank) VALUES(mumbai,'Deluxe',2,6000,1) RETURNING id INTO mumbai_deluxe;
 INSERT INTO hotel.room(hotel_id,room_type_id,room_number) VALUES(pune,deluxe,'101'),(pune,deluxe,'102'),(pune,suite,'201'),(pune,suite,'202'),(mumbai,mumbai_deluxe,'101');
 INSERT INTO hotel.facility(hotel_id,name,description) VALUES(pune,'Pool','Non-bookable amenity'),(pune,'Gym','Non-bookable amenity');
 INSERT INTO hotel.service(hotel_id,name,unit_price) VALUES(pune,'Laundry',200),(mumbai,'Laundry',250);
 INSERT INTO hotel.service(hotel_id,name,unit_price) VALUES(pune,'Spa treatment',1500) RETURNING id INTO spa;
 INSERT INTO hotel.accommodation_package(hotel_id,room_type_id,name,nights,price) VALUES(pune,suite,'Two-night retreat',2,19000) RETURNING id INTO retreat;
 INSERT INTO hotel.package_service VALUES(retreat,spa,1,1);
 INSERT INTO hotel.event_space(hotel_id,name,capacity,hourly_rate) VALUES(pune,'Orchid Hall',100,3000),(pune,'Boardroom',20,1200),(mumbai,'Jasmine Hall',80,3500);
 INSERT INTO hotel.catering_package(hotel_id,name,price_per_plate) VALUES(pune,'Lunch',800),(pune,'Tea',250),(mumbai,'Lunch',900);
 INSERT INTO hotel.product(name) VALUES('Hotel mug') RETURNING id INTO mug;
 INSERT INTO hotel.product(name) VALUES('Travel kit') RETURNING id INTO kit;
 INSERT INTO hotel.product(name) VALUES('Bathrobe') RETURNING id INTO robe;
 INSERT INTO hotel.inventory(hotel_id,product_id,reorder_level,unit_price) VALUES(pune,mug,5,500),(pune,kit,3,300),(pune,robe,2,2000),(mumbai,mug,4,550);
 PERFORM hotel.adjust_stock(admin_id,'cloud-stock-1',pune,mug,20);
 PERFORM hotel.adjust_stock(admin_id,'cloud-stock-2',pune,kit,10);
 PERFORM hotel.adjust_stock(admin_id,'cloud-stock-3',pune,robe,1);
 PERFORM hotel.adjust_stock(admin_id,'cloud-stock-4',mumbai,mug,15);
END $$;
COMMIT;
