const crypto = require('crypto');
const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');

// Service booking: customers book a garage service for one of their vehicles;
// garage owners accept, reject, start and complete bookings.
const router = express.Router();
router.use(requireAuth);

// --- Booking rules ----------------------------------------------------------

const SLOT_MINUTES = 30; // start times every 30 minutes
const DEFAULT_DURATION = 60; // when the garage didn't set a duration
const DEFAULT_HOURS = { opens_at: '09:00', closes_at: '18:00' };
const MAX_DAYS_AHEAD = 60;
// How many cars a garage can take in the same time window.
const SLOT_CAPACITY = Number(process.env.BOOKING_SLOT_CAPACITY) || 2;

// Bookings that still occupy a slot.
const ACTIVE = ['pending', 'confirmed', 'inspection', 'quotation_pending', 'approved', 'in_progress', 'ready_for_pickup'];

// Who may move a booking from one status to another.
const TRANSITIONS = {
  customer: {
    pending: ['cancelled'],
    confirmed: ['cancelled'],
  },
  garage_owner: {
    pending: ['confirmed', 'rejected'],
    confirmed: ['in_progress', 'cancelled'],
    in_progress: ['completed'],
  },
};

// --- Date helpers (all times are the garage's local wall-clock time) --------

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_RE = /^([01]\d|2[0-3]):([0-5]\d)$/;

const pad = (n) => String(n).padStart(2, '0');
const toMinutes = (hhmm) => Number(hhmm.slice(0, 2)) * 60 + Number(hhmm.slice(3, 5));
const toHHMM = (mins) => `${pad(Math.floor(mins / 60))}:${pad(mins % 60)}`;
const sqlDateTime = (d) =>
  `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:00`;
const ymd = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;

/** Parses "YYYY-MM-DD" into a local Date at midnight, or null if invalid. */
function parseDate(value) {
  if (!DATE_RE.test(value || '')) return null;
  const [y, m, d] = value.split('-').map(Number);
  const date = new Date(y, m - 1, d);
  return date.getFullYear() === y && date.getMonth() === m - 1 && date.getDate() === d ? date : null;
}

function atTime(day, minutes) {
  return new Date(day.getFullYear(), day.getMonth(), day.getDate(), 0, minutes);
}

function parseHours(raw) {
  let hours = raw;
  if (typeof raw === 'string') {
    try {
      hours = JSON.parse(raw);
    } catch {
      hours = null;
    }
  }
  return hours && TIME_RE.test(hours.opens_at || '') && TIME_RE.test(hours.closes_at || '') ? hours : DEFAULT_HOURS;
}

/** Checks the date is between today and MAX_DAYS_AHEAD. Returns an error message or null. */
function dateRangeError(day) {
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  const last = new Date(today);
  last.setDate(last.getDate() + MAX_DAYS_AHEAD);
  if (day < today) return 'Choose today or a later date.';
  if (day > last) return `You can book up to ${MAX_DAYS_AHEAD} days ahead.`;
  return null;
}

/**
 * Builds the list of start times for one day, marking each as available or
 * not (in the past, or the garage already has SLOT_CAPACITY cars then).
 * `conn` may be a transaction connection.
 */
async function buildSlots(conn, garage, day, durationMinutes) {
  const hours = parseHours(garage.opening_hours);
  const open = toMinutes(hours.opens_at);
  const close = toMinutes(hours.closes_at);
  const dayStart = atTime(day, 0);
  const dayEnd = atTime(day, 24 * 60);

  const [busy] = await conn.query(
    `SELECT scheduled_start, scheduled_end FROM bookings
      WHERE garage_id = ? AND status IN (?) AND scheduled_start < ? AND scheduled_end > ?`,
    [garage.id, ACTIVE, sqlDateTime(dayEnd), sqlDateTime(dayStart)],
  );

  const now = new Date();
  const slots = [];
  for (let m = open; m + durationMinutes <= close; m += SLOT_MINUTES) {
    const start = atTime(day, m);
    const end = atTime(day, m + durationMinutes);
    const overlapping = busy.filter((b) => b.scheduled_start < end && b.scheduled_end > start).length;
    let reason = null;
    if (start <= now) reason = 'past';
    else if (overlapping >= SLOT_CAPACITY) reason = 'full';
    slots.push({ time: toHHMM(m), available: !reason, reason, start, end });
  }
  return slots;
}

