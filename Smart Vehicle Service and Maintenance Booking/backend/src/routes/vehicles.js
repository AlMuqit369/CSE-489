const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { validateHistoryEntry, validateReminder, validateVehicle } = require('../validation');
const {
  loadHistory,
  loadHistoryEntry,
  loadReminder,
  loadReminders,
  raiseMileage,
  vehicleSummaries,
} = require('../maintenanceData');

// My Vehicles: a customer manages only their own vehicles, their service
// history and their maintenance reminders.
const router = express.Router();
router.use(requireAuth, requireRole('customer'));

const fieldErrors = (res, errors) => res.status(400).json({ message: 'Please fix the highlighted fields.', errors });

/** summary: last service date, most urgent reminder and how many are due (see vehicleSummaries). */
function toVehicle(row, summary = {}) {
  return {
    id: row.id,
    registration_number: row.registration_number,
    make: row.make,
    model: row.model,
    model_year: row.model_year,
    vehicle_type: row.vehicle_type,
    mileage_km: row.mileage_km,
    created_at: row.created_at,
    updated_at: row.updated_at,
    last_service_date: summary.last_service_date ?? null,
    next_reminder: summary.next_reminder ?? null,
    due_reminders: summary.due_reminders ?? 0,
  };
}

/** One vehicle with its summary, for responses. */
async function vehicleResponse(row) {
  const summaries = await vehicleSummaries(getPool(), [row]);
  return toVehicle(row, summaries.get(row.id));
}

const DUPLICATE = {
  message: 'This vehicle is already registered.',
  errors: { registration_number: 'This registration number is already registered.' },
};

async function findOwned(id, userId) {
  const [rows] = await getPool().query(
    'SELECT * FROM vehicles WHERE id = ? AND owner_user_id = ? LIMIT 1',
    [id, userId],
  );
  return rows[0];
}

// GET /api/vehicles
router.get('/', async (req, res) => {
  const [rows] = await getPool().query(
    'SELECT * FROM vehicles WHERE owner_user_id = ? ORDER BY created_at DESC, id DESC',
    [req.auth.userId],
  );
  const summaries = await vehicleSummaries(getPool(), rows);
  res.json({ vehicles: rows.map((r) => toVehicle(r, summaries.get(r.id))) });
});

