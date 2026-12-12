const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { validateService } = require('../validation');
const { toGarage, servicesFor } = require('../garageData');
const { logAction, readNote } = require('../audit');
const { loadServiceRequests } = require('../serviceRequests');

// Admin panel: platform overview, garage verification, user management,
// the service catalogue and the audit log. Admin accounts are not
// self-registered; create one with `npm run create:admin` (or seed:demo).
const router = express.Router();
router.use(requireAuth, requireRole('admin'));

const GARAGE_STATUSES = ['pending', 'verified', 'rejected', 'suspended'];
const USER_ROLES = ['customer', 'garage_owner', 'mechanic', 'admin'];

// Which garage status changes an admin may make, and the audit action name.
const GARAGE_TRANSITIONS = {
  pending: { verified: 'garage_verified', rejected: 'garage_rejected' },
  verified: { suspended: 'garage_suspended' },
  suspended: { verified: 'garage_reinstated' },
  rejected: { verified: 'garage_verified' },
};
// These changes affect the garage owner, so the admin must give a reason.
const NOTE_REQUIRED = ['rejected', 'suspended'];

/** Escapes a search term for use in LIKE '%...%'. */
const likeTerm = (s) => `%${s.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;

function toAuditEntry(row) {
  return {
    id: row.id,
    action: row.action,
    target_type: row.target_type,
    target_id: row.target_id,
    target_label: row.target_label,
    note: row.note,
    created_at: row.created_at,
    actor: row.actor_user_id
      ? { id: row.actor_user_id, full_name: row.actor_name, role: row.actor_role }
      : null,
  };
}

async function auditEntries(db, { targetType, targetId, limit = 50 } = {}) {
  const where = [];
  const params = [];
  if (targetType) {
    where.push('a.target_type = ?');
    params.push(targetType);
  }
  if (targetId) {
    where.push('a.target_id = ?');
    params.push(targetId);
  }
  params.push(limit);
  const [rows] = await db.query(
    `SELECT a.*, u.full_name AS actor_name, u.role AS actor_role
       FROM audit_logs a LEFT JOIN users u ON u.id = a.actor_user_id
      ${where.length ? `WHERE ${where.join(' AND ')}` : ''}
      ORDER BY a.created_at DESC, a.id DESC
      LIMIT ?`,
    params,
  );
  return rows.map(toAuditEntry);
}

function toAdminUser(row) {
  return {
    id: row.id,
    full_name: row.full_name,
    email: row.email,
    phone: row.phone,
    role: row.role,
    is_active: Boolean(row.is_active),
    created_at: row.created_at,
  };
}

const GARAGE_SELECT = `
  SELECT g.*,
         u.full_name AS owner_name, u.email AS owner_email, u.phone AS owner_phone, u.is_active AS owner_active,
         (SELECT COUNT(*) FROM garage_services gs WHERE gs.garage_id = g.id) AS service_count,
         (SELECT COUNT(*) FROM bookings b WHERE b.garage_id = g.id) AS booking_count
    FROM garages g
    JOIN users u ON u.id = g.owner_user_id`;

function toAdminGarage(row, services = []) {
  return {
    ...toGarage(row, services),
    verified_at: row.verified_at,
    service_count: Number(row.service_count),
    booking_count: Number(row.booking_count),
    owner: {
      id: row.owner_user_id,
      full_name: row.owner_name,
      email: row.owner_email,
      phone: row.owner_phone,
      is_active: Boolean(row.owner_active),
    },
    next_statuses: Object.keys(GARAGE_TRANSITIONS[row.status] || {}),
  };
}

async function loadAdminGarage(db, id) {
  const [rows] = await db.query(`${GARAGE_SELECT} WHERE g.id = ? LIMIT 1`, [id]);
  const row = rows[0];
  if (!row) return null;
  const services = await servicesFor([row.id]);
  return {
    ...toAdminGarage(row, services.get(row.id)),
    history: await auditEntries(db, { targetType: 'garage', targetId: row.id }),
  };
}

// ---------------------------------------------------------------------------
// Overview
// ---------------------------------------------------------------------------

// GET /api/admin/overview
router.get('/overview', async (req, res) => {
  const db = getPool();
  const [garageRows] = await db.query('SELECT status, COUNT(*) AS n FROM garages GROUP BY status');
  const [userRows] = await db.query('SELECT role, is_active, COUNT(*) AS n FROM users GROUP BY role, is_active');
  const [[bookings]] = await db.query(
    `SELECT COUNT(*) AS total,
            COALESCE(SUM(DATE(scheduled_start) = CURDATE()), 0) AS today,
            COALESCE(SUM(status IN ('pending', 'confirmed', 'inspection', 'quotation_pending', 'approved',
                                    'in_progress', 'ready_for_pickup')), 0) AS active,
            COALESCE(SUM(status IN ('completed', 'delivered')), 0) AS completed
       FROM bookings`,
  );
  const [[services]] = await db.query(
    `SELECT COUNT(*) AS total, COALESCE(SUM(is_active), 0) AS active,
            (SELECT COUNT(*) FROM service_requests WHERE status = 'pending') AS requests
       FROM services`,
  );

  const garages = Object.fromEntries(GARAGE_STATUSES.map((s) => [s, 0]));
  for (const r of garageRows) garages[r.status] = Number(r.n);
  garages.total = Object.values(garages).reduce((a, b) => a + b, 0);

  const users = Object.fromEntries(USER_ROLES.map((r) => [r, 0]));
  let inactive = 0;
  for (const r of userRows) {
    users[r.role] += Number(r.n);
    if (!r.is_active) inactive += Number(r.n);
  }
  users.total = USER_ROLES.reduce((sum, r) => sum + users[r], 0);
  users.inactive = inactive;

  res.json({
    garages,
    users,
    bookings: {
      total: Number(bookings.total),
      today: Number(bookings.today),
      active: Number(bookings.active),
      completed: Number(bookings.completed),
    },
    services: { total: Number(services.total), active: Number(services.active), pending_requests: Number(services.requests) },
    recent_activity: await auditEntries(db, { limit: 5 }),
  });
});

// GET /api/admin/audit-logs?target_type=garage&limit=100
router.get('/audit-logs', async (req, res) => {
  const limit = Math.min(Math.max(Number(req.query.limit) || 100, 1), 200);
  const targetType = String(req.query.target_type || '') || undefined;
  res.json({ entries: await auditEntries(getPool(), { targetType, limit }) });
});

// ---------------------------------------------------------------------------
// Garage verification
// ---------------------------------------------------------------------------

// GET /api/admin/garages?status=pending&search=dhanmondi
router.get('/garages', async (req, res) => {
  const status = String(req.query.status || '');
  const search = String(req.query.search || '').trim();
  const where = [];
  const params = [];
  if (GARAGE_STATUSES.includes(status)) {
    where.push('g.status = ?');
    params.push(status);
  }
  if (search) {
    where.push('(g.name LIKE ? OR g.area LIKE ? OR g.address LIKE ? OR u.full_name LIKE ? OR u.email LIKE ?)');
    const like = likeTerm(search);
    params.push(like, like, like, like, like);
  }

  // Oldest pending request first, so the queue is handled in order.
  const [rows] = await getPool().query(
    `${GARAGE_SELECT}
      ${where.length ? `WHERE ${where.join(' AND ')}` : ''}
      ORDER BY g.status = 'pending' DESC,
               CASE WHEN g.status = 'pending' THEN g.created_at END ASC,
               g.name
      LIMIT 200`,
    params,
  );
  res.json({ garages: rows.map((r) => toAdminGarage(r)) });
});

// GET /api/admin/garages/:id
router.get('/garages/:id', async (req, res) => {
  const garage = await loadAdminGarage(getPool(), req.params.id);
  if (!garage) return res.status(404).json({ message: 'Garage not found.' });
  return res.json({ garage });
});

// POST /api/admin/garages/:id/status   body: { status: verified|rejected|suspended, note }
router.post('/garages/:id/status', async (req, res) => {
  const status = String((req.body || {}).status || '');
  const note = readNote(req.body);
  if (NOTE_REQUIRED.includes(status) && !note) {
    return res.status(400).json({
      message: 'Give a reason so the garage owner knows what to fix.',
      errors: { note: 'Enter a reason.' },
    });
  }

  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const [rows] = await conn.query('SELECT id, name, status FROM garages WHERE id = ? LIMIT 1 FOR UPDATE', [
      req.params.id,
    ]);
    const garage = rows[0];
    if (!garage) {
      await conn.rollback();
      return res.status(404).json({ message: 'Garage not found.' });
    }
    const action = (GARAGE_TRANSITIONS[garage.status] || {})[status];
    if (!action) {
      await conn.rollback();
      return res.status(409).json({ message: `A ${garage.status} garage can't be changed to "${status}".` });
    }

    if (status === 'verified') {
      await conn.query(
        `UPDATE garages SET status = 'verified', status_note = NULL, verified_by = ?, verified_at = NOW()
          WHERE id = ?`,
        [req.auth.userId, garage.id],
      );
    } else {
      await conn.query('UPDATE garages SET status = ?, status_note = ? WHERE id = ?', [status, note, garage.id]);
    }
    await logAction(conn, {
      actorId: req.auth.userId,
      action,
      targetType: 'garage',
      targetId: garage.id,
      targetLabel: garage.name,
      note,
    });
    await conn.commit();
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }

  return res.json({ garage: await loadAdminGarage(getPool(), req.params.id) });
});

