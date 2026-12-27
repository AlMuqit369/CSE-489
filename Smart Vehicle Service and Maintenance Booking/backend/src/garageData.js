const { getPool } = require('./db');

// Customers only see and use verified garages whose owner's account is active:
// deactivating an owner takes their shops offline. For queries on "garages g".
const GARAGE_OPEN = `(g.status = 'verified' AND EXISTS (
  SELECT 1 FROM users owner WHERE owner.id = g.owner_user_id AND owner.is_active = 1))`;

// Garage helpers shared by the owner/customer routes and the admin routes.

function parseJson(value) {
  if (value == null) return null;
  if (typeof value === 'object') return value; // MySQL returns JSON as an object
  try {
    return JSON.parse(value); // MariaDB (XAMPP) returns it as text
  } catch {
    return null;
  }
}

function toGarage(row, services = []) {
  return {
    id: row.id,
    owner_user_id: row.owner_user_id,
    name: row.name,
    description: row.description,
    business_phone: row.business_phone,
    email: row.email,
    whatsapp_number: row.whatsapp_number,
    address: row.address,
    area: row.area,
    opening_hours: parseJson(row.opening_hours),
    latitude: row.latitude == null ? null : Number(row.latitude),
    longitude: row.longitude == null ? null : Number(row.longitude),
    distance_km: row.distance_km == null ? null : Math.round(Number(row.distance_km) * 10) / 10,
    status: row.status,
    average_rating: Number(row.average_rating),
    review_count: Number(row.review_count || 0),
    status_note: row.status_note || null,
    offers_delivery: Boolean(row.offers_delivery),
    delivery_fee: Number(row.delivery_fee || 0),
    delivery_radius_km: row.delivery_radius_km == null ? null : Number(row.delivery_radius_km),
    offers_roadside: Boolean(row.offers_roadside),
    roadside_radius_km: Number(row.roadside_radius_km ?? 10),
    roadside_fee: Number(row.roadside_fee || 0),
    created_at: row.created_at,
    services,
  };
}

/**
 * Loads offered services for the given garage ids, grouped by garage id.
 * onlyAvailable: what customers see (hides services the garage switched off
 * and services an admin removed from the catalogue).
 */
async function servicesFor(garageIds, { onlyAvailable = false } = {}) {
  const grouped = new Map(garageIds.map((id) => [id, []]));
  if (!garageIds.length) return grouped;

  const [rows] = await getPool().query(
    `SELECT gs.garage_id, gs.service_id, s.name, s.is_active AS catalogue_active, gs.starting_price, gs.estimated_minutes, gs.is_available
       FROM garage_services gs
       JOIN services s ON s.id = gs.service_id
      WHERE gs.garage_id IN (?) ${onlyAvailable ? 'AND gs.is_available = 1 AND s.is_active = 1' : ''}
      ORDER BY s.name`,
    [garageIds],
  );
  for (const r of rows) {
    grouped.get(r.garage_id).push({
      service_id: r.service_id,
      name: r.name,
      starting_price: Number(r.starting_price),
      estimated_minutes: r.estimated_minutes,
      is_available: Boolean(r.is_available),
      catalogue_active: Boolean(r.catalogue_active),
    });
  }
  return grouped;
}

/**
 * The branch a garage owner is working on: the one named by the X-Garage-Id
 * header if it is theirs, otherwise their first garage. undefined if none.
 */
async function ownerGarage(db, auth) {
  const [rows] = await db.query(
    `SELECT * FROM garages WHERE owner_user_id = ?
      ORDER BY id = ? DESC, id LIMIT 1`,
    [auth.userId, auth.garageId || 0],
  );
  return rows[0];
}

/** SQL for the distance in km from (?, ?) = (lat, lng) to a garage g (haversine). */
const DISTANCE_SQL = `(6371 * 2 * ASIN(SQRT(
  POWER(SIN(RADIANS(g.latitude - ?) / 2), 2) +
  COS(RADIANS(?)) * COS(RADIANS(g.latitude)) * POWER(SIN(RADIANS(g.longitude - ?) / 2), 2))))`;

/** { lat, lng } from ?lat=&lng= in a query string, or null. */
function point(query) {
  const lat = Number(query.lat);
  const lng = Number(query.lng);
  if (query.lat === undefined || query.lng === undefined || !Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  if (Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  return { lat, lng };
}

module.exports = { parseJson, toGarage, servicesFor, ownerGarage, point, DISTANCE_SQL, GARAGE_OPEN };