// POST /api/vehicles
router.post('/', async (req, res) => {
  const { errors, value } = validateVehicle(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  try {
    const [result] = await getPool().query(
      `INSERT INTO vehicles (owner_user_id, registration_number, make, model, model_year, vehicle_type, mileage_km)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [req.auth.userId, value.registrationNumber, value.make, value.model, value.modelYear, value.vehicleType, value.mileageKm],
    );
    const vehicle = await findOwned(result.insertId, req.auth.userId);
    return res.status(201).json({ vehicle: await vehicleResponse(vehicle) });
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') return res.status(409).json(DUPLICATE);
    throw err;
  }
});

// PUT /api/vehicles/:id
router.put('/:id', async (req, res) => {
  const { errors, value } = validateVehicle(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  try {
    const [result] = await getPool().query(
      `UPDATE vehicles
          SET registration_number = ?, make = ?, model = ?, model_year = ?, vehicle_type = ?, mileage_km = ?
        WHERE id = ? AND owner_user_id = ?`,
      [value.registrationNumber, value.make, value.model, value.modelYear, value.vehicleType, value.mileageKm,
        req.params.id, req.auth.userId],
    );
    if (!result.affectedRows) return res.status(404).json({ message: 'Vehicle not found.' });
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') return res.status(409).json(DUPLICATE);
    throw err;
  }

  const vehicle = await findOwned(req.params.id, req.auth.userId);
  return res.json({ vehicle: await vehicleResponse(vehicle) });
});

// DELETE /api/vehicles/:id
router.delete('/:id', async (req, res) => {
  // Keep service history: a vehicle that has bookings can't be removed.
  const [[{ n }]] = await getPool().query('SELECT COUNT(*) AS n FROM bookings WHERE vehicle_id = ?', [req.params.id]);
  if (n > 0) {
    return res.status(409).json({ message: 'This vehicle has bookings, so it can\'t be removed. Its service history is kept.' });
  }

  const [result] = await getPool().query(
    'DELETE FROM vehicles WHERE id = ? AND owner_user_id = ?',
    [req.params.id, req.auth.userId],
  );
  if (!result.affectedRows) return res.status(404).json({ message: 'Vehicle not found.' });
  return res.status(204).end();
});

// --- Mileage -------------------------------------------------------------------

// PATCH /api/vehicles/:id/mileage   body: { mileage_km }
// The odometer reading reminders are measured against. It only goes up here;
// a typo can be fixed with PUT /api/vehicles/:id.
router.patch('/:id/mileage', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const km = Number((req.body || {}).mileage_km);
  if (!Number.isInteger(km) || km < 0 || km > 2000000) {
    return fieldErrors(res, { mileage_km: 'Enter the odometer in km (0 - 2,000,000).' });
  }
  if (vehicle.mileage_km != null && km < vehicle.mileage_km) {
    return fieldErrors(res, {
      mileage_km: `It was ${vehicle.mileage_km.toLocaleString('en-US')} km. To fix a mistake, edit the vehicle.`,
    });
  }
  await getPool().query('UPDATE vehicles SET mileage_km = ? WHERE id = ?', [km, vehicle.id]);
  return res.json({ vehicle: await vehicleResponse(await findOwned(vehicle.id, req.auth.userId)) });
});

// --- Service history -----------------------------------------------------------

// GET /api/vehicles/:id/history   newest first
router.get('/:id/history', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  return res.json({ vehicle: await vehicleResponse(vehicle), history: await loadHistory(getPool(), vehicle.id) });
});

// POST /api/vehicles/:id/history   (a service done outside the app)
// body: { title, service_date, odometer_km, garage_name, cost, warranty_until, notes }
router.post('/:id/history', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const { errors, value } = validateHistoryEntry(req.body || {});
  if (Object.keys(errors).length) return fieldErrors(res, errors);
  const db = getPool();
  const [result] = await db.query(
    `INSERT INTO service_history (vehicle_id, garage_name, title, notes, service_date, odometer_km, cost, warranty_until, source)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'manual')`,
    [vehicle.id, value.garageName, value.title, value.notes, value.serviceDate, value.odometerKm, value.cost, value.warrantyUntil],
  );
  if (value.odometerKm != null) await raiseMileage(db, vehicle.id, value.odometerKm);
  return res.status(201).json({
    entry: await loadHistoryEntry(db, vehicle.id, result.insertId),
    vehicle: await vehicleResponse(await findOwned(vehicle.id, req.auth.userId)),
  });
});

/** The entry, if it is one the customer wrote; otherwise sends the error and returns null. */
async function editableEntry(req, res, vehicle) {
  const entry = await loadHistoryEntry(getPool(), vehicle.id, req.params.entryId);
  if (!entry) {
    res.status(404).json({ message: 'History entry not found.' });
    return null;
  }
  if (entry.source !== 'manual') {
    res.status(409).json({ message: 'Services booked through the app are recorded by the garage and cannot be changed.' });
    return null;
  }
  return entry;
}

// PUT /api/vehicles/:id/history/:entryId   (manual entries only)   same body as POST
router.put('/:id/history/:entryId', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const entry = await editableEntry(req, res, vehicle);
  if (!entry) return undefined;
  const { errors, value } = validateHistoryEntry(req.body || {});
  if (Object.keys(errors).length) return fieldErrors(res, errors);
  const db = getPool();
  await db.query(
    `UPDATE service_history
        SET garage_name = ?, title = ?, notes = ?, service_date = ?, odometer_km = ?, cost = ?, warranty_until = ?
      WHERE id = ?`,
    [value.garageName, value.title, value.notes, value.serviceDate, value.odometerKm, value.cost, value.warrantyUntil, entry.id],
  );
  if (value.odometerKm != null) await raiseMileage(db, vehicle.id, value.odometerKm);
  return res.json({
    entry: await loadHistoryEntry(db, vehicle.id, entry.id),
    vehicle: await vehicleResponse(await findOwned(vehicle.id, req.auth.userId)),
  });
});

// DELETE /api/vehicles/:id/history/:entryId   (manual entries only)
router.delete('/:id/history/:entryId', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const entry = await editableEntry(req, res, vehicle);
  if (!entry) return undefined;
  await getPool().query('DELETE FROM service_history WHERE id = ?', [entry.id]);
  return res.status(204).end();
});

// --- Maintenance reminders -----------------------------------------------------

// GET /api/vehicles/:id/reminders   { vehicle, reminders (active, most urgent first), completed (last 20) }
router.get('/:id/reminders', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const { active, completed } = await loadReminders(getPool(), vehicle);
  return res.json({ vehicle: await vehicleResponse(vehicle), reminders: active, completed });
});

// POST /api/vehicles/:id/reminders
// body: { title, due_date, due_odometer_km, repeat_months, repeat_km, notes }
router.post('/:id/reminders', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const { errors, value } = validateReminder(req.body || {}, vehicle.mileage_km);
  if (Object.keys(errors).length) return fieldErrors(res, errors);
  const db = getPool();
  const [result] = await db.query(
    `INSERT INTO maintenance_reminders (vehicle_id, title, notes, due_date, due_odometer_km, repeat_months, repeat_km)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
    [vehicle.id, value.title, value.notes, value.dueDate, value.dueOdometerKm, value.repeatMonths, value.repeatKm],
  );
  return res.status(201).json({ reminder: await loadReminder(db, vehicle, result.insertId) });
});

async function activeReminder(req, res, vehicle) {
  const reminder = await loadReminder(getPool(), vehicle, req.params.reminderId);
  if (!reminder) {
    res.status(404).json({ message: 'Reminder not found.' });
    return null;
  }
  if (reminder.status !== 'active') {
    res.status(409).json({ message: 'This reminder is already done.' });
    return null;
  }
  return reminder;
}

// PUT /api/vehicles/:id/reminders/:reminderId   same body as POST
router.put('/:id/reminders/:reminderId', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const reminder = await activeReminder(req, res, vehicle);
  if (!reminder) return undefined;
  const { errors, value } = validateReminder(req.body || {}, vehicle.mileage_km);
  if (Object.keys(errors).length) return fieldErrors(res, errors);
  const db = getPool();
  await db.query(
    `UPDATE maintenance_reminders
        SET title = ?, notes = ?, due_date = ?, due_odometer_km = ?, repeat_months = ?, repeat_km = ?
      WHERE id = ?`,
    [value.title, value.notes, value.dueDate, value.dueOdometerKm, value.repeatMonths, value.repeatKm, reminder.id],
  );
  return res.json({ reminder: await loadReminder(db, vehicle, reminder.id) });
});

