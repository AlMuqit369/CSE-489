const bcrypt = require('bcryptjs');
const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole, requireVerifiedEmail } = require('../middleware/auth');
const { validateGarage, validateGarageServices, validateMechanic } = require('../validation');
const {
  toGarage, servicesFor, ownerGarage, point, DISTANCE_SQL, GARAGE_OPEN,
} = require('../garageData');
const { logAction } = require('../audit');
const { validateServiceRequest, loadServiceRequests } = require('../serviceRequests');
const { listReviews, reviewSummary } = require('../reviewData');

const router = express.Router();
router.use(requireAuth);

// Only verified garages (with an active owner) are shown to customers and can take bookings. New
// garages start as "pending" until an admin verifies them (routes/admin.js).

const findGarageByOwner = (auth) => ownerGarage(getPool(), auth);

async function garageResponse(row, opts) {
  const services = await servicesFor([row.id], opts);
  return toGarage(row, services.get(row.id));
}

// ---------------------------------------------------------------------------
// Garage owner: their own garage
// ---------------------------------------------------------------------------

// GET /api/garages/mine  -> { garage: {...} | null }
router.get('/mine', requireRole('garage_owner'), async (req, res) => {
  const row = await findGarageByOwner(req.auth);
  res.json({ garage: row ? await garageResponse(row) : null });
});

// GET /api/garages/mine/branches  -> { branches: [...] }  every garage this owner runs
router.get('/mine/branches', requireRole('garage_owner'), async (req, res) => {
  const [rows] = await getPool().query('SELECT * FROM garages WHERE owner_user_id = ? ORDER BY id', [req.auth.userId]);
  res.json({ branches: rows.map((r) => toGarage(r)) });
});

const MAX_BRANCHES = 10;

