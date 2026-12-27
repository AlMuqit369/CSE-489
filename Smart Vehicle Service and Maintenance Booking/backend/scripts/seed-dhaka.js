/**
 * Adds realistic Dhaka demo data on top of the basic demo (safe to run again).
 *
 *   npm run seed:dhaka        (runs seed-demo.js first)
 *
 * The shops, people and phone numbers are made up. The places are real Dhaka
 * areas with their real map positions, the cars are models common in Dhaka,
 * and the products are real brands at prices Bangladeshi shops listed online
 * (checked December 2026; see "Dhaka demo data" in the README for the sources).
 *
 * Shop owners (password for all: Demo1234)
 *   tejgaon@demo.test      Tejgaon Auto Hub (and a new Mirpur DOHS branch waiting for approval)
 *   mirpur@demo.test       Mirpur Car Care Point
 *   gulshan@demo.test      Gulshan Premium Detailing
 *   bashundhara@demo.test  Bashundhara Tyre & Battery House
 *   motijheel@demo.test    Motijheel Motors
 *   dholaikhal@demo.test   Dholaikhal Spare Parts Centre
 *   mohakhali@demo.test    Mohakhali AC & Electric
 *   badda@demo.test        Badda Quick Lube
 *   jatrabari@demo.test    Jatrabari Auto Works (new shop waiting for approval)
 *
 * Customers (password Demo1234): nusrat@, tanvir@, farhana@, arif@demo.test,
 * each with a car, past bookings and reviews, so shops show ratings.
 */
const bcrypt = require('bcryptjs');
const { initDatabase } = require('../src/db');
const { refreshGarageRating } = require('../src/reviewData');

const PASSWORD = 'Demo1234';

// Opening hours used by most shops (Friday is the weekly holiday for many, but
// the app keeps one daily time range).
const DAY = { opens_at: '09:00', closes_at: '20:00' };

/*
 * Each shop: owner, place, what it does and what it sells.
 *   services: [catalogue name, starting price ৳, minutes]
 *   parts:    [code, name, unit, on hand, minimum, cost ৳, price ৳, sale price ৳ or null, category, description]
 */
