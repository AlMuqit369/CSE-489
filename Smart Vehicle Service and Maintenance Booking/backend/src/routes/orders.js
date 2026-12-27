const crypto = require('crypto');
const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole, requireVerifiedEmail } = require('../middleware/auth');
const { normalisePhone } = require('../validation');
const { moveStock } = require('../inventoryData');
const { GARAGE_OPEN } = require('../garageData');
const { PRODUCT_VISIBLE, discountPercent } = require('../productData');

// Shop orders. A customer orders listed products from one shop (a cart with
// several shops is checked out shop by shop), for pickup or home delivery, and
// pays cash (the shop marks it received) or online through the SANDBOX gateway
// (test mode: no card or account details, no real money).
//
//   placed -> confirmed -> ready (pickup) | out_for_delivery (delivery) -> completed
//   placed | confirmed | ready | out_for_delivery -> cancelled
//
// Stock is taken from the shop's inventory when the order is placed (so two
// customers cannot buy the last item) and put back if it is cancelled. An
// order can only be completed once it is paid.
//
// An online order that is not paid within PAY_MINUTES is cancelled, so it does
// not hold the shop's stock. Once the shop has confirmed it, the shop decides.
const router = express.Router();
router.use(requireAuth, requireRole('customer', 'garage_owner'));
router.use(async (req, res, next) => {
  await expireUnpaid();
  next();
});

const PAY_MINUTES = Number(process.env.ORDER_PAY_MINUTES) || 30;
const REQUEST_ID_RE = /^[\w-]{8,64}$/;

const MAX_ITEMS = 20;
const MAX_QUANTITY = 99;
const ACTIVE = ['placed', 'confirmed', 'ready', 'out_for_delivery'];
const PAY_METHODS = ['card', 'mobile_banking'];

const num = (v) => (v == null ? null : Number(v));
const round2 = (n) => Math.round(n * 100) / 100;
const bdt = (n) => `৳${Number(n).toLocaleString('en-US', { maximumFractionDigits: 2 })}`;
const isCustomer = (auth) => auth.role === 'customer';

const STATUS_NOTE = {
  placed: 'Order placed',
  confirmed: 'The shop confirmed the order',
  ready: 'Ready for pickup',
  out_for_delivery: 'Out for delivery',
  completed: 'Completed',
  cancelled: 'Cancelled',
};

/** Distance in km between two { lat, lng } points (haversine). */
function distanceKm(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const h = Math.sin(rad(b.lat - a.lat) / 2) ** 2
    + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lng - a.lng) / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(h));
}

/** WHERE part limiting orders to the signed-in user's: [sql, params]. */
function scope(auth) {
  return isCustomer(auth)
    ? ['o.customer_user_id = ?', [auth.userId]]
    : ['o.garage_id IN (SELECT id FROM garages WHERE owner_user_id = ?)', [auth.userId]];
}

const ORDER_SELECT = `
  SELECT o.*, g.name AS garage_name, g.area AS garage_area, g.address AS garage_address,
         g.business_phone AS garage_phone, g.whatsapp_number AS garage_whatsapp,
         g.latitude AS garage_latitude, g.longitude AS garage_longitude,
         u.full_name AS customer_name,
         (SELECT COUNT(*) FROM order_items i WHERE i.order_id = o.id) AS item_count,
         (SELECT SUM(i.quantity) FROM order_items i WHERE i.order_id = o.id) AS unit_count,
         (SELECT i.name FROM order_items i WHERE i.order_id = o.id ORDER BY i.id LIMIT 1) AS first_item
    FROM orders o
    JOIN garages g ON g.id = o.garage_id
    JOIN users u ON u.id = o.customer_user_id`;