// DELETE /api/vehicles/:id/reminders/:reminderId
router.delete('/:id/reminders/:reminderId', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const [result] = await getPool().query('DELETE FROM maintenance_reminders WHERE id = ? AND vehicle_id = ?', [
    req.params.reminderId,
    vehicle.id,
  ]);
  if (!result.affectedRows) return res.status(404).json({ message: 'Reminder not found.' });
  return res.status(204).end();
});

// POST /api/vehicles/:id/reminders/:reminderId/complete
// body: { odometer_km, add_to_history }
// Marks it done (raising the vehicle's mileage to the reading given). A
// repeating reminder schedules the next one from today and from that reading.
// add_to_history also logs it as a service done today.
router.post('/:id/reminders/:reminderId/complete', async (req, res) => {
  const vehicle = await findOwned(req.params.id, req.auth.userId);
  if (!vehicle) return res.status(404).json({ message: 'Vehicle not found.' });
  const body = req.body || {};
  const rawKm = body.odometer_km;
  const km = rawKm === undefined || rawKm === null || rawKm === '' ? null : Number(rawKm);
  if (km !== null && (!Number.isInteger(km) || km < 0 || km > 2000000)) {
    return fieldErrors(res, { odometer_km: 'Enter the odometer in km (0 - 2,000,000).' });
  }
  if (km !== null && vehicle.mileage_km != null && km < vehicle.mileage_km) {
    return fieldErrors(res, { odometer_km: `The vehicle is already at ${vehicle.mileage_km.toLocaleString('en-US')} km.` });
  }

  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const [locked] = await conn.query(
      "SELECT * FROM maintenance_reminders WHERE id = ? AND vehicle_id = ? FOR UPDATE",
      [req.params.reminderId, vehicle.id],
    );
    const r = locked[0];
    if (!r || r.status !== 'active') {
      await conn.rollback();
      return res.status(r ? 409 : 404).json({ message: r ? 'This reminder is already done.' : 'Reminder not found.' });
    }
    if (km !== null) await raiseMileage(conn, vehicle.id, km);
    const reading = km ?? vehicle.mileage_km;
    await conn.query(
      "UPDATE maintenance_reminders SET status = 'completed', completed_at = NOW(), completed_odometer_km = ? WHERE id = ?",
      [reading, r.id],
    );
    let nextId = null;
    if (r.repeat_months || r.repeat_km) {
      const nextKm = r.repeat_km ? (reading ?? r.due_odometer_km) + r.repeat_km : null;
      const [created] = await conn.query(
        `INSERT INTO maintenance_reminders (vehicle_id, title, notes, due_date, due_odometer_km, repeat_months, repeat_km)
         VALUES (?, ?, ?, IF(? IS NULL, NULL, DATE_ADD(CURDATE(), INTERVAL ? MONTH)), ?, ?, ?)`,
        [vehicle.id, r.title, r.notes, r.repeat_months, r.repeat_months, nextKm, r.repeat_months, r.repeat_km],
      );
      nextId = created.insertId;
    }
    if (body.add_to_history === true) {
      await conn.query(
        `INSERT INTO service_history (vehicle_id, title, notes, service_date, odometer_km, source)
         VALUES (?, ?, ?, CURDATE(), ?, 'manual')`,
        [vehicle.id, r.title, r.notes, reading],
      );
    }
    await conn.commit();

    const updated = await findOwned(vehicle.id, req.auth.userId);
    return res.json({
      reminder: await loadReminder(conn, updated, r.id),
      next_reminder: nextId ? await loadReminder(conn, updated, nextId) : null,
      vehicle: await vehicleResponse(updated),
    });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
});

module.exports = router;
