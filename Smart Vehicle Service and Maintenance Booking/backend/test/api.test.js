const { after, before, describe, it } = require('node:test');
const assert = require('node:assert/strict');
const { startApi, dayFromNow } = require('./helpers');

let api;
before(async () => { api = await startApi(); });
after(async () => { if (api) await api.stop(); });

const cart = (shop, extra = {}) => ({
  garage_id: shop.id,
  items: [{ product_id: shop.partId, quantity: 2 }],
  fulfilment: 'pickup',
  payment_method: 'cash',
  ...extra,
});
const order = (customer, body) => api.call('POST', '/orders', { token: customer.token, body });

describe('sign-in limit', () => {
  const login = (identifier, password) => api.call('POST', '/auth/login', { body: { identifier, password } });

  it('blocks an account after 5 failures, even with the right password', async () => {
    const [u, other] = [await api.user('customer'), await api.user('customer')];
    for (let i = 0; i < 5; i++) assert.equal((await login(u.email, 'wrong')).status, 401);
    const blocked = await login(u.email, api.password);
    assert.equal(blocked.status, 429);
    assert.match(blocked.body.message, /Try again in 15 minutes/);
    assert.ok(Number(blocked.headers.get('retry-after')) > 0);
    assert.equal((await login(other.email, api.password)).status, 200);
  });

  it('checks at most 5 passwords when many are sent at once', async () => {
    const u = await api.user('customer');
    const results = await Promise.all(Array.from({ length: 20 }, () => login(u.email, 'wrong')));
    assert.equal(results.filter((r) => r.status === 401).length, 5);
    assert.equal(results.filter((r) => r.status === 429).length, 15);
  });

  it('starts again after a successful sign-in', async () => {
    const u = await api.user('customer');
    for (let round = 0; round < 2; round++) {
      for (let i = 0; i < 4; i++) assert.equal((await login(u.email, 'wrong')).status, 401);
      assert.equal((await login(u.email, api.password)).status, 200);
    }
  });
});

