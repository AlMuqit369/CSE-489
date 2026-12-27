const crypto = require('crypto');
const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole, requireVerifiedEmail } = require('../middleware/auth');
const { normalisePhone } = require('../validation');
const { point, DISTANCE_SQL, GARAGE_OPEN } = require('../garageData');

// Roadside help. A customer whose car cannot reach a shop shares their
// location and the problem; every verified shop that offers roadside help
// within its range sees it, and the first to accept goes out:
//
//   open -> accepted -> on_the_way -> arrived -> completed
//   open | accepted | on_the_way -> cancelled (customer)
//   accepted | on_the_way -> open again (the shop drops it, with a reason)
//   open for ROADSIDE_EXPIRE_MINUTES (default 30) with no shop -> closed
//
// The customer's phone is shown to a shop only once it has accepted.
// Payment after the work: cash (the shop marks it) or online (SANDBOX).
const router = express.Router();
router.use(requireAuth, requireRole('customer', 'garage_owner'));

// An open request no shop accepts in time is closed, so the customer is not
// left waiting (and can ask again or call a garage). The clock starts when
// the request is sent, or again when a shop drops it.
const EXPIRE_MINUTES = Number(process.env.ROADSIDE_EXPIRE_MINUTES) || 30;
const EXPIRED_REASON = 'No shop accepted in time';

/** Closes open requests that have waited too long. */
async function expireStale(db) {
  const [stale] = await db.query(
    "SELECT id FROM roadside_requests WHERE status = 'open' AND updated_at < NOW() - INTERVAL ? MINUTE",
    [EXPIRE_MINUTES],
  );
  if (!stale.length) return;
  const ids = stale.map((r) => r.id);
  const [result] = await db.query(
    "UPDATE roadside_requests SET status = 'cancelled', cancel_reason = ? WHERE id IN (?) AND status = 'open'",
    [EXPIRED_REASON, ids],
  );
  if (!result.affectedRows) return;
  await db.query(
    `INSERT INTO roadside_history (request_id, status, note)
     SELECT r.id, 'cancelled', ? FROM roadside_requests r
      WHERE r.id IN (?) AND r.cancel_reason = ? AND r.status = 'cancelled'
        AND NOT EXISTS (SELECT 1 FROM roadside_history h WHERE h.request_id = r.id AND h.status = 'cancelled')`,
    [`No shop accepted within ${EXPIRE_MINUTES} minutes, so the request was closed. You can ask again.`, ids, EXPIRED_REASON],
  );
}
router.use(async (req, res, next) => {
  await expireStale(getPool());
  next();
});

const PROBLEMS = ['flat_tyre', 'battery', 'wont_start', 'fuel', 'overheating', 'locked_out', 'accident', 'other'];
const PROBLEM_LABEL = {
  flat_tyre: 'Flat tyre', battery: 'Battery dead', wont_start: "Won't start", fuel: 'Out of fuel',
  overheating: 'Overheating', locked_out: 'Locked out', accident: 'Accident / towing', other: 'Other problem',
};
const ACTIVE = ['open', 'accepted', 'on_the_way', 'arrived'];
const SHOP_NEXT = { accepted: 'on_the_way', on_the_way: 'arrived', arrived: 'completed' };
const STATUS_NOTE = { on_the_way: 'The shop is on the way', arrived: 'The shop has arrived' };

const num = (v) => (v == null ? null : Number(v));
const round1 = (n) => Math.round(n * 10) / 10;
const bdt = (n) => `৳${Number(n).toLocaleString('en-US', { maximumFractionDigits: 2 })}`;
const isCustomer = (auth) => auth.role === 'customer';

function distanceKm(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const h = Math.sin(rad(b.lat - a.lat) / 2) ** 2
    + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lng - a.lng) / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(h));
}

