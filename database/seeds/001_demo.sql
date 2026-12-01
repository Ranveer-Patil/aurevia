BEGIN;
SET search_path=hotel,public;
INSERT INTO hotel(name,address,city,country,postal_code) VALUES
 ('Aurevia Pune','Demo address, Pune','Pune','India','411001'),
 ('Aurevia Mumbai','Demo address, Mumbai','Mumbai','India','400001');
INSERT INTO customer(customer_type,display_name,email,company_name,tax_identifier) VALUES
 ('individual','Asha Demo','asha@example.test',NULL,NULL),
 ('corporate','Rohan Demo','events@example.test','Example Conferences Ltd','DEMO-NOT-A-TAX-ID');
INSERT INTO guest(full_name,email) VALUES('Asha Demo','asha@example.test'),('Rohan Demo','rohan@example.test'),('Meera Demo','meera@example.test');
INSERT INTO department(name) VALUES('Operations'),('Finance'),('Stores');
INSERT INTO staff(full_name,email,department_id) VALUES
 ('Pune Admin','pune.admin@example.test',1),('Mumbai Admin','mumbai.admin@example.test',1),
 ('Pune Front Desk','frontdesk@example.test',1),('Pune Billing','billing@example.test',2),('Pune Inventory','inventory@example.test',3);
INSERT INTO staff_hotel_role VALUES(1,1,'admin'),(2,2,'admin'),(3,1,'frontdesk'),(4,1,'billing'),(5,1,'inventory');
-- No fake passwords or usable login credentials are seeded.
INSERT INTO room_type(hotel_id,name,capacity,nightly_rate,upgrade_rank) VALUES
 (1,'Deluxe',2,5000,1),(1,'Suite',4,9000,2),(2,'Deluxe',2,6000,1);
INSERT INTO room(hotel_id,room_type_id,room_number) VALUES
 (1,1,'101'),(1,1,'102'),(1,2,'201'),(1,2,'202'),(2,3,'101');
INSERT INTO facility(hotel_id,name,description) VALUES(1,'Pool','Non-bookable amenity'),(1,'Gym','Non-bookable amenity');
INSERT INTO service(hotel_id,name,unit_price) VALUES(1,'Laundry',200),(1,'Spa treatment',1500),(2,'Laundry',250);
INSERT INTO accommodation_package(hotel_id,room_type_id,name,nights,price) VALUES(1,1,'Two-night retreat',2,11000);
INSERT INTO package_service VALUES(1,2,1,1);
INSERT INTO event_space(hotel_id,name,capacity,hourly_rate) VALUES(1,'Orchid Hall',100,3000),(1,'Boardroom',20,1200),(2,'Jasmine Hall',80,3500);
INSERT INTO catering_package(hotel_id,name,price_per_plate) VALUES(1,'Lunch',800),(1,'Tea',250),(2,'Lunch',900);
INSERT INTO product(name) VALUES('Hotel mug'),('Travel kit'),('Bathrobe');
INSERT INTO inventory(hotel_id,product_id,reorder_level,unit_price) VALUES(1,1,5,500),(1,2,3,300),(1,3,2,2000),(2,1,4,550);
SELECT adjust_stock(1,'seed-stock-1',1,1,20);
SELECT adjust_stock(1,'seed-stock-2',1,2,10);
SELECT adjust_stock(1,'seed-stock-3',1,3,1);
SELECT adjust_stock(2,'seed-stock-4',2,1,15);
COMMIT;
