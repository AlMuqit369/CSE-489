// Service history & maintenance reminders: shared by the vehicle routes, the
// booking routes (a delivered booking is written to the history) and start-up
// (bookings delivered before this feature existed are added once).

// A reminder is "soon" this many days, or this many km, before it is due.
const SOON_DAYS = 14;
const SOON_KM = 500;

const num = (v) => (v == null ? null : Number(v));

// DATE columns are sent as "YYYY-MM-DD" so no time zone can shift the day.
const SELECT_HISTORY = `
  SELECT h.*, DATE_FORMAT(h.service_date, '%Y-%m-%d') AS service_on,
         DATE_FORMAT(h.warranty_until, '%Y-%m-%d') AS warranty_on,
         h.warranty_until >= CURDATE() AS under_warranty,
         b.booking_code
    FROM service_history h
    LEFT JOIN bookings b ON b.id = h.booking_id`;

function toHistoryEntry(row) {
  return {
    id: row.id,
    vehicle_id: row.vehicle_id,
    source: row.source,
    title: row.title,
    notes: row.notes,
    service_date: row.service_on,
    odometer_km: row.odometer_km,
    cost: num(row.cost),
    garage_id: row.garage_id,
    garage_name: row.garage_name,
    warranty_until: row.warranty_on,
    under_warranty: row.warranty_on ? Boolean(row.under_warranty) : false,
    booking_id: row.booking_id,
    booking_code: row.booking_code || null,
    created_at: row.created_at,
  };
}

/** A vehicle's history, newest first. */
async function loadHistory(conn, vehicleId) {
  const [rows] = await conn.query(
    `${SELECT_HISTORY} WHERE h.vehicle_id = ? ORDER BY h.service_date DESC, h.id DESC`,
    [vehicleId],
  );
  return rows.map(toHistoryEntry);
}

async function loadHistoryEntry(conn, vehicleId, id) {
  const [rows] = await conn.query(`${SELECT_HISTORY} WHERE h.vehicle_id = ? AND h.id = ? LIMIT 1`, [vehicleId, id]);
  return rows[0] ? toHistoryEntry(rows[0]) : null;
}

/**
 * Adds a delivered booking to its vehicle's service history: the service, the
 * garage, the delivery date, the odometer from the inspection, what the paid
 * invoice charged and the garage's warranty. Raises the vehicle's mileage if
 * the inspection read more. Does nothing if the booking is already recorded.
 */
async function recordDeliveredBooking(conn, bookingId) {
  const [rows] = await conn.query(
    `SELECT b.id, b.vehicle_id, b.garage_id, b.service_name, g.name AS garage_name,
            DATE_FORMAT(COALESCE(
              (SELECT MAX(h.changed_at) FROM booking_status_history h
                WHERE h.booking_id = b.id AND h.new_status = 'delivered'),
              b.updated_at), '%Y-%m-%d') AS delivered_on,
            (SELECT i.odometer_km FROM inspections i WHERE i.booking_id = b.id) AS odometer_km,
            inv.id AS invoice_id, inv.total_amount, inv.warranty_months
       FROM bookings b
       JOIN garages g ON g.id = b.garage_id
       LEFT JOIN invoices inv ON inv.id = (
            SELECT i.id FROM invoices i WHERE i.booking_id = b.id AND i.status = 'paid' ORDER BY i.id DESC LIMIT 1)
      WHERE b.id = ? AND b.status = 'delivered'`,
    [bookingId],
  );
  const b = rows[0];
  if (!b) return;

  let notes = null;
  if (b.invoice_id) {
    const [items] = await conn.query(
      'SELECT description FROM invoice_items WHERE invoice_id = ? ORDER BY sort_order, id',
      [b.invoice_id],
    );
    notes = items.map((i) => i.description).join(', ').slice(0, 1000) || null;
  }
  const months = Number(b.warranty_months) || 0;
  await conn.query(
    `INSERT INTO service_history
       (vehicle_id, booking_id, garage_id, garage_name, title, notes, service_date, odometer_km, cost, warranty_until, source)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, IF(? > 0, DATE_ADD(?, INTERVAL ? MONTH), NULL), 'booking')
     ON DUPLICATE KEY UPDATE id = id`,
    [b.vehicle_id, b.id, b.garage_id, b.garage_name, b.service_name, notes, b.delivered_on, b.odometer_km,
      b.total_amount, months, b.delivered_on, months],
  );
  if (b.odometer_km != null) await raiseMileage(conn, b.vehicle_id, b.odometer_km);
}

/** Bookings delivered before service history existed get their entry once. */
async function backfillHistory(conn) {
  const [rows] = await conn.query(
    `SELECT b.id FROM bookings b
      WHERE b.status = 'delivered' AND NOT EXISTS (SELECT 1 FROM service_history h WHERE h.booking_id = b.id)`,
  );
  for (const r of rows) await recordDeliveredBooking(conn, r.id);
  return rows.length;
}

