const fs = require('fs');
const path = require('path');
const mysql = require('mysql2/promise');
const config = require('./config');

let pool;

/**
 * Creates the database and tables if they do not exist yet, then opens a
 * connection pool. Called once when the server starts.
 */
async function initDatabase() {
  const { database, ...serverOptions } = config.db;

  // Connect without selecting a database so we can create it if needed.
  const admin = await mysql.createConnection({ ...serverOptions, multipleStatements: true });
  try {
    const schema = fs
      .readFileSync(path.join(__dirname, '..', 'sql', 'schema.sql'), 'utf8')
      .replaceAll('smart_vehicle_service', database);
    await admin.query(schema);
  } finally {
    await admin.end();
  }

  pool = mysql.createPool({
    ...config.db,
    waitForConnections: true,
    connectionLimit: 10,
  });
  return pool;
}

function getPool() {
  if (!pool) throw new Error('Database not initialised. Call initDatabase() first.');
  return pool;
}

module.exports = { initDatabase, getPool };