const REQUEST_SELECT = `
  SELECT r.*, u.full_name AS customer_name,
         v.make AS v_make, v.model AS v_model, v.registration_number AS v_reg,
         g.name AS g_name, g.area AS g_area, g.business_phone AS g_phone, g.whatsapp_number AS g_whatsapp,
         g.latitude AS g_latitude, g.longitude AS g_longitude, g.owner_user_id AS g_owner
    FROM roadside_requests r
    JOIN users u ON u.id = r.customer_user_id
    LEFT JOIN vehicles v ON v.id = r.vehicle_id
    LEFT JOIN garages g ON g.id = r.garage_id`;

/** The owner's branches that do roadside help (verified, on the map). */
async function roadsideBranches(conn, ownerId) {
  const [rows] = await conn.query(
    `SELECT * FROM garages
      WHERE owner_user_id = ? AND status = 'verified' AND offers_roadside = 1 AND latitude IS NOT NULL
      ORDER BY id`,
    [ownerId],
  );
  return rows;
}

/** Of [branches], those that reach the request's location, nearest first. */
function branchesInReach(branches, row) {
  const at = { lat: Number(row.latitude), lng: Number(row.longitude) };
  return branches
    .map((g) => ({ g, km: distanceKm(at, { lat: Number(g.latitude), lng: Number(g.longitude) }) }))
    .filter((b) => b.km <= Number(b.g.roadside_radius_km))
    .sort((a, b) => a.km - b.km);
}

/** What the signed-in user can do now. */
function actionsFor(row, auth, reach) {
  const s = row.status;
  const unpaid = row.payment_status === 'unpaid';
  if (isCustomer(auth)) {
    return {
      can_cancel: ['open', 'accepted', 'on_the_way'].includes(s),
      can_pay: s === 'completed' && unpaid && Number(row.final_amount) > 0,
    };
  }
  const mine = row.g_owner === auth.userId;
  return {
    can_accept: s === 'open' && reach.length > 0,
    can_decline: s === 'open' && reach.length > 0,
    next_status: mine ? SHOP_NEXT[s] || null : null,
    can_release: mine && ['accepted', 'on_the_way'].includes(s),
    can_mark_cash: mine && s === 'completed' && unpaid && Number(row.final_amount) > 0,
  };
}

function toRequest(row, auth, { reach = [], history = null } = {}) {
  const customer = isCustomer(auth);
  const mine = !customer && row.g_owner === auth.userId;
  const at = { lat: Number(row.latitude), lng: Number(row.longitude) };
  const shopPoint = row.g_latitude == null ? null : { lat: Number(row.g_latitude), lng: Number(row.g_longitude) };
  const out = {
    id: row.id,
    request_code: row.request_code,
    problem: row.problem,
    problem_label: PROBLEM_LABEL[row.problem],
    description: row.description,
    latitude: at.lat,
    longitude: at.lng,
    location_note: row.location_note,
    // The phone is the customer's own, or for the shop that took the job.
    contact_phone: customer || mine ? row.contact_phone : null,
    vehicle: row.v_make ? { make: row.v_make, model: row.v_model, registration_number: customer || mine ? row.v_reg : null } : null,
    customer: { name: row.customer_name },
    status: row.status,
    garage: row.garage_id && (customer || mine)
      ? {
        id: row.garage_id,
        name: row.g_name,
        area: row.g_area,
        business_phone: row.g_phone,
        whatsapp_number: row.g_whatsapp,
        latitude: shopPoint && shopPoint.lat,
        longitude: shopPoint && shopPoint.lng,
        distance_km: shopPoint ? round1(distanceKm(at, shopPoint)) : null,
      }
      : null,
    eta_minutes: row.eta_minutes,
    callout_fee: num(row.callout_fee),
    final_amount: num(row.final_amount),
    work_note: row.work_note,
    payment: {
      status: row.payment_status,
      method: row.payment_method,
      paid_via: row.paid_via,
      reference: row.payment_reference,
      paid_at: row.paid_at,
    },
    cancel_reason: row.cancel_reason,
    // Closed because no shop accepted in time (not by the customer).
    expired: row.status === 'cancelled' && row.cancel_reason === EXPIRED_REASON,
    // While open: since when it has waited, and when it closes if no shop accepts.
    open_since: row.status === 'open' ? row.updated_at : null,
    expires_at: row.status === 'open' ? new Date(new Date(row.updated_at).getTime() + EXPIRE_MINUTES * 60000) : null,
    created_at: row.created_at,
    accepted_at: row.accepted_at,
    completed_at: row.completed_at,
    // Shop: its branches that can take an open request, nearest first.
    branches: !customer && row.status === 'open'
      ? reach.map((b) => ({ id: b.g.id, name: b.g.name, distance_km: round1(b.km), fee: Number(b.g.roadside_fee) }))
      : undefined,
    actions: actionsFor(row, auth, reach),
  };
  if (history) {
    out.history = history.map((h) => ({ status: h.status, note: h.note, by: h.by_name, created_at: h.created_at }));
  }
  return out;
}