/** Odometers only go up: sets the mileage if it is higher than what is stored. */
async function raiseMileage(conn, vehicleId, km) {
  await conn.query('UPDATE vehicles SET mileage_km = ? WHERE id = ? AND (mileage_km IS NULL OR mileage_km < ?)', [
    km,
    vehicleId,
    km,
  ]);
}

// --- Reminders ------------------------------------------------------------------

const SELECT_REMINDER = `
  SELECT r.*, DATE_FORMAT(r.due_date, '%Y-%m-%d') AS due_on, DATEDIFF(r.due_date, CURDATE()) AS days_left
    FROM maintenance_reminders r`;

const URGENCY_RANK = { overdue: 0, soon: 1, planned: 2 };

/** overdue | soon | planned, from the date and the vehicle's mileage. */
function urgencyOf(daysLeft, kmLeft) {
  if ((daysLeft != null && daysLeft < 0) || (kmLeft != null && kmLeft <= 0)) return 'overdue';
  if ((daysLeft != null && daysLeft <= SOON_DAYS) || (kmLeft != null && kmLeft <= SOON_KM)) return 'soon';
  return 'planned';
}

function toReminder(row, mileageKm) {
  const active = row.status === 'active';
  const daysLeft = row.due_on ? Number(row.days_left) : null;
  const kmLeft = row.due_odometer_km != null && mileageKm != null ? row.due_odometer_km - mileageKm : null;
  return {
    id: row.id,
    vehicle_id: row.vehicle_id,
    title: row.title,
    notes: row.notes,
    due_date: row.due_on,
    due_odometer_km: row.due_odometer_km,
    repeat_months: row.repeat_months,
    repeat_km: row.repeat_km,
    status: row.status,
    days_left: active ? daysLeft : null,
    km_left: active ? kmLeft : null,
    urgency: active ? urgencyOf(daysLeft, kmLeft) : null,
    completed_at: row.completed_at,
    completed_odometer_km: row.completed_odometer_km,
    created_at: row.created_at,
  };
}

/** Most urgent first; then the nearest date, then the nearest mileage. */
function byUrgency(a, b) {
  const big = Number.MAX_SAFE_INTEGER;
  return (
    URGENCY_RANK[a.urgency] - URGENCY_RANK[b.urgency] ||
    (a.days_left ?? big) - (b.days_left ?? big) ||
    (a.km_left ?? big) - (b.km_left ?? big) ||
    a.id - b.id
  );
}

/** Active reminders (most urgent first) and the last 20 done. */
async function loadReminders(conn, vehicle) {
  const [rows] = await conn.query(
    `${SELECT_REMINDER} WHERE r.vehicle_id = ?
      ORDER BY r.status = 'active' DESC, r.completed_at DESC, r.id DESC`,
    [vehicle.id],
  );
  const all = rows.map((r) => toReminder(r, vehicle.mileage_km));
  return {
    active: all.filter((r) => r.status === 'active').sort(byUrgency),
    completed: all.filter((r) => r.status === 'completed').slice(0, 20),
  };
}

async function loadReminder(conn, vehicle, id) {
  const [rows] = await conn.query(`${SELECT_REMINDER} WHERE r.vehicle_id = ? AND r.id = ? LIMIT 1`, [vehicle.id, id]);
  return rows[0] ? toReminder(rows[0], vehicle.mileage_km) : null;
}

/**
 * For the vehicle list and Home: per vehicle, the date of the last service,
 * the most urgent active reminder and how many are overdue or due soon.
 */
async function vehicleSummaries(conn, vehicles) {
  const out = new Map(vehicles.map((v) => [v.id, { last_service_date: null, next_reminder: null, due_reminders: 0 }]));
  if (!vehicles.length) return out;
  const ids = vehicles.map((v) => v.id);
  const mileage = new Map(vehicles.map((v) => [v.id, v.mileage_km]));
  const [[last], [reminders]] = await Promise.all([
    conn.query(
      `SELECT vehicle_id, DATE_FORMAT(MAX(service_date), '%Y-%m-%d') AS last_on
         FROM service_history WHERE vehicle_id IN (?) GROUP BY vehicle_id`,
      [ids],
    ),
    conn.query(`${SELECT_REMINDER} WHERE r.vehicle_id IN (?) AND r.status = 'active'`, [ids]),
  ]);
  for (const l of last) out.get(l.vehicle_id).last_service_date = l.last_on;
  const grouped = new Map(ids.map((id) => [id, []]));
  for (const r of reminders) grouped.get(r.vehicle_id).push(toReminder(r, mileage.get(r.vehicle_id)));
  for (const [id, list] of grouped) {
    list.sort(byUrgency);
    const s = out.get(id);
    s.next_reminder = list[0] || null;
    s.due_reminders = list.filter((r) => r.urgency !== 'planned').length;
  }
  return out;
}

module.exports = {
  SOON_DAYS,
  SOON_KM,
  loadHistory,
  loadHistoryEntry,
  recordDeliveredBooking,
  backfillHistory,
  raiseMileage,
  loadReminders,
  loadReminder,
  vehicleSummaries,
};