// ---------------------------------------------------------------------------
// User management
// ---------------------------------------------------------------------------

// GET /api/admin/users?role=customer&status=inactive&search=alex
router.get('/users', async (req, res) => {
  const role = String(req.query.role || '');
  const status = String(req.query.status || '');
  const search = String(req.query.search || '').trim();
  const where = [];
  const params = [];
  if (USER_ROLES.includes(role)) {
    where.push('role = ?');
    params.push(role);
  }
  if (status === 'active' || status === 'inactive') {
    where.push('is_active = ?');
    params.push(status === 'active' ? 1 : 0);
  }
  if (search) {
    where.push('(full_name LIKE ? OR email LIKE ? OR phone LIKE ?)');
    const like = likeTerm(search);
    params.push(like, like, like);
  }
  const [rows] = await getPool().query(
    `SELECT id, full_name, email, phone, role, is_active, created_at FROM users
      ${where.length ? `WHERE ${where.join(' AND ')}` : ''}
      ORDER BY created_at DESC, id DESC
      LIMIT 200`,
    params,
  );
  res.json({ users: rows.map(toAdminUser) });
});

// POST /api/admin/users/:id/active   body: { is_active: true|false, note }
router.post('/users/:id/active', async (req, res) => {
  const body = req.body || {};
  if (typeof body.is_active !== 'boolean') {
    return res.status(400).json({ message: 'Send is_active as true or false.' });
  }
  const isActive = body.is_active;
  const note = readNote(body);
  if (!isActive && !note) {
    return res.status(400).json({ message: 'Give a reason for deactivating this account.', errors: { note: 'Enter a reason.' } });
  }

  const db = getPool();
  const [rows] = await db.query('SELECT * FROM users WHERE id = ? LIMIT 1', [req.params.id]);
  const user = rows[0];
  if (!user) return res.status(404).json({ message: 'User not found.' });
  if (user.id === req.auth.userId) {
    return res.status(409).json({ message: "You can't deactivate your own account." });
  }
  if (user.role === 'admin') {
    return res.status(409).json({ message: "Admin accounts can't be changed here." });
  }

  if (Boolean(user.is_active) !== isActive) {
    await db.query('UPDATE users SET is_active = ? WHERE id = ?', [isActive, user.id]);
    await logAction(db, {
      actorId: req.auth.userId,
      action: isActive ? 'user_activated' : 'user_deactivated',
      targetType: 'user',
      targetId: user.id,
      targetLabel: `${user.full_name} (${user.email})`,
      note,
    });
  }
  return res.json({ user: toAdminUser({ ...user, is_active: isActive }) });
});