describe('password reset', () => {
  const NEW = 'Brandnew99';
  const forgot = (identifier) => api.call('POST', '/auth/forgot-password', { body: { identifier } });
  const reset = (identifier, code, password = NEW) => api.call('POST', '/auth/reset-password', { body: { identifier, code, password } });
  const login = (identifier, password) => api.call('POST', '/auth/login', { body: { identifier, password } });
  const wrong = (code) => String((Number(code) + 1) % 1000000).padStart(6, '0');

  it('sets a new password once, signs in, and signs out other devices', async () => {
    const u = await api.user('customer');
    assert.equal((await forgot(u.email.toUpperCase())).status, 200);
    const code = await api.lastCode(u.email);
    const [stored] = (await api.db.query('SELECT * FROM email_codes WHERE user_id = ?', [u.id]))[0];
    assert.ok(!JSON.stringify(stored).includes(code), 'the code is not stored in plain text');

    const done = await reset(u.email, code);
    assert.equal(done.status, 200);
    assert.equal((await api.call('GET', '/auth/me', { token: done.body.token })).status, 200);
    assert.equal((await api.call('GET', '/auth/me', { token: u.token })).status, 401);
    assert.equal((await login(u.email, api.password)).status, 401);
    assert.equal((await login(u.email, NEW)).status, 200);
    assert.equal((await reset(u.email, code, 'Another123')).status, 400); // used up
  });

  it('works with the phone number and lifts the sign-in block', async () => {
    const u = await api.user('customer');
    const { phone } = await api.one('SELECT phone FROM users WHERE id = ?', [u.id]);
    for (let i = 0; i < 5; i++) await login(u.email, 'wrong');
    assert.equal((await login(u.email, api.password)).status, 429);
    await forgot(phone);
    assert.equal((await reset(phone, await api.lastCode(u.email))).status, 200);
    assert.equal((await login(u.email, NEW)).status, 200);
  });

  it('gives the same answer for unknown and deactivated accounts', async () => {
    const [u, off] = [await api.user('customer'), await api.user('customer')];
    await api.db.query('UPDATE users SET is_active = 0 WHERE id = ?', [off.id]);
    const answers = [await forgot(u.email), await forgot(off.email), await forgot('nobody@example.test')];
    for (const a of answers) {
      assert.equal(a.status, 200);
      assert.deepEqual(a.body, answers[0].body);
    }
    await api.lastCode(u.email);
    assert.equal(await api.one('SELECT 1 FROM email_codes WHERE user_id = ?', [off.id]), undefined);
    assert.deepEqual((await reset('nobody@example.test', '123456')).body, (await reset(off.email, '123456')).body);
  });

  it('refuses the right code after 5 wrong guesses, even sent at once', async () => {
    const u = await api.user('customer');
    await forgot(u.email);
    const code = await api.lastCode(u.email);
    const guesses = await Promise.all(Array.from({ length: 6 }, () => reset(u.email, wrong(code))));
    assert.ok(guesses.every((g) => g.status === 400));
    assert.equal((await reset(u.email, code)).status, 400);
    assert.equal((await login(u.email, api.password)).status, 200); // unchanged
  });

  it('refuses expired and replaced codes, and weak passwords', async () => {
    const u = await api.user('customer');
    await forgot(u.email);
    const first = await api.lastCode(u.email);
    await forgot(u.email);
    const second = await api.lastCode(u.email, { not: first });
    assert.equal((await reset(u.email, first)).status, 400);
    const weak = await reset(u.email, second, 'short');
    assert.equal(weak.status, 400);
    assert.ok(weak.body.errors.password);
    await api.db.query('UPDATE email_codes SET expires_at = NOW() - INTERVAL 1 SECOND WHERE user_id = ?', [u.id]);
    assert.equal((await reset(u.email, second)).status, 400);
  });

  it('sends at most 3 codes to an account in 15 minutes', async () => {
    const u = await api.user('customer');
    for (let i = 0; i < 3; i++) assert.equal((await forgot(u.email)).status, 200);
    const blocked = await forgot(u.email);
    assert.equal(blocked.status, 429);
    assert.match(blocked.body.message, /Try again in 15 minutes/);
  });
});

