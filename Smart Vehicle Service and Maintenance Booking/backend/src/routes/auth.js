const express = require('express');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const config = require('../config');
const { getPool } = require('../db');
const { requireAuth } = require('../middleware/auth');
const {
  startAttempt, forgetFailures, countCodeRequest, countCodeTry,
} = require('../loginLimiter');
const { sendCodeLater, useCode } = require('../emailCodes');
const {
  validateRegistration,
  validateLogin,
  validatePasswordReset,
  emailError,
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
    email_verified: row.email_verified_at !== null,
    created_at: row.created_at,
  };
}

function signToken(user) {
  return jwt.sign({ sub: String(user.id), role: user.role, v: user.token_version }, config.jwtSecret, {
    expiresIn: config.jwtExpiresIn,
  });
}

/** An email or phone number as typed -> the users column and value to look for. */
function accountLookup(identifier) {
  return identifier.includes('@')
    ? { column: 'email', lookup: normaliseEmail(identifier) }
    : { column: 'phone', lookup: normalisePhone(identifier) };
}

function tooMany(res, what, seconds) {
  const minutes = Math.ceil(seconds / 60);
  const wait = minutes > 90 ? `${Math.ceil(minutes / 60)} hours` : `${minutes} minute${minutes === 1 ? '' : 's'}`;
  res.set('Retry-After', String(seconds));
  return res.status(429).json({ message: `Too many ${what}. Try again in ${wait}.` });
}

function wrongCode(res) {
  const message = 'That code is wrong or has expired. Check the newest email, or send a new code.';
  return res.status(400).json({ message, errors: { code: message } });
}

// POST /api/auth/register   (also emails a code to verify the address)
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
  if (!countCodeRequest(req.ip, `verify:${user.id}`)) sendCodeLater(user, 'verify_email');
  return res.status(201).json({ token: signToken(user), user: publicUser(user) });
});

// POST /api/auth/login   body: { identifier: email or phone, password }
router.post('/login', async (req, res) => {
  const { errors, value } = validateLogin(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }

  const { column, lookup } = accountLookup(value.identifier);

  const attempt = startAttempt(req.ip, lookup);
  if (attempt.blockedSeconds) return tooMany(res, 'failed sign-ins', attempt.blockedSeconds);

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

// POST /api/auth/forgot-password   body: { identifier: email or phone }
// Emails a 6-digit code. The answer is the same, and just as quick, whether or
// not the account exists, so it does not reveal who is registered.
router.post('/forgot-password', async (req, res) => {
  const identifier = String((req.body || {}).identifier || '').trim();
  const { column, lookup } = accountLookup(identifier);
  if (!lookup) {
    const message = 'Enter your email or phone number.';
    return res.status(400).json({ message, errors: { identifier: message } });
  }
  const blockedSeconds = countCodeRequest(req.ip, lookup);
  if (blockedSeconds) return tooMany(res, 'codes requested', blockedSeconds);

  const [rows] = await getPool().query(`SELECT * FROM users WHERE ${column} = ? LIMIT 1`, [lookup]);
  sendCodeLater(rows[0], 'password_reset');
  return res.json({ message: 'If that account exists, a 6-digit code is on its way to its email address.' });
});

// POST /api/auth/reset-password   body: { identifier, code, password }
// Sets the new password, signs out every other device and signs in here.
router.post('/reset-password', async (req, res) => {
  const { errors, value } = validatePasswordReset(req.body || {});
  if (Object.keys(errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  }
  const blockedSeconds = countCodeTry(req.ip);
  if (blockedSeconds) return tooMany(res, 'tries', blockedSeconds);

  const { column, lookup } = accountLookup(value.identifier);
  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const [[user]] = await conn.query(`SELECT * FROM users WHERE ${column} = ? LIMIT 1`, [lookup]);
    const accepted = user && user.is_active && await useCode(conn, user, 'password_reset', value.code);
    if (!accepted) {
      await conn.commit(); // keeps the count of wrong guesses
      return wrongCode(res);
    }
    await conn.query(
      // The code came by email, so this also proves the address.
      `UPDATE users SET password_hash = ?, token_version = token_version + 1,
              email_verified_at = COALESCE(email_verified_at, NOW()) WHERE id = ?`,
      [await bcrypt.hash(value.password, BCRYPT_ROUNDS), user.id],
    );
    const [[updated]] = await conn.query('SELECT * FROM users WHERE id = ?', [user.id]);
    await conn.commit();
    forgetFailures(req.ip, [updated.email, updated.phone]);
    return res.json({ token: signToken(updated), user: publicUser(updated) });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
});

// POST /api/auth/verify-email/send   body: { email? }
// Emails a new verification code. Until it is verified, a mistyped address can
// be corrected by sending the right one.
router.post('/verify-email/send', requireAuth, async (req, res) => {
  const db = getPool();
  const [[user]] = await db.query('SELECT * FROM users WHERE id = ?', [req.auth.userId]);
  if (user.email_verified_at) return res.json({ user: publicUser(user) });

  const email = (req.body || {}).email == null ? user.email : normaliseEmail(req.body.email);
  const problem = emailError(email);
  if (problem) return res.status(400).json({ message: problem, errors: { email: problem } });
  const blockedSeconds = countCodeRequest(req.ip, `verify:${user.id}`);
  if (blockedSeconds) return tooMany(res, 'codes requested', blockedSeconds);

  if (email !== user.email) {
    try {
      await db.query('UPDATE users SET email = ? WHERE id = ? AND email_verified_at IS NULL', [email, user.id]);
    } catch (err) {
      if (err.code !== 'ER_DUP_ENTRY') throw err;
      const message = 'An account with this email already exists.';
      return res.status(409).json({ message, errors: { email: message } });
    }
    user.email = email;
  }
  sendCodeLater(user, 'verify_email');
  return res.json({ user: publicUser(user) });
});

// POST /api/auth/verify-email   body: { code }
router.post('/verify-email', requireAuth, async (req, res) => {
  const code = String((req.body || {}).code || '').replace(/\s/g, '');
  if (!/^\d{6}$/.test(code)) {
    const message = 'Enter the 6-digit code from the email.';
    return res.status(400).json({ message, errors: { code: message } });
  }
  const blockedSeconds = countCodeTry(req.ip);
  if (blockedSeconds) return tooMany(res, 'tries', blockedSeconds);

  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    // Locked so the address can't be changed while its code is checked.
    const [[user]] = await conn.query('SELECT * FROM users WHERE id = ? FOR UPDATE', [req.auth.userId]);
    if (!user.email_verified_at) {
      if (!await useCode(conn, user, 'verify_email', code)) {
        await conn.commit(); // keeps the count of wrong guesses
        return wrongCode(res);
      }
      await conn.query('UPDATE users SET email_verified_at = NOW() WHERE id = ?', [user.id]);
      user.email_verified_at = new Date();
    }
    await conn.commit();
    return res.json({ user: publicUser(user) });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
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