const SHOPS = [
  {
    owner: { name: 'Kamrul Hasan', email: 'tejgaon@demo.test', phone: '01700000101' },
    name: 'Tejgaon Auto Hub',
    description: 'Full workshop for Japanese cars: engine, gearbox, brakes and computer scan. Pick-up from home on request.',
    address: 'Road 3, Tejgaon Industrial Area', area: 'Tejgaon', lat: 23.7639, lng: 90.3989,
    hours: { opens_at: '09:00', closes_at: '19:00' },
    delivery: [100, 10], roadside: [10, 600],
    services: [
      ['General service', 4000, 150], ['Engine repair', 6000, 300], ['Brake service', 1800, 60],
      ['Diagnostics', 1200, 40], ['Oil & filter change', 1500, 45],
    ],
    parts: [
      ['BP-P83106N', 'Brembo front brake pads P83106N', 'set', 4, 2, 4700, 6000, 5500, 'spare_parts',
        'Front pads for Toyota Allion, Premio (NZT260) and Prius. Check fitment with your chassis number. Fitting extra.'],
      ['EO-MFF-4L', 'Mobil Super Friction Fighter 5W-30 (4 L)', 'can', 10, 4, 2650, 3060, null, 'oils_fluids',
        'Synthetic-technology engine oil for petrol cars. One can does most 1.5 L Toyotas.'],
    ],
  },
  {
    owner: { name: 'Shahidul Islam', email: 'mirpur@demo.test', phone: '01700000102' },
    name: 'Mirpur Car Care Point',
    description: 'Quick oil changes, AC gas refill and washing near Mirpur 10 roundabout.',
    address: 'Section 10, Begum Rokeya Sarani, Mirpur', area: 'Mirpur', lat: 23.8069, lng: 90.3687,
    hours: DAY, delivery: null, roadside: [8, 500],
    services: [
      ['Oil & filter change', 1200, 40], ['AC service', 3000, 90], ['Car wash', 600, 30], ['Battery service', 300, 20],
    ],
    parts: [
      ['SF-MC-5L', 'Motocare snow foam shampoo (5 L)', 'can', 6, 2, 650, 850, null, 'car_care',
        'Thick snow foam for car and bike washing. Dilute before use.'],
      ['EO-MFF-4L', 'Mobil Super Friction Fighter 5W-30 (4 L)', 'can', 8, 4, 2650, 3060, 2907, 'oils_fluids',
        'Synthetic-technology engine oil for petrol cars. Free fitting with an oil change.'],
    ],
  },
  {
    owner: { name: 'Sabrina Rahman', email: 'gulshan@demo.test', phone: '01700000103' },
    name: 'Gulshan Premium Detailing',
    description: 'Hand wash, interior shampoo and paint polish. Premium wash about 75 minutes, express wash about 25.',
    address: 'Road 90, Gulshan 2', area: 'Gulshan', lat: 23.7949, lng: 90.4143,
    hours: { opens_at: '10:00', closes_at: '21:00' }, delivery: null, roadside: null,
    services: [['Car wash', 1400, 75]],
    parts: [
      ['SF-MC-500', 'Motocare snow foam shampoo (500 ml)', 'bottle', 20, 5, 180, 250, null, 'car_care',
        'pH-balanced snow foam shampoo for a scratch-free wash at home.'],
      ['FC-FLAM', 'Flamingo foam cleaner (interior)', 'can', 12, 4, 260, 350, null, 'car_care',
        'Spray foam for seats, carpets and door panels. Wipe off with a microfibre cloth.'],
    ],
  },
  {
    owner: { name: 'Mahbub Alam', email: 'bashundhara@demo.test', phone: '01700000104' },
    name: 'Bashundhara Tyre & Battery House',
    description: 'Tyres, batteries, alignment and balancing. We come to you for flat tyres and dead batteries.',
    address: 'Block C, Bashundhara R/A', area: 'Bashundhara', lat: 23.8193, lng: 90.4526,
    hours: DAY, delivery: [120, 12], roadside: [15, 700],
    services: [
      ['Tire service', 300, 30], ['Wheel alignment', 1000, 45], ['Battery service', 300, 20],
    ],
    parts: [
      ['BT-NS40ZL', 'Hamko NS40ZL 35Ah car battery', 'piece', 6, 2, 4800, 5500, null, 'batteries',
        'Low-maintenance battery for Axio, Allion, Premio and similar 1.5 L cars. Old battery exchange accepted.'],
      ['BT-NS60L', 'Hamko NS60L 45Ah car battery', 'piece', 2, 2, 7000, 8000, 7500, 'batteries',
        'For bigger engines and cars with more electrics (Noah, Harrier, Vezel). Fitting free.'],
      ['TY-185-65-15', 'Dunlop SP Touring 185/65 R15 tyre', 'piece', 8, 4, 9000, 10200, null, 'tyres_wheels',
        'Thailand-made tyre for Axio, Allion, Premio and Fielder. Price per tyre, balancing included.'],
    ],
  },
  {
    owner: { name: 'Abdul Karim', email: 'motijheel@demo.test', phone: '01700000105' },
    name: 'Motijheel Motors',
    description: 'Servicing and brake work for office cars in Motijheel and Dilkusha. Corporate accounts welcome.',
    address: 'Dilkusha C/A, Motijheel', area: 'Motijheel', lat: 23.733, lng: 90.4172,
    hours: { opens_at: '08:30', closes_at: '18:30' }, delivery: null, roadside: [6, 500],
    services: [['General service', 3500, 120], ['Brake service', 1600, 60], ['Engine repair', 5500, 300]],
    parts: [],
  },
  {
    owner: { name: 'Jamal Uddin', email: 'dholaikhal@demo.test', phone: '01700000106' },
    name: 'Dholaikhal Spare Parts Centre',
    description: 'Japanese reconditioned and new spare parts from Old Dhaka. Home delivery across Dhaka.',
    address: 'Dholaikhal Road, Sutrapur', area: 'Old Dhaka', lat: 23.7115, lng: 90.4142,
    hours: { opens_at: '10:00', closes_at: '20:00' }, delivery: [150, null], roadside: null,
    services: [['Engine repair', 4500, 240]],
    parts: [
      ['BP-P83106N', 'Brembo front brake pads P83106N', 'set', 10, 3, 4600, 6000, 5400, 'spare_parts',
        'Genuine Brembo pads for Toyota Allion, Premio and Prius. Send your chassis number to check fitment.'],
      ['EO-MOB1-4L', 'Mobil 1 5W-30 full synthetic (4 L)', 'can', 6, 2, 6600, 7440, 7190, 'oils_fluids',
        'Full synthetic oil for longer change intervals and hybrid engines.'],
      ['EO-HX3-1L', 'Shell Helix HX3 20W-50 (1 L)', 'bottle', 24, 6, 370, 440, null, 'oils_fluids',
        'Mineral oil for older engines. Sold by the litre.'],
      ['TY-185-65-15', 'Dunlop SP Touring 185/65 R15 tyre', 'piece', 4, 2, 9000, 10200, null, 'tyres_wheels',
        'Price per tyre. Fitting not included.'],
    ],
  },
  {
    owner: { name: 'Rezaul Karim', email: 'mohakhali@demo.test', phone: '01700000107' },
    name: 'Mohakhali AC & Electric',
    description: 'Car AC, wiring, battery and computer scan specialists near Mohakhali bus terminal.',
    address: 'Mohakhali C/A, Mohakhali', area: 'Mohakhali', lat: 23.7786, lng: 90.405,
    hours: DAY, delivery: null, roadside: [8, 500],
    services: [['AC service', 3500, 120], ['Battery service', 300, 20], ['Diagnostics', 1500, 45]],
    parts: [
      ['BT-NS40ZL', 'Hamko NS40ZL 35Ah car battery', 'piece', 3, 2, 4800, 5500, 5300, 'batteries',
        'Fitted free at the shop. Old battery exchange accepted.'],
    ],
  },
  {
    owner: { name: 'Faruk Ahmed', email: 'badda@demo.test', phone: '01700000108' },
    name: 'Badda Quick Lube',
    description: 'Oil change in 30 minutes while you wait, on Pragati Sarani.',
    address: 'Pragati Sarani, Middle Badda', area: 'Badda', lat: 23.7806, lng: 90.4265,
    hours: { opens_at: '08:00', closes_at: '22:00' }, delivery: [80, 6], roadside: null,
    services: [['Oil & filter change', 1000, 30], ['Car wash', 500, 30]],
    parts: [
      ['EO-MFF-4L', 'Mobil Super Friction Fighter 5W-30 (4 L)', 'can', 12, 4, 2650, 3060, null, 'oils_fluids',
        'Synthetic-technology engine oil. Free fitting with an oil change.'],
      ['EO-MOB1-4L', 'Mobil 1 5W-30 full synthetic (4 L)', 'can', 4, 2, 6600, 7440, null, 'oils_fluids',
        'Full synthetic oil for longer change intervals.'],
      ['EO-HX3-1L', 'Shell Helix HX3 20W-50 (1 L)', 'bottle', 1, 6, 370, 440, null, 'oils_fluids',
        'Mineral oil for older engines. Sold by the litre.'],
    ],
  },
];

