const crypto = require('crypto');
const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { validateInspection, validateQuotation } = require('../validation');
const { effectiveStatus, loadInspection, loadQuotations } = require('../quotationData');

// Service booking: customers book a garage service for one of their vehicles;
// garage owners accept, reject, start and complete bookings.
//
// Inspection & quotation: after confirming, the garage can inspect the car,
// write a report and send an itemised quotation. The customer approves it,
// asks for changes or declines it. Repair starts only after approval, and
// extra work during a repair needs a new, approved quotation version.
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

// Who may move a booking from one status to another with POST /:id/status.
// (quotation_pending is reached by sending a quotation, and left by the
// customer's answer, not through this table.)
const TRANSITIONS = {
  customer: {
    pending: ['cancelled'],
    confirmed: ['cancelled'],
  },
  garage_owner: {
    pending: ['confirmed', 'rejected'],
    // Simple jobs at the listed price can start straight away; anything that
    // needs a price goes through inspection and a quotation.
    confirmed: ['inspection', 'in_progress', 'cancelled'],
    inspection: ['cancelled'],
    quotation_pending: ['cancelled'],
    approved: ['in_progress', 'cancelled'],
    in_progress: ['completed'],
  },
};

// The garage may send a (new) quotation while the booking is in one of these.
const QUOTABLE = ['inspection', 'quotation_pending', 'approved', 'in_progress'];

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

/** Loads a verified garage that customers can book, with one of its available services. */
async function loadBookable(conn, garageId, serviceId, { lock = false } = {}) {
  const [garages] = await conn.query(
    `SELECT * FROM garages WHERE id = ? AND status = 'verified' LIMIT 1 ${lock ? 'FOR UPDATE' : ''}`,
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
         u.full_name AS customer_name, u.phone AS customer_phone,
         (SELECT q.grand_total FROM quotations q
           WHERE q.booking_id = b.id AND q.status IN ('sent', 'approved')
           ORDER BY q.version DESC LIMIT 1) AS quotation_total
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
    quotation_total: row.quotation_total == null ? null : Number(row.quotation_total),
    next_statuses: nextStatuses(row, auth),
  };
  if (history) out.history = history;
  return out;
}

/**
 * Full booking for the details screen: timeline, inspection report,
 * quotation versions and what the current user may do with them.
 */
async function detailed(conn, row, auth) {
  const [history, inspection, quotations] = await Promise.all([
    historyFor(conn, row.id),
    loadInspection(conn, row.id),
    loadQuotations(conn, row.id),
  ]);
  const isOwner = auth.role === 'garage_owner' && row.garage_owner_id === auth.userId;
  const isCustomer = auth.role === 'customer' && row.customer_user_id === auth.userId;
  const latest = quotations[0];
  return {
    ...toBooking(row, auth, history),
    inspection,
    quotations,
    can_edit_inspection: isOwner && row.status === 'inspection',
    can_send_quotation: isOwner && Boolean(inspection) && QUOTABLE.includes(row.status),
    respondable_quotation_id:
      isCustomer && row.status === 'quotation_pending' && latest && latest.status === 'sent' ? latest.id : null,
  };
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
    return res.status(201).json({ booking: await detailed(conn, row, req.auth) });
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
  return res.json({ booking: await detailed(db, row, req.auth) });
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
    // A cancelled job's unanswered quotation can no longer be approved.
    if (status === 'cancelled') {
      await conn.query("UPDATE quotations SET status = 'expired' WHERE booking_id = ? AND status = 'sent'", [row.id]);
    }
    await conn.commit();

    const updated = await findVisible(conn, row.id, req.auth);
    return res.json({ booking: await detailed(conn, updated, req.auth) });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
});

// ---------------------------------------------------------------------------
// Inspection & quotation
// ---------------------------------------------------------------------------

const bdt = (n) => `BDT ${Number(n).toLocaleString('en-US', { maximumFractionDigits: 2 })}`;

/**
 * Runs `work(conn, booking)` in a transaction with the booking row locked, so
 * two requests can't change the same booking at once. `work` returns
 * [status, body] for an error, or nothing on success; the updated booking is
 * then sent back.
 */
