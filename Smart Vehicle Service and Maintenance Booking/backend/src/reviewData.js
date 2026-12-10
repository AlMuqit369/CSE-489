// Reviews & ratings: shared by the booking routes (writing a review or a
// reply) and the garage routes (the public list on a garage's profile).

// A customer can change their review for this many days after posting it.
const REVIEW_EDIT_DAYS = 30;

const SELECT_REVIEW = `
  SELECT r.*, u.full_name AS customer_name, b.service_name, v.make, v.model,
         r.created_at > NOW() - INTERVAL ${REVIEW_EDIT_DAYS} DAY AS editable
    FROM reviews r
    JOIN users u    ON u.id = r.customer_user_id
    JOIN bookings b ON b.id = r.booking_id
    LEFT JOIN vehicles v ON v.id = b.vehicle_id`;

/** Reviews are public, so only the first name and an initial: "Demo Customer" -> "Demo C." */
function shortName(full) {
  const parts = String(full || '').trim().split(/\s+/).filter(Boolean);
  if (!parts.length) return 'Customer';
  if (parts.length === 1) return parts[0];
  return `${parts[0]} ${parts[parts.length - 1][0].toUpperCase()}.`;
}

/** withBooking: the garage owner's own list, so they can open the booking and reply. */
function toReview(row, { withBooking = false } = {}) {
  const out = {
    id: row.id,
    rating: Number(row.rating),
    comment: row.comment,
    customer_name: shortName(row.customer_name),
    service_name: row.service_name,
    vehicle: row.make ? `${row.make} ${row.model}` : null,
    created_at: row.created_at,
    updated_at: row.updated_at,
    reply: row.garage_reply,
    replied_at: row.replied_at,
  };
  if (withBooking) out.booking_id = row.booking_id;
  return out;
}

/** The review on one booking, or null. `editable` says if it is still inside the edit window. */
async function loadReview(conn, bookingId) {
  const [rows] = await conn.query(`${SELECT_REVIEW} WHERE r.booking_id = ? LIMIT 1`, [bookingId]);
  return rows.length ? { review: toReview(rows[0]), editable: Boolean(rows[0].editable) } : null;
}

/** Recomputes the garage's average and count from its reviews. */
async function refreshGarageRating(conn, garageId) {
  await conn.query(
    `UPDATE garages g
        SET g.average_rating = COALESCE((SELECT ROUND(AVG(r.rating), 2) FROM reviews r WHERE r.garage_id = g.id), 0),
            g.review_count = (SELECT COUNT(*) FROM reviews r WHERE r.garage_id = g.id),
            g.updated_at = g.updated_at
      WHERE g.id = ?`,
    [garageId],
  );
}

/** Average, count and how many reviews gave each number of stars. */
async function reviewSummary(conn, garageId) {
  const [rows] = await conn.query(
    'SELECT rating, COUNT(*) AS n FROM reviews WHERE garage_id = ? GROUP BY rating',
    [garageId],
  );
  const breakdown = { 5: 0, 4: 0, 3: 0, 2: 0, 1: 0 };
  let count = 0;
  let sum = 0;
  for (const r of rows) {
    breakdown[r.rating] = Number(r.n);
    count += Number(r.n);
    sum += Number(r.rating) * Number(r.n);
  }
  return {
    average_rating: count ? Math.round((sum / count) * 100) / 100 : 0,
    review_count: count,
    breakdown,
  };
}

/** Newest first. `stars` filters to one rating. */
async function listReviews(conn, garageId, { offset = 0, limit = 20, stars = null, withBooking = false } = {}) {
  const params = [garageId];
  let where = 'r.garage_id = ?';
  if (stars) {
    where += ' AND r.rating = ?';
    params.push(stars);
  }
  const [rows] = await conn.query(`${SELECT_REVIEW} WHERE ${where} ORDER BY r.created_at DESC, r.id DESC LIMIT ? OFFSET ?`, [
    ...params,
    limit + 1, // one extra to know if there are more
    offset,
  ]);
  return {
    reviews: rows.slice(0, limit).map((r) => toReview(r, { withBooking })),
    has_more: rows.length > limit,
  };
}

module.exports = { REVIEW_EDIT_DAYS, loadReview, refreshGarageRating, reviewSummary, listReviews, shortName };