describe('email verification', () => {
  const send = (u, body = {}) => api.call('POST', '/auth/verify-email/send', { token: u.token, body });
  const verify = (u, code) => api.call('POST', '/auth/verify-email', { token: u.token, body: { code } });
  const me = async (u) => (await api.call('GET', '/auth/me', { token: u.token })).body.user;

  it('emails a code at sign-up, and the code verifies the account once', async () => {
    const email = 'new.person@example.test';
    const { status, body } = await api.call('POST', '/auth/register', {
      body: { full_name: 'New Person', email, phone: '01811112222', password: 'Test1234', role: 'customer' },
    });
    assert.equal(status, 201);
    assert.equal(body.user.email_verified, false);
    const code = await api.lastCode(email);
    assert.equal((await verify(body, 'abc')).status, 400);
    assert.equal((await verify(body, String((Number(code) + 1) % 1000000).padStart(6, '0'))).status, 400);
    assert.equal((await me(body)).email_verified, false);
    const done = await verify(body, code);
    assert.equal(done.status, 200);
    assert.equal(done.body.user.email_verified, true);
    assert.equal((await me(body)).email_verified, true);
  });

  it('must be done before ordering, booking, roadside help or opening a shop', async () => {
    const [c, owner] = [await api.user('customer', { verified: false }), await api.user('garage_owner', { verified: false })];
    const shop = await api.shop();
    const car = await api.vehicle(c);
    const garage = {
      name: 'My shop', business_phone: '01712345678', address: 'Road 1, Mirpur', area: 'Mirpur', latitude: 23.8, longitude: 90.36,
    };
    const actions = () => Promise.all([
      order(c, cart(shop)),
      api.call('POST', '/bookings', {
        token: c.token,
        body: { garage_id: shop.id, service_id: shop.serviceId, vehicle_id: car, date: dayFromNow(1), time: '11:00' },
      }),
      api.call('POST', '/roadside', { token: c.token, body: { problem: 'battery', latitude: 0, longitude: 0 } }),
      api.call('PUT', '/garages/mine', { token: owner.token, body: garage }),
    ]);
    for (const r of await actions()) {
      assert.equal(r.status, 403);
      assert.equal(r.body.code, 'email_not_verified');
    }
    assert.equal((await api.call('POST', '/garages/mine/branches', { token: owner.token, body: garage })).status, 403);
    // Looking around still works.
    assert.equal((await api.call('GET', '/products', { token: c.token })).status, 200);

    for (const u of [c, owner]) {
      await send(u);
      assert.equal((await verify(u, await api.lastCode(u.email))).status, 200);
    }
    // 409: no shop does roadside help at that spot, so it got past the check.
    assert.deepEqual((await actions()).map((r) => r.status), [201, 201, 409, 201]);
  });

  it('lets a mistyped address be corrected, and the old code stops working', async () => {
    const [u, other] = [await api.user('customer', { verified: false }), await api.user('customer')];
    await send(u);
    const old = await api.lastCode(u.email);
    assert.equal((await send(u, { email: 'not-an-email' })).status, 400);
    assert.equal((await send(u, { email: other.email })).status, 409);
    const changed = await send(u, { email: ' Right.One@example.test ' });
    assert.equal(changed.body.user.email, 'right.one@example.test');
    const code = await api.lastCode('right.one@example.test');
    if (old !== code) assert.equal((await verify(u, old)).status, 400);
    assert.equal((await verify(u, code)).status, 200);
    // Once verified, the address can't be changed this way.
    await send(u, { email: 'another@example.test' });
    assert.equal((await me(u)).email, 'right.one@example.test');
  });

  it('is also done by a password reset, and its codes are not interchangeable', async () => {
    const u = await api.user('customer', { verified: false });
    await send(u);
    const code = await api.lastCode(u.email);
    const reset = (c) => api.call('POST', '/auth/reset-password', { body: { identifier: u.email, code: c, password: 'Brandnew99' } });
    assert.equal((await reset(code)).status, 400);
    await api.call('POST', '/auth/forgot-password', { body: { identifier: u.email } });
    const done = await reset(await api.lastCode(u.email, { not: code }));
    assert.equal(done.status, 200);
    assert.equal(done.body.user.email_verified, true);
  });
});