/** Loads a garage that customers can book, with one of its available services. */
async function loadBookable(conn, garageId, serviceId, { lock = false } = {}) {
  const [garages] = await conn.query(
    `SELECT * FROM garages WHERE id = ? AND status IN ('verified', 'pending') LIMIT 1 ${lock ? 'FOR UPDATE' : ''}`,
    [garageId],
  );
  const garage = garages[0];
  if (!garage) return { error: [404, 'Garage not found.'] };

  const [services] = await conn.query(
    `SELECT gs.id, gs.starting_price, gs.estimated_minutes, s.name
       FROM garage_services gs JOIN services s ON s.id = gs.service_id
      WHERE gs.garage_id = ? AND gs.service_id = ? AND gs.is_available = 1 AND s.is_active = 1
      LIMIT 1`,
    [garage.id, serviceId],
  );
  const service = services[0];
  if (!service) return { error: [400, 'This garage does not offer that service right now.'], field: 'service_id' };

  return { garage, service, duration: service.estimated_minutes || DEFAULT_DURATION };
}

// --- Output -----------------------------------------------------------------

const SELECT_BOOKING = `
  SELECT b.*,
         DATE_FORMAT(b.scheduled_start, '%Y-%m-%dT%H:%i') AS start_local,
         DATE_FORMAT(b.scheduled_end,   '%Y-%m-%dT%H:%i') AS end_local,
         g.name AS garage_name, g.area AS garage_area, g.address AS garage_address,
         g.business_phone AS garage_phone, g.owner_user_id AS garage_owner_id,
         v.registration_number, v.make, v.model, v.vehicle_type,
         u.full_name AS customer_name, u.phone AS customer_phone
    FROM bookings b
    JOIN garages g  ON g.id = b.garage_id
    JOIN vehicles v ON v.id = b.vehicle_id
    JOIN users u    ON u.id = b.customer_user_id`;

/** Which statuses the current user may move this booking to. */
function nextStatuses(row, auth) {
  const isCustomer = auth.role === 'customer' && row.customer_user_id === auth.userId;
  const isOwner = auth.role === 'garage_owner' && row.garage_owner_id === auth.userId;
  const role = isCustomer ? 'customer' : isOwner ? 'garage_owner' : null;
  return (role && TRANSITIONS[role][row.status]) || [];
}

function toBooking(row, auth, history) {
  const out = {
    id: row.id,
    booking_code: row.booking_code,
    status: row.status,
    scheduled_start: row.start_local,
    scheduled_end: row.end_local,
    service_name: row.service_name,
    starting_price: Number(row.starting_price),
    issue_description: row.issue_description,
    created_at: row.created_at,
    garage: {
      id: row.garage_id,
      name: row.garage_name,
      area: row.garage_area,
      address: row.garage_address,
      business_phone: row.garage_phone,
    },
    vehicle: {
      id: row.vehicle_id,
      registration_number: row.registration_number,
      make: row.make,
      model: row.model,
      vehicle_type: row.vehicle_type,
    },
    customer: { id: row.customer_user_id, full_name: row.customer_name, phone: row.customer_phone },
    next_statuses: nextStatuses(row, auth),
  };
  if (history) out.history = history;
  return out;
}

/** Loads one booking the current user is allowed to see, or undefined. */
async function findVisible(conn, id, auth) {
  const [rows] = await conn.query(
    `${SELECT_BOOKING} WHERE b.id = ? AND (b.customer_user_id = ? OR g.owner_user_id = ?) LIMIT 1`,
    [id, auth.userId, auth.userId],
  );
  return rows[0];
}

