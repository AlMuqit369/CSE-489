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
 * Also adds a verified garage "Greenline Auto Care" (Dhanmondi) with 4 priced services,
 * a second verified branch "Greenline Auto Care - Uttara" (car wash) for the same owner
 * and one vehicle for the customer, so booking can be tried straight away,
 * a pending garage "Metro Motor Works" for the admin to verify, a mechanic
 * on Greenline's staff for jobs to be assigned to, and some spare parts in
 * Greenline's inventory (one low on stock, one out of stock). Four of the parts,
 * and a car shampoo at the Uttara branch, are listed in the shop (two on sale).
 * Greenline delivers shop orders (৳80, up to 15 km); Uttara is pickup only.
 * Both branches offer roadside help (Dhanmondi 12 km / ৳500, Uttara 8 km / ৳400).
 * Uttara has asked the admin to add "Ceramic coating" (waiting for approval).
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

// Shop listings by code: [category, sale price or null, description]
const LISTINGS = {
  'BP-FRONT': ['spare_parts', 3900, 'Ceramic front brake pads for Toyota Corolla, Axio and Premio. We can fit them too.'],
  'OF-TOY': ['spare_parts', null, 'Oil filter for most Toyota petrol engines.'],
  'EO-5W30': ['oils_fluids', 1100, 'Fully synthetic 5W-30 engine oil, sold by the litre.'],
  'WB-22': ['accessories', null, '22-inch frameless wiper blade.'],
};

/**
 * Lists the given parts (by code) in the shop. Only parts never given a
 * category are changed, so listings edited in the app are kept.
 */
async function listInShop(db, garageId, listings) {
  for (const [sku, [category, salePrice, description]] of Object.entries(listings)) {
    await db.query(
      `UPDATE inventory_parts SET is_listed = TRUE, category = ?, sale_price = ?, description = ?
        WHERE garage_id = ? AND sku = ? AND category IS NULL`,
      [category, salePrice, description, garageId, sku],
    );
  }
}