/** What the customer or the shop can do with the order now. */
function actionsFor(row, auth) {
  const s = row.status;
  const paid = row.payment_status === 'paid';
  if (isCustomer(auth)) {
    return {
      can_pay: row.payment_method === 'online_sandbox' && row.payment_status === 'unpaid' && ACTIVE.includes(s),
      can_cancel: s === 'placed',
    };
  }
  const next = { placed: 'confirmed', confirmed: row.fulfilment === 'pickup' ? 'ready' : 'out_for_delivery' }[s];
  const finishing = s === 'ready' || s === 'out_for_delivery';
  return {
    next_status: next || (finishing ? 'completed' : null),
    can_complete: finishing && paid,
    can_mark_cash: row.payment_method === 'cash' && row.payment_status === 'unpaid' && ACTIVE.includes(s) && s !== 'placed',
    can_cancel: ACTIVE.includes(s),
  };
}

const isAwaitingPayment = (row) => row.status === 'placed'
  && row.payment_method === 'online_sandbox' && row.payment_status === 'unpaid';

function toOrder(row, auth, items = null, history = null) {
  const order = {
    id: row.id,
    order_code: row.order_code,
    status: row.status,
    fulfilment: row.fulfilment,
    delivery_address: row.delivery_address,
    delivery_latitude: num(row.delivery_latitude),
    delivery_longitude: num(row.delivery_longitude),
    contact_phone: row.contact_phone,
    customer_note: row.customer_note,
    items_total: num(row.items_total),
    delivery_fee: num(row.delivery_fee),
    total_amount: num(row.total_amount),
    payment: {
      method: row.payment_method,
      status: row.payment_status,
      paid_via: row.paid_via,
      reference: row.payment_reference,
      paid_at: row.paid_at,
      // When an unpaid online order closes by itself.
      pay_by: isAwaitingPayment(row) ? new Date(new Date(row.created_at).getTime() + PAY_MINUTES * 60000) : null,
    },
    cancel_reason: row.cancel_reason,
    cancelled_by: row.cancelled_by,
    item_count: Number(row.item_count || 0),
    unit_count: Number(row.unit_count || 0),
    first_item: row.first_item,
    garage: {
      id: row.garage_id,
      name: row.garage_name,
      area: row.garage_area,
      address: row.garage_address,
      business_phone: row.garage_phone,
      whatsapp_number: row.garage_whatsapp,
      latitude: num(row.garage_latitude),
      longitude: num(row.garage_longitude),
    },
    // contact_phone (above) is the number the customer gave for this order.
    customer: { id: row.customer_user_id, name: row.customer_name },
    created_at: row.created_at,
    updated_at: row.updated_at,
    completed_at: row.completed_at,
    actions: actionsFor(row, auth),
  };
  if (items) {
    order.items = items.map((i) => ({
      id: i.id,
      product_id: i.part_id,
      name: i.name,
      unit: i.unit,
      unit_price: num(i.unit_price),
      original_price: num(i.original_price),
      discount_percent: discountPercent(num(i.original_price), num(i.unit_price) < num(i.original_price) ? num(i.unit_price) : null),
      quantity: i.quantity,
      line_total: num(i.line_total),
    }));
  }
  if (history) {
    order.history = history.map((h) => ({
      status: h.status,
      note: h.note,
      by: h.by_name,
      created_at: h.created_at,
    }));
  }
  return order;
}

async function loadOrder(conn, id, auth, { lock = false } = {}) {
  const [where, params] = scope(auth);
  const [rows] = await conn.query(`${ORDER_SELECT} WHERE o.id = ? AND ${where} ${lock ? 'FOR UPDATE' : ''}`, [id, ...params]);
  return rows[0];
}

async function fullOrder(conn, id, auth) {
  const row = await loadOrder(conn, id, auth);
  if (!row) return null;
  const [[items], [history]] = await Promise.all([
    conn.query('SELECT * FROM order_items WHERE order_id = ? ORDER BY id', [id]),
    conn.query(
      `SELECT h.*, u.full_name AS by_name FROM order_status_history h
         LEFT JOIN users u ON u.id = h.changed_by_user_id
        WHERE h.order_id = ? ORDER BY h.id`,
      [id],
    ),
  ]);
  return toOrder(row, auth, items, history);
}