// ---------------------------------------------------------------------------
// Service catalogue
// ---------------------------------------------------------------------------

async function loadServices(db, id) {
  const [rows] = await db.query(
    `SELECT s.id, s.name, s.description, s.is_active,
            (SELECT COUNT(*) FROM garage_services gs WHERE gs.service_id = s.id) AS garage_count
       FROM services s
      ${id ? 'WHERE s.id = ?' : ''}
      ORDER BY s.name`,
    id ? [id] : [],
  );
  return rows.map((r) => ({
    id: r.id,
    name: r.name,
    description: r.description,
    is_active: Boolean(r.is_active),
    garage_count: Number(r.garage_count),
  }));
}

const duplicateName = (res) =>
  res.status(409).json({
    message: 'A service with this name already exists.',
    errors: { name: 'A service with this name already exists.' },
  });

// GET /api/admin/service-requests?status=pending|approved|rejected|all   -> { requests, pending }
// New services shops asked for. Pending ones come oldest first (answer in order).
router.get('/service-requests', async (req, res) => {
  const db = getPool();
  const status = ['pending', 'approved', 'rejected', 'withdrawn'].includes(req.query.status) ? req.query.status : 'pending';
  let requests = await loadServiceRequests(db, 'r.status = ?', [status]);
  if (status === 'pending') requests = requests.reverse();
  const [[{ n }]] = await db.query("SELECT COUNT(*) AS n FROM service_requests WHERE status = 'pending'");
  res.json({ requests, pending: Number(n) });
});