async function main() {
  const db = await initDatabase();
  const hash = await bcrypt.hash(PASSWORD, 10);
  const ids = {};

  for (const u of USERS) {
    await db.query(
      `INSERT INTO users (full_name, email, phone, password_hash, role, is_active, email_verified_at)
       VALUES (?, ?, ?, ?, ?, TRUE, NOW())
       ON DUPLICATE KEY UPDATE full_name = VALUES(full_name), phone = VALUES(phone),
         password_hash = VALUES(password_hash), role = VALUES(role), is_active = TRUE,
         email_verified_at = COALESCE(email_verified_at, NOW())`,
      [u.full_name, u.email, u.phone, hash, u.role],
    );
    const [[row]] = await db.query('SELECT id FROM users WHERE email = ?', [u.email]);
    ids[u.key] = row.id;
  }

  // Owners can run several branches, so garages are matched by owner and name.
  // keepStatus: leave the status alone if the garage exists (an admin may have
  // changed it in the app).
  async function upsertGarage(ownerId, g, { verified, keepStatus = false }) {
    const [[found]] = await db.query('SELECT id FROM garages WHERE owner_user_id = ? AND name = ?', [ownerId, g.name]);
    const fields = [g.description, g.phone, g.email || null, g.whatsapp || null, g.address, g.area, g.lat, g.lng,
      JSON.stringify(g.hours)];
    if (found) {
      await db.query(
        `UPDATE garages SET description = ?, business_phone = ?, email = ?, whatsapp_number = ?, address = ?, area = ?,
                latitude = ?, longitude = ?, opening_hours = ?
                ${keepStatus ? '' : `, status = ${verified ? "'verified', status_note = NULL" : "'pending'"}`}
          WHERE id = ?`,
        [...fields, found.id],
      );
      return found;
    }
    const [r] = await db.query(
      `INSERT INTO garages (description, business_phone, email, whatsapp_number, address, area, latitude, longitude,
                            opening_hours, owner_user_id, name, status, verified_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [...fields, ownerId, g.name, verified ? 'verified' : 'pending', verified ? new Date() : null],
    );
    return { id: r.insertId };
  }

  const garage = await upsertGarage(ids.owner, {
    name: 'Greenline Auto Care', description: 'Demo garage for testing bookings.', phone: '01811111111',
    email: 'garage@demo.test', whatsapp: '01811111111', address: 'House 21, Road 7, Dhanmondi', area: 'Dhanmondi',
    lat: 23.7465, lng: 90.376, hours: { opens_at: '09:00', closes_at: '18:00' },
  }, { verified: true });

  // Greenline delivers within 15 km for ৳80; the Uttara branch is pickup only.
  await db.query(
    'UPDATE garages SET offers_delivery = TRUE, delivery_fee = 80, delivery_radius_km = 15 WHERE id = ?',
    [garage.id],
  );
  // Both Greenline branches go out to roadside breakdowns (see below for Uttara).
  await db.query(
    'UPDATE garages SET offers_roadside = TRUE, roadside_radius_km = 12, roadside_fee = 500 WHERE id = ?',
    [garage.id],
  );

  // A second, verified branch of the same owner, for the map and branch switching.
  const branch = await upsertGarage(ids.owner, {
    name: 'Greenline Auto Care - Uttara', description: 'Car wash and quick services.', phone: '01811111112',
    whatsapp: '01811111112', address: 'House 9, Sector 7, Uttara', area: 'Uttara',
    lat: 23.8728, lng: 90.3984, hours: { opens_at: '08:00', closes_at: '20:00' },
  }, { verified: true });
  await db.query(
    'UPDATE garages SET offers_roadside = TRUE, roadside_radius_km = 8, roadside_fee = 400 WHERE id = ?',
    [branch.id],
  );
  // Uttara asked the admin to add a service that is not in the catalogue yet.
  const [asked] = await db.query("SELECT 1 FROM service_requests WHERE garage_id = ? AND name = 'Ceramic coating'", [branch.id]);
  if (!asked.length) {
    await db.query(
      `INSERT INTO service_requests (garage_id, requested_by_user_id, name, description, starting_price, estimated_minutes)
       VALUES (?, ?, 'Ceramic coating', 'Paint protection coating that lasts about two years.', 15000, 480)`,
      [branch.id, ids.owner],
    );
  }
  for (const [name, price, minutes] of [['Car wash', 600, 45], ['Oil & filter change', 2600, 45]]) {
    await db.query(
      `INSERT IGNORE INTO garage_services (garage_id, service_id, starting_price, estimated_minutes, is_available)
       SELECT ?, id, ?, ?, TRUE FROM services WHERE name = ?`,
      [branch.id, price, minutes, name],
    );
  }
  const [shampoo] = await db.query(
    `INSERT IGNORE INTO inventory_parts
       (garage_id, sku, name, unit, quantity_on_hand, minimum_quantity, unit_cost, selling_price)
     VALUES (?, 'CS-500', 'Car shampoo 500 ml', 'bottle', 15, 4, 280, 450)`,
    [branch.id],
  );
  if (shampoo.affectedRows) {
    await db.query(
      `INSERT INTO inventory_transactions (part_id, recorded_by_user_id, transaction_type, quantity, quantity_after, unit_cost, note)
       VALUES (?, ?, 'stock_in', 15, 15, 280, 'Opening stock')`,
      [shampoo.insertId, ids.owner],
    );
  }
  await listInShop(db, branch.id, { 'CS-500': ['car_care', 399, 'pH-neutral car shampoo with wax. Safe on all paint.'] });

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
  await listInShop(db, garage.id, LISTINGS);

  // A second garage that is still waiting for an admin. Running the seed again
  // does not reset its status, so a verification done in the app is kept.
  const garage2 = await upsertGarage(ids.owner2, {
    name: 'Metro Motor Works', description: 'Engine and brake specialists.', phone: '01822222222',
    address: 'Plot 5, Ring Road, Mohammadpur', area: 'Mohammadpur',
    lat: 23.7662, lng: 90.3589, hours: { opens_at: '10:00', closes_at: '19:00' },
  }, { verified: false, keepStatus: true });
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