async function insertGarage(db, ownerId, value) {
  const [result] = await db.query(
    `INSERT INTO garages
       (name, description, business_phone, email, whatsapp_number, address, area, latitude, longitude,
        opening_hours, owner_user_id)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [...profileParams(value), ownerId],
  );
  return result.insertId;
}

function profileParams(value) {
  return [
    value.name, value.description, value.businessPhone, value.email, value.whatsapp,
    value.address, value.area, value.latitude, value.longitude,
    value.openingHours ? JSON.stringify(value.openingHours) : null,
  ];
}

// PUT /api/garages/mine  -> update the branch being worked on (X-Garage-Id),
// or create the owner's first garage. Edits never need the admin again.
router.put('/mine', requireRole('garage_owner'), async (req, res) => {
  const { errors, value } = validateGarage(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  const db = getPool();
  const existing = await findGarageByOwner(req.auth);

  if (!existing) {
    if (!req.auth.emailVerified) return requireVerifiedEmail(req, res);
    const id = await insertGarage(db, req.auth.userId, value);
    const [rows] = await db.query('SELECT * FROM garages WHERE id = ?', [id]);
    return res.status(201).json({ garage: await garageResponse(rows[0]) });
  }

  // A rejected garage goes back to the admin's queue once the owner fixes
  // the profile. Suspended garages stay suspended until an admin reinstates them.
  const resubmit = existing.status === 'rejected';
  await db.query(
    `UPDATE garages
        SET name = ?, description = ?, business_phone = ?, email = ?, whatsapp_number = ?,
            address = ?, area = ?, latitude = ?, longitude = ?, opening_hours = ?
            ${resubmit ? ", status = 'pending', status_note = NULL" : ''}
      WHERE id = ?`,
    [...profileParams(value), existing.id],
  );
  if (resubmit) {
    await logAction(db, {
      actorId: req.auth.userId,
      action: 'garage_resubmitted',
      targetType: 'garage',
      targetId: existing.id,
      targetLabel: value.name,
      note: 'Profile updated after rejection',
    });
  }
  const [rows] = await db.query('SELECT * FROM garages WHERE id = ?', [existing.id]);
  return res.json({ garage: await garageResponse(rows[0]) });
});

// POST /api/garages/mine/branches  -> a new branch at another location.
// Every new branch waits for an admin to verify it, like the first garage.
router.post('/mine/branches', requireRole('garage_owner'), requireVerifiedEmail, async (req, res) => {
  const { errors, value } = validateGarage(req.body || {});
  if (value.latitude == null && !errors.location) errors.location = 'Set the branch location on the map.';
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }
  const db = getPool();
  const [[{ count }]] = await db.query('SELECT COUNT(*) AS count FROM garages WHERE owner_user_id = ?', [req.auth.userId]);
  if (count >= MAX_BRANCHES) {
    return res.status(409).json({ message: `You can run up to ${MAX_BRANCHES} branches.` });
  }
  const id = await insertGarage(db, req.auth.userId, value);
  await logAction(db, {
    actorId: req.auth.userId,
    action: 'garage_branch_opened',
    targetType: 'garage',
    targetId: id,
    targetLabel: value.name,
    note: value.address,
  });
  const [rows] = await db.query('SELECT * FROM garages WHERE id = ?', [id]);
  return res.status(201).json({ garage: await garageResponse(rows[0]) });
});

// PUT /api/garages/mine/delivery  body: { offers_delivery, delivery_fee, delivery_radius_km }
// Home delivery for shop orders, for the branch being worked on. No approval needed.
router.put('/mine/delivery', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.status(404).json({ message: 'Set up your garage first.' });
  const body = req.body || {};
  const offers = body.offers_delivery === true;
  const fee = body.delivery_fee === undefined || body.delivery_fee === null || body.delivery_fee === '' ? 0 : Number(body.delivery_fee);
  const hasRadius = body.delivery_radius_km !== undefined && body.delivery_radius_km !== null && body.delivery_radius_km !== '';
  const radius = hasRadius ? Number(body.delivery_radius_km) : null;
  const errors = {};
  if (!Number.isFinite(fee) || fee < 0 || fee > 10000) errors.delivery_fee = 'Enter a fee from 0 to 10,000.';
  if (hasRadius && (!Number.isFinite(radius) || radius < 1 || radius > 200)) errors.delivery_radius_km = 'Enter 1 to 200 km, or leave it empty.';
  if (offers && hasRadius && garage.latitude == null) errors.delivery_radius_km = 'Set your shop location on the map first.';
  if (Object.keys(errors).length) return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  await getPool().query(
    'UPDATE garages SET offers_delivery = ?, delivery_fee = ?, delivery_radius_km = ? WHERE id = ?',
    [offers, Math.round(fee * 100) / 100, radius == null ? null : Math.round(radius * 10) / 10, garage.id],
  );
  const [rows] = await getPool().query('SELECT * FROM garages WHERE id = ?', [garage.id]);
  return res.json({ garage: await garageResponse(rows[0]) });
});

// PUT /api/garages/mine/roadside  body: { offers_roadside, roadside_radius_km, roadside_fee }
// Roadside help for the branch being worked on. It needs the branch on the map.
router.put('/mine/roadside', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.status(404).json({ message: 'Set up your garage first.' });
  const body = req.body || {};
  const offers = body.offers_roadside === true;
  const radius = body.roadside_radius_km === undefined || body.roadside_radius_km === '' ? 10 : Number(body.roadside_radius_km);
  const fee = body.roadside_fee === undefined || body.roadside_fee === null || body.roadside_fee === '' ? 0 : Number(body.roadside_fee);
  const errors = {};
  if (!Number.isFinite(radius) || radius < 1 || radius > 100) errors.roadside_radius_km = 'Enter 1 to 100 km.';
  if (!Number.isFinite(fee) || fee < 0 || fee > 20000) errors.roadside_fee = 'Enter a fee from 0 to 20,000.';
  if (offers && garage.latitude == null) errors.offers_roadside = 'Set your shop location on the map first (Edit profile).';
  if (Object.keys(errors).length) return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  await getPool().query(
    'UPDATE garages SET offers_roadside = ?, roadside_radius_km = ?, roadside_fee = ? WHERE id = ?',
    [offers, Math.round(radius * 10) / 10, Math.round(fee * 100) / 100, garage.id],
  );
  const [rows] = await getPool().query('SELECT * FROM garages WHERE id = ?', [garage.id]);
  return res.json({ garage: await garageResponse(rows[0]) });
});

// PUT /api/garages/mine/services  body: { services: [{ service_id, starting_price, estimated_minutes, is_available }] }
// Replaces the whole list in one transaction. Existing rows are updated in
// place (not deleted and re-inserted) so bookings keep pointing at them.
router.put('/mine/services', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.status(404).json({ message: 'Create your garage profile first.' });

  const db = getPool();
  // Active catalogue services, plus ones this garage already offers that an
  // admin has since hidden (so saving the rest of the menu still works).
  const [allowed] = await db.query(
    `SELECT id FROM services WHERE is_active = 1
     UNION SELECT service_id FROM garage_services WHERE garage_id = ?`,
    [garage.id],
  );
  const { errors, value } = validateGarageServices(req.body || {}, new Set(allowed.map((s) => s.id)));
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please check the service prices.', errors });
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    if (value.length) {
      await conn.query(
        `INSERT INTO garage_services (garage_id, service_id, starting_price, estimated_minutes, is_available)
         VALUES ?
         ON DUPLICATE KEY UPDATE starting_price = VALUES(starting_price),
                                 estimated_minutes = VALUES(estimated_minutes),
                                 is_available = VALUES(is_available)`,
        [value.map((s) => [garage.id, s.serviceId, s.startingPrice, s.estimatedMinutes, s.isAvailable])],
      );
      await conn.query('DELETE FROM garage_services WHERE garage_id = ? AND service_id NOT IN (?)', [
        garage.id,
        value.map((s) => s.serviceId),
      ]);
    } else {
      await conn.query('DELETE FROM garage_services WHERE garage_id = ?', [garage.id]);
    }
    await conn.commit();
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }

  return res.json({ garage: await garageResponse(garage) });
});

// GET /api/garages/mine/service-requests  -> { requests }
// New services this branch asked the admin to add, newest first.
router.get('/mine/service-requests', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.status(404).json({ message: 'Create your garage profile first.' });
  res.json({ requests: await loadServiceRequests(getPool(), 'r.garage_id = ?', [garage.id], 50) });
});

// POST /api/garages/mine/service-requests  body: { name, description, starting_price, estimated_minutes }
// Asks the admin to add a service that is not in the catalogue. Once
// approved, this branch offers it at this price.
router.post('/mine/service-requests', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.status(404).json({ message: 'Create your garage profile first.' });
  const { errors, value } = validateServiceRequest(req.body || {});
  if (Object.keys(errors).length) return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  const db = getPool();
  const [existing] = await db.query('SELECT name, is_active FROM services WHERE LOWER(name) = LOWER(?) LIMIT 1', [value.name]);
  if (existing.length && existing[0].is_active) {
    const msg = `"${existing[0].name}" is already in the list. Tick it under Services & prices.`;
    return res.status(409).json({ message: msg, errors: { name: msg } });
  }
  const [pending] = await db.query(
    "SELECT 1 FROM service_requests WHERE garage_id = ? AND status = 'pending' AND LOWER(name) = LOWER(?) LIMIT 1",
    [garage.id, value.name],
  );
  if (pending.length) {
    const msg = 'You already asked for this; the admin will look at it soon.';
    return res.status(409).json({ message: msg, errors: { name: msg } });
  }
  const [count] = await db.query("SELECT COUNT(*) AS n FROM service_requests WHERE garage_id = ? AND status = 'pending'", [garage.id]);
  if (count[0].n >= 10) return res.status(409).json({ message: 'You have 10 requests waiting. Wait for the admin to answer them first.' });
  const [created] = await db.query(
    `INSERT INTO service_requests (garage_id, requested_by_user_id, name, description, starting_price, estimated_minutes)
     VALUES (?, ?, ?, ?, ?, ?)`,
    [garage.id, req.auth.userId, value.name, value.description, value.startingPrice, value.estimatedMinutes],
  );
  const [request] = await loadServiceRequests(db, 'r.id = ?', [created.insertId], 1);
  return res.status(201).json({ request });
});

// POST /api/garages/mine/service-requests/:id/withdraw   (only while pending)
router.post('/mine/service-requests/:id/withdraw', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.status(404).json({ message: 'Create your garage profile first.' });
  const db = getPool();
  const [result] = await db.query(
    "UPDATE service_requests SET status = 'withdrawn' WHERE id = ? AND garage_id = ? AND status = 'pending'",
    [Number(req.params.id), garage.id],
  );
  if (!result.affectedRows) {
    const [found] = await db.query('SELECT status FROM service_requests WHERE id = ? AND garage_id = ?', [Number(req.params.id), garage.id]);
    if (!found.length) return res.status(404).json({ message: 'Request not found.' });
    return res.status(409).json({ message: `This request was already ${found[0].status}.` });
  }
  const [request] = await loadServiceRequests(db, 'r.id = ?', [Number(req.params.id)], 1);
  return res.json({ request });
});

// ---------------------------------------------------------------------------
// Customers: find a garage
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// Garage owner: mechanics (staff accounts the owner creates)
// ---------------------------------------------------------------------------

// Jobs a mechanic is currently working on.
const OPEN_ASSIGNMENT = ['assigned', 'accepted'];
const ACTIVE_BOOKING = ['confirmed', 'inspection', 'quotation_pending', 'approved', 'in_progress'];

async function listMechanics(db, garageId, onlyUserId = null) {
  const [rows] = await db.query(
    `SELECT u.id, u.full_name, u.email, u.phone, gm.specialty, gm.is_active, gm.added_at,
            (SELECT COUNT(*) FROM mechanic_assignments ma JOIN bookings b ON b.id = ma.booking_id
              WHERE ma.mechanic_user_id = u.id AND ma.status IN (?) AND b.status IN (?)) AS active_jobs,
            (SELECT COUNT(*) FROM mechanic_assignments ma
              WHERE ma.mechanic_user_id = u.id AND ma.status = 'completed') AS completed_jobs
       FROM garage_mechanics gm JOIN users u ON u.id = gm.mechanic_user_id
      WHERE gm.garage_id = ? ${onlyUserId ? 'AND u.id = ?' : ''}
      ORDER BY gm.is_active DESC, u.full_name`,
    [OPEN_ASSIGNMENT, ACTIVE_BOOKING, garageId, ...(onlyUserId ? [onlyUserId] : [])],
  );
  return rows.map((r) => ({
    id: r.id,
    full_name: r.full_name,
    email: r.email,
    phone: r.phone,
    specialty: r.specialty,
    is_active: Boolean(r.is_active),
    added_at: r.added_at,
    active_jobs: Number(r.active_jobs),
    completed_jobs: Number(r.completed_jobs),
  }));
}

// GET /api/garages/mine/mechanics
router.get('/mine/mechanics', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.json({ mechanics: [] });
  return res.json({ mechanics: await listMechanics(getPool(), garage.id) });
});

// POST /api/garages/mine/mechanics   body: { full_name, email, phone, password, specialty }
// Creates a mechanic account that signs in with this email/phone and password.
router.post('/mine/mechanics', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  if (!garage) return res.status(409).json({ message: 'Create your garage profile first.' });

  const { errors, value } = validateMechanic(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }
  const db = getPool();
  const [existing] = await db.query('SELECT email, phone FROM users WHERE email = ? OR phone = ?', [value.email, value.phone]);
  if (existing.length) {
    const dup = {};
    if (existing.some((u) => u.email === value.email)) dup.email = 'An account with this email already exists.';
    if (existing.some((u) => u.phone === value.phone)) dup.phone = 'An account with this phone number already exists.';
    return res.status(409).json({ message: 'That email or phone is already used by another account.', errors: dup });
  }

  const hash = await bcrypt.hash(value.password, 10);
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    const [user] = await conn.query(
      "INSERT INTO users (full_name, email, phone, password_hash, role, email_verified_at) VALUES (?, ?, ?, ?, 'mechanic', NOW())",
      [value.fullName, value.email, value.phone, hash],
    );
    await conn.query(
      'INSERT INTO garage_mechanics (garage_id, mechanic_user_id, specialty) VALUES (?, ?, ?)',
      [garage.id, user.insertId, value.specialty],
    );
    await conn.commit();
    const [mechanic] = await listMechanics(conn, garage.id, user.insertId);
    return res.status(201).json({ mechanic });
  } catch (err) {
    await conn.rollback();
    if (err.code === 'ER_DUP_ENTRY') {
      return res.status(409).json({ message: 'That email or phone is already used by another account.' });
    }
    throw err;
  } finally {
    conn.release();
  }
});

// PUT /api/garages/mine/mechanics/:userId   body: { is_active?, specialty? }
// Removing a mechanic also stops them signing in. Their open jobs must be
// reassigned first.
router.put('/mine/mechanics/:userId', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth);
  const db = getPool();
  const userId = Number(req.params.userId);
  const [current] = garage
    ? await db.query('SELECT * FROM garage_mechanics WHERE garage_id = ? AND mechanic_user_id = ?', [garage.id, userId])
    : [[]];
  if (!current.length) return res.status(404).json({ message: 'Mechanic not found.' });

  const body = req.body || {};
  if (body.specialty !== undefined) {
    const specialty = String(body.specialty || '').trim().replace(/\s+/g, ' ');
    if (specialty.length > 100) {
      return res.status(400).json({ message: 'Please fix the highlighted fields.', errors: { specialty: 'Keep the specialty under 100 characters.' } });
    }
    await db.query('UPDATE garage_mechanics SET specialty = ? WHERE id = ?', [specialty || null, current[0].id]);
  }
  if (body.is_active !== undefined) {
    const active = Boolean(body.is_active);
    if (!active) {
      const [mine] = await listMechanics(db, garage.id, userId);
      if (mine.active_jobs > 0) {
        return res.status(409).json({
          message: `Reassign their ${mine.active_jobs} open job${mine.active_jobs === 1 ? '' : 's'} first.`,
        });
      }
    }
    await db.query('UPDATE garage_mechanics SET is_active = ? WHERE id = ?', [active, current[0].id]);
    await db.query("UPDATE users SET is_active = ? WHERE id = ? AND role = 'mechanic'", [active, userId]);
  }
  const [mechanic] = await listMechanics(db, garage.id, userId);
  return res.json({ mechanic });
});

// GET /api/garages?search=brake&service_id=3&lat=23.75&lng=90.39&max_km=10&sort=distance|rating
// With lat/lng each garage gets distance_km, and the default order is nearest first.
router.get('/', async (req, res) => {
  const search = String(req.query.search || '').trim();
  const serviceId = Number(req.query.service_id) || null;
  const here = point(req.query);
  const maxKm = Number(req.query.max_km) > 0 ? Number(req.query.max_km) : null;
  const sort = req.query.sort === 'rating' || !here ? 'rating' : 'distance';

  const where = [GARAGE_OPEN];
  const params = [];
  if (search) {
    where.push('(g.name LIKE ? OR g.area LIKE ? OR g.address LIKE ?)');
    const like = `%${search.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
    params.push(like, like, like);
  }
  if (serviceId) {
    where.push('EXISTS (SELECT 1 FROM garage_services gs WHERE gs.garage_id = g.id AND gs.service_id = ? AND gs.is_available = 1)');
    params.push(serviceId);
  }
  const distance = here ? `, IF(g.latitude IS NULL, NULL, ${DISTANCE_SQL}) AS distance_km` : '';
  const distanceParams = here ? [here.lat, here.lat, here.lng] : [];
  if (here && maxKm) {
    where.push(`g.latitude IS NOT NULL AND ${DISTANCE_SQL} <= ?`);
    params.push(here.lat, here.lat, here.lng, maxKm);
  }
  const rating = 'g.average_rating DESC, g.review_count DESC, g.name';
  const order = sort === 'distance' ? `distance_km IS NULL, distance_km, ${rating}` : rating;

  const [rows] = await getPool().query(
    `SELECT g.* ${distance} FROM garages g
      WHERE ${where.join(' AND ')}
      ORDER BY ${order}
      LIMIT 100`,
    [...distanceParams, ...params],
  );
  const services = await servicesFor(rows.map((r) => r.id), { onlyAvailable: true });
  res.json({ garages: rows.map((r) => toGarage(r, services.get(r.id))) });
});