describe('orders', () => {
  it('places a repeated checkout only once, one after another or together', async () => {
    const [c, shop] = [await api.user('customer'), await api.shop()];
    const body = cart(shop, { client_request_id: 'checkout-0001' });
    const together = await Promise.all([order(c, body), order(c, body), order(c, body)]);
    assert.deepEqual(together.map((r) => r.status).sort(), [200, 200, 201]);
    const later = await order(c, body);
    assert.equal(later.status, 200);
    assert.equal(new Set([...together, later].map((r) => r.body.order.id)).size, 1);
    assert.equal(await api.stock(shop.partId), 8);
  });

  it('keeps separate checkouts and other customers apart', async () => {
    const [c, other, shop] = [await api.user('customer'), await api.user('customer'), await api.shop()];
    assert.equal((await order(c, cart(shop, { client_request_id: 'checkout-0001' }))).status, 201);
    assert.equal((await order(c, cart(shop, { client_request_id: 'checkout-0002' }))).status, 201);
    assert.equal((await order(other, cart(shop, { client_request_id: 'checkout-0001' }))).status, 201);
    assert.equal((await order(c, cart(shop))).status, 201); // apps that send no id still work
    assert.equal(await api.stock(shop.partId), 2);
    assert.equal((await order(c, cart(shop, { client_request_id: 'x' }))).status, 400);
  });

  const makeOld = (id) => api.db.query('UPDATE orders SET created_at = NOW() - INTERVAL 31 MINUTE WHERE id = ?', [id]);
  const read = async (c, id) => (await api.call('GET', `/orders/${id}`, { token: c.token })).body.order;

  it('cancels an online order that is not paid in time and frees its stock', async () => {
    const [c, shop] = [await api.user('customer'), await api.shop()];
    const placed = (await order(c, cart(shop, { payment_method: 'online' }))).body.order;
    assert.ok(new Date(placed.payment.pay_by) > new Date());
    assert.equal((await read(c, placed.id)).status, 'placed');
    assert.equal(await api.stock(shop.partId), 8);

    await makeOld(placed.id);
    await Promise.all([read(c, placed.id), read(c, placed.id), read(c, placed.id)]);
    const closed = await read(c, placed.id);
    assert.equal(closed.status, 'cancelled');
    assert.equal(closed.cancelled_by, null);
    assert.equal(closed.cancel_reason, 'Not paid within 30 minutes');
    assert.equal(closed.payment.pay_by, null);
    assert.equal(await api.stock(shop.partId), 10); // put back once, not three times
    const pay = await api.call('POST', `/orders/${placed.id}/pay`, { token: c.token, body: { method: 'card' } });
    assert.equal(pay.status, 409);
  });

  it('leaves paid, cash and confirmed orders open', async () => {
    const [c, shop] = [await api.user('customer'), await api.shop()];
    const cash = (await order(c, cart(shop))).body.order;
    const paid = (await order(c, cart(shop, { payment_method: 'online' }))).body.order;
    const confirmed = (await order(c, cart(shop, { payment_method: 'online' }))).body.order;
    assert.equal((await api.call('POST', `/orders/${paid.id}/pay`, { token: c.token, body: { method: 'card' } })).status, 200);
    const ok = await api.call('POST', `/orders/${confirmed.id}/status`, { token: shop.owner.token, body: { status: 'confirmed' } });
    assert.equal(ok.status, 200);
    for (const o of [cash, paid, confirmed]) await makeOld(o.id);
    assert.equal((await read(c, cash.id)).status, 'placed');
    assert.equal((await read(c, paid.id)).status, 'placed');
    assert.equal((await read(c, confirmed.id)).status, 'confirmed');
  });
});