// POST /api/admin/service-requests/:id/approve
// body: { service_id }                 the shop's service already exists under another name
//    or { name, description, note }    add it to the catalogue (name may be tidied)
// Either way the shop then offers it at the price it asked with.
router.post('/service-requests/:id/approve', async (req, res) => {
  const body = req.body || {};
  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const [rows] = await conn.query('SELECT * FROM service_requests WHERE id = ? FOR UPDATE', [Number(req.params.id)]);
    const request = rows[0];
    if (!request) {
      await conn.rollback();
      return res.status(404).json({ message: 'Request not found.' });
    }
    if (request.status !== 'pending') {
      await conn.rollback();
      return res.status(409).json({ message: `This request was already ${request.status}.` });
    }
    let serviceId;
    let serviceName;
    let action;
    if (body.service_id != null && body.service_id !== '') {
      const [found] = await conn.query('SELECT id, name, is_active FROM services WHERE id = ?', [Number(body.service_id)]);
      if (!found.length) {
        await conn.rollback();
        return res.status(400).json({ message: 'Choose a service from the list.', errors: { service_id: 'Choose a service from the list.' } });
      }
      serviceId = found[0].id;
      serviceName = found[0].name;
      action = 'service_request_matched';
      // Matching to a hidden service makes it visible again.
      if (!found[0].is_active) await conn.query('UPDATE services SET is_active = 1 WHERE id = ?', [serviceId]);
    } else {
      const { errors, value } = validateService({
        name: body.name ?? request.name,
        description: body.description === undefined ? request.description : body.description,
      });
      if (Object.keys(errors).length) {
        await conn.rollback();
        return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
      }
      const [same] = await conn.query('SELECT id, name FROM services WHERE LOWER(name) = LOWER(?) LIMIT 1', [value.name]);
      if (same.length) {
        await conn.rollback();
        const msg = `"${same[0].name}" already exists. Choose it under "Already in the list" instead.`;
        return res.status(409).json({ message: msg, errors: { name: msg } });
      }
      const [created] = await conn.query('INSERT INTO services (name, description, is_active) VALUES (?, ?, 1)', [value.name, value.description]);
      serviceId = created.insertId;
      serviceName = value.name;
      action = 'service_request_approved';
    }
    // The shop now offers it at its price (an existing row for it keeps the shop's own price).
    await conn.query(
      `INSERT INTO garage_services (garage_id, service_id, starting_price, estimated_minutes, is_available)
       VALUES (?, ?, ?, ?, 1)
       ON DUPLICATE KEY UPDATE is_available = is_available`,
      [request.garage_id, serviceId, request.starting_price, request.estimated_minutes],
    );
    const note = readNote(body);
    await conn.query(
      `UPDATE service_requests SET status = 'approved', service_id = ?, admin_note = ?, reviewed_by_user_id = ?, reviewed_at = NOW()
        WHERE id = ?`,
      [serviceId, note, req.auth.userId, request.id],
    );
    const [[garage]] = await conn.query('SELECT name FROM garages WHERE id = ?', [request.garage_id]);
    await logAction(conn, {
      actorId: req.auth.userId,
      action,
      targetType: 'service',
      targetId: serviceId,
      targetLabel: serviceName,
      note: `Requested by ${garage.name} as "${request.name}"${note ? `: ${note}` : ''}`,
    });
    await conn.commit();
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
  const [request] = await loadServiceRequests(getPool(), 'r.id = ?', [Number(req.params.id)], 1);
  return res.json({ request });
});

