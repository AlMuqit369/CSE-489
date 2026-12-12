const { optionalInt } = require('./validation');

// Shops asking for a service that is not in the catalogue yet; an admin
// approves or rejects it. Shared by routes/garages.js and routes/admin.js.

const SELECT = `
  SELECT r.*, g.name AS garage_name, g.area AS garage_area, g.status AS garage_status,
         u.full_name AS requested_by, rv.full_name AS reviewed_by, s.name AS service_name
    FROM service_requests r
    JOIN garages g ON g.id = r.garage_id
    LEFT JOIN users u ON u.id = r.requested_by_user_id
    LEFT JOIN users rv ON rv.id = r.reviewed_by_user_id
    LEFT JOIN services s ON s.id = r.service_id`;

function toServiceRequest(row) {
  return {
    id: row.id,
    name: row.name,
    description: row.description,
    starting_price: Number(row.starting_price),
    estimated_minutes: row.estimated_minutes,
    status: row.status,
    garage: { id: row.garage_id, name: row.garage_name, area: row.garage_area, status: row.garage_status },
    requested_by: row.requested_by,
    service: row.service_id ? { id: row.service_id, name: row.service_name } : null,
    admin_note: row.admin_note,
    reviewed_by: row.reviewed_by,
    reviewed_at: row.reviewed_at,
    created_at: row.created_at,
  };
}

/** Name, description, price and minutes a shop sends. */
function validateServiceRequest(body) {
  const errors = {};
  const name = String(body.name || '').trim().replace(/\s+/g, ' ');
  const description = String(body.description || '').trim();
  const price = Number(body.starting_price);
  const minutes = optionalInt(body.estimated_minutes);
  if (name.length < 2) errors.name = 'Enter the service name.';
  else if (name.length > 100) errors.name = 'Name must be 100 characters or fewer.';
  if (description.length > 500) errors.description = 'Keep the description under 500 characters.';
  if (body.starting_price === undefined || body.starting_price === '' || !Number.isFinite(price) || price < 0 || price > 1000000) {
    errors.starting_price = 'Enter a price between 0 and 1,000,000.';
  }
  if (minutes !== undefined && (!Number.isInteger(minutes) || minutes < 5 || minutes > 1440)) {
    errors.estimated_minutes = 'Duration must be 5 - 1440 minutes.';
  }
  return {
    errors,
    value: {
      name,
      description: description || null,
      startingPrice: Math.round(price * 100) / 100,
      estimatedMinutes: minutes ?? null,
    },
  };
}

async function loadServiceRequests(db, where, params, limit = 200) {
  const [rows] = await db.query(`${SELECT} WHERE ${where} ORDER BY r.created_at DESC, r.id DESC LIMIT ${limit}`, params);
  return rows.map(toServiceRequest);
}

module.exports = { toServiceRequest, validateServiceRequest, loadServiceRequests };