async function historyFor(conn, bookingId) {
  const [rows] = await conn.query(
    `SELECT h.old_status, h.new_status, h.note, h.changed_at, u.full_name AS changed_by, u.role AS changed_by_role
       FROM booking_status_history h LEFT JOIN users u ON u.id = h.changed_by_user_id
      WHERE h.booking_id = ? ORDER BY h.changed_at, h.id`,
    [bookingId],
  );
  return rows;
}

function newBookingCode() {
  const year = new Date().getFullYear();
  return `SVS-${year}-${crypto.randomBytes(3).toString('hex').toUpperCase()}`;
}

// --- Routes -----------------------------------------------------------------

// GET /api/bookings/availability?garage_id=1&service_id=2&date=2026-12-08
router.get('/availability', async (req, res) => {
  const day = parseDate(String(req.query.date || ''));
  if (!day) return res.status(400).json({ message: 'Choose a valid date.' });
  const rangeError = dateRangeError(day);
  if (rangeError) return res.status(400).json({ message: rangeError });

  const db = getPool();
  const found = await loadBookable(db, Number(req.query.garage_id), Number(req.query.service_id));
  if (found.error) return res.status(found.error[0]).json({ message: found.error[1] });

  const slots = await buildSlots(db, found.garage, day, found.duration);
  return res.json({
    date: ymd(day),
    duration_minutes: found.duration,
    slots: slots.map(({ time, available, reason }) => ({ time, available, reason })),
  });
});

