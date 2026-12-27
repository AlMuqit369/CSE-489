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
    await addMissingColumns(admin, database);
    await allowBranches(admin, database);
  } finally {
    await admin.end();
  }

  pool = mysql.createPool({
    ...config.db,
    waitForConnections: true,
    connectionLimit: 10,
  });
  // Bookings delivered before service history existed get their entry once.
  await require('./maintenanceData').backfillHistory(pool);
  return pool;
}

// Columns added after the first release. CREATE TABLE IF NOT EXISTS does not
// change a table that already exists, so older databases get them here.
const ADDED_COLUMNS = [
  ['users', 'token_version', 'INT NOT NULL DEFAULT 0 AFTER is_active'],
  // Accounts from before email verification count as verified.
  ['users', 'email_verified_at', 'DATETIME NULL AFTER role', 'UPDATE users SET email_verified_at = created_at, updated_at = updated_at'],
  ['garages', 'status_note', 'VARCHAR(500) NULL AFTER status'],
  ['garages', 'review_count', 'INT NOT NULL DEFAULT 0 AFTER average_rating'],
  ['invoices', 'warranty_months', 'TINYINT NULL AFTER notes'],
  ['inventory_parts', 'is_listed', 'BOOLEAN NOT NULL DEFAULT FALSE AFTER is_active'],
  ['inventory_parts', 'sale_price', 'DECIMAL(10,2) NULL AFTER is_listed'],
  ['inventory_parts', 'category', 'VARCHAR(30) NULL AFTER sale_price'],
  ['inventory_parts', 'description', 'TEXT NULL AFTER category'],
  ['garages', 'offers_delivery', 'BOOLEAN NOT NULL DEFAULT FALSE AFTER review_count'],
  ['garages', 'delivery_fee', 'DECIMAL(10,2) NOT NULL DEFAULT 0 AFTER offers_delivery'],
  ['garages', 'delivery_radius_km', 'DECIMAL(5,1) NULL AFTER delivery_fee'],
  ['garages', 'offers_roadside', 'BOOLEAN NOT NULL DEFAULT FALSE AFTER delivery_radius_km'],
  ['garages', 'roadside_radius_km', 'DECIMAL(5,1) NOT NULL DEFAULT 10 AFTER offers_roadside'],
  ['garages', 'roadside_fee', 'DECIMAL(10,2) NOT NULL DEFAULT 0 AFTER roadside_radius_km'],
  ['orders', 'client_request_id', 'VARCHAR(64) NULL AFTER payment_reference, ADD UNIQUE KEY uq_orders_request (customer_user_id, client_request_id)'],
  ['inventory_transactions', 'order_id', 'INT NULL AFTER note, ADD KEY idx_stock_order (order_id)'],
];

async function addMissingColumns(conn, database) {
  for (const [table, column, definition, fillIn] of ADDED_COLUMNS) {
    const [rows] = await conn.query(
      'SELECT 1 FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND COLUMN_NAME = ?',
      [database, table, column],
    );
    if (!rows.length) {
      await conn.query(`ALTER TABLE \`${database}\`.\`${table}\` ADD COLUMN \`${column}\` ${definition}`);
      if (fillIn) await conn.query(fillIn.replace('UPDATE users', `UPDATE \`${database}\`.users`));
    }
  }
}

// The first release allowed one garage per owner (UNIQUE uq_garages_owner).
// Owners can now open branches, so older databases swap it for a plain index.
async function allowBranches(conn, database) {
  const [rows] = await conn.query(
    'SELECT 1 FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND INDEX_NAME = ?',
    [database, 'garages', 'uq_garages_owner'],
  );
  if (rows.length) {
    await conn.query(
      `ALTER TABLE \`${database}\`.garages ADD KEY idx_garages_owner (owner_user_id), DROP INDEX uq_garages_owner`,
    );
  }
}

function getPool() {
  if (!pool) throw new Error('Database not initialised. Call initDatabase() first.');
  return pool;
}

module.exports = { initDatabase, getPool };
