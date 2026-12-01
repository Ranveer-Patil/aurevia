#!/usr/bin/env python3
"""Integration and two-session concurrency tests. Requires freshly migrated + seeded DB.
Uses psql and Python standard library only. Never creates/drops a database.
"""
import datetime, json, os, pathlib, subprocess, sys, time

ROOT = pathlib.Path(__file__).resolve().parents[2]
if not os.environ.get('PGDATABASE', '').endswith('_test'):
    sys.exit('Refusing to run: PGDATABASE must end in _test and contain disposable demo data.')
BASE = ['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1']
PREFIX = "SET search_path=hotel,public; SET timezone='Asia/Kolkata'; SET statement_timeout='8s'; "
RESULTS=[]

def run(sql, app=True):
    return subprocess.run(BASE, input=PREFIX + ('SET ROLE hotel_app; ' if app else '') + sql,
                          text=True, capture_output=True, timeout=15)

def q(sql, app=True):
    r=run(sql,app)
    if r.returncode:
        raise AssertionError(r.stderr.strip()+'\nSQL: '+sql)
    return r.stdout.strip()

def check(label, sql, expected='t', app=False):
    value=q(sql,app)
    if value!=str(expected): raise AssertionError(f'{label}: expected {expected!r}, got {value!r}')
    RESULTS.append({'test':label,'status':'passed'})
    print('PASS',label,flush=True)

def reject(label, sql, contains=None, app=True):
    r=run(sql,app)
    if not r.returncode or (contains and contains not in r.stderr):
        raise AssertionError(f'{label}: expected rejection {contains!r}; got {r.stdout} {r.stderr}')
    RESULTS.append({'test':label,'status':'passed'})
    print('PASS',label,flush=True)

def folio(key, customer=1, actor=1, hotel=1):
    return int(q(f"SELECT open_folio({actor},'{key}',{hotel},{customer});"))

def stay(key, f, rooms='ARRAY[1]::bigint[]', start=10, end=12, occupants=1, package='NULL'):
    return int(q(f"SELECT reserve_rooms(1,'{key}',{f},{rooms},CURRENT_DATE+{start},CURRENT_DATE+{end},{occupants},{package});"))