// POST /api/bookings   (customer)
// body: { garage_id, service_id, vehicle_id, date: "YYYY-MM-DD", time: "HH:MM", issue_description }
router.post('/', requireRole('customer'), async (req, res) => {
  const body = req.body || {};
  const errors = {};
  const day = parseDate(String(body.date || ''));
  const time = String(body.time || '');
  const issue = String(body.issue_description || '').trim();

  if (!day) errors.date = 'Choose a date.';
  else if (dateRangeError(day)) errors.date = dateRangeError(day);
  if (!TIME_RE.test(time)) errors.time = 'Choose a time.';
  if (!Number(body.vehicle_id)) errors.vehicle_id = 'Choose a vehicle.';
  if (!Number(body.service_id)) errors.service_id = 'Choose a service.';
  if (issue.length > 1000) errors.issue_description = 'Keep the description under 1000 characters.';
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please complete the booking details.', errors });
  }

  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();

    // Lock the garage row so two customers can't take the last place in a slot at once.
    const found = await loadBookable(conn, Number(body.garage_id), Number(body.service_id), { lock: true });
    if (found.error) {
      await conn.rollback();
      return res.status(found.error[0]).json({
        message: found.error[1],
        ...(found.field ? { errors: { [found.field]: found.error[1] } } : {}),
      });
    }
    const { garage, service, duration } = found;

    const [vehicles] = await conn.query(
      'SELECT id FROM vehicles WHERE id = ? AND owner_user_id = ? LIMIT 1',
      [body.vehicle_id, req.auth.userId],
    );
    if (!vehicles.length) {
      await conn.rollback();
      return res.status(400).json({ message: 'Choose one of your vehicles.', errors: { vehicle_id: 'Choose one of your vehicles.' } });
    }

    const slot = (await buildSlots(conn, garage, day, duration)).find((s) => s.time === time);
    if (!slot) {
      await conn.rollback();
      return res.status(400).json({ message: 'That time is outside the garage\'s opening hours.', errors: { time: 'Choose another time.' } });
    }
    if (!slot.available) {
      await conn.rollback();
      const message = slot.reason === 'past' ? 'That time has already passed.' : 'That time is fully booked. Please choose another time.';
      return res.status(409).json({ message, errors: { time: message } });
    }

    // The same vehicle can't be in two places at once.
    const [clash] = await conn.query(
      `SELECT b.booking_code, g.name FROM bookings b JOIN garages g ON g.id = b.garage_id
        WHERE b.vehicle_id = ? AND b.status IN (?) AND b.scheduled_start < ? AND b.scheduled_end > ? LIMIT 1`,
      [body.vehicle_id, ACTIVE, sqlDateTime(slot.end), sqlDateTime(slot.start)],
    );
    if (clash.length) {
      await conn.rollback();
      const message = `This vehicle already has a booking at that time (${clash[0].booking_code} at ${clash[0].name}).`;
      return res.status(409).json({ message, errors: { vehicle_id: message } });
    }

    let bookingId;
    for (let attempt = 0; !bookingId; attempt++) {
      try {
        const [result] = await conn.query(
          `INSERT INTO bookings
             (booking_code, customer_user_id, garage_id, vehicle_id, garage_service_id, service_name,
              starting_price, scheduled_start, scheduled_end, issue_description)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          [newBookingCode(), req.auth.userId, garage.id, body.vehicle_id, service.id, service.name,
            service.starting_price, sqlDateTime(slot.start), sqlDateTime(slot.end), issue || null],
        );
        bookingId = result.insertId;
      } catch (err) {
        if (err.code !== 'ER_DUP_ENTRY' || attempt >= 4) throw err; // retry on a code collision
      }
    }
    await conn.query(
      'INSERT INTO booking_status_history (booking_id, changed_by_user_id, old_status, new_status, note) VALUES (?, ?, NULL, ?, ?)',
      [bookingId, req.auth.userId, 'pending', 'Booking requested'],
    );
    await conn.commit();

    const row = await findVisible(conn, bookingId, req.auth);
    return res.status(201).json({ booking: toBooking(row, req.auth, await historyFor(conn, bookingId)) });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
});

// GET /api/bookings   (customer: their bookings; garage owner: their garage's bookings)
router.get('/', requireRole('customer', 'garage_owner'), async (req, res) => {
  const column = req.auth.role === 'customer' ? 'b.customer_user_id' : 'g.owner_user_id';
  const [rows] = await getPool().query(
    `${SELECT_BOOKING} WHERE ${column} = ? ORDER BY b.scheduled_start DESC LIMIT 200`,
    [req.auth.userId],
  );
  res.json({ bookings: rows.map((r) => toBooking(r, req.auth)) });
});

// GET /api/bookings/:id
router.get('/:id', async (req, res) => {
  const db = getPool();
  const row = await findVisible(db, req.params.id, req.auth);
  if (!row) return res.status(404).json({ message: 'Booking not found.' });
  return res.json({ booking: toBooking(row, req.auth, await historyFor(db, row.id)) });
});

// POST /api/bookings/:id/status   body: { status, note }
router.post('/:id/status', async (req, res) => {
  const status = String((req.body || {}).status || '');
  const note = String((req.body || {}).note || '').trim().slice(0, 500) || null;

  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const row = await findVisible(conn, req.params.id, req.auth);
    if (!row) {
      await conn.rollback();
      return res.status(404).json({ message: 'Booking not found.' });
    }
    if (!nextStatuses(row, req.auth).includes(status)) {
      await conn.rollback();
      return res.status(409).json({ message: `This booking can't be changed to "${status}" right now.` });
    }

    // Only update if nobody changed it meanwhile.
    const [result] = await conn.query('UPDATE bookings SET status = ? WHERE id = ? AND status = ?', [status, row.id, row.status]);
    if (!result.affectedRows) {
      await conn.rollback();
      return res.status(409).json({ message: 'This booking was just updated. Pull down to refresh.' });
    }
    await conn.query(
      'INSERT INTO booking_status_history (booking_id, changed_by_user_id, old_status, new_status, note) VALUES (?, ?, ?, ?, ?)',
      [row.id, req.auth.userId, row.status, status, note],
    );
    await conn.commit();

    const updated = await findVisible(conn, row.id, req.auth);
    return res.json({ booking: toBooking(updated, req.auth, await historyFor(conn, row.id)) });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
});

module.exports = router;
