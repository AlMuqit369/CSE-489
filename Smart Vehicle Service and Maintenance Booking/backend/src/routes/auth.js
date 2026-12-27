const express = require('express');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const config = require('../config');
const { getPool } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { startAttempt } = require('../loginLimiter');
const {
  validateRegistration,
  validateLogin,
  normaliseEmail,
  normalisePhone,
} = require('../validation');

const router = express.Router();
const BCRYPT_ROUNDS = 10;

/** Shape of a user sent to the app. Never includes password_hash. */
function publicUser(row) {
  return {
    id: row.id,
    full_name: row.full_name,
    email: row.email,
    phone: row.phone,
    role: row.role,
    created_at: row.created_at,
  };
}

function signToken(user) {
  return jwt.sign({ sub: String(user.id), role: user.role }, config.jwtSecret, {
    expiresIn: config.jwtExpiresIn,
  });
}

// POST /api/auth/register
router.post('/register', async (req, res) => {
  const { errors, value } = validateRegistration(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  const db = getPool();

  // Friendly per-field messages for duplicates. The UNIQUE keys below still
  // protect against two sign-ups racing each other.
  const [existing] = await db.query(
    'SELECT email, phone FROM users WHERE email = ? OR phone = ?',
    [value.email, value.phone],
  );
  if (existing.length) {
    const dupErrors = {};
    if (existing.some((u) => u.email === value.email)) dupErrors.email = 'An account with this email already exists.';
    if (existing.some((u) => u.phone === value.phone)) dupErrors.phone = 'An account with this phone number already exists.';
    return res.status(409).json({ message: 'You already have an account. Try signing in.', errors: dupErrors });
  }

  const passwordHash = await bcrypt.hash(value.password, BCRYPT_ROUNDS);

  let insertId;
  try {
    const [result] = await db.query(
      'INSERT INTO users (full_name, email, phone, password_hash, role) VALUES (?, ?, ?, ?, ?)',
      [value.fullName, value.email, value.phone, passwordHash, value.role],
    );
    insertId = result.insertId;
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') {
      return res.status(409).json({ message: 'You already have an account. Try signing in.' });
    }
    throw err;
  }

  const [rows] = await db.query('SELECT * FROM users WHERE id = ?', [insertId]);
  const user = rows[0];
  return res.status(201).json({ token: signToken(user), user: publicUser(user) });
});

// POST /api/auth/login   body: { identifier: email or phone, password }
router.post('/login', async (req, res) => {
  const { errors, value } = validateLogin(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  const isEmail = value.identifier.includes('@');
  const lookup = isEmail ? normaliseEmail(value.identifier) : normalisePhone(value.identifier);
  const column = isEmail ? 'email' : 'phone';

  const attempt = startAttempt(req.ip, lookup);
  if (attempt.blockedSeconds) {
    const minutes = Math.ceil(attempt.blockedSeconds / 60);
    res.set('Retry-After', String(attempt.blockedSeconds));
    return res.status(429).json({
      message: `Too many failed sign-ins. Try again in ${minutes} minute${minutes === 1 ? '' : 's'}.`,
    });
  }

  const [rows] = await getPool().query(`SELECT * FROM users WHERE ${column} = ? LIMIT 1`, [lookup]);
  const user = rows[0];

  // Same message whether the account is missing or the password is wrong,
  // so the API does not reveal which emails/phones are registered.
  const passwordOk = user ? await bcrypt.compare(value.password, user.password_hash) : false;
  if (!user || !passwordOk) {
    return res.status(401).json({ message: 'Incorrect email/phone or password.' });
  }
  attempt.succeeded();
  if (!user.is_active) {
    return res.status(403).json({ message: 'This account has been deactivated. Contact support.' });
  }

  return res.json({ token: signToken(user), user: publicUser(user) });
});

// GET /api/auth/me   (used by the app to restore a saved session)
router.get('/me', requireAuth, async (req, res) => {
  const [rows] = await getPool().query('SELECT * FROM users WHERE id = ? LIMIT 1', [req.auth.userId]);
  const user = rows[0];
  if (!user || !user.is_active) {
    return res.status(401).json({ message: 'Your session has expired. Please sign in again.' });
  }
  return res.json({ user: publicUser(user) });
});

module.exports = router;