async function withLockedBooking(req, res, work) {
  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const [locked] = await conn.query('SELECT id FROM bookings WHERE id = ? FOR UPDATE', [req.params.id]);
    const row = locked.length ? await findVisible(conn, req.params.id, req.auth) : null;
    if (!row) {
      await conn.rollback();
      return res.status(404).json({ message: 'Booking not found.' });
    }
    const failure = await work(conn, row);
    if (failure) {
      await conn.rollback();
      return res.status(failure[0]).json(failure[1]);
    }
    await conn.commit();
    const updated = await findVisible(conn, row.id, req.auth);
    return res.json({ booking: await detailed(conn, updated, req.auth) });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

async function addHistory(conn, bookingId, userId, oldStatus, newStatus, note) {
  await conn.query(
    'INSERT INTO booking_status_history (booking_id, changed_by_user_id, old_status, new_status, note) VALUES (?, ?, ?, ?, ?)',
    [bookingId, userId, oldStatus, newStatus, note ? String(note).slice(0, 500) : null],
  );
}

const isGarageOf = (row, auth) => auth.role === 'garage_owner' && row.garage_owner_id === auth.userId;

// PUT /api/bookings/:id/inspection   (garage owner, while the booking is in "inspection")
// body: { summary, odometer_km, findings: [{ item_name, condition: good|attention|urgent, notes, recommended_action }] }
router.put('/:id/inspection', requireRole('garage_owner'), async (req, res) => {
  const { errors, value } = validateInspection(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  return withLockedBooking(req, res, async (conn, row) => {
    if (!isGarageOf(row, req.auth)) return [404, { message: 'Booking not found.' }];
    if (row.status !== 'inspection') {
      return [409, { message: 'Start the inspection first. The report can be edited while the booking is in inspection.' }];
    }

    const [existing] = await conn.query('SELECT id FROM inspections WHERE booking_id = ? LIMIT 1', [row.id]);
    let inspectionId = existing[0] && existing[0].id;
    if (inspectionId) {
      await conn.query(
        'UPDATE inspections SET summary = ?, odometer_km = ?, inspected_by_user_id = ?, inspected_at = NOW() WHERE id = ?',
        [value.summary, value.odometerKm, req.auth.userId, inspectionId],
      );
      await conn.query('DELETE FROM inspection_findings WHERE inspection_id = ?', [inspectionId]);
    } else {
      const [result] = await conn.query(
        'INSERT INTO inspections (booking_id, inspected_by_user_id, summary, odometer_km) VALUES (?, ?, ?, ?)',
        [row.id, req.auth.userId, value.summary, value.odometerKm],
      );
      inspectionId = result.insertId;
    }
    if (value.findings.length) {
      await conn.query(
        `INSERT INTO inspection_findings (inspection_id, item_name, item_condition, notes, recommended_action, sort_order)
         VALUES ?`,
        [value.findings.map((f, i) => [inspectionId, f.itemName, f.condition, f.notes, f.recommendedAction, i])],
      );
    }
    // Keep the vehicle's mileage up to date (never lower it).
    if (value.odometerKm != null) {
      await conn.query(
        'UPDATE vehicles SET mileage_km = ? WHERE id = ? AND (mileage_km IS NULL OR mileage_km < ?)',
        [value.odometerKm, row.vehicle_id, value.odometerKm],
      );
    }
    const urgent = value.findings.filter((f) => f.condition === 'urgent').length;
    await addHistory(conn, row.id, req.auth.userId, row.status, row.status,
      `Inspection report ${existing[0] ? 'updated' : 'saved'}${urgent ? ` (${urgent} urgent item${urgent === 1 ? '' : 's'})` : ''}`);
    return null;
  });
});

// POST /api/bookings/:id/quotations   (garage owner) - sends a new quotation version
// body: { items: [{ item_type: labor|part|fee, description, quantity, unit_price }],
//         tax_percent, estimated_minutes, valid_days, garage_note }
router.post('/:id/quotations', requireRole('garage_owner'), async (req, res) => {
  const { errors, value } = validateQuotation(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  return withLockedBooking(req, res, async (conn, row) => {
    if (!isGarageOf(row, req.auth)) return [404, { message: 'Booking not found.' }];
    if (!QUOTABLE.includes(row.status)) {
      return [409, { message: `A quotation can't be sent while the booking is ${row.status.replace('_', ' ')}.` }];
    }
    const [insp] = await conn.query('SELECT id FROM inspections WHERE booking_id = ? LIMIT 1', [row.id]);
    if (!insp.length) return [409, { message: 'Save the inspection report before sending a quotation.' }];

    const [[{ last }]] = await conn.query('SELECT COALESCE(MAX(version), 0) AS last FROM quotations WHERE booking_id = ?', [row.id]);
    const version = Number(last) + 1;
    // A quotation for extra work (the job was already approved or started)
    // remembers where to go back to if the customer turns it down. When
    // re-quoting while waiting for an answer, keep the earlier version's value.
    let resumeStatus = null;
    if (row.status === 'approved' || row.status === 'in_progress') {
      resumeStatus = row.status;
    } else if (row.status === 'quotation_pending') {
      const [[prev]] = await conn.query(
        "SELECT resume_status FROM quotations WHERE booking_id = ? AND status = 'sent' ORDER BY version DESC LIMIT 1",
        [row.id],
      );
      resumeStatus = (prev && prev.resume_status) || null;
    }

    // An unanswered older version can no longer be approved.
    await conn.query("UPDATE quotations SET status = 'expired' WHERE booking_id = ? AND status = 'sent'", [row.id]);
    const [result] = await conn.query(
      `INSERT INTO quotations
         (booking_id, version, created_by_user_id, status, labor_total, parts_total, other_charges, tax_percent,
          tax_amount, grand_total, estimated_minutes, valid_until, garage_note, resume_status, sent_at)
       VALUES (?, ?, ?, 'sent', ?, ?, ?, ?, ?, ?, ?, DATE_ADD(NOW(), INTERVAL ? DAY), ?, ?, NOW())`,
      [row.id, version, req.auth.userId, value.laborTotal, value.partsTotal, value.otherCharges, value.taxPercent,
        value.taxAmount, value.grandTotal, value.estimatedMinutes, value.validDays, value.garageNote, resumeStatus],
    );
    await conn.query(
      'INSERT INTO quotation_items (quotation_id, item_type, description, quantity, unit_price, line_total, sort_order) VALUES ?',
      [value.items.map((it, i) => [result.insertId, it.type, it.description, it.quantity, it.unitPrice, it.lineTotal, i])],
    );
    await conn.query("UPDATE bookings SET status = 'quotation_pending' WHERE id = ?", [row.id]);
    await addHistory(conn, row.id, req.auth.userId, row.status, 'quotation_pending',
      `Quotation v${version} sent: ${bdt(value.grandTotal)}${resumeStatus ? ' (extra work)' : ''}`);
    return null;
  });
});

// POST /api/bookings/:id/quotations/:quotationId/respond   (customer)
// body: { action: approve | revise | reject, note }   (note required for revise)
router.post('/:id/quotations/:quotationId/respond', requireRole('customer'), async (req, res) => {
  const action = String((req.body || {}).action || '');
  const note = String((req.body || {}).note || '').trim().slice(0, 1000) || null;
  if (!['approve', 'revise', 'reject'].includes(action)) {
    return res.status(400).json({ message: 'Choose approve, revise or reject.' });
  }
  if (action === 'revise' && !note) {
    return res.status(400).json({ message: 'Tell the garage what to change.', errors: { note: 'Describe the changes you want.' } });
  }

  return withLockedBooking(req, res, async (conn, row) => {
    if (row.customer_user_id !== req.auth.userId) return [404, { message: 'Booking not found.' }];
    const [qs] = await conn.query('SELECT * FROM quotations WHERE booking_id = ? ORDER BY version DESC LIMIT 1', [row.id]);
    const q = qs[0];
    if (!q || q.id !== Number(req.params.quotationId)) {
      return [409, { message: 'This is not the latest quotation. Pull down to refresh.' }];
    }
    if (row.status !== 'quotation_pending' || q.status !== 'sent') {
      return [409, { message: 'This quotation has already been answered.' }];
    }
    if (effectiveStatus(q) === 'expired') {
      return [409, { message: 'This quotation has expired. Ask the garage to send a new one.' }];
    }

    const newQuoteStatus = { approve: 'approved', revise: 'revision_requested', reject: 'rejected' }[action];
    // Turning down extra work goes back to the already-approved job; turning
    // down the first quotation goes back to inspection (revise) or ends it.
    let bookingStatus;
    if (action === 'approve') bookingStatus = 'approved';
    else if (q.resume_status) bookingStatus = q.resume_status;
    else bookingStatus = action === 'revise' ? 'inspection' : 'cancelled';
    // A repair that was paused for extra work carries on once it is approved.
    if (action === 'approve' && q.resume_status === 'in_progress') bookingStatus = 'in_progress';

    await conn.query(
      `UPDATE quotations SET status = ?, customer_response_note = ?, responded_by_user_id = ?, responded_at = NOW()
        WHERE id = ?`,
      [newQuoteStatus, note, req.auth.userId, q.id],
    );
    await conn.query('UPDATE bookings SET status = ? WHERE id = ?', [bookingStatus, row.id]);
    const total = bdt(q.grand_total);
    const label = {
      approve: `Quotation v${q.version} approved (${total})`,
      revise: `Changes requested on quotation v${q.version}`,
      reject: `Quotation v${q.version} declined`,
    }[action];
    await addHistory(conn, row.id, req.auth.userId, row.status, bookingStatus, note ? `${label}: ${note}` : label);
    return null;
  });
});

module.exports = router;