def race(label, first_sql, second_sql, expected_second_error=None, expect_same=False):
    """First operation finishes but holds its transaction; second must wait on it.
    The psql echo is a synchronization marker, not a timing guess about initial acquisition.
    """
    first=subprocess.Popen(BASE,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    first.stdin.write(PREFIX+"SET ROLE hotel_app; BEGIN; "+first_sql+"\n\\echo HELD\nSELECT pg_sleep(1.2); COMMIT;\n")
    first.stdin.close()
    lines=[]
    while True:
        line=first.stdout.readline()
        if not line: raise AssertionError('Race setup failed: '+first.stderr.read())
        if line.strip()=='HELD': break
        lines.append(line.strip())
    started=time.monotonic()
    second=run(second_sql)
    waited=time.monotonic()-started
    first.wait(timeout=10)
    if first.returncode: raise AssertionError(first.stderr.read())
    if waited<0.7: raise AssertionError(label+': second session did not wait for the first')
    if expected_second_error:
        if not second.returncode or expected_second_error not in second.stderr:
            raise AssertionError(label+': '+second.stdout+second.stderr)
    elif second.returncode: raise AssertionError(label+': '+second.stderr)
    if expect_same and second.stdout.strip()!=lines[0]: raise AssertionError(label+': retry returned another record')
    RESULTS.append({'test':label,'status':'passed','second_session_wait_seconds':round(waited,3)})
    print('PASS',label,flush=True)
    return lines[0]

try:
    check('Seed contains expected inventory', 'SELECT count(*)=4 FROM inventory;')
    check('Demo inventory starts reconciled', 'SELECT NOT EXISTS(SELECT 1 FROM inventory_reconciliation WHERE difference<>0);')
    reject('Application cannot write raw tables', "INSERT INTO guest(full_name) VALUES('bypass');", 'permission denied')
    reject('Application cannot read all hotel records', 'SELECT * FROM folio;', 'permission denied')
    reject('Application cannot call internal money helper', "SELECT _add_charge(1,'room',1,'bypass',1,1);", 'permission denied')
    reject('Hotel access is checked', "SELECT open_folio(3,'wrong-hotel-01',2,1);", 'Not authorized')
    reject('Inventory staff cannot take payments', "SELECT open_folio(5,'wrong-role-001',1,1);", 'Not authorized')
    f=folio('main-folio-001')
    check('Idempotent folio creation',f"SELECT open_folio(1,'main-folio-001',1,1)={f};",app=True)
    reject('Changed idempotency payload rejected',"SELECT open_folio(1,'main-folio-001',1,2);",'different input')
    b=stay('main-reservation',f)
    check('Two nights charged at snapshotted room rate',f'SELECT total_amount=10000 FROM folio_balance WHERE folio_id={f};')
    reject('Overlapping room booking rejected',f"SELECT reserve_rooms(1,'overlap-room-01',{f},ARRAY[1]::bigint[],CURRENT_DATE+11,CURRENT_DATE+13);",'conflicting key')
    reject('Cross-hotel room rejected',f"SELECT reserve_rooms(1,'cross-hotel-room',{f},ARRAY[5]::bigint[],CURRENT_DATE+10,CURRENT_DATE+12);",'no rows')
    reject('Zero-length stay rejected',f"SELECT reserve_rooms(1,'zero-length-stay',{f},ARRAY[2]::bigint[],CURRENT_DATE+10,CURRENT_DATE+10);",'Invalid stay dates')
    reject('Null date rejected',f"SELECT reserve_rooms(1,'null-date-stay',{f},ARRAY[2]::bigint[],NULL,CURRENT_DATE+10);",'Invalid stay dates')
    reject('Room overcapacity rejected',f"SELECT reserve_rooms(1,'too-many-guests',{f},ARRAY[2]::bigint[],CURRENT_DATE+10,CURRENT_DATE+12,3);",'capacity')
    reject('Duplicate rooms rejected',f"SELECT reserve_rooms(1,'duplicate-rooms',{f},ARRAY[2,2]::bigint[],CURRENT_DATE+10,CURRENT_DATE+12);",'Invalid rooms')
    adjacent=stay('adjacent-reservation',f,start=12,end=14)
    check('Adjacent stays are allowed',f'SELECT count(*)=2 FROM reservation WHERE booking_id IN ({b},{adjacent});')
    before=q('SELECT count(*) FROM booking;',False)
    reject('Multi-room failure rolls back earlier allocations',f"SELECT reserve_rooms(1,'atomic-room-fail',{f},ARRAY[2,5]::bigint[],CURRENT_DATE+10,CURRENT_DATE+12);",'no rows')
    check('Failed booking leaves no partial rows',f"SELECT (SELECT count(*) FROM booking)={before} AND NOT EXISTS(SELECT 1 FROM request_log WHERE request_key='atomic-room-fail');")
    check('Availability query excludes booked room',f"SELECT NOT EXISTS(SELECT 1 FROM available_rooms(1,1,CURRENT_DATE+10,CURRENT_DATE+12) WHERE room_id=1);",app=True)
    # Catalog price updates must not rewrite old contracts.
    q('UPDATE room_type SET nightly_rate=5500 WHERE id=1;',False)
    check('Catalog price change preserves old charges',f'SELECT total_amount=20000 FROM folio_balance WHERE folio_id={f};')
    q('UPDATE room_type SET nightly_rate=5000 WHERE id=1;',False)
    a=int(q(f'SELECT id FROM room_allocation WHERE booking_id={b};',False))
    upgrade=int(q(f"SELECT upgrade_room(1,'main-upgrade-01',{a},3,CURRENT_DATE+11);"))
    check('Upgrade preserves old period and new room',f"SELECT (SELECT check_out=CURRENT_DATE+11 FROM room_allocation WHERE id={a}) AND (SELECT amount=4000 FROM room_upgrade WHERE id={upgrade});")
    new_alloc=int(q(f'SELECT new_allocation_id FROM room_upgrade WHERE id={upgrade};',False))
    reject('Room downgrade rejected',f"SELECT upgrade_room(1,'downgrade-reject',{new_alloc},1,CURRENT_DATE+11);",'higher room category')
    check('Upgrade premium is added once',f'SELECT total_amount=24000 FROM folio_balance WHERE folio_id={f};')
    # Event and stay deliberately share the same folio.
    e=int(q(f"SELECT reserve_event(1,'event-booking-01',{f},1,'Conference',CURRENT_DATE+10+TIME '10:00',CURRENT_DATE+10+TIME '12:00',50);"))
    check('Stay and event consolidate in one folio',f"SELECT count(DISTINCT kind)=2 FROM booking WHERE folio_id={f};")
    reject('Event overlap rejected',f"SELECT reserve_event(1,'event-overlap-01',{f},1,'Conflict',CURRENT_DATE+10+TIME '11:00',CURRENT_DATE+10+TIME '13:00',20);",'conflicting key')
    reject('Event capacity enforced',f"SELECT reserve_event(1,'event-too-large',{f},2,'Too big',CURRENT_DATE+10+TIME '11:00',CURRENT_DATE+10+TIME '13:00',21);",'attendee')
    q(f"SELECT add_catering(1,'catering-lunch-01',{e},1,50,CURRENT_DATE+10+TIME '11:00');")
    q(f"SELECT add_catering(1,'catering-tea-0001',{e},2,50,CURRENT_DATE+10+TIME '11:30');")
    check('Event supports multiple catering selections',f'SELECT count(*)=2 FROM event_catering WHERE booking_id={e};')
    reject('Catering outside event rejected',f"SELECT add_catering(1,'catering-wrong-time',{e},1,10,CURRENT_DATE+10+TIME '13:00');",'within it')
    reject('Cross-hotel catering rejected',f"SELECT add_catering(1,'catering-wrong-hotel',{e},3,10,CURRENT_DATE+10+TIME '11:00');",'no rows')
    reject('Premature invoice rejected',f'SELECT issue_invoice(1,{f});','All bookings')
    # Inventory atomicity and return.
    order=int(q(f"SELECT place_order(1,'product-order-01',{b},'[{{\"product_id\":1,\"quantity\":2}},{{\"product_id\":2,\"quantity\":1}}]');"))
    check('Sale reduces stock', 'SELECT quantity=18 FROM inventory WHERE hotel_id=1 AND product_id=1;')
    reject('Multi-item oversell rolls back entire order',f"SELECT place_order(1,'atomic-stock-fail',{b},'[{{\"product_id\":1,\"quantity\":1}},{{\"product_id\":2,\"quantity\":999}}]');",'Insufficient stock')
    check('Failed order restores earlier stock update','SELECT quantity=18 FROM inventory WHERE hotel_id=1 AND product_id=1;')
    reject('Negative order quantity rejected',f"SELECT place_order(1,'negative-quantity',{b},'[{{\"product_id\":1,\"quantity\":-1}}]');",'Invalid order item')
    q(f"SELECT return_order(1,'return-order-001',{order});")
    check('Return replenishes stock','SELECT quantity=20 FROM inventory WHERE hotel_id=1 AND product_id=1;')
    reject('Double return rejected',f"SELECT return_order(1,'return-order-002',{order});",'already returned')
    check('Stock ledger still reconciles','SELECT NOT EXISTS(SELECT 1 FROM inventory_reconciliation WHERE difference<>0);')
    # Package + check-in + repeated actual service consumption.
    pf=folio('package-folio-01')
    pb=stay('package-booking-01',pf,rooms='ARRAY[2]::bigint[]',start=0,end=2,occupants=2,package='1')
    reject('Service cannot be consumed before check-in',f"SELECT record_service(1,'service-before-checkin',{pb},2,1);",'current checked-in')
    q(f'SELECT register_guest(1,{pb},1); SELECT register_guest(1,{pb},2); SELECT check_in(1,{pb});')
    reject('Guest registration respects occupancy',f'SELECT register_guest(1,{pb},3);','Guest count')
    q(f"SELECT record_service(1,'included-spa-001',{pb},2,1);")
    q(f"SELECT record_service(1,'extra-spa-00001',{pb},2,1);")
    check('Repeated service usage preserves separate records',f'SELECT count(*)=2 AND sum(included_quantity)=1 FROM service_usage WHERE booking_id={pb};')
    check('Package allowance charged only once',f'SELECT total_amount=12500 FROM folio_balance WHERE folio_id={pf};')
    q('UPDATE accommodation_package SET price=13000 WHERE id=1; UPDATE package_service SET quantity=5 WHERE package_id=1;',False)
    check('Package terms retain original snapshot',f'SELECT price=11000 AND (SELECT quantity=1 FROM package_entitlement WHERE package_booking_id=p.id) FROM package_booking p WHERE booking_id={pb};')
    q('UPDATE accommodation_package SET price=11000 WHERE id=1; UPDATE package_service SET quantity=1 WHERE package_id=1;',False)
    reject('Wrong package duration rejected',f"SELECT reserve_rooms(1,'package-wrong-duration',{pf},ARRAY[1]::bigint[],CURRENT_DATE+50,CURRENT_DATE+53,1,1);",'exact number')
    reject('Checked-in stay cannot use pre-arrival cancellation',f"SELECT cancel_booking(1,'cancel-checked-in',{pb},'Changed plans');",'Only confirmed')
    reject('Early checkout outside chosen scope rejected',f'SELECT complete_booking(1,{pb});','departure date')
    # Cancellation, deposit, partial refunds, invoice snapshot, close.
    cf=folio('cancel-folio-01')
    cb=stay('cancel-stay-001',cf,start=30,end=32)
    payment=int(q(f"SELECT record_payment(1,'deposit-payment-01',{cf},10000,'bank','demo-bank-001');"))
    check('Deposit works before final invoice',f'SELECT NOT EXISTS(SELECT 1 FROM invoice WHERE folio_id={cf}) AND EXISTS(SELECT 1 FROM payment WHERE id={payment});')
    check('Payment retry creates no duplicate',f"SELECT record_payment(1,'deposit-payment-01',{cf},10000,'bank','demo-bank-001')={payment};",app=True)
    reject('External payment reference is unique',f"SELECT record_payment(1,'duplicate-reference',{cf},10000,'bank','demo-bank-001');",'duplicate key')
    reject('Nonfinite payment rejected',f"SELECT record_payment(1,'payment-nan-0001',{cf},'NaN','cash');",'finite')
    reject('Sub-cent payment rejected',f"SELECT record_payment(1,'payment-fraction',{cf},0.001,'cash');",'Invalid payment')
    q(f"SELECT cancel_booking(1,'cancel-operation-01',{cb},'Changed plans');")
    check('Cancellation keeps 10 percent fee and releases room',f"SELECT (SELECT total_amount=1000 AND balance_due=-9000 FROM folio_balance WHERE folio_id={cf}) AND NOT EXISTS(SELECT 1 FROM room_allocation WHERE booking_id={cb} AND state='active');")
    q(f"SELECT refund_payment(1,'partial-refund-01',{payment},4000,'Cancellation credit');")
    reject('Refund cannot exceed folio credit',f"SELECT refund_payment(1,'oversized-refund',{payment},6000,'Too much');",'exceeds')
    q(f"SELECT refund_payment(1,'partial-refund-02',{payment},5000,'Remaining cancellation credit');")
    check('Partial refunds reconcile to fee',f'SELECT refunded_amount=9000 AND balance_due=0 FROM folio_balance WHERE folio_id={cf};')
    invoice=int(q(f'SELECT issue_invoice(1,{cf});'))
    q("UPDATE customer SET display_name='Updated customer name' WHERE id=1;",False)
    check('Invoice snapshots customer identity',f"SELECT customer_name='Asha Demo' AND total_amount=1000 FROM invoice WHERE id={invoice};")
    q(f'SELECT close_folio(1,{cf});')
    reject('Closed folio rejects new payments',f"SELECT record_payment(1,'closed-payment-01',{cf},1,'cash');",'closed folio')
    reject('Financial records cannot be overwritten',f'UPDATE payment SET amount=1 WHERE id={payment};','immutable',False)
    # Maintenance shares booking exclusions.
    block=int(q("SELECT block_resource(1,'maintenance-room-01',1,'room',1,CURRENT_DATE+40,CURRENT_DATE+42,'Repair');"))
    reject('Maintenance blocks room sales',f"SELECT reserve_rooms(1,'blocked-room-sale',{f},ARRAY[1]::bigint[],CURRENT_DATE+40,CURRENT_DATE+42);",'conflicting key')
    q(f"SELECT release_block(1,'room',{block});")
    check('Released maintenance restores availability',"SELECT EXISTS(SELECT 1 FROM available_rooms(1,1,CURRENT_DATE+40,CURRENT_DATE+42) WHERE room_id=1);",app=True)
    q('UPDATE room SET active=false WHERE id=1;',False)
    reject('Inactive room cannot be newly booked',f"SELECT reserve_rooms(1,'inactive-room-sale',{f},ARRAY[1]::bigint[],CURRENT_DATE+40,CURRENT_DATE+42);",'no rows')
    check('Deactivation retains booking history',f'SELECT EXISTS(SELECT 1 FROM room_allocation WHERE booking_id={b});')
    q('UPDATE room SET active=true WHERE id=1;',False)
    # Admin catalog commands are also exercised as hotel_app.
    new_service=int(q("SELECT save_catalog(1,'admin-new-service',1,'service',NULL,'{\"name\":\"Airport transfer\",\"unit_price\":1200}');"))
    check('Admin can add catalog entries without DDL',f"SELECT name='Airport transfer' AND unit_price=1200 FROM service WHERE id={new_service};")
    q(f"SELECT save_catalog(1,'admin-service-price',1,'service',{new_service},'{{\"unit_price\":1400}}');")
    q(f"SELECT save_catalog(1,'admin-service-disable',1,'service',{new_service},'{{\"active\":false}}');")
    check('Admin can change price and deactivate',f'SELECT unit_price=1400 AND NOT active FROM service WHERE id={new_service};')
    reject('Front desk cannot alter catalog prices',f"SELECT save_catalog(3,'frontdesk-price-change',1,'service',{new_service},'{{\"unit_price\":1}}');",'Not authorized')
    reject('Catalog cross-hotel update rejected',"SELECT save_catalog(1,'catalog-wrong-hotel',1,'service',3,'{\"unit_price\":1}');",'does not belong')
    reject('Catalog identifiers cannot be injected',"SELECT save_catalog(1,'catalog-injection',1,'service; DROP TABLE hotel.guest',NULL,'{\"name\":\"x\"}');",'Unknown catalog')
    reject('Catalog cannot mutate ownership',f"SELECT save_catalog(1,'catalog-owner-change',1,'service',{new_service},'{{\"hotel_id\":2}}');",'immutable catalog field')
    reject('Used room cannot silently change type',"SELECT save_catalog(1,'catalog-room-retype',1,'room',1,'{\"room_type_id\":2}');",'allocation history')
    reject('Used room category capacity cannot change',"SELECT save_catalog(1,'catalog-type-capacity',1,'room_type',1,'{\"capacity\":1}');",'immutable')
    prod=int(q("SELECT create_product(5,'new-product-001',1,'Demo slippers');"))
    q(f"SELECT configure_inventory(5,'new-inventory-001',1,{prod},450,2); SELECT adjust_stock(5,'new-stock-0001',1,{prod},5);")
    check('New product and stock onboarding reconcile',f'SELECT quantity=5 AND difference=0 FROM inventory_reconciliation WHERE hotel_id=1 AND product_id={prod};')
    q("SELECT set_package_service(1,'package-change-001',1,1,2,2);")
    check('Package edits do not change sold allowances',f'SELECT quantity=1 FROM package_entitlement e JOIN package_booking p ON p.id=e.package_booking_id WHERE p.booking_id={pb};')
    q("SELECT set_package_service(1,'package-change-002',1,1,2,1);")
    nc=int(q("SELECT create_customer(3,'new-customer-0001',1,'corporate','Corporate contact','contact@example.test',NULL,'Demo Company',NULL);"))
    check('Corporate customer creation respects subtype',f"SELECT customer_type='corporate' AND company_name='Demo Company' FROM customer WHERE id={nc};")
    reject('Corporate customer needs company name',"SELECT create_customer(3,'invalid-corporate',1,'corporate','Missing company');",'check constraint')
    ng=int(q("SELECT create_guest(3,'new-guest-00001',1,'Additional guest');"))
    check('Staying guests remain distinct from customers',f"SELECT full_name='Additional guest' FROM guest WHERE id={ng};")
    reject('Read operation enforces hotel access',f'SELECT * FROM get_folio(2,{f});','Not authorized')
    q('UPDATE staff SET active=false WHERE id=3;',False)
    reject('Inactive staff cannot reuse an authorized operation',f'SELECT * FROM get_folio(3,{f});','Not authorized')
    q('UPDATE staff SET active=true WHERE id=3;',False)
    # Failure after releasing old room must restore its original allocation.
    uf=folio('failed-upgrade-folio')
    ub=stay('failed-upgrade-stay',uf,start=80,end=82)
    ua=int(q(f'SELECT id FROM room_allocation WHERE booking_id={ub};',False))
    blocker=stay('upgrade-blocker-stay',uf,rooms='ARRAY[3]::bigint[]',start=80,end=82)
    reject('Conflicting upgrade rolls back',f"SELECT upgrade_room(1,'conflicting-upgrade',{ua},3,CURRENT_DATE+81);",'conflicting key')
    check('Failed upgrade preserves original room and charges',f"SELECT (SELECT state='active' AND check_out=CURRENT_DATE+82 FROM room_allocation WHERE id={ua}) AND NOT EXISTS(SELECT 1 FROM room_upgrade WHERE booking_id={ub});")
    before=q('SELECT count(*) FROM booking;',False)
    q(f"BEGIN; SELECT reserve_rooms(1,'explicit-rollback-booking',{uf},ARRAY[2]::bigint[],CURRENT_DATE+85,CURRENT_DATE+87); ROLLBACK;")
    check('Explicit caller rollback removes transaction and request key',f"SELECT (SELECT count(*) FROM booking)={before} AND NOT EXISTS(SELECT 1 FROM request_log WHERE request_key='explicit-rollback-booking');")
    ef=folio('event-cancel-folio')
    ec=int(q(f"SELECT reserve_event(1,'event-cancel-booking',{ef},2,'Cancellation test',CURRENT_DATE+90+TIME '10:00',CURRENT_DATE+90+TIME '12:00',10);"))
    q(f"SELECT add_catering(1,'event-cancel-catering',{ec},1,10,CURRENT_DATE+90+TIME '11:00'); SELECT cancel_booking(1,'event-cancel-operation',{ec},'Client cancelled');")
    check('Event cancellation reverses space and catering with fee',f'SELECT total_amount=1040 FROM folio_balance WHERE folio_id={ef};')
    check('Event cancellation releases time slot',f"SELECT state='released' FROM event_allocation WHERE booking_id={ec};")
    # Historical fixtures use owner-only SQL, never a test-clock backdoor in production APIs.
    hf=folio('historic-stay-folio')
    hist=int(q(f"""BEGIN;
      INSERT INTO booking(hotel_id,customer_id,folio_id,kind,status,tax_rate,cancellation_rate,created_by)
      VALUES(1,1,{hf},'stay','checked_in',0.1,0.1,1) RETURNING id \\gset h_
      INSERT INTO reservation(booking_id,check_in,check_out) VALUES(:h_id,CURRENT_DATE-2,CURRENT_DATE);
      INSERT INTO room_allocation(hotel_id,room_id,booking_id,check_in,check_out,purpose,occupants,nightly_rate)
      VALUES(1,4,:h_id,CURRENT_DATE-2,CURRENT_DATE,'stay',1,9000) RETURNING id \\gset a_
      SELECT _add_charge(:h_id,'room',:a_id,'Historical stay fixture',2,9000) \\gset charge_
      INSERT INTO reservation_guest VALUES(:h_id,1);
      SELECT :h_id; COMMIT;""",False))
    q(f'SELECT complete_booking(1,{hist});')
    check('Checkout completes a checked-in stay at departure',f"SELECT status='completed' FROM booking WHERE id={hist};")
    hi=int(q(f'SELECT issue_invoice(1,{hf});'))
    check('Invoice includes rounded tax',f'SELECT net_amount=18000 AND tax_amount=1800 AND total_amount=19800 FROM invoice WHERE id={hi};')
    reject('Unpaid folio cannot close',f'SELECT close_folio(1,{hf});','zero balance')
    q(f"SELECT record_payment(1,'historic-final-payment',{hf},19800,'cash'); SELECT close_folio(1,{hf});")
    check('Completed stay can invoice, settle, and close',f"SELECT status='closed' AND balance_due=0 FROM folio_balance WHERE folio_id={hf};")
    he=folio('historic-event-folio')
    heid=int(q(f"""BEGIN;
      INSERT INTO booking(hotel_id,customer_id,folio_id,kind,tax_rate,cancellation_rate,created_by)
      VALUES(1,1,{he},'event',0,0.1,1) RETURNING id \\gset e_
      INSERT INTO event_reservation(booking_id,name,attendees) VALUES(:e_id,'Past event fixture',10);
      INSERT INTO event_allocation(hotel_id,event_space_id,booking_id,starts_at,ends_at,purpose,hourly_rate)
      VALUES(1,2,:e_id,now()-INTERVAL '3 hours',now()-INTERVAL '1 hour','event',1200) RETURNING id \\gset ea_
      SELECT _add_charge(:e_id,'event',:ea_id,'Past event fixture',1,2400) \\gset c_
      SELECT :e_id; COMMIT;""",False))
    q(f'SELECT complete_booking(1,{heid});')
    check('Ended event can complete',f"SELECT status='completed' FROM booking WHERE id={heid};")
    reject('Completed booking cannot accept more orders',f"SELECT place_order(1,'completed-order-reject',{heid},'[{{\"product_id\":1,\"quantity\":1}}]');",'cannot accept')

    # Real two-session tests, different folios for competing resources.
    rf1=folio('race-folio-one'); rf2=folio('race-folio-two')
    race('Concurrent room overlap: exactly one booking succeeds',
         f"SELECT reserve_rooms(1,'race-room-first',{rf1},ARRAY[1]::bigint[],CURRENT_DATE+60,CURRENT_DATE+62);",
         f"SELECT reserve_rooms(1,'race-room-second',{rf2},ARRAY[1]::bigint[],CURRENT_DATE+60,CURRENT_DATE+62);",'conflicting key')
    race('Concurrent event overlap: exactly one event succeeds',
         f"SELECT reserve_event(1,'race-event-first',{rf1},2,'Race',CURRENT_DATE+60+TIME '10:00',CURRENT_DATE+60+TIME '12:00',10);",
         f"SELECT reserve_event(1,'race-event-second',{rf2},2,'Race',CURRENT_DATE+60+TIME '10:00',CURRENT_DATE+60+TIME '12:00',10);",'conflicting key')
    rb1=stay('race-stock-stay1',rf1,rooms='ARRAY[2]::bigint[]',start=70,end=72)
    rb2=stay('race-stock-stay2',rf2,rooms='ARRAY[3]::bigint[]',start=70,end=72)
    race('Concurrent last-unit sale: stock never goes negative',
         f"SELECT place_order(1,'race-stock-first',{rb1},'[{{\"product_id\":3,\"quantity\":1}}]');",
         f"SELECT place_order(1,'race-stock-second',{rb2},'[{{\"product_id\":3,\"quantity\":1}}]');",'Insufficient stock')
    race('Concurrent duplicate payment returns the same payment',
         f"SELECT record_payment(1,'race-same-payment',{rf1},500,'cash');",
         f"SELECT record_payment(1,'race-same-payment',{rf1},500,'cash');",expect_same=True)
    refund_folio=folio('race-refund-folio')
    rp=int(q(f"SELECT record_payment(1,'race-refund-deposit',{refund_folio},100,'cash');"))
    race('Concurrent refunds cannot exceed payment or credit',
         f"SELECT refund_payment(1,'race-refund-first',{rp},80,'Test credit');",
         f"SELECT refund_payment(1,'race-refund-second',{rp},80,'Test credit');",'exceeds')
    check('Final inventory reconciliation', 'SELECT NOT EXISTS(SELECT 1 FROM inventory_reconciliation WHERE difference<>0);')
    check('No active room overlaps remain',"SELECT NOT EXISTS(SELECT 1 FROM room_allocation a JOIN room_allocation b ON a.id<b.id AND a.room_id=b.room_id AND a.state='active' AND b.state='active' AND a.during && b.during);")
    check('No active event overlaps remain',"SELECT NOT EXISTS(SELECT 1 FROM event_allocation a JOIN event_allocation b ON a.id<b.id AND a.event_space_id=b.event_space_id AND a.state='active' AND b.state='active' AND a.during && b.during);")
    check('Original payment refund limits hold', 'SELECT NOT EXISTS(SELECT 1 FROM payment p JOIN refund r ON r.payment_id=p.id GROUP BY p.id HAVING sum(r.amount)>p.amount);')
    check('All issued invoice totals reconcile', 'SELECT NOT EXISTS(SELECT 1 FROM invoice i JOIN folio_balance b ON b.folio_id=i.folio_id WHERE i.total_amount<>b.total_amount);')
except Exception as exc:
    RESULTS.append({'test':'RUN FAILURE','status':'failed','error':str(exc)})
    print('FAIL',exc,file=sys.stderr)
finally:
    report={'executed_at_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'database':os.environ['PGDATABASE'],
            'postgresql':q('SELECT version();',False),'results':RESULTS,
            'passed':sum(r['status']=='passed' for r in RESULTS),'failed':sum(r['status']=='failed' for r in RESULTS)}
    (ROOT/'docs'/'test-results.json').write_text(json.dumps(report,indent=2)+'\n')
    print(f"{report['passed']} passed, {report['failed']} failed")
if report['failed']: sys.exit(1)