// New shops/branches the admin still has to approve.
const PENDING = [
  {
    ownerEmail: 'tejgaon@demo.test',
    name: 'Tejgaon Auto Hub - Mirpur DOHS',
    description: 'New branch of Tejgaon Auto Hub for servicing and brakes.',
    address: 'Avenue 3, Mirpur DOHS', area: 'Mirpur DOHS', lat: 23.8366, lng: 90.3695, hours: DAY,
    services: [['General service', 4000, 150], ['Brake service', 1800, 60]],
  },
  {
    owner: { name: 'Nazmul Haque', email: 'jatrabari@demo.test', phone: '01700000109' },
    name: 'Jatrabari Auto Works',
    description: 'Engine and suspension work for cars and microbuses near the Jatrabari flyover.',
    address: 'Dhaka-Chattogram Highway, Jatrabari', area: 'Jatrabari', lat: 23.7104, lng: 90.4347, hours: DAY,
    services: [['Engine repair', 5000, 300], ['Wheel alignment', 900, 45]],
  },
];

// [email, name, phone, registration, make, model, year, type, km]
const CUSTOMERS = [
  ['nusrat@demo.test', 'Nusrat Jahan', '01700000201', 'DHAKA METRO GA 27-4512', 'Toyota', 'Axio', 2016, 'sedan', 68400],
  ['tanvir@demo.test', 'Tanvir Ahmed', '01700000202', 'DHAKA METRO GA 31-0876', 'Toyota', 'Premio', 2018, 'sedan', 52100],
  ['farhana@demo.test', 'Farhana Islam', '01700000203', 'DHAKA METRO GHA 13-2290', 'Honda', 'Vezel', 2019, 'suv', 39800],
  ['arif@demo.test', 'Arif Hossain', '01700000204', 'DHAKA METRO CHA 53-7741', 'Toyota', 'Noah', 2015, 'van', 112300],
];

