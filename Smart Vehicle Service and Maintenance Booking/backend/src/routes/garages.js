const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { validateGarage, validateGarageServices } = require('../validation');

const router = express.Router();
router.use(requireAuth);

// Garages customers can see. Admin verification comes later, so new garages
// (status "pending") are listed too, with a badge in the app.
const VISIBLE_STATUSES = ['verified', 'pending'];

function parseJson(value) {
  if (value == null) return null;
  if (typeof value === 'object') return value; // MySQL returns JSON as an object
  try {
    return JSON.parse(value); // MariaDB (XAMPP) returns it as text
  } catch {
    return null;
  }
}

function toGarage(row, services = []) {
  return {
    id: row.id,
    owner_user_id: row.owner_user_id,
    name: row.name,
    description: row.description,
    business_phone: row.business_phone,
    email: row.email,
    whatsapp_number: row.whatsapp_number,
    address: row.address,
    area: row.area,
    opening_hours: parseJson(row.opening_hours),
    status: row.status,
    average_rating: Number(row.average_rating),
    created_at: row.created_at,
    services,
  };
}

/** Loads offered services for the given garage ids, grouped by garage id. */
async function servicesFor(garageIds, { onlyAvailable = false } = {}) {
  const grouped = new Map(garageIds.map((id) => [id, []]));
  if (!garageIds.length) return grouped;

  const [rows] = await getPool().query(
    `SELECT gs.garage_id, gs.service_id, s.name, gs.starting_price, gs.estimated_minutes, gs.is_available
       FROM garage_services gs
       JOIN services s ON s.id = gs.service_id
      WHERE gs.garage_id IN (?) ${onlyAvailable ? 'AND gs.is_available = 1' : ''}
      ORDER BY s.name`,
    [garageIds],
  );
  for (const r of rows) {
    grouped.get(r.garage_id).push({
      service_id: r.service_id,
      name: r.name,
      starting_price: Number(r.starting_price),
      estimated_minutes: r.estimated_minutes,
      is_available: Boolean(r.is_available),
    });
  }
  return grouped;
}

async function findGarageByOwner(userId) {
  const [rows] = await getPool().query('SELECT * FROM garages WHERE owner_user_id = ? LIMIT 1', [userId]);
  return rows[0];
}

async function garageResponse(row, opts) {
  const services = await servicesFor([row.id], opts);
  return toGarage(row, services.get(row.id));
}

// ---------------------------------------------------------------------------
// Garage owner: their own garage
// ---------------------------------------------------------------------------

// GET /api/garages/mine  -> { garage: {...} | null }
router.get('/mine', requireRole('garage_owner'), async (req, res) => {
  const row = await findGarageByOwner(req.auth.userId);
  res.json({ garage: row ? await garageResponse(row) : null });
});

// PUT /api/garages/mine  -> create or update the profile
router.put('/mine', requireRole('garage_owner'), async (req, res) => {
  const { errors, value } = validateGarage(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  const db = getPool();
  const params = [
    value.name, value.description, value.businessPhone, value.email, value.whatsapp,
    value.address, value.area, value.openingHours ? JSON.stringify(value.openingHours) : null,
  ];
  const existing = await findGarageByOwner(req.auth.userId);

  if (existing) {
    await db.query(
      `UPDATE garages
          SET name = ?, description = ?, business_phone = ?, email = ?, whatsapp_number = ?,
              address = ?, area = ?, opening_hours = ?
        WHERE id = ?`,
      [...params, existing.id],
    );
  } else {
    try {
      await db.query(
        `INSERT INTO garages
           (name, description, business_phone, email, whatsapp_number, address, area, opening_hours, owner_user_id)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [...params, req.auth.userId],
      );
    } catch (err) {
      // Two requests raced to create the garage; the first one won.
      if (err.code !== 'ER_DUP_ENTRY') throw err;
    }
  }

  const row = await findGarageByOwner(req.auth.userId);
  return res.status(existing ? 200 : 201).json({ garage: await garageResponse(row) });
});

// PUT /api/garages/mine/services  body: { services: [{ service_id, starting_price, estimated_minutes, is_available }] }
// Replaces the whole list in one transaction. Existing rows are updated in
// place (not deleted and re-inserted) so bookings keep pointing at them.
router.put('/mine/services', requireRole('garage_owner'), async (req, res) => {
  const garage = await findGarageByOwner(req.auth.userId);
  if (!garage) return res.status(404).json({ message: 'Create your garage profile first.' });

  const db = getPool();
  const [active] = await db.query('SELECT id FROM services WHERE is_active = 1');
  const { errors, value } = validateGarageServices(req.body || {}, new Set(active.map((s) => s.id)));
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

// ---------------------------------------------------------------------------
// Customers: find a garage
// ---------------------------------------------------------------------------

// GET /api/garages?search=brake&service_id=3
router.get('/', async (req, res) => {
  const search = String(req.query.search || '').trim();
  const serviceId = Number(req.query.service_id) || null;

  const where = ['g.status IN (?)'];
  const params = [VISIBLE_STATUSES];
  if (search) {
    where.push('(g.name LIKE ? OR g.area LIKE ? OR g.address LIKE ?)');
    const like = `%${search.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
    params.push(like, like, like);
  }
  if (serviceId) {
    where.push('EXISTS (SELECT 1 FROM garage_services gs WHERE gs.garage_id = g.id AND gs.service_id = ? AND gs.is_available = 1)');
    params.push(serviceId);
  }

  const [rows] = await getPool().query(
    `SELECT g.* FROM garages g
      WHERE ${where.join(' AND ')}
      ORDER BY g.status = 'verified' DESC, g.average_rating DESC, g.name
      LIMIT 100`,
    params,
  );
  const services = await servicesFor(rows.map((r) => r.id), { onlyAvailable: true });
  res.json({ garages: rows.map((r) => toGarage(r, services.get(r.id))) });
});

// GET /api/garages/:id
router.get('/:id', async (req, res) => {
  const [rows] = await getPool().query('SELECT * FROM garages WHERE id = ? LIMIT 1', [req.params.id]);
  const row = rows[0];
  const isOwner = row && row.owner_user_id === req.auth.userId;
  if (!row || (!isOwner && !VISIBLE_STATUSES.includes(row.status))) {
    return res.status(404).json({ message: 'Garage not found.' });
  }
  return res.json({ garage: await garageResponse(row, { onlyAvailable: !isOwner }) });
});

module.exports = router;
