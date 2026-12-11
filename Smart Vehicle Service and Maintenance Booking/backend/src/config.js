require('dotenv').config({ quiet: true });
const path = require('path');

const config = {
  port: Number(process.env.PORT) || 3000,
  db: {
    host: process.env.DB_HOST || '127.0.0.1',
    port: Number(process.env.DB_PORT) || 3306,
    user: process.env.DB_USER || 'root',
    password: process.env.DB_PASSWORD || '',
    database: process.env.DB_NAME || 'smart_vehicle_service',
  },
  jwtSecret: process.env.JWT_SECRET || '',
  jwtExpiresIn: process.env.JWT_EXPIRES_IN || '7d',
  // Uploaded product photos; served at /uploads.
  uploadDir: process.env.UPLOAD_DIR || path.join(__dirname, '..', 'uploads'),
};

if (!config.jwtSecret || config.jwtSecret.startsWith('replace-with')) {
  // A fixed development secret keeps the demo working out of the box,
  // but it must be replaced in .env for anything beyond local testing.
  console.warn('[config] JWT_SECRET is not set in .env - using an insecure development secret.');
  config.jwtSecret = 'dev-only-insecure-secret-change-me';
}

module.exports = config;