// GET /api/garages/:id/reviews?offset=0&limit=20&stars=5
// Public reviews, newest first, with the average and the star breakdown. The
// garage's owner also gets each review's booking id, to reply from it.
router.get('/:id/reviews', async (req, res) => {
  const db = getPool();
  const [rows] = await db.query(`SELECT g.id, g.owner_user_id, ${GARAGE_OPEN} AS is_open FROM garages g WHERE g.id = ? LIMIT 1`, [req.params.id]);
  const row = rows[0];
  const isOwner = row && row.owner_user_id === req.auth.userId;
  if (!row || (!isOwner && !row.is_open)) {
    return res.status(404).json({ message: 'Garage not found.' });
  }
  const offset = Math.max(0, Number.parseInt(req.query.offset, 10) || 0);
  const limit = Math.min(50, Math.max(1, Number.parseInt(req.query.limit, 10) || 20));
  const stars = [1, 2, 3, 4, 5].includes(Number(req.query.stars)) ? Number(req.query.stars) : null;
  const [summary, page] = await Promise.all([
    reviewSummary(db, row.id),
    listReviews(db, row.id, { offset, limit, stars, withBooking: isOwner }),
  ]);
  return res.json({ summary, ...page });
});

// GET /api/garages/:id?lat=&lng=   (distance_km when lat/lng are sent)
router.get('/:id', async (req, res) => {
  const here = point(req.query);
  const [rows] = await getPool().query(
    `SELECT g.*, ${GARAGE_OPEN} AS is_open ${here ? `, IF(g.latitude IS NULL, NULL, ${DISTANCE_SQL}) AS distance_km` : ''}
       FROM garages g WHERE g.id = ? LIMIT 1`,
    [...(here ? [here.lat, here.lat, here.lng] : []), req.params.id],
  );
  const row = rows[0];
  const isOwner = row && row.owner_user_id === req.auth.userId;
  if (!row || (!isOwner && !row.is_open)) {
    return res.status(404).json({ message: 'Garage not found.' });
  }
  return res.json({ garage: await garageResponse(row, { onlyAvailable: !isOwner }) });
});

module.exports = router;