// POST /api/admin/service-requests/:id/reject  body: { note }  (the shop sees the reason)
router.post('/service-requests/:id/reject', async (req, res) => {
  const note = readNote(req.body);
  if (!note) return res.status(400).json({ message: 'Tell the shop why.', errors: { note: 'Give a reason.' } });
  const db = getPool();
  const [rows] = await db.query('SELECT r.*, g.name AS garage_name FROM service_requests r JOIN garages g ON g.id = r.garage_id WHERE r.id = ?', [Number(req.params.id)]);
  const request = rows[0];
  if (!request) return res.status(404).json({ message: 'Request not found.' });
  const [result] = await db.query(
    `UPDATE service_requests SET status = 'rejected', admin_note = ?, reviewed_by_user_id = ?, reviewed_at = NOW()
      WHERE id = ? AND status = 'pending'`,
    [note, req.auth.userId, request.id],
  );
  if (!result.affectedRows) return res.status(409).json({ message: `This request was already ${request.status}.` });
  await logAction(db, {
    actorId: req.auth.userId,
    action: 'service_request_rejected',
    targetType: 'service_request',
    targetId: request.id,
    targetLabel: `${request.name} (${request.garage_name})`,
    note,
  });
  const [out] = await loadServiceRequests(db, 'r.id = ?', [request.id], 1);
  return res.json({ request: out });
});

// GET /api/admin/services   (includes hidden services)
router.get('/services', async (req, res) => {
  res.json({ services: await loadServices(getPool()) });
});

// POST /api/admin/services   body: { name, description }
router.post('/services', async (req, res) => {
  const { errors, value } = validateService(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }
  const db = getPool();
  let id;
  try {
    const [result] = await db.query('INSERT INTO services (name, description, is_active) VALUES (?, ?, ?)', [
      value.name,
      value.description,
      value.isActive ?? true,
    ]);
    id = result.insertId;
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') return duplicateName(res);
    throw err;
  }
  await logAction(db, { actorId: req.auth.userId, action: 'service_created', targetType: 'service', targetId: id, targetLabel: value.name });
  const [service] = await loadServices(db, id);
  return res.status(201).json({ service });
});

// PUT /api/admin/services/:id   body: { name, description, is_active }
// Hiding a service (is_active = false) removes it from the catalogue and from
// new bookings; garages keep their price so it comes back if re-enabled.
router.put('/services/:id', async (req, res) => {
  const { errors, value } = validateService(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }
  const db = getPool();
  const [rows] = await db.query('SELECT * FROM services WHERE id = ? LIMIT 1', [req.params.id]);
  const current = rows[0];
  if (!current) return res.status(404).json({ message: 'Service not found.' });

  const isActive = value.isActive ?? Boolean(current.is_active);
  try {
    await db.query('UPDATE services SET name = ?, description = ?, is_active = ? WHERE id = ?', [
      value.name,
      value.description,
      isActive,
      current.id,
    ]);
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') return duplicateName(res);
    throw err;
  }

  let action = 'service_updated';
  if (isActive !== Boolean(current.is_active)) action = isActive ? 'service_enabled' : 'service_hidden';
  await logAction(db, {
    actorId: req.auth.userId,
    action,
    targetType: 'service',
    targetId: current.id,
    targetLabel: value.name,
    note: current.name !== value.name ? `Renamed from "${current.name}"` : null,
  });
  const [service] = await loadServices(db, current.id);
  return res.json({ service });
});

module.exports = router;
