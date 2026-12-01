-- Owner/reporting-account examples. Do not grant unrestricted hotel-wide reads
-- to a browser-facing application connection. Substitute explicit filters.
SET search_path=hotel,public;

-- Outstanding customer balances and credits (negative balance = customer credit).
SELECT * FROM folio_balance WHERE hotel_id=1 ORDER BY folio_id;

-- Low stock and stock-ledger reconciliation.
SELECT * FROM low_stock WHERE hotel_id=1 ORDER BY product_id;
SELECT * FROM inventory_reconciliation WHERE difference<>0;

-- Actual occupied rooms now: arrivals must have checked in.
SELECT r.room_number,b.id AS booking_id,a.occupants
FROM room_allocation a JOIN room r ON r.id=a.room_id JOIN booking b ON b.id=a.booking_id
JOIN hotel h ON h.id=a.hotel_id
WHERE a.hotel_id=1 AND a.state='active' AND b.status='checked_in'
AND a.during @> (now() AT TIME ZONE h.timezone)::date;

-- Room nights committed in the next 30 local calendar days (not occupancy rate).
SELECT a.hotel_id,sum(upper(a.during*w.period)-lower(a.during*w.period)) AS booked_room_nights
FROM room_allocation a JOIN hotel h ON h.id=a.hotel_id
CROSS JOIN LATERAL(SELECT daterange((now() AT TIME ZONE h.timezone)::date,
 (now() AT TIME ZONE h.timezone)::date+30,'[)') period) w
WHERE a.hotel_id=1 AND a.purpose='stay' AND a.state='active' AND a.during && w.period
GROUP BY a.hotel_id;

-- Posted charge totals by booking kind: these are not recognized accounting revenue.
SELECT b.hotel_id,b.kind,sum(c.net_amount) net_charges,sum(c.tax_amount) tax
FROM charge c JOIN booking b ON b.id=c.booking_id WHERE b.hotel_id=1 GROUP BY b.hotel_id,b.kind;

-- Upcoming confirmed events.
SELECT e.name,e.attendees,a.starts_at,a.ends_at,s.name AS space
FROM event_reservation e JOIN booking b ON b.id=e.booking_id
JOIN event_allocation a ON a.booking_id=e.booking_id JOIN event_space s ON s.id=a.event_space_id
WHERE b.hotel_id=1 AND b.status='confirmed' AND a.starts_at>=now() ORDER BY a.starts_at;

-- Payment/refund reconciliation without multiplying joined child rows.
SELECT p.id,p.amount,coalesce(sum(r.amount),0) refunded,p.amount-coalesce(sum(r.amount),0) net_received
FROM payment p LEFT JOIN refund r ON r.payment_id=p.id
JOIN folio f ON f.id=p.folio_id WHERE f.hotel_id=1 GROUP BY p.id;

-- A final invoice's line set is the immutable folio charge ledger.
SELECT i.id AS invoice_number,c.description,c.quantity,c.unit_price,c.net_amount,c.tax_amount
FROM invoice i JOIN charge c ON c.folio_id=i.folio_id ORDER BY i.id,c.id;
