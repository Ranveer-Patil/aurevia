'use strict';

// Real HTTP tests. Run against a freshly migrated/seeded disposable database via
// scripts/run-integration.cjs. No owner SQL or authentication bypass is used here.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

const base = (process.env.API_BASE_URL || 'http://127.0.0.1:4317/api/v1').replace(/\/$/, '');
const tokens = {};
const state = {};
const key = () => 'e2e-' + randomUUID();
const hotel = (id = '1') => '/hotels/' + id;
const day = (offset) => new Date(Date.now() + (offset * 86400000) + 19800000).toISOString().slice(0, 10);
const plusDays = (value, offset) => new Date(Date.parse(value + 'T00:00:00Z') + offset * 86400000).toISOString().slice(0, 10);

function noSecrets(value) {
  if (!value || typeof value !== 'object') return;
  for (const [name, child] of Object.entries(value)) {
    assert.ok(!/password|password_hash|token_hash|credential|secret/i.test(name), 'Response exposed a credential field');
    noSecrets(child);
  }
}

async function request(method, path, body, options = {}) {
  const headers = { Accept: 'application/json' };
  if (options.role !== null) {
    const token = options.token ?? tokens[options.role || 'ADMIN'];
    if (token) headers.Authorization = 'Bearer ' + token;
  }
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  if (options.key !== null && method !== 'GET') headers['Idempotency-Key'] = options.key || key();
  const response = await fetch(base + path, {
    method, headers, body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(15000),
  });
  const text = await response.text();
  let data;
  try { data = text ? JSON.parse(text) : null; }
  catch { assert.fail(`${method} ${path}: response was not JSON`); }
  noSecrets(data);
  if (response.status >= 400) {
    assert.equal(typeof data?.error?.code, 'string');
    assert.equal(typeof data?.error?.message, 'string');
    assert.equal(typeof data?.error?.requestId, 'string');
    assert.ok(!/SELECT |INSERT |UPDATE |DELETE |PL\/pgSQL|violates .*constraint|Key \(|password_hash|node_modules|at .+\.ts:/i.test(JSON.stringify(data)), 'Error leaked internal SQL or stack details');
  }
  if (options.status !== undefined) {
    // Do not include successful authentication responses or tokens in failures.
    assert.equal(response.status, options.status, `${method} ${path}: ${data?.error?.code || 'unexpected HTTP status'}`);
  }
  return { status: response.status, data, headers: response.headers };
}

async function get(path, role = 'ADMIN', status = 200) {
  return (await request('GET', path, undefined, { role, status })).data;
}
async function command(path, body = {}, options = {}) {
  return (await request('POST', path, body, { status: 200, ...options })).data;
}
async function createFolio(hotelId = '1', options = {}) {
  const result = await command(hotel(hotelId) + '/folios', { customerId: '1' }, options);
  assert.match(result.id, /^[1-9]\d*$/);
  return result.id;
}
async function reserve(folioId, roomIds, start, end, options = {}) {
  return command(hotel() + '/reservations', { folioId, roomIds, checkIn: day(start), checkOut: day(end), occupantsPerRoom: 1 }, options);
}
async function folio(id) { return get(hotel() + '/folios/' + id); }
async function booking(id, role = 'ADMIN') { return get(hotel() + '/bookings/' + id, role); }
function moneyStrings(f) {
  for (const field of ['net_amount', 'tax_amount', 'total_amount', 'paid_amount', 'refunded_amount', 'balance_due']) {
    assert.match(f[field], /^-?\d+\.\d{2}$/, `${field} must be an exact decimal string`);
  }
  for (const charge of f.charges) {
    assert.equal(typeof charge.id, 'string');
    assert.equal(typeof charge.unit_price, 'string');
    assert.equal(typeof charge.net_amount, 'string');
  }
}

test('Hotel backend HTTP integration', { timeout: 110000 }, async (t) => {
  await t.test('public liveness and unauthenticated protected routes', async () => {
    await request('GET', '/health/live', undefined, { role: null, status: 200 });
    await request('GET', '/hotels', undefined, { role: null, status: 401 });
    await request('GET', '/hotels', undefined, { token: 'unknown-session-token', status: 401 });
  });

  await t.test('real staff login returns opaque tokens and safe user profiles', async () => {
    for (const role of ['ADMIN', 'FRONTDESK', 'BILLING', 'INVENTORY']) {
      const username = process.env[`TEST_${role}_USERNAME`];
      const password = process.env[`TEST_${role}_PASSWORD`];
      assert.ok(username && password, `Provide TEST_${role}_USERNAME and TEST_${role}_PASSWORD through the integration runner`);
      const { data } = await request('POST', '/auth/login', { username, password }, { role: null, key: null, status: 200 });
      assert.equal(typeof data.token, 'string');
      assert.ok(data.token.length >= 32, 'Session token is too short');
      assert.equal(data.tokenType, 'Bearer');
      assert.ok(Number.isFinite(Date.parse(data.expiresAt)));
      assert.ok(data.user && typeof data.user === 'object');
      tokens[role] = data.token;
      await get('/auth/me', role);
    }
  });

  await t.test('hotel assignment and role-based read boundaries', async () => {
    const adminHotels = await get('/hotels');
    assert.deepEqual(adminHotels.items.map(h => h.id).sort(), ['1', '2']);
    const frontdeskHotels = await get('/hotels', 'FRONTDESK');
    assert.deepEqual(frontdeskHotels.items.map(h => h.id), ['1']);
    await get('/hotels/2/dashboard', 'FRONTDESK', 403);
    state.localDate = (await get('/hotels/1/dashboard')).local_date;
    assert.match(state.localDate, /^\d{4}-\d{2}-\d{2}$/);
    const inventoryDashboard = await get('/hotels/1/dashboard', 'INVENTORY');
    assert.equal(inventoryDashboard.outstanding_balance, undefined);
    await get('/hotels/1/folios', 'INVENTORY', 403);
  });

  await t.test('strict identifiers, actor injection, pagination and retry-key validation', async () => {
    await request('POST', hotel() + '/folios', { customerId: '1' }, { key: null, status: 400 });
    await request('POST', hotel() + '/folios', { customerId: '1', actorId: '1' }, { status: 400 });
    await request('POST', hotel() + '/folios', { customerId: 1 }, { status: 400 });
    await get('/hotels/9223372036854775808/dashboard', 'ADMIN', 400);
    await get('/hotels/1/bookings?limit=101', 'ADMIN', 400);
    await get('/hotels/1/bookings?actorId=1', 'ADMIN', 400);
    await get('/hotels/1/bookings/9007199254740993', 'ADMIN', 404);
  });

  await t.test('create folio once on retry and isolate idempotency by actor', async () => {
    state.folioKey = key();
    const first = await command(hotel() + '/folios', { customerId: '1' }, { key: state.folioKey });
    const second = await command(hotel() + '/folios', { customerId: '1' }, { key: state.folioKey });
    assert.deepEqual(second, first);
    state.folio = first.id;
    await request('POST', hotel() + '/folios', { customerId: '2' }, { key: state.folioKey, status: 409 });
    const other = await command(hotel() + '/folios', { customerId: '1' }, { role: 'FRONTDESK', key: state.folioKey });
    assert.notEqual(other.id, first.id);
  });

  await t.test('reserve stay and retain dates, prices, and allocation IDs', async () => {
    const result = await reserve(state.folio, ['1'], 30, 32, { role: 'FRONTDESK' });
    state.booking = result.id;
    const details = await booking(result.id);
    assert.equal(details.stay.check_in, day(30));
    assert.equal(details.stay.check_out, day(32));
    assert.equal(details.room_allocations.length, 1);
    assert.equal(typeof details.room_allocations[0].id, 'string');
    const f = await folio(state.folio);
    moneyStrings(f);
    assert.equal(f.total_amount, '10000.00');
    const inventoryBooking = await booking(result.id, 'INVENTORY');
    assert.equal(inventoryBooking.folio_id, undefined);
    assert.equal(inventoryBooking.room_allocations, undefined);
    assert.equal(inventoryBooking.guests, undefined);
  });

  await t.test('reject invalid dates, duplicate rooms, and cross-hotel references', async () => {
    const body = { folioId: state.folio, roomIds: ['2'], checkIn: day(35), checkOut: day(37) };
    await request('POST', hotel() + '/reservations', { ...body, checkIn: '2028-02-30' }, { status: 400 });
    await request('POST', hotel() + '/reservations', { ...body, checkOut: body.checkIn }, { status: 400 });
    await request('POST', hotel() + '/reservations', { ...body, roomIds: ['2', '2'] }, { status: 400 });
    await request('POST', hotel() + '/reservations', { ...body, roomIds: ['5'] }, { status: 404 });
    await request('POST', hotel() + '/reservations', { ...body, occupantsPerRoom: 100 }, { status: 422 });
    await request('POST', hotel() + '/reservations', body, { role: 'BILLING', status: 403 });
  });

  await t.test('multi-room failure rolls back the entire booking and preserves retry key', async () => {
    const f = await createFolio();
    const retryKey = key();
    await request('POST', hotel() + '/reservations', { folioId: f, roomIds: ['2', '5'], checkIn: day(35), checkOut: day(37) }, { key: retryKey, status: 404 });
    const empty = await folio(f);
    assert.equal(empty.bookings.length, 0);
    assert.equal(empty.charges.length, 0);
    const corrected = await reserve(f, ['2'], 35, 37, { key: retryKey });
    assert.equal((await booking(corrected.id)).room_allocations.length, 1);
  });

  await t.test('hotel URL cannot be bypassed by a two-hotel admin', async () => {
    state.hotel2Folio = await createFolio('2');
    const b = await command('/hotels/2/reservations', { folioId: state.hotel2Folio, roomIds: ['5'], checkIn: day(30), checkOut: day(32) });
    state.hotel2Booking = b.id;
    const p = await command('/hotels/2/folios/' + state.hotel2Folio + '/payments', { amount: '10.00', method: 'cash' });
    state.hotel2Payment = p.id;
    await get('/hotels/1/folios/' + state.hotel2Folio, 'ADMIN', 404);
    await get('/hotels/1/bookings/' + b.id, 'ADMIN', 404);
    await request('POST', '/hotels/1/folios/' + state.hotel2Folio + '/payments', { amount: '1.00', method: 'cash' }, { status: 404 });
    await request('POST', '/hotels/1/bookings/' + b.id + '/cancellations', { reason: 'Wrong URL' }, { status: 404 });
    await request('POST', '/hotels/1/payments/' + p.id + '/refunds', { amount: '1.00', reason: 'Wrong URL' }, { status: 404 });
    await request('POST', '/hotels/1/reservations', { folioId: state.hotel2Folio, roomIds: ['1'], checkIn: day(30), checkOut: day(32) }, { status: 404 });
  });

  await t.test('multi-product failure rolls back earlier stock changes and all charges', async () => {
    const before = await folio(state.folio);
    await request('POST', hotel() + '/bookings/' + state.booking + '/orders', { items: [{ productId: '1', quantity: 1 }, { productId: '2', quantity: 999 }] }, { status: 422 });
    assert.equal((await booking(state.booking)).orders.length, 0);
    assert.equal((await folio(state.folio)).charges.length, before.charges.length);
  });

  await t.test('sell and return products exactly once', async () => {
    const result = await command(hotel() + '/bookings/' + state.booking + '/orders', { items: [{ productId: '1', quantity: 2 }, { productId: '2', quantity: 1 }] }, { role: 'INVENTORY' });
    assert.equal((await folio(state.folio)).total_amount, '11300.00');
    const returnKey = key();
    const returned = await command(hotel() + '/orders/' + result.id + '/return', {}, { role: 'INVENTORY', key: returnKey });
    assert.deepEqual(await command(hotel() + '/orders/' + result.id + '/return', {}, { role: 'INVENTORY', key: returnKey }), returned);
    await request('POST', hotel() + '/orders/' + result.id + '/return', {}, { role: 'INVENTORY', status: 422 });
    assert.equal((await folio(state.folio)).total_amount, '10000.00');
    assert.equal((await booking(state.booking)).orders[0].status, 'returned');
    await request('POST', '/hotels/2/orders/' + result.id + '/return', {}, { status: 404 });
  });

  await t.test('payment validation and financial role enforcement', async () => {
    const path = hotel() + '/folios/' + state.folio + '/payments';
    for (const amount of [1.25, '0.001', 'NaN', 'Infinity', '1e3', '1000000000000.00', '0.00']) {
      await request('POST', path, { amount, method: 'cash' }, { status: 400 });
    }
    await request('POST', path, { amount: '1.00', method: 'card' }, { status: 400 });
    await request('POST', path, { amount: '1.00', method: 'cash' }, { role: 'FRONTDESK', status: 403 });
    await request('POST', path, { amount: '1.00', method: 'cash' }, { role: 'INVENTORY', status: 403 });
  });

  await t.test('simultaneous identical payment requests create one receipt', async () => {
    const retryKey = key();
    const path = hotel() + '/folios/' + state.folio + '/payments';
    const body = { amount: '10000.00', method: 'bank', reference: 'bank-' + randomUUID() };
    const replies = await Promise.all([1, 2].map(() => command(path, body, { role: 'BILLING', key: retryKey })));
    assert.equal(replies[0].id, replies[1].id);
    state.payment = replies[0].id;
    const f = await folio(state.folio);
    assert.equal(f.payments.length, 1);
    assert.equal(f.paid_amount, '10000.00');
    assert.equal(f.payments[0].actor_id, '4');
    await request('POST', path, body, { role: 'BILLING', status: 409 });
  });

  await t.test('future cancellation releases room and retains exactly the agreed fee', async () => {
    await request('POST', hotel() + '/folios/' + state.folio + '/invoice', {}, { role: 'BILLING', status: 422 });
    await command(hotel() + '/bookings/' + state.booking + '/cancellations', { reason: 'Guest changed travel plans' }, { role: 'FRONTDESK' });
    const f = await folio(state.folio);
    moneyStrings(f);
    assert.equal(f.total_amount, '1000.00');
    assert.equal(f.balance_due, '-9000.00');
    assert.equal((await booking(state.booking)).status, 'cancelled');
    assert.ok((await booking(state.booking)).room_allocations.every(a => a.state === 'released'));
  });

  await t.test('partial refunds, immutable invoice, and fully settled folio closure', async () => {
    const refundPath = hotel() + '/payments/' + state.payment + '/refunds';
    await command(refundPath, { amount: '4000.00', reason: 'First cancellation refund' }, { role: 'BILLING' });
    await request('POST', refundPath, { amount: '6000.00', reason: 'Over credit' }, { role: 'BILLING', status: 422 });
    await command(refundPath, { amount: '5000.00', reason: 'Remaining cancellation refund' }, { role: 'BILLING' });
    const path = hotel() + '/folios/' + state.folio;
    const first = await command(path + '/invoice', {}, { role: 'BILLING', key: null });
    assert.deepEqual(await command(path + '/invoice', {}, { role: 'BILLING', key: null }), first);
    await command(path + '/close', {}, { role: 'BILLING', key: null });
    const f = await folio(state.folio);
    assert.equal(f.status, 'closed');
    assert.equal(f.balance_due, '0.00');
    assert.equal(f.refunded_amount, '9000.00');
    assert.equal(f.invoice.total_amount, '1000.00');
    await request('POST', path + '/payments', { amount: '1.00', method: 'cash' }, { role: 'BILLING', status: 422 });
  });

  await t.test('upgrade preserves allocation history and posts the remaining-night premium', async () => {
    const f = await createFolio();
    const b = await reserve(f, ['2'], 40, 42);
    const original = (await booking(b.id)).room_allocations[0].id;
    await command(hotel() + '/allocations/' + original + '/upgrade', { targetRoomId: '3', effectiveDate: day(41) });
    const details = await booking(b.id);
    assert.equal(details.room_allocations.length, 2);
    assert.equal(details.room_allocations[0].check_out, day(41));
    assert.equal(details.upgrades[0].amount, '4000.00');
    assert.equal((await folio(f)).total_amount, '14000.00');
    await request('POST', '/hotels/2/allocations/' + original + '/upgrade', { targetRoomId: '5', effectiveDate: day(41) }, { status: 404 });
  });

  await t.test('package stay check-in and repeated usage consume allowance once', async () => {
    const f = await createFolio();
    const b = await command(hotel() + '/reservations', { folioId: f, roomIds: ['2'], checkIn: state.localDate, checkOut: plusDays(state.localDate, 2), occupantsPerRoom: 2, packageId: '1' });
    await request('POST', hotel() + '/bookings/' + b.id + '/check-in', {}, { status: 422, key: null });
    const guest = await command(hotel() + '/guests', { name: 'Integration Guest', email: 'integration@example.test' });
    await command(hotel() + '/bookings/' + b.id + '/guests', { guestId: guest.id }, { key: null });
    await command(hotel() + '/bookings/' + b.id + '/check-in', {}, { key: null });
    await command(hotel() + '/bookings/' + b.id + '/services', { serviceId: '2', quantity: 1 });
    await command(hotel() + '/bookings/' + b.id + '/services', { serviceId: '2', quantity: 1 });
    const details = await booking(b.id);
    assert.equal(details.status, 'checked_in');
    assert.equal(details.services.length, 2);
    assert.equal(details.services.reduce((n, service) => n + service.included_quantity, 0), 1);
    assert.equal((await folio(f)).total_amount, '12500.00');
    await request('POST', hotel() + '/bookings/' + b.id + '/complete', {}, { status: 422, key: null });
    await request('POST', hotel() + '/bookings/' + b.id + '/cancellations', { reason: 'Already checked in' }, { status: 422 });
  });

  await t.test('event offsets, equivalent-instant retries, catering, and boundary validation', async () => {
    const f = await createFolio();
    const eventKey = key();
    const body = { folioId: f, spaceId: '1', name: 'Integration Conference', startsAt: day(60) + 'T10:00:00+05:30', endsAt: day(60) + 'T12:00:00+05:30', attendees: 10 };
    const event = await command(hotel() + '/events', body, { key: eventKey });
    const equivalent = { ...body, startsAt: new Date(body.startsAt).toISOString(), endsAt: new Date(body.endsAt).toISOString() };
    assert.deepEqual(await command(hotel() + '/events', equivalent, { key: eventKey }), event);
    await request('POST', hotel() + '/events', { ...body, startsAt: day(60) + 'T10:00:00' }, { status: 400 });
    await request('POST', hotel() + '/events', body, { status: 409 });
    await command(hotel() + '/bookings/' + event.id + '/catering', { packageId: '1', plates: 1, servingTime: day(60) + 'T11:00:00+05:30' });
    await command(hotel() + '/bookings/' + event.id + '/catering', { packageId: '2', plates: 1, servingTime: day(60) + 'T11:30:00+05:30' });
    await request('POST', hotel() + '/bookings/' + event.id + '/catering', { packageId: '1', plates: 1, servingTime: body.endsAt }, { status: 422 });
    const details = await booking(event.id);
    assert.equal(Date.parse(details.event.starts_at), Date.parse(body.startsAt));
    assert.equal(details.catering.length, 2);
    assert.equal((await folio(f)).total_amount, '7050.00');
  });

  await t.test('simultaneous overlapping reservations allow exactly one commit', async () => {
    const folios = await Promise.all([createFolio(), createFolio()]);
    const results = await Promise.all(folios.map(folioId => request('POST', hotel() + '/reservations', { folioId, roomIds: ['4'], checkIn: day(70), checkOut: day(72) })));
    assert.deepEqual(results.map(r => r.status).sort(), [200, 409]);
    const contents = await Promise.all(folios.map(folio));
    assert.equal(contents.reduce((n, f) => n + f.bookings.length, 0), 1);
    assert.equal(contents.reduce((n, f) => n + f.charges.length, 0), 1);
    const adjacent = await createFolio();
    assert.match((await reserve(adjacent, ['4'], 72, 74)).id, /^\d+$/);
  });

  await t.test('simultaneous sales cannot oversell the last product unit', async () => {
    const folios = await Promise.all([createFolio(), createFolio()]);
    const bookings = await Promise.all(folios.map((f, i) => reserve(f, [String(i + 1)], 75, 77)));
    const results = await Promise.all(bookings.map(b => request('POST', hotel() + '/bookings/' + b.id + '/orders', { items: [{ productId: '3', quantity: 1 }] }, { role: 'INVENTORY' })));
    assert.deepEqual(results.map(r => r.status).sort(), [200, 422]);
    const details = await Promise.all(bookings.map(b => booking(b.id)));
    assert.equal(details.reduce((n, b) => n + b.orders.length, 0), 1);
    const f = await Promise.all(folios.map(folio));
    assert.equal(f.reduce((n, account) => n + account.charges.filter(c => c.kind === 'product').length, 0), 1);
  });

  await t.test('simultaneous refunds cannot exceed the remaining account credit', async () => {
    const f = await createFolio();
    const p = await command(hotel() + '/folios/' + f + '/payments', { amount: '10000.00', method: 'cash' }, { role: 'BILLING' });
    const path = hotel() + '/payments/' + p.id + '/refunds';
    const replies = await Promise.all([1, 2].map(() => request('POST', path, { amount: '6000.00', reason: 'Competing partial refund' }, { role: 'BILLING' })));
    assert.deepEqual(replies.map(r => r.status).sort(), [200, 422]);
    const account = await folio(f);
    assert.equal(account.refunds.length, 1);
    assert.equal(account.refunded_amount, '6000.00');
    assert.equal(account.balance_due, '-4000.00');
  });

  await t.test('catalog schemas, role boundaries, and literal SQL punctuation', async () => {
    const path = hotel() + '/catalog/service';
    await request('POST', path, { name: 'Invalid', unit_price: { value: '100.00' } }, { status: 400 });
    await request('POST', path, { name: 'Invalid', unit_price: '1.001' }, { status: 400 });
    await request('POST', path, { name: 'Invalid', unit_price: '1.00', hotel_id: '2' }, { status: 400 });
    await request('POST', path, { name: 'Forbidden', unit_price: '1.00' }, { role: 'FRONTDESK', status: 403 });
    const literalName = "Guest's transfer'); SELECT 1; -- " + randomUUID();
    const service = await command(path, { name: literalName, unit_price: '123.45' });
    await request('PATCH', path + '/' + service.id, {}, { status: 400 });
    await request('PATCH', path + '/' + service.id, { active: false }, { status: 200 });
    const list = await get(path + '?limit=100');
    const row = list.items.find(item => item.id === service.id);
    assert.ok(row);
    assert.equal(row.name, literalName);
    assert.equal(row.unit_price, '123.45');
    assert.equal(row.active, false);
  });

  await t.test('maintenance shares room exclusion and rejects wrong-hotel release', async () => {
    const block = await command(hotel() + '/maintenance', { kind: 'room', resourceId: '1', startsAt: day(85) + 'T00:00:00+05:30', endsAt: day(87) + 'T00:00:00+05:30', note: 'Integration maintenance' });
    const f = await createFolio();
    await request('POST', hotel() + '/reservations', { folioId: f, roomIds: ['1'], checkIn: day(85), checkOut: day(87) }, { status: 409 });
    await request('POST', '/hotels/2/maintenance/room/' + block.id + '/release', {}, { status: 404, key: null });
    await command(hotel() + '/maintenance/room/' + block.id + '/release', {}, { key: null });
    assert.match((await reserve(f, ['1'], 85, 87)).id, /^\d+$/);
  });

  await t.test('every catalog and report branch has a safe, scoped read contract', async () => {
    for (const kind of ['room_type','room','facility','service','accommodation_package','event_space','catering_package','inventory','product']) {
      const page = await get(hotel() + '/catalog/' + kind + '?limit=1&offset=0');
      assert.ok(Array.isArray(page.items)); assert.equal(page.limit,1); assert.equal(page.offset,0);
      assert.equal(typeof page.total,'number');
    }
    for (const kind of ['balances','low_stock','inventory_reconciliation','occupied_rooms','booked_room_nights','charges','upcoming_events','payment_reconciliation']) {
      const report = await get(hotel() + '/reports/' + kind);
      assert.ok(Array.isArray(report.items));
    }
    for (const path of ['/customers','/guests','/stock-movements','/folios']) {
      const page = await get(hotel()+path+'?limit=1&offset=0'); assert.ok(Array.isArray(page.items)); assert.equal(page.limit,1);
    }
    await get(hotel()+'/catalog/unknown','ADMIN',400);
    await get(hotel()+'/reports/unknown','ADMIN',400);
    const response = await request('GET',hotel()+'/dashboard',undefined,{status:200});
    assert.equal(response.headers.get('cache-control'),'no-store');
  });

  await t.test('calendar scopes, half-open dates, pagination and maintenance rediscovery', async () => {
    const query = '?startDate='+day(85)+'&endDate='+day(87)+'&purpose=maintenance';
    const page = await get(hotel()+'/calendar'+query);
    const block = page.items.find(x=>x.note==='Integration maintenance');
    assert.ok(block); assert.equal(block.state,'released'); assert.equal(block.kind,'room'); assert.equal(block.booking_id,null);
    assert.equal(typeof block.id,'string'); assert.equal(page.timezone,'Asia/Kolkata');
    assert.equal((await get(hotel()+'/calendar'+query+'&limit=1')).items.length,1);
    assert.equal((await get('/hotels/2/calendar'+query)).items.length,0);
    await get(hotel()+'/calendar'+query,'INVENTORY',403);
    await get('/hotels/2/calendar'+query,'FRONTDESK',403);
    await get(hotel()+'/calendar?startDate='+day(0)+'&endDate='+day(367),'ADMIN',400);
    await get(hotel()+'/calendar?startDate='+day(85)+'&endDate='+day(85),'ADMIN',400);
    const eventBlock = await command(hotel()+'/maintenance',{kind:'event',resourceId:'1',startsAt:day(90)+'T10:00:00+05:30',endsAt:day(90)+'T12:00:00+05:30',note:'Event maintenance'});
    const events = await get(hotel()+'/calendar?startDate='+day(90)+'&endDate='+day(91)+'&purpose=maintenance');
    assert.ok(events.items.some(x=>x.id===eventBlock.id && x.kind==='event' && x.state==='active'));
    assert.equal((await get(hotel()+'/calendar?startDate='+day(91)+'&endDate='+day(92)+'&purpose=maintenance')).total,0);
    await command(hotel()+'/maintenance/event/'+eventBlock.id+'/release',{}, {key:null});
  });

  await t.test('large supported amounts preserve exact cents in nested JSON', async () => {
    const f = await createFolio();
    const amount = '999999999999.99';
    await command(hotel() + '/folios/' + f + '/payments', { amount, method: 'cash' }, { role: 'BILLING' });
    const account = await folio(f);
    assert.equal(account.paid_amount, amount);
    assert.equal(account.payments[0].amount, amount);
    assert.equal(account.balance_due, '-' + amount);
  });

  await t.test('wrong credentials are rejected and logout revokes the existing session', async () => {
    // Fifth login attempt follows the four successful role logins; no throttle bypass.
    await request('POST', '/auth/login', { username: process.env.TEST_ADMIN_USERNAME, password: 'Wrong!Password-Never-Used-123' }, { role: null, key: null, status: 401 });
    await request('POST', '/auth/login', {username:'unknown_user',password:'Wrong!Password-Never-Used-123'}, {role:null,key:null,status:429});
    await command('/auth/logout', {}, { key: null });
    await get('/auth/me', 'ADMIN', 401);
    await get('/hotels', 'ADMIN', 401);
  });
});