// Finished jobs with reviews: [code, customer, shop, service, days ago, stars, comment, shop reply or null]
const PAST_JOBS = [
  ['SVS-DHK-0001', 'nusrat@demo.test', 'Tejgaon Auto Hub', 'General service', 40, 5,
    'Full service done on time and they showed me the old parts.', 'Thank you! See you at the next service.'],
  ['SVS-DHK-0002', 'tanvir@demo.test', 'Tejgaon Auto Hub', 'Diagnostics', 25, 4,
    'Found the check-engine fault quickly. Waiting area is small.', null],
  ['SVS-DHK-0003', 'arif@demo.test', 'Tejgaon Auto Hub', 'Brake service', 12, 5,
    'Brakes feel new. Fair price.', null],
  ['SVS-DHK-0004', 'tanvir@demo.test', 'Mirpur Car Care Point', 'AC service', 30, 4,
    'AC is cold again. Took a bit longer than they said.', 'Sorry for the wait, we had a gas delivery delay.'],
  ['SVS-DHK-0005', 'nusrat@demo.test', 'Mirpur Car Care Point', 'Car wash', 9, 3,
    'Outside was clean but the mats were still wet.', null],
  ['SVS-DHK-0006', 'farhana@demo.test', 'Gulshan Premium Detailing', 'Car wash', 20, 5,
    'Interior looks brand new. Worth it.', 'Thank you, glad you liked it!'],
  ['SVS-DHK-0007', 'farhana@demo.test', 'Bashundhara Tyre & Battery House', 'Wheel alignment', 35, 5,
    'Car no longer pulls to the left.', null],
  ['SVS-DHK-0008', 'arif@demo.test', 'Bashundhara Tyre & Battery House', 'Tire service', 15, 4,
    'Fixed the puncture fast.', null],
  ['SVS-DHK-0009', 'arif@demo.test', 'Motijheel Motors', 'General service', 50, 4,
    'Good work, a bit busy in the morning.', null],
  ['SVS-DHK-0010', 'tanvir@demo.test', 'Mohakhali AC & Electric', 'Battery service', 18, 5,
    'Tested the battery free and fitted a new one in 20 minutes.', null],
  ['SVS-DHK-0011', 'nusrat@demo.test', 'Badda Quick Lube', 'Oil & filter change', 22, 4,
    'Really quick, done in half an hour.', null],
  ['SVS-DHK-0012', 'farhana@demo.test', 'Badda Quick Lube', 'Oil & filter change', 6, 5,
    'Cheapest oil change around and they did not upsell.', 'Thanks for coming!'],
];

// Upcoming bookings: [code, customer, shop, service, days from now, hour, status, issue]
const UPCOMING = [
  ['SVS-DHK-0101', 'nusrat@demo.test', 'Tejgaon Auto Hub', 'Engine repair', 2, 10, 'confirmed',
    'Engine shakes at idle when the AC is on.'],
  ['SVS-DHK-0102', 'arif@demo.test', 'Mohakhali AC & Electric', 'AC service', 3, 15, 'pending',
    'AC blows warm air in traffic.'],
];