/**
 * Loads a request the user may see: their own (customer); for a shop owner,
 * one their branch took, or an open one within reach they have not declined.
 * Returns { row, reach } or null.
 */
async function visibleRequest(conn, id, auth, { lock = false } = {}) {
  const [rows] = await conn.query(`${REQUEST_SELECT} WHERE r.id = ? ${lock ? 'FOR UPDATE' : ''}`, [id]);
  const row = rows[0];
  if (!row) return null;
  if (isCustomer(auth)) return row.customer_user_id === auth.userId ? { row, reach: [] } : null;
  if (row.g_owner === auth.userId) return { row, reach: [] };
  if (row.status !== 'open') return null;
  const [declined] = await conn.query(
    'SELECT 1 FROM roadside_declines WHERE request_id = ? AND owner_user_id = ?',
    [row.id, auth.userId],
  );
  if (declined.length) return null;
  const reach = branchesInReach(await roadsideBranches(conn, auth.userId), row);
  return reach.length ? { row, reach } : null;
}

async function fullRequest(conn, id, auth) {
  const found = await visibleRequest(conn, id, auth);
  if (!found) return null;
  const [history] = await conn.query(
    `SELECT h.*, u.full_name AS by_name FROM roadside_history h
       LEFT JOIN users u ON u.id = h.changed_by_user_id
      WHERE h.request_id = ? ORDER BY h.id`,
    [id],
  );
  return toRequest(found.row, auth, { reach: found.reach, history });
}

const addHistory = (conn, id, status, note, userId) => conn.query(
  'INSERT INTO roadside_history (request_id, status, note, changed_by_user_id) VALUES (?, ?, ?, ?)',
  [id, status, note, userId],
);

/** Runs fn(conn) in a transaction; fn returns [status, body, keep]. */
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

/** Shops that reach (lat, lng): verified, roadside on, within their range. */
async function shopsNear(db, at) {
  const [rows] = await db.query(
    `SELECT g.id, g.name, g.area, g.business_phone, g.roadside_fee, g.roadside_radius_km,
            ${DISTANCE_SQL} AS distance_km
       FROM garages g
      WHERE ${GARAGE_OPEN} AND g.offers_roadside = 1 AND g.latitude IS NOT NULL
     HAVING distance_km <= roadside_radius_km
      ORDER BY distance_km
      LIMIT 20`,
    [at.lat, at.lat, at.lng],
  );
  return rows.map((g) => ({
    id: g.id,
    name: g.name,
    area: g.area,
    business_phone: g.business_phone,
    fee: Number(g.roadside_fee),
    distance_km: round1(Number(g.distance_km)),
  }));
}

// ---------------------------------------------------------------------------

// GET /api/roadside/nearby?lat=&lng=  -> { shops }  who could come (customers)
router.get('/nearby', async (req, res) => {
  const at = point(req.query);
  if (!at) return res.status(400).json({ message: 'Share your location first.' });
  return res.json({ shops: await shopsNear(getPool(), at) });
});

