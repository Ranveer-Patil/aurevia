\set ON_ERROR_STOP on
BEGIN;
SET LOCAL ROLE hotel_app;
SET LOCAL search_path=hotel,public;
SET LOCAL timezone='Asia/Kolkata';
SELECT open_folio(1,'demo-folio-0001',1,1) AS id \gset f_
SELECT reserve_rooms(1,'demo-reservation-01',:f_id,ARRAY[1]::bigint[],CURRENT_DATE+120,CURRENT_DATE+122) AS id \gset b_
SELECT record_payment(1,'demo-deposit-0001',:f_id,10000,'cash') AS id \gset p_
SELECT * FROM get_folio(1,:f_id);
SELECT cancel_booking(1,'demo-cancellation-01',:b_id,'Guest changed plans');
SELECT refund_payment(1,'demo-refund-0001',:p_id,9000,'Deposit less cancellation fee');
SELECT issue_invoice(1,:f_id);
SELECT close_folio(1,:f_id);
SELECT * FROM get_folio(1,:f_id);
-- Force deferred integrity checks before rolling back this repeatable demo.
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
