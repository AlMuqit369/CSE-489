const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { validateVehicle } = require('../validation');

// My Vehicles: a customer manages only their own vehicles.
const router = express.Router();
router.use(requireAuth, requireRole('customer'));

function toVehicle(row) {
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
  };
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
  res.json({ vehicles: rows.map(toVehicle) });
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
    return res.status(201).json({ vehicle: toVehicle(vehicle) });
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
  return res.json({ vehicle: toVehicle(vehicle) });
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

module.exports = router;