// GET /api/roadside?status=active|done
// Customers: their requests. Shop owners: open requests near their roadside
// branches (not declined) plus the jobs their branches took.
// -> { requests, counts: { open, active } }
router.get('/', async (req, res) => {
  const db = getPool();
  const done = req.query.status === 'done';
  if (isCustomer(req.auth)) {
    const [rows] = await db.query(
      `${REQUEST_SELECT} WHERE r.customer_user_id = ? AND r.status ${done ? 'NOT IN' : 'IN'} (?)
        ORDER BY r.created_at DESC, r.id DESC LIMIT 100`,
      [req.auth.userId, ACTIVE],
    );
    const [[{ active }]] = await db.query(
      'SELECT COUNT(*) AS active FROM roadside_requests WHERE customer_user_id = ? AND status IN (?)',
      [req.auth.userId, ACTIVE],
    );
    return res.json({ requests: rows.map((r) => toRequest(r, req.auth)), counts: { open: 0, active: Number(active) } });
  }

  const branches = await roadsideBranches(db, req.auth.userId);
  let open = [];
  if (branches.length) {
    const [rows] = await db.query(
      `${REQUEST_SELECT}
        WHERE r.status = 'open'
          AND NOT EXISTS (SELECT 1 FROM roadside_declines d WHERE d.request_id = r.id AND d.owner_user_id = ?)
        ORDER BY r.created_at DESC LIMIT 200`,
      [req.auth.userId],
    );
    open = rows
      .map((r) => ({ r, reach: branchesInReach(branches, r) }))
      .filter((x) => x.reach.length);
  }
  const [taken] = await db.query(
    `${REQUEST_SELECT}
      WHERE g.owner_user_id = ? AND r.status ${done ? "IN ('completed','cancelled')" : "IN ('accepted','on_the_way','arrived')"}
      ORDER BY r.updated_at DESC LIMIT 100`,
    [req.auth.userId],
  );
  const [[{ active }]] = await db.query(
    `SELECT COUNT(*) AS active FROM roadside_requests r JOIN garages g ON g.id = r.garage_id
      WHERE g.owner_user_id = ? AND r.status IN ('accepted','on_the_way','arrived')`,
    [req.auth.userId],
  );
  const list = done
    ? taken.map((r) => toRequest(r, req.auth))
    : [...open.map((x) => toRequest(x.r, req.auth, { reach: x.reach })), ...taken.map((r) => toRequest(r, req.auth))];
  return res.json({ requests: list, counts: { open: open.length, active: Number(active) } });
});

// GET /api/roadside/:id
router.get('/:id', async (req, res) => {
  const request = await fullRequest(getPool(), Number(req.params.id), req.auth);
  if (!request) return res.status(404).json({ message: 'Request not found.' });
  return res.json({ request });
});

