// Runs the real API against its own throwaway database, which is created for
// the test run and dropped afterwards. Needs MySQL running (see backend/.env).
require('dotenv').config({ quiet: true });
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const mysql = require('mysql2/promise');
const bcrypt = require('bcryptjs');

const PASSWORD = 'Test1234';
const connection = {
  host: process.env.DB_HOST || '127.0.0.1',
  port: Number(process.env.DB_PORT) || 3306,
  user: process.env.DB_USER || 'root',
  password: process.env.DB_PASSWORD || '',
};

function freePort() {
  return new Promise((resolve, reject) => {
    const probe = net.createServer().once('error', reject);
    probe.listen(0, '127.0.0.1', () => {
      const { port } = probe.address();
      probe.close(() => resolve(port));
    });
  });
}

async function startApi() {
  // Never the real database: always a new name.
  const database = `svs_test_${process.pid}_${Date.now()}`;
  const uploads = fs.mkdtempSync(path.join(os.tmpdir(), 'svs-test-'));
  const port = await freePort();
  const base = `http://127.0.0.1:${port}/api`;
  const server = spawn(process.execPath, [path.join(__dirname, '..', 'src', 'server.js')], {
    env: {
      ...process.env,
      DB_NAME: database,
      PORT: String(port),
      UPLOAD_DIR: uploads,
      JWT_SECRET: 'test-secret-only-for-this-run',
      LOGIN_MAX_FAILURES: '5',
      LOGIN_BLOCK_MINUTES: '15',
      ORDER_PAY_MINUTES: '30',
      SMTP_HOST: '', // emails are printed, see lastCode()
      NODE_ENV: 'test',
    },
  });
  let log = '';
  server.stdout.on('data', (d) => { log += d; });
  server.stderr.on('data', (d) => { log += d; });

  let db;
  async function stop() {
    if (db) await db.end();
    if (server.exitCode === null) {
      const exited = new Promise((resolve) => { server.once('exit', resolve); });
      server.kill();
      await exited;
    }
    const admin = await mysql.createConnection(connection);
    await admin.query(`DROP DATABASE IF EXISTS \`${database}\``);
    await admin.end();
    fs.rmSync(uploads, { recursive: true, force: true });
  }

  async function call(method, url, { token, body } = {}) {
    const res = await fetch(base + url, {
      method,
      headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      body: body ? JSON.stringify(body) : undefined,
    });
    return { status: res.status, headers: res.headers, body: await res.json().catch(() => ({})) };
  }

  try {
    for (let i = 0; ; i++) {
      const up = await fetch(`${base}/health`).then((r) => r.ok, () => false);
      if (up) break;
      if (server.exitCode !== null || i > 200) throw new Error(`The API did not start:\n${log}`);
      await new Promise((resolve) => { setTimeout(resolve, 100); });
    }
    db = await mysql.createConnection({ ...connection, database });
  } catch (err) {
    await stop();
    throw err;
  }

  const hash = await bcrypt.hash(PASSWORD, 4);
  const insert = async (table, row) => {
    const [result] = await db.query('INSERT INTO ?? SET ?', [table, row]);
    return result.insertId;
  };
  const one = async (sql, params) => (await db.query(sql, params))[0][0];
  let n = 0;

  /** A signed-in user: { id, email, token }. */
  async function user(role, { verified = true } = {}) {
    n += 1;
    const email = `${role}${n}@example.test`;
    const id = await insert('users', {
      full_name: `Test ${role} ${n}`, email, phone: `017${String(n).padStart(8, '0')}`, password_hash: hash, role, email_verified_at: verified ? new Date() : null,
    });
    const { body } = await call('POST', '/auth/login', { body: { identifier: email, password: PASSWORD } });
    return { id, email, token: body.token };
  }

  /** A verified shop with one bookable service and one listed product (10 in stock). */
  async function shop() {
    const owner = await user('garage_owner');
    const id = await insert('garages', {
      owner_user_id: owner.id, name: `Shop ${n}`, address: 'Road 7, Dhanmondi', area: 'Dhanmondi',
      business_phone: '01811111111', status: 'verified',
    });
    const service = await one('SELECT id FROM services WHERE is_active = 1 ORDER BY id LIMIT 1');
    await insert('garage_services', { garage_id: id, service_id: service.id, starting_price: 1000, estimated_minutes: 60 });
    const partId = await insert('inventory_parts', {
      garage_id: id, name: 'Brake pads', unit: 'piece', quantity_on_hand: 10, selling_price: 500, is_listed: 1,
    });
    return { id, owner, partId, serviceId: service.id };
  }

  const vehicle = (customer) => {
    n += 1;
    return insert('vehicles', {
      owner_user_id: customer.id, registration_number: `TEST-${n}`, make: 'Toyota', model: 'Axio', vehicle_type: 'car',
    });
  };
  const stock = async (partId) => Number((await one('SELECT quantity_on_hand AS q FROM inventory_parts WHERE id = ?', [partId])).q);

  /** The newest code "emailed" to this address, waiting for the email if needed. */
  async function lastCode(email, { not } = {}) {
    for (let i = 0; i < 50; i++) {
      const codes = [...log.matchAll(/To: (\S+)\n[^]*?\n[^\n]* is (\d{6})\n/g)].filter((m) => m[1] === email);
      if (codes.length && codes.at(-1)[2] !== not) return codes.at(-1)[2];
      await new Promise((resolve) => { setTimeout(resolve, 50); });
    }
    return null;
  }

  return { lastCode, call, db, one, stop, user, shop, vehicle, stock, password: PASSWORD };
}

/** "YYYY-MM-DD", some days from today. */
function dayFromNow(days) {
  const d = new Date();
  d.setDate(d.getDate() + days);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

module.exports = { startApi, dayFromNow };