const addHistory = (conn, orderId, status, note, userId) => conn.query(
  'INSERT INTO order_status_history (order_id, status, note, changed_by_user_id) VALUES (?, ?, ?, ?)',
  [orderId, status, note, userId],
);

/**
 * Runs fn(conn) in a transaction. fn returns [status, body, keep]: an error
 * status rolls back unless keep is true (a declined payment is still noted).
 */
async function inTransaction(res, fn) {
  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const [status, body, keep] = await fn(conn);
    if (status >= 400 && !keep) await conn.rollback();
    else await conn.commit();
    return res.status(status).json(body);
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

/** Checks the checkout form. Products and the shop are checked in the transaction. */
function validateCheckout(body, user) {
  const errors = {};
  const garageId = Number(body.garage_id);
  if (!Number.isInteger(garageId) || garageId <= 0) errors.garage_id = 'Choose a shop.';

  const list = Array.isArray(body.items) ? body.items : [];
  const items = [];
  const seen = new Set();
  if (!list.length) errors.items = 'Your cart is empty.';
  else if (list.length > MAX_ITEMS) errors.items = `Up to ${MAX_ITEMS} different products in one order.`;
  list.forEach((item, i) => {
    const productId = Number(item && item.product_id);
    const quantity = Number(item && item.quantity);
    if (!Number.isInteger(productId) || productId <= 0) errors[`items.${i}`] = 'Unknown product.';
    else if (seen.has(productId)) errors[`items.${i}`] = 'Listed twice.';
    else if (!Number.isInteger(quantity) || quantity < 1 || quantity > MAX_QUANTITY) {
      errors[`items.${i}`] = `Quantity must be 1 to ${MAX_QUANTITY}.`;
    }
    seen.add(productId);
    items.push({ productId, quantity });
  });

  const fulfilment = body.fulfilment;
  if (!['pickup', 'delivery'].includes(fulfilment)) errors.fulfilment = 'Choose pickup or delivery.';
  const address = String(body.delivery_address || '').trim();
  const hasLat = body.delivery_latitude != null && body.delivery_latitude !== '';
  const lat = hasLat ? Number(body.delivery_latitude) : null;
  const lng = hasLat ? Number(body.delivery_longitude) : null;
  if (fulfilment === 'delivery') {
    if (address.length < 5) errors.delivery_address = 'Enter the delivery address.';
    else if (address.length > 255) errors.delivery_address = 'Address is too long.';
    if (hasLat && !(Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) {
      errors.delivery_location = 'That location is not valid. Pick it on the map again.';
    }
  }

  const phone = normalisePhone(body.contact_phone || user.phone);
  if (!/^01[3-9]\d{8}$/.test(phone)) errors.contact_phone = 'Enter an 11-digit mobile number, e.g. 01712345678.';

  const payment = body.payment_method;
  if (!['cash', 'online'].includes(payment)) errors.payment_method = 'Choose cash or online payment.';

  const note = String(body.note || '').trim();
  if (note.length > 500) errors.note = 'Keep the note under 500 characters.';

  const requestId = body.client_request_id == null ? null : String(body.client_request_id);
  if (requestId !== null && !REQUEST_ID_RE.test(requestId)) errors.client_request_id = 'Not a valid request id.';

  return {
    errors,
    value: {
      garageId,
      items,
      fulfilment,
      address: fulfilment === 'delivery' ? address : null,
      location: fulfilment === 'delivery' && hasLat ? { lat, lng } : null,
      phone,
      payment: payment === 'online' ? 'online_sandbox' : 'cash',
      note: note || null,
      requestId,
    },
  };
}

// ---------------------------------------------------------------------------

// GET /api/orders?status=active|completed|cancelled  -> { orders, counts: { new, active } }
// Customers: their orders. Shop owners: orders for all their branches.
router.get('/', async (req, res) => {
  const db = getPool();
  const [where, params] = scope(req.auth);
  const filter = {
    active: `AND o.status IN ('placed','confirmed','ready','out_for_delivery')`,
    completed: `AND o.status = 'completed'`,
    cancelled: `AND o.status = 'cancelled'`,
  }[req.query.status] || '';
  const [rows] = await db.query(`${ORDER_SELECT} WHERE ${where} ${filter} ORDER BY o.created_at DESC, o.id DESC LIMIT 200`, params);
  const [[counts]] = await db.query(
    `SELECT COALESCE(SUM(o.status = 'placed'), 0) AS fresh,
            COALESCE(SUM(o.status IN ('placed','confirmed','ready','out_for_delivery')), 0) AS active
       FROM orders o WHERE ${where}`,
    params,
  );
  res.json({
    orders: rows.map((r) => toOrder(r, req.auth)),
    counts: { new: Number(counts.fresh), active: Number(counts.active) },
  });
});

// GET /api/orders/:id  -> { order } with items and history (the receipt)
router.get('/:id', async (req, res) => {
  const order = await fullOrder(getPool(), Number(req.params.id), req.auth);
  if (!order) return res.status(404).json({ message: 'Order not found.' });
  return res.json({ order });
});

// POST /api/orders   (customer)
// body: { garage_id, items: [{ product_id, quantity }], fulfilment: pickup|delivery,
//         delivery_address, delivery_latitude, delivery_longitude, contact_phone,
//         payment_method: cash|online, note, client_request_id }
// client_request_id (optional) is made by the app for each checkout. Sending the
// same one again (after a timeout, or a double tap) returns the first order.
router.post('/', requireVerifiedEmail, async (req, res) => {
  if (!isCustomer(req.auth)) return res.status(403).json({ message: 'Only customers can place orders.' });
  const db = getPool();
  const [[user]] = await db.query('SELECT phone FROM users WHERE id = ?', [req.auth.userId]);
  const { errors, value } = validateCheckout(req.body || {}, user);
  if (Object.keys(errors).length) return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });

  return inTransaction(res, async (conn) => {
    const [garages] = await conn.query(`SELECT g.*, ${GARAGE_OPEN} AS is_open FROM garages g WHERE g.id = ? FOR UPDATE`, [value.garageId]);
    const garage = garages[0];
    // The lock above makes a repeat wait for the first request to finish.
    if (value.requestId) {
      const [same] = await conn.query(
        'SELECT id, garage_id FROM orders WHERE customer_user_id = ? AND client_request_id = ?',
        [req.auth.userId, value.requestId],
      );
      if (same.length && same[0].garage_id !== value.garageId) {
        return [409, { message: 'This checkout was already used for another shop.' }];
      }
      if (same.length) return [200, { order: await fullOrder(conn, same[0].id, req.auth) }];
    }
    if (!garage || !garage.is_open) return [404, { message: 'Shop not found.' }];

    let deliveryFee = 0;
    if (value.fulfilment === 'delivery') {
      if (!garage.offers_delivery) {
        return [400, { message: 'This shop does not deliver. Choose pickup.', errors: { fulfilment: 'This shop does not deliver.' } }];
      }
      deliveryFee = Number(garage.delivery_fee);
      const radius = num(garage.delivery_radius_km);
      if (radius != null && garage.latitude != null) {
        if (!value.location) {
          return [400, { message: 'Pick the delivery location on the map.', errors: { delivery_location: 'Pick the delivery location on the map.' } }];
        }
        const km = distanceKm(value.location, { lat: Number(garage.latitude), lng: Number(garage.longitude) });
        if (km > radius) {
          const msg = `This shop delivers up to ${radius} km away; this address is ${Math.round(km * 10) / 10} km away.`;
          return [400, { message: msg, errors: { delivery_location: msg } }];
        }
      }
    }

    // Lock the products in id order so two orders cannot deadlock.
    const ids = value.items.map((i) => i.productId);
    const [products] = await conn.query(
      `SELECT p.* FROM inventory_parts p JOIN garages g ON g.id = p.garage_id
        WHERE p.id IN (?) AND p.garage_id = ? AND ${PRODUCT_VISIBLE}
        ORDER BY p.id FOR UPDATE`,
      [ids, garage.id],
    );
    const byId = new Map(products.map((p) => [p.id, p]));
    const itemErrors = {};
    const lines = value.items.map((item, i) => {
      const p = byId.get(item.productId);
      if (!p) {
        itemErrors[`items.${i}`] = 'This product is no longer sold by this shop.';
        return null;
      }
      const onHand = Number(p.quantity_on_hand);
      if (item.quantity > onHand) {
        itemErrors[`items.${i}`] = onHand > 0 ? `Only ${onHand} ${p.unit} left of ${p.name}.` : `${p.name} is out of stock.`;
      }
      const price = Number(p.selling_price);
      const unitPrice = p.sale_price != null && Number(p.sale_price) < price ? Number(p.sale_price) : price;
      return { part: p, quantity: item.quantity, unitPrice, originalPrice: price, lineTotal: round2(unitPrice * item.quantity) };
    });
    if (Object.keys(itemErrors).length) {
      return [409, { message: 'Some items in your cart changed. Check them and try again.', errors: itemErrors }];
    }

    const itemsTotal = round2(lines.reduce((sum, l) => sum + l.lineTotal, 0));
    const total = round2(itemsTotal + deliveryFee);
    const [created] = await conn.query(
      `INSERT INTO orders (order_code, customer_user_id, garage_id, fulfilment, delivery_address, delivery_latitude,
                           delivery_longitude, contact_phone, customer_note, items_total, delivery_fee, total_amount,
                           payment_method, client_request_id)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        `TMP-${crypto.randomBytes(8).toString('hex')}`, req.auth.userId, garage.id, value.fulfilment, value.address,
        value.location ? value.location.lat : null, value.location ? value.location.lng : null,
        value.phone, value.note, itemsTotal, deliveryFee, total, value.payment, value.requestId,
      ],
    );
    const orderId = created.insertId;
    const code = `ORD-${new Date().getFullYear()}-${String(orderId).padStart(5, '0')}`;
    await conn.query('UPDATE orders SET order_code = ? WHERE id = ?', [code, orderId]);
    await conn.query(
      'INSERT INTO order_items (order_id, part_id, name, unit, unit_price, original_price, quantity, line_total) VALUES ?',
      [lines.map((l) => [orderId, l.part.id, l.part.name, l.part.unit, l.unitPrice, l.originalPrice, l.quantity, l.lineTotal])],
    );
    for (const l of lines) {
      const moved = await moveStock(conn, {
        garageId: garage.id,
        partId: l.part.id,
        type: 'stock_out',
        change: -l.quantity,
        note: `Sold in order ${code}`,
        orderId,
        userId: req.auth.userId,
      });
      if (moved.error) return moved.error;
    }
    const how = value.payment === 'cash' ? 'cash' : 'online (sandbox)';
    await addHistory(conn, orderId, 'placed', `${bdt(total)}, ${value.fulfilment === 'pickup' ? 'pickup' : 'home delivery'}, ${how}`, req.auth.userId);
    return [201, { order: await fullOrder(conn, orderId, req.auth) }];
  });
});

/** Puts the order's stock back and refunds an online payment (sandbox). auth is null when it closes by itself. */
async function cancelOrder(conn, row, auth, reason) {
  const [items] = await conn.query('SELECT * FROM order_items WHERE order_id = ? AND part_id IS NOT NULL ORDER BY part_id', [row.id]);
  for (const item of items) {
    // Archived parts are not sold any more, so their stock is left alone.
    const [parts] = await conn.query('SELECT is_active FROM inventory_parts WHERE id = ?', [item.part_id]);
    if (!parts.length) continue;
    if (parts[0].is_active) {
      await moveStock(conn, {
        garageId: row.garage_id,
        partId: item.part_id,
        type: 'stock_in',
        change: item.quantity,
        note: `Order ${row.order_code} cancelled`,
        orderId: row.id,
        userId: auth && auth.userId,
      });
    }
  }
  const refund = row.payment_status === 'paid';
  const by = auth ? (isCustomer(auth) ? 'customer' : 'shop') : null;
  await conn.query(
    `UPDATE orders SET status = 'cancelled', cancel_reason = ?, cancelled_by = ?
       ${refund ? ", payment_status = 'refunded'" : ''} WHERE id = ?`,
    [reason, by, row.id],
  );
  const who = by ? `by the ${by}` : 'automatically';
  const note = `Cancelled ${who}${reason ? `: ${reason}` : ''}${refund ? `. ${bdt(row.total_amount)} refunded (sandbox)` : ''}`;
  await addHistory(conn, row.id, 'cancelled', note, auth && auth.userId);
}

/** Cancels online orders that were not paid in time and puts their stock back. */
async function expireUnpaid() {
  const [stale] = await getPool().query(
    `SELECT id FROM orders WHERE status = 'placed' AND payment_method = 'online_sandbox' AND payment_status = 'unpaid'
        AND created_at <= NOW() - INTERVAL ? MINUTE ORDER BY id LIMIT 100`,
    [PAY_MINUTES],
  );
  for (const { id } of stale) {
    const conn = await getPool().getConnection();
    try {
      await conn.beginTransaction();
      // Read again under a lock: it may have just been paid, confirmed or cancelled.
      const [[row]] = await conn.query('SELECT * FROM orders WHERE id = ? FOR UPDATE', [id]);
      if (row && isAwaitingPayment(row)) {
        await cancelOrder(conn, row, null, `Not paid within ${PAY_MINUTES} minutes`);
      }
      await conn.commit();
    } catch (err) {
      // Tried again next time; it must not break the request that ran this.
      await conn.rollback();
      console.error(`Could not close unpaid order ${id}:`, err);
    } finally {
      conn.release();
    }
  }
}

// POST /api/orders/:id/status   body: { status, reason }
// Shop: confirmed, ready (pickup), out_for_delivery (delivery), completed (once
// paid), cancelled (with a reason). Customer: cancelled while still "placed".
router.post('/:id/status', async (req, res) => {
  const target = String((req.body || {}).status || '');
  const reason = String((req.body || {}).reason || '').trim().slice(0, 500);
  return inTransaction(res, async (conn) => {
    const row = await loadOrder(conn, Number(req.params.id), req.auth, { lock: true });
    if (!row) return [404, { message: 'Order not found.' }];
    const actions = actionsFor(row, req.auth);

    if (target === 'cancelled') {
      if (!actions.can_cancel) {
        return [409, {
          message: isCustomer(req.auth)
            ? 'The shop has already confirmed this order. Message the shop to cancel it.'
            : 'This order can no longer be cancelled.',
        }];
      }
      if (!isCustomer(req.auth) && !reason) {
        return [400, { message: 'Tell the customer why.', errors: { reason: 'Give a reason.' } }];
      }
      await cancelOrder(conn, row, req.auth, reason || null);
    } else {
      if (isCustomer(req.auth)) return [403, { message: 'Only the shop can update the order.' }];
      if (target !== actions.next_status) {
        return [409, { message: `This order is ${row.status.replaceAll('_', ' ')}; it cannot be marked ${target.replaceAll('_', ' ') || 'that'}.` }];
      }
      if (target === 'completed' && !actions.can_complete) {
        return [409, {
          message: row.payment_method === 'cash'
            ? 'Mark the cash as received first.'
            : 'The customer has not paid online yet.',
        }];
      }
      await conn.query(
        `UPDATE orders SET status = ? ${target === 'completed' ? ', completed_at = NOW()' : ''} WHERE id = ?`,
        [target, row.id],
      );
      const done = target === 'completed' ? (row.fulfilment === 'pickup' ? 'Picked up by the customer' : 'Delivered') : STATUS_NOTE[target];
      await addHistory(conn, row.id, target, reason ? `${done}: ${reason}` : done, req.auth.userId);
    }
    return [200, { order: await fullOrder(conn, row.id, req.auth) }];
  });
});

// POST /api/orders/:id/cash-received   (shop, cash orders once confirmed)
router.post('/:id/cash-received', async (req, res) => {
  if (isCustomer(req.auth)) return res.status(403).json({ message: 'Only the shop can record cash.' });
  return inTransaction(res, async (conn) => {
    const row = await loadOrder(conn, Number(req.params.id), req.auth, { lock: true });
    if (!row) return [404, { message: 'Order not found.' }];
    if (!actionsFor(row, req.auth).can_mark_cash) {
      return [409, {
        message: row.payment_status === 'paid' ? 'This order is already paid.' : 'Confirm the order before recording cash.',
      }];
    }
    await conn.query("UPDATE orders SET payment_status = 'paid', paid_at = NOW() WHERE id = ?", [row.id]);
    await addHistory(conn, row.id, row.status, `${bdt(row.total_amount)} received in cash`, req.auth.userId);
    return [200, { order: await fullOrder(conn, row.id, req.auth) }];
  });
});

// POST /api/orders/:id/pay   (customer, SANDBOX gateway)
// body: { method: card|mobile_banking, simulate: success|failure }
// Test mode only: nothing is collected and no money moves. A decline leaves
// the order unpaid so the customer can try again.
router.post('/:id/pay', async (req, res) => {
  if (!isCustomer(req.auth)) return res.status(403).json({ message: 'Only the customer can pay online.' });
  const method = String((req.body || {}).method || '');
  if (!PAY_METHODS.includes(method)) {
    return res.status(400).json({ message: 'Choose card or mobile banking.', errors: { method: 'Choose card or mobile banking.' } });
  }
  const fail = (req.body || {}).simulate === 'failure';
  return inTransaction(res, async (conn) => {
    const row = await loadOrder(conn, Number(req.params.id), req.auth, { lock: true });
    if (!row) return [404, { message: 'Order not found.' }];
    if (!actionsFor(row, req.auth).can_pay) {
      return [409, {
        message: row.payment_status === 'paid' ? 'This order is already paid.'
          : row.status === 'cancelled' ? 'This order was cancelled.'
            : 'This order is paid in cash.',
      }];
    }
    if (fail) {
      await addHistory(conn, row.id, row.status, 'Online payment declined by the sandbox gateway', req.auth.userId);
      return [402, { message: 'The payment was declined (sandbox). Nothing was charged; try again.', order: await fullOrder(conn, row.id, req.auth) }, true];
    }
    const reference = `SBX-${crypto.randomBytes(5).toString('hex').toUpperCase()}`;
    await conn.query(
      "UPDATE orders SET payment_status = 'paid', paid_via = ?, payment_reference = ?, paid_at = NOW() WHERE id = ?",
      [method, reference, row.id],
    );
    const via = method === 'card' ? 'card' : 'mobile banking';
    await addHistory(conn, row.id, row.status, `${bdt(row.total_amount)} paid online by ${via} (sandbox, ${reference})`, req.auth.userId);
    return [200, { order: await fullOrder(conn, row.id, req.auth) }];
  });
});

module.exports = router;
module.exports.expireUnpaid = expireUnpaid;