// POST /api/roadside   (customer)
// body: { problem, description, latitude, longitude, location_note, contact_phone, vehicle_id }
router.post('/', requireVerifiedEmail, async (req, res) => {
  if (!isCustomer(req.auth)) return res.status(403).json({ message: 'Only customers can ask for roadside help.' });
  const body = req.body || {};
  const errors = {};
  const problem = String(body.problem || '');
  if (!PROBLEMS.includes(problem)) errors.problem = "Choose what's wrong.";
  const description = String(body.description || '').trim();
  if (description.length > 1000) errors.description = 'Keep it under 1000 characters.';
  const at = point({ lat: body.latitude, lng: body.longitude });
  if (!at) errors.location = 'Share your location or pick it on the map.';
  const note = String(body.location_note || '').trim();
  if (note.length > 255) errors.location_note = 'Keep it under 255 characters.';
  const db = getPool();
  const [[user]] = await db.query('SELECT phone FROM users WHERE id = ?', [req.auth.userId]);
  const phone = normalisePhone(body.contact_phone || user.phone);
  if (!/^01[3-9]\d{8}$/.test(phone)) errors.contact_phone = 'Enter an 11-digit mobile number, e.g. 01712345678.';
  let vehicleId = null;
  if (body.vehicle_id != null && body.vehicle_id !== '') {
    const [v] = await db.query('SELECT id FROM vehicles WHERE id = ? AND owner_user_id = ?', [Number(body.vehicle_id), req.auth.userId]);
    if (!v.length) errors.vehicle_id = 'Choose one of your vehicles.';
    else vehicleId = v[0].id;
  }
  if (Object.keys(errors).length) return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });

  return inTransaction(res, async (conn) => {
    // One request at a time; lock the customer's rows so two taps make one request.
    await conn.query('SELECT id FROM users WHERE id = ? FOR UPDATE', [req.auth.userId]);
    const [active] = await conn.query(
      'SELECT request_code FROM roadside_requests WHERE customer_user_id = ? AND status IN (?)',
      [req.auth.userId, ACTIVE],
    );
    if (active.length) {
      return [409, { message: `You already have a request open (${active[0].request_code}). Cancel it first to ask again.` }];
    }
    const shops = await shopsNear(conn, at);
    if (!shops.length) {
      return [409, { message: 'No shop near you offers roadside help right now. Try calling a garage from the Garages tab.' }];
    }
    const [created] = await conn.query(
      `INSERT INTO roadside_requests (request_code, customer_user_id, vehicle_id, problem, description, latitude, longitude,
                                      location_note, contact_phone)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [`TMP-${crypto.randomBytes(8).toString('hex')}`, req.auth.userId, vehicleId, problem, description || null,
        Math.round(at.lat * 1e7) / 1e7, Math.round(at.lng * 1e7) / 1e7, note || null, phone],
    );
    const id = created.insertId;
    const code = `RSA-${new Date().getFullYear()}-${String(id).padStart(5, '0')}`;
    await conn.query('UPDATE roadside_requests SET request_code = ? WHERE id = ?', [code, id]);
    await addHistory(conn, id, 'open', `${PROBLEM_LABEL[problem]}: sent to ${shops.length} shop${shops.length === 1 ? '' : 's'} nearby`, req.auth.userId);
    return [201, { request: await fullRequest(conn, id, req.auth), shops }];
  });
});

// POST /api/roadside/:id/accept   (shop)  body: { garage_id, eta_minutes }
// The first shop to accept gets the job.
router.post('/:id/accept', async (req, res) => {
  if (isCustomer(req.auth)) return res.status(403).json({ message: 'Only shops accept requests.' });
  const eta = Number((req.body || {}).eta_minutes);
  if (!Number.isInteger(eta) || eta < 5 || eta > 240) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors: { eta_minutes: 'Say how many minutes (5 to 240).' } });
  }
  return inTransaction(res, async (conn) => {
    const [locked] = await conn.query('SELECT status FROM roadside_requests WHERE id = ? FOR UPDATE', [Number(req.params.id)]);
    if (!locked.length) return [404, { message: 'Request not found.' }];
    if (locked[0].status !== 'open') return [409, { message: 'Another shop has already taken this request, or it was cancelled.' }];
    const found = await visibleRequest(conn, Number(req.params.id), req.auth);
    if (!found) return [404, { message: 'Request not found.' }];
    const wanted = Number((req.body || {}).garage_id) || found.reach[0].g.id;
    const branch = found.reach.find((b) => b.g.id === wanted);
    if (!branch) return [400, { message: 'That branch is too far or does not do roadside help.', errors: { garage_id: 'Choose a branch in range.' } }];
    await conn.query(
      `UPDATE roadside_requests SET status = 'accepted', garage_id = ?, eta_minutes = ?, callout_fee = ?, accepted_at = NOW()
        WHERE id = ?`,
      [branch.g.id, eta, Number(branch.g.roadside_fee), found.row.id],
    );
    await addHistory(conn, found.row.id, 'accepted',
      `${branch.g.name} accepted: about ${eta} min away, call-out fee ${bdt(branch.g.roadside_fee)}`, req.auth.userId);
    return [200, { request: await fullRequest(conn, found.row.id, req.auth) }];
  });
});

// POST /api/roadside/:id/decline   (shop)  -> stops showing it to this owner
router.post('/:id/decline', async (req, res) => {
  if (isCustomer(req.auth)) return res.status(403).json({ message: 'Only shops decline requests.' });
  const db = getPool();
  const found = await visibleRequest(db, Number(req.params.id), req.auth);
  if (!found || found.row.status !== 'open' || !found.reach.length) return res.status(404).json({ message: 'Request not found.' });
  await db.query('INSERT IGNORE INTO roadside_declines (request_id, owner_user_id) VALUES (?, ?)', [found.row.id, req.auth.userId]);
  return res.json({ declined: true });
});

// POST /api/roadside/:id/status   body: { status, reason, amount, work_note, cash_received }
// Shop that took it: on_the_way, arrived, completed (amount, optional
// cash_received) or open (drop it, with a reason, for another shop).
// Customer: cancelled (until the shop arrives).
router.post('/:id/status', async (req, res) => {
  const body = req.body || {};
  const target = String(body.status || '');
  const reason = String(body.reason || '').trim().slice(0, 500);
  return inTransaction(res, async (conn) => {
    const found = await visibleRequest(conn, Number(req.params.id), req.auth, { lock: true });
    if (!found) return [404, { message: 'Request not found.' }];
    const { row } = found;
    const actions = actionsFor(row, req.auth, found.reach);

    if (isCustomer(req.auth)) {
      if (target !== 'cancelled') return [403, { message: 'Only the shop can update the job.' }];
      if (!actions.can_cancel) return [409, { message: row.status === 'arrived' ? 'The shop is already with you.' : 'This request is closed.' }];
      await conn.query("UPDATE roadside_requests SET status = 'cancelled', cancel_reason = ? WHERE id = ?", [reason || null, row.id]);
      await addHistory(conn, row.id, 'cancelled', `Cancelled by the customer${reason ? `: ${reason}` : ''}`, req.auth.userId);
      return [200, { request: await fullRequest(conn, row.id, req.auth) }];
    }

    if (row.g_owner !== req.auth.userId) return [403, { message: 'Accept the request first.' }];
    if (target === 'open') {
      if (!actions.can_release) return [409, { message: 'This job can no longer be dropped.' }];
      if (!reason) return [400, { message: 'Tell the customer why.', errors: { reason: 'Give a reason.' } }];
      await conn.query(
        `UPDATE roadside_requests SET status = 'open', garage_id = NULL, eta_minutes = NULL, callout_fee = NULL, accepted_at = NULL
          WHERE id = ?`,
        [row.id],
      );
      // The shop that dropped it does not see it again.
      await conn.query('INSERT IGNORE INTO roadside_declines (request_id, owner_user_id) VALUES (?, ?)', [row.id, req.auth.userId]);
      await addHistory(conn, row.id, 'open', `${row.g_name} could not come: ${reason}. Waiting for another shop.`, req.auth.userId);
      return [200, { released: true }];
    }
    if (target !== actions.next_status) {
      return [409, { message: `This job is ${row.status.replaceAll('_', ' ')}; it cannot be marked ${target.replaceAll('_', ' ') || 'that'}.` }];
    }
    if (target === 'completed') {
      const amount = Number(body.amount);
      const workNote = String(body.work_note || '').trim();
      if (body.amount === undefined || body.amount === '' || !Number.isFinite(amount) || amount < 0 || amount > 1000000) {
        return [400, { message: 'Please fix the highlighted fields.', errors: { amount: 'Enter the total charged (call-out fee and work).' } }];
      }
      if (workNote.length > 500) return [400, { message: 'Please fix the highlighted fields.', errors: { work_note: 'Keep it under 500 characters.' } }];
      const paidCash = body.cash_received === true && amount > 0;
      await conn.query(
        `UPDATE roadside_requests SET status = 'completed', final_amount = ?, work_note = ?, completed_at = NOW()
            ${paidCash ? ", payment_status = 'paid', payment_method = 'cash', paid_at = NOW()" : ''}
          WHERE id = ?`,
        [Math.round(amount * 100) / 100, workNote || null, row.id],
      );
      await addHistory(conn, row.id, 'completed',
        `Done${workNote ? `: ${workNote}` : ''}. Charged ${bdt(amount)}${paidCash ? ', paid in cash' : ''}`, req.auth.userId);
    } else {
      await conn.query('UPDATE roadside_requests SET status = ? WHERE id = ?', [target, row.id]);
      await addHistory(conn, row.id, target, STATUS_NOTE[target], req.auth.userId);
    }
    return [200, { request: await fullRequest(conn, row.id, req.auth) }];
  });
});

// POST /api/roadside/:id/cash-received   (the shop that did the job)
router.post('/:id/cash-received', async (req, res) => {
  if (isCustomer(req.auth)) return res.status(403).json({ message: 'Only the shop can record cash.' });
  return inTransaction(res, async (conn) => {
    const found = await visibleRequest(conn, Number(req.params.id), req.auth, { lock: true });
    if (!found) return [404, { message: 'Request not found.' }];
    if (!actionsFor(found.row, req.auth, found.reach).can_mark_cash) {
      return [409, { message: found.row.payment_status === 'paid' ? 'This job is already paid.' : 'Finish the job first.' }];
    }
    await conn.query(
      "UPDATE roadside_requests SET payment_status = 'paid', payment_method = 'cash', paid_at = NOW() WHERE id = ?",
      [found.row.id],
    );
    await addHistory(conn, found.row.id, 'completed', `${bdt(found.row.final_amount)} received in cash`, req.auth.userId);
    return [200, { request: await fullRequest(conn, found.row.id, req.auth) }];
  });
});

// POST /api/roadside/:id/pay   (customer, SANDBOX)  body: { method: card|mobile_banking, simulate }
router.post('/:id/pay', async (req, res) => {
  if (!isCustomer(req.auth)) return res.status(403).json({ message: 'Only the customer can pay online.' });
  const method = String((req.body || {}).method || '');
  if (!['card', 'mobile_banking'].includes(method)) {
    return res.status(400).json({ message: 'Choose card or mobile banking.', errors: { method: 'Choose card or mobile banking.' } });
  }
  const fail = (req.body || {}).simulate === 'failure';
  return inTransaction(res, async (conn) => {
    const found = await visibleRequest(conn, Number(req.params.id), req.auth, { lock: true });
    if (!found) return [404, { message: 'Request not found.' }];
    const { row } = found;
    if (!actionsFor(row, req.auth, []).can_pay) {
      return [409, { message: row.payment_status === 'paid' ? 'This job is already paid.' : 'You can pay once the shop finishes the job.' }];
    }
    if (fail) {
      await addHistory(conn, row.id, row.status, 'Online payment declined by the sandbox gateway', req.auth.userId);
      return [402, { message: 'The payment was declined (sandbox). Nothing was charged; try again.' }, true];
    }
    const reference = `SBX-${crypto.randomBytes(5).toString('hex').toUpperCase()}`;
    await conn.query(
      `UPDATE roadside_requests SET payment_status = 'paid', payment_method = 'online_sandbox', paid_via = ?,
              payment_reference = ?, paid_at = NOW() WHERE id = ?`,
      [method, reference, row.id],
    );
    await addHistory(conn, row.id, row.status,
      `${bdt(row.final_amount)} paid online by ${method === 'card' ? 'card' : 'mobile banking'} (sandbox, ${reference})`, req.auth.userId);
    return [200, { request: await fullRequest(conn, row.id, req.auth) }];
  });
});

module.exports = router;
