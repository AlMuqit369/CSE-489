/**
 * Creates demo accounts for trying the app (safe to run again).
 *
 *   npm run seed:demo
 *
 * Accounts (password for all: Demo1234)
 *   Vehicle owner : customer@demo.test   / 01711111111
 *   Garage owner  : garage@demo.test     / 01811111111
 *   Garage owner  : garage2@demo.test    / 01822222222  (garage waiting for verification)
 *   Admin         : admin@demo.test      / 01911111111
 *   Mechanic      : mechanic@demo.test   / 01611111111  (works at Greenline Auto Care)
 *
 * Also adds a verified garage "Greenline Auto Care" with 4 priced services
 * and one vehicle for the customer, so booking can be tried straight away,
 * a pending garage "Metro Motor Works" for the admin to verify, a mechanic
 * on Greenline's staff for jobs to be assigned to, and some spare parts in
 * Greenline's inventory (one low on stock, one out of stock).
 */
const bcrypt = require('bcryptjs');
const { initDatabase } = require('../src/db');

const PASSWORD = 'Demo1234';

const USERS = [
  { key: 'customer', full_name: 'Demo Customer', email: 'customer@demo.test', phone: '01711111111', role: 'customer' },
  { key: 'owner', full_name: 'Demo Garage Owner', email: 'garage@demo.test', phone: '01811111111', role: 'garage_owner' },
  { key: 'owner2', full_name: 'Second Garage Owner', email: 'garage2@demo.test', phone: '01822222222', role: 'garage_owner' },
  { key: 'admin', full_name: 'Demo Admin', email: 'admin@demo.test', phone: '01911111111', role: 'admin' },
  { key: 'mechanic', full_name: 'Rafiq Hasan', email: 'mechanic@demo.test', phone: '01611111111', role: 'mechanic' },
];

// [service name, starting price BDT, minutes]
const SERVICES = [
  ['General service', 3500, 120],
  ['Oil & filter change', 2500, 45],
  ['Brake service', 1800, 60],
  ['Car wash', 500, 30],
];

// [code, name, unit, on hand, minimum, cost, selling price, supplier]
const PARTS = [
  ['BP-FRONT', 'Front brake pads', 'set', 6, 4, 3200, 4200, 'Rangs Auto Parts'],
  ['OF-TOY', 'Oil filter (Toyota)', 'piece', 12, 5, 350, 550, 'Rangs Auto Parts'],
  ['EO-5W30', 'Engine oil 5W-30', 'litre', 18, 20, 900, 1200, 'Meghna Lubricants'],
  ['AF-STD', 'Air filter', 'piece', 8, 3, 450, 700, null],
  ['WB-22', 'Wiper blade 22"', 'piece', 0, 2, 600, 900, null],
];

async function main() {
  const db = await initDatabase();
  const hash = await bcrypt.hash(PASSWORD, 10);
  const ids = {};

  for (const u of USERS) {
    await db.query(
      `INSERT INTO users (full_name, email, phone, password_hash, role, is_active)
       VALUES (?, ?, ?, ?, ?, TRUE)
       ON DUPLICATE KEY UPDATE full_name = VALUES(full_name), phone = VALUES(phone),
         password_hash = VALUES(password_hash), role = VALUES(role), is_active = TRUE`,
      [u.full_name, u.email, u.phone, hash, u.role],
    );
    const [[row]] = await db.query('SELECT id FROM users WHERE email = ?', [u.email]);
    ids[u.key] = row.id;
  }

  await db.query(
    `INSERT INTO garages (owner_user_id, name, description, business_phone, email, address, area,
                          opening_hours, status, verified_at)
     VALUES (?, 'Greenline Auto Care', 'Demo garage for testing bookings.', '01811111111',
             'garage@demo.test', 'House 21, Road 7, Dhanmondi', 'Dhanmondi', ?, 'verified', NOW())
     ON DUPLICATE KEY UPDATE status = 'verified', status_note = NULL`,
    [ids.owner, JSON.stringify({ opens_at: '09:00', closes_at: '18:00' })],
  );
  const [[garage]] = await db.query('SELECT id FROM garages WHERE owner_user_id = ?', [ids.owner]);

  for (const [name, price, minutes] of SERVICES) {
    await db.query(
      `INSERT INTO garage_services (garage_id, service_id, starting_price, estimated_minutes, is_available)
       SELECT ?, id, ?, ?, TRUE FROM services WHERE name = ?
       ON DUPLICATE KEY UPDATE starting_price = VALUES(starting_price),
         estimated_minutes = VALUES(estimated_minutes), is_available = TRUE`,
      [garage.id, price, minutes, name],
    );
  }

  await db.query(
    `INSERT INTO garage_mechanics (garage_id, mechanic_user_id, specialty, is_active)
     VALUES (?, ?, 'Brakes & suspension', TRUE)
     ON DUPLICATE KEY UPDATE garage_id = VALUES(garage_id), is_active = TRUE`,
    [garage.id, ids.mechanic],
  );

  // Spare parts. Only added once, so stock changed in the app is kept.
  for (const [sku, name, unit, onHand, minimum, cost, price, supplier] of PARTS) {
    const [added] = await db.query(
      `INSERT IGNORE INTO inventory_parts
         (garage_id, sku, name, unit, quantity_on_hand, minimum_quantity, unit_cost, selling_price, supplier_name)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [garage.id, sku, name, unit, onHand, minimum, cost, price, supplier],
    );
    if (added.affectedRows && onHand > 0) {
      await db.query(
        `INSERT INTO inventory_transactions
           (part_id, recorded_by_user_id, transaction_type, quantity, quantity_after, unit_cost, supplier_name, note)
         VALUES (?, ?, 'stock_in', ?, ?, ?, ?, 'Opening stock')`,
        [added.insertId, ids.owner, onHand, onHand, cost, supplier],
      );
    }
  }

  // A second garage that is still waiting for an admin. Running the seed again
  // does not reset its status, so a verification done in the app is kept.
  await db.query(
    `INSERT IGNORE INTO garages (owner_user_id, name, description, business_phone, address, area, opening_hours)
     VALUES (?, 'Metro Motor Works', 'Engine and brake specialists.', '01822222222',
             'Plot 5, Ring Road, Mohammadpur', 'Mohammadpur', ?)`,
    [ids.owner2, JSON.stringify({ opens_at: '10:00', closes_at: '19:00' })],
  );
  const [[garage2]] = await db.query('SELECT id FROM garages WHERE owner_user_id = ?', [ids.owner2]);
  await db.query(
    `INSERT IGNORE INTO garage_services (garage_id, service_id, starting_price, estimated_minutes, is_available)
     SELECT ?, id, 4500, 180, TRUE FROM services WHERE name = 'Engine repair'`,
    [garage2.id],
  );

  await db.query(
    `INSERT IGNORE INTO vehicles (owner_user_id, registration_number, make, model, model_year, vehicle_type, mileage_km)
     VALUES (?, 'DHAKA METRO GA 11-2345', 'Toyota', 'Corolla', 2019, 'sedan', 42650)`,
    [ids.customer],
  );

  console.log('Demo data ready. See the comment at the top of scripts/seed-demo.js for the logins.');
  await db.end();
}

main().catch((err) => {
  console.error(err.code === 'ECONNREFUSED' ? 'MySQL is not running. Start it in XAMPP first.' : err);
  process.exit(1);
});
