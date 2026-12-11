const jwt = require('jsonwebtoken');
const config = require('../config');
const { getPool } = require('../db');

/**
 * Requires a valid "Authorization: Bearer <token>" header for an account that
 * is still active. On success, sets req.auth = { userId, role }.
 *
 * The account is read from the database on every request, so when an admin
 * deactivates a user their saved token stops working straight away (it does
 * not stay valid until it expires).
 */
async function requireAuth(req, res, next) {
  const header = req.get('authorization') || '';
  const [scheme, token] = header.split(' ');
  if (scheme !== 'Bearer' || !token) {
    return res.status(401).json({ message: 'Please sign in to continue.' });
  }

  let payload;
  try {
    payload = jwt.verify(token, config.jwtSecret);
  } catch {
    return res.status(401).json({ message: 'Your session has expired. Please sign in again.' });
  }

  const [rows] = await getPool().query('SELECT id, role, is_active FROM users WHERE id = ? LIMIT 1', [
    Number(payload.sub),
  ]);
  const user = rows[0];
  if (!user) {
    return res.status(401).json({ message: 'Your session has expired. Please sign in again.' });
  }
  if (!user.is_active) {
    return res.status(401).json({ message: 'This account has been deactivated. Contact support.' });
  }

  // Garage owners with several branches say which one they are working on.
  const garageId = Number.parseInt(req.get('x-garage-id'), 10);
  req.auth = { userId: user.id, role: user.role, garageId: garageId > 0 ? garageId : null };
  return next();
}

/** Restricts a route to the given roles. Use after requireAuth. */
function requireRole(...roles) {
  return (req, res, next) => {
    if (!req.auth || !roles.includes(req.auth.role)) {
      return res.status(403).json({ message: 'You do not have permission to do that.' });
    }
    return next();
  };
}

module.exports = { requireAuth, requireRole };
