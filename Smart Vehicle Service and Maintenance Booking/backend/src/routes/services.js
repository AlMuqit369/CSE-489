const express = require('express');
const { getPool } = require('../db');
const { requireAuth } = require('../middleware/auth');

// Service catalogue (Oil change, Brake service, ...).
const router = express.Router();

// GET /api/services
router.get('/', requireAuth, async (req, res) => {
  const [rows] = await getPool().query(
    'SELECT id, name, description FROM services WHERE is_active = 1 ORDER BY name',
  );
  res.json({ services: rows });
});

module.exports = router;