describe('bookings', () => {
  const book = (customer, shop, vehicleId, day) => api.call('POST', '/bookings', {
    token: customer.token,
    body: { garage_id: shop.id, service_id: shop.serviceId, vehicle_id: vehicleId, date: dayFromNow(day), time: '11:00' },
  });

  it('never books one car at two garages at the same moment', async () => {
    const [c, a, b] = [await api.user('customer'), await api.shop(), await api.shop()];
    const car = await api.vehicle(c);
    for (let day = 1; day <= 12; day++) {
      const results = await Promise.all([book(c, a, car, day), book(c, b, car, day)]);
      assert.deepEqual(results.map((r) => r.status).sort(), [201, 409], `day ${day}`);
    }
  });

  it('still books different cars at the same moment', async () => {
    const [c, a, b] = [await api.user('customer'), await api.shop(), await api.shop()];
    const cars = [await api.vehicle(c), await api.vehicle(c)];
    const results = await Promise.all([book(c, a, cars[0], 1), book(c, b, cars[1], 1)]);
    assert.deepEqual(results.map((r) => r.status), [201, 201]);
  });

  /** A booking whose quotation is approved, with 3 parts taken from stock. */
  async function jobWithParts() {
    const [c, shop] = [await api.user('customer'), await api.shop()];
    const { id } = (await book(c, shop, await api.vehicle(c), 1)).body.booking;
    await api.db.query("UPDATE bookings SET status = 'approved' WHERE id = ?", [id]);
    const send = (path, body) => api.call('POST', `/bookings/${id}${path}`, { token: shop.owner.token, body });
    assert.equal((await send('/parts', { part_id: shop.partId, quantity: 3 })).status, 200);
    assert.equal(await api.stock(shop.partId), 7);
    return { id, shop, send };
  }

  it('puts parts back when a job is cancelled before the repair starts', async () => {
    const { shop, send } = await jobWithParts();
    const cancelled = await send('/status', { status: 'cancelled', note: 'Customer changed their mind' });
    assert.equal(cancelled.status, 200);
    assert.deepEqual(cancelled.body.booking.parts_used, []);
    assert.equal(await api.stock(shop.partId), 10);
  });

  it('lets the garage return unfitted parts when a started repair is cancelled', async () => {
    const { id, shop, send } = await jobWithParts();
    assert.equal((await send('/status', { status: 'in_progress' })).status, 200);
    // Paused for extra work the customer has to approve.
    await api.db.query("UPDATE bookings SET status = 'quotation_pending' WHERE id = ?", [id]);
    const cancelled = await send('/status', { status: 'cancelled', note: 'Stopped' });
    assert.equal(await api.stock(shop.partId), 7); // some may be fitted: not returned by itself
    assert.equal(cancelled.body.booking.can_return_parts, true);
    assert.equal(cancelled.body.booking.can_use_parts, false);
    assert.equal((await send('/parts/return', { part_id: shop.partId, quantity: 2 })).status, 200);
    assert.equal((await send('/parts/return', { part_id: shop.partId, quantity: 2 })).status, 409);
    assert.equal((await send('/parts', { part_id: shop.partId, quantity: 1 })).status, 409);
    assert.equal(await api.stock(shop.partId), 9);
  });
});

describe('deactivated shop owner', () => {
  it('takes the shop offline until the account is active again', async () => {
    const [c, admin, shop] = [await api.user('customer'), await api.user('admin'), await api.shop()];
    const car = await api.vehicle(c);
    await api.db.query(
      'UPDATE garages SET latitude = 23.75, longitude = 90.39, offers_roadside = 1, roadside_radius_km = 5 WHERE id = ?',
      [shop.id],
    );
    const get = (path) => api.call('GET', path, { token: c.token });
    const chat = (await api.call('POST', '/chats', { token: c.token, body: { garage_id: shop.id, body: 'Hello' } })).body;
    const seen = async () => ({
      details: (await get(`/garages/${shop.id}`)).status,
      reviews: (await get(`/garages/${shop.id}/reviews`)).status,
      listed: (await get('/garages')).body.garages.some((g) => g.id === shop.id),
      product: (await get(`/products/${shop.partId}`)).status,
      inShop: (await get('/products')).body.products.some((p) => p.id === shop.partId),
      roadside: (await get('/roadside/nearby?lat=23.75&lng=90.39')).body.shops.some((s) => s.id === shop.id),
      message: (await api.call('POST', `/chats/${chat.conversation.id}/messages`, { token: c.token, body: { body: 'Hi' } })).status,
      order: (await order(c, cart(shop))).status,
    });
    const setActive = (isActive) => api.call('POST', `/admin/users/${shop.owner.id}/active`, {
      token: admin.token, body: { is_active: isActive, note: 'Test' },
    });
    const open = {
      details: 200, reviews: 200, listed: true, product: 200, inShop: true, roadside: true, message: 201, order: 201,
    };

    assert.deepEqual(await seen(), open);
    assert.equal((await setActive(false)).status, 200);
    assert.deepEqual(await seen(), {
      details: 404, reviews: 404, listed: false, product: 404, inShop: false, roadside: false, message: 409, order: 404,
    });
    const booking = await api.call('POST', '/bookings', {
      token: c.token,
      body: { garage_id: shop.id, service_id: shop.serviceId, vehicle_id: car, date: dayFromNow(1), time: '11:00' },
    });
    assert.equal(booking.status, 404);
    assert.equal((await setActive(true)).status, 200);
    assert.deepEqual(await seen(), open);
  });
});