async function main() {
  const db = await initDatabase();
  const hash = await bcrypt.hash(PASSWORD, 10);
  const userIds = {};
  const garageIds = {};

  async function upsertUser(email, fullName, phone, role) {
    await db.query(
      `INSERT INTO users (full_name, email, phone, password_hash, role, is_active, email_verified_at)
       VALUES (?, ?, ?, ?, ?, TRUE, NOW())
       ON DUPLICATE KEY UPDATE full_name = VALUES(full_name), phone = VALUES(phone),
         password_hash = VALUES(password_hash), role = VALUES(role), is_active = TRUE,
         email_verified_at = COALESCE(email_verified_at, NOW())`,
      [fullName, email, phone, hash, role],
    );
    const [[row]] = await db.query('SELECT id FROM users WHERE email = ?', [email]);
    userIds[email] = row.id;
    return row.id;
  }

  // Matched by owner and name. Verified shops are (re)set to verified; pending
  // ones keep the status an admin may have given them in the app.
  async function upsertGarage(ownerId, g, verified, phone) {
    const fields = [g.description, phone, g.address, g.area, g.lat, g.lng, JSON.stringify(g.hours)];
    const [[found]] = await db.query('SELECT id FROM garages WHERE owner_user_id = ? AND name = ?', [ownerId, g.name]);
    if (found) {
      await db.query(
        `UPDATE garages SET description = ?, business_phone = ?, whatsapp_number = business_phone, address = ?, area = ?,
                latitude = ?, longitude = ?, opening_hours = ?
                ${verified ? ", status = 'verified', status_note = NULL" : ''}
          WHERE id = ?`,
        [...fields, found.id],
      );
      return found.id;
    }
    const [r] = await db.query(
      `INSERT INTO garages (description, business_phone, whatsapp_number, address, area, latitude, longitude, opening_hours,
                            owner_user_id, name, status, verified_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [g.description, phone, phone, g.address, g.area, g.lat, g.lng, JSON.stringify(g.hours),
        ownerId, g.name, verified ? 'verified' : 'pending', verified ? new Date() : null],
    );
    return r.insertId;
  }

  async function setServices(garageId, services) {
    for (const [name, price, minutes] of services) {
      await db.query(
        `INSERT INTO garage_services (garage_id, service_id, starting_price, estimated_minutes, is_available)
         SELECT ?, id, ?, ?, TRUE FROM services WHERE name = ?
         ON DUPLICATE KEY UPDATE starting_price = VALUES(starting_price),
           estimated_minutes = VALUES(estimated_minutes), is_available = TRUE`,
        [garageId, price, minutes, name],
      );
    }
  }

  for (const shop of SHOPS) {
    const ownerId = await upsertUser(shop.owner.email, shop.owner.name, shop.owner.phone, 'garage_owner');
    const id = await upsertGarage(ownerId, shop, true, shop.owner.phone);
    garageIds[shop.name] = id;
    await db.query(
      `UPDATE garages SET offers_delivery = ?, delivery_fee = ?, delivery_radius_km = ?,
              offers_roadside = ?, roadside_radius_km = ?, roadside_fee = ? WHERE id = ?`,
      [Boolean(shop.delivery), shop.delivery ? shop.delivery[0] : 0, shop.delivery ? shop.delivery[1] : null,
        Boolean(shop.roadside), shop.roadside ? shop.roadside[0] : 10, shop.roadside ? shop.roadside[1] : 0, id],
    );
    await setServices(id, shop.services);

    // Parts are only added once, so stock and listings changed in the app are kept.
    for (const [sku, name, unit, onHand, minimum, cost, price, sale, category, description] of shop.parts) {
      const [added] = await db.query(
        `INSERT IGNORE INTO inventory_parts
           (garage_id, sku, name, unit, quantity_on_hand, minimum_quantity, unit_cost, selling_price,
            is_listed, sale_price, category, description)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, TRUE, ?, ?, ?)`,
        [id, sku, name, unit, onHand, minimum, cost, price, sale, category, description],
      );
      if (added.affectedRows && onHand > 0) {
        await db.query(
          `INSERT INTO inventory_transactions (part_id, recorded_by_user_id, transaction_type, quantity, quantity_after, unit_cost, note)
           VALUES (?, ?, 'stock_in', ?, ?, ?, 'Opening stock')`,
          [added.insertId, ownerId, onHand, onHand, cost],
        );
      }
    }
  }

  for (const p of PENDING) {
    const ownerId = p.owner
      ? await upsertUser(p.owner.email, p.owner.name, p.owner.phone, 'garage_owner')
      : userIds[p.ownerEmail];
    const phone = p.owner ? p.owner.phone : SHOPS.find((s) => s.owner.email === p.ownerEmail).owner.phone;
    const id = await upsertGarage(ownerId, p, false, phone);
    await setServices(id, p.services);
  }

  const vehicleIds = {};
  for (const [email, name, phone, reg, make, model, year, type, km] of CUSTOMERS) {
    const userId = await upsertUser(email, name, phone, 'customer');
    await db.query(
      `INSERT IGNORE INTO vehicles (owner_user_id, registration_number, make, model, model_year, vehicle_type, mileage_km)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [userId, reg, make, model, year, type, km],
    );
    const [[v]] = await db.query('SELECT id FROM vehicles WHERE registration_number = ?', [reg]);
    vehicleIds[email] = v.id;
  }

  // A booking at the shop's price for that service. Only added once.
  async function addBooking(code, email, shopName, service, start, status, issue) {
    const garageId = garageIds[shopName];
    const [[gs]] = await db.query(
      `SELECT gs.id, gs.starting_price, gs.estimated_minutes FROM garage_services gs
         JOIN services s ON s.id = gs.service_id WHERE gs.garage_id = ? AND s.name = ?`,
      [garageId, service],
    );
    const end = new Date(start.getTime() + gs.estimated_minutes * 60000);
    const [added] = await db.query(
      `INSERT IGNORE INTO bookings (booking_code, customer_user_id, garage_id, vehicle_id, garage_service_id, service_name,
                                    starting_price, scheduled_start, scheduled_end, issue_description, status, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [code, userIds[email], garageId, vehicleIds[email], gs.id, service, gs.starting_price, start, end, issue, status,
        new Date(start.getTime() - 2 * 86400000)],
    );
    const [[b]] = await db.query('SELECT id FROM bookings WHERE booking_code = ?', [code]);
    if (added.affectedRows) {
      await db.query(
        `INSERT INTO booking_status_history (booking_id, changed_by_user_id, old_status, new_status, note, changed_at)
         VALUES (?, ?, NULL, 'pending', 'Booked', ?)`,
        [b.id, userIds[email], new Date(start.getTime() - 2 * 86400000)],
      );
      if (status !== 'pending') {
        await db.query(
          `INSERT INTO booking_status_history (booking_id, changed_by_user_id, old_status, new_status, changed_at)
           VALUES (?, NULL, 'pending', ?, ?)`,
          [b.id, status, status === 'confirmed' ? new Date() : end],
        );
      }
    }
    return { id: b.id, garageId, end };
  }

  const day = (offset, hour) => {
    const d = new Date();
    d.setDate(d.getDate() + offset);
    d.setHours(hour, 0, 0, 0);
    return d;
  };

  for (const [code, email, shopName, service, daysAgo, stars, comment, reply] of PAST_JOBS) {
    const b = await addBooking(code, email, shopName, service, day(-daysAgo, 10), 'delivered', null);
    await db.query(
      `INSERT IGNORE INTO reviews (booking_id, garage_id, customer_user_id, rating, comment, garage_reply, replied_at, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [b.id, b.garageId, userIds[email], stars, comment, reply, reply ? b.end : null, b.end],
    );
  }
  for (const [code, email, shopName, service, inDays, hour, status, issue] of UPCOMING) {
    await addBooking(code, email, shopName, service, day(inDays, hour), status, issue);
  }

  for (const id of Object.values(garageIds)) await refreshGarageRating(db, id);

  console.log(`Dhaka demo data ready: ${SHOPS.length} shops, ${PENDING.length} waiting for approval, `
    + `${CUSTOMERS.length} customers. Logins are listed at the top of scripts/seed-dhaka.js.`);
  await db.end();
}

main().catch((err) => {
  console.error(err.code === 'ECONNREFUSED' ? 'MySQL is not running. Start it in XAMPP first.' : err);
  process.exit(1);
});
