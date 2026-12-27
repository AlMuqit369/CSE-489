/**
 * Creates an admin account. Admins can't sign up in the app.
 *
 *   npm run create:admin -- "Full Name" admin@example.com 01912345678 "StrongPass1"
 *
 * Uses the same rules as sign-up (valid email, 11-digit BD mobile number,
 * password of 8+ characters with a letter and a number).
 */
const bcrypt = require('bcryptjs');
const { initDatabase } = require('../src/db');
const { validateRegistration } = require('../src/validation');

async function main() {
  const [fullName, email, phone, password] = process.argv.slice(2);
  if (!password) {
    console.error('Usage: npm run create:admin -- "Full Name" email phone password');
    process.exit(1);
  }

  const { errors, value } = validateRegistration({ full_name: fullName, email, phone, password, role: 'customer' });
  if (Object.keys(errors).length) {
    for (const [field, message] of Object.entries(errors)) console.error(`${field}: ${message}`);
    process.exit(1);
  }

  const db = await initDatabase();
  try {
    const [existing] = await db.query('SELECT id FROM users WHERE email = ? OR phone = ?', [value.email, value.phone]);
    if (existing.length) {
      console.error('An account with this email or phone number already exists.');
      process.exitCode = 1;
      return;
    }
    const hash = await bcrypt.hash(value.password, 10);
    await db.query(
      "INSERT INTO users (full_name, email, phone, password_hash, role, email_verified_at) VALUES (?, ?, ?, ?, 'admin', NOW())",
      [value.fullName, value.email, value.phone, hash],
    );
    console.log(`Admin account created for ${value.email}. Sign in to the app with it.`);
  } finally {
    await db.end();
  }
}

main().catch((err) => {
  console.error(err.code === 'ECONNREFUSED' ? 'MySQL is not running. Start it in XAMPP first.' : err);
  process.exit(1);
});
