// Garage spare-parts inventory: parts, stock movements and parts used on jobs.
// Stock only changes through moveStock, which locks the part row so two
// movements at once cannot both spend the same last item.

const { ownerGarage } = require('./garageData');
const { discountPercent, photosFor } = require('./productData');
const round2 = (n) => Math.round(n * 100) / 100;
const num = (v) => (v === null || v === undefined ? null : Number(v));

/** 'out' (nothing left), 'low' (at or below the minimum) or 'ok'. */
function stockStatus(onHand, minimum) {
  if (onHand <= 0) return 'out';
  if (minimum > 0 && onHand <= minimum) return 'low';
  return 'ok';
}

function toPart(row, photos = []) {
  const onHand = Number(row.quantity_on_hand);
  const minimum = Number(row.minimum_quantity);
  const unitCost = num(row.unit_cost);
  const sellingPrice = num(row.selling_price);
  const salePrice = num(row.sale_price);
  return {
    id: row.id,
    garage_id: row.garage_id,
    sku: row.sku,
    name: row.name,
    unit: row.unit,
    quantity_on_hand: onHand,
    minimum_quantity: minimum,
    unit_cost: unitCost,
    selling_price: sellingPrice,
    sale_price: salePrice,
    discount_percent: discountPercent(sellingPrice, salePrice),
    is_listed: Boolean(row.is_listed),
    category: row.category ?? null,
    description: row.description ?? null,
    photos,
    supplier_name: row.supplier_name,
    supplier_phone: row.supplier_phone,
    is_active: Boolean(row.is_active),
    stock_status: stockStatus(onHand, minimum),
    stock_value: unitCost === null ? null : round2(unitCost * onHand),
    last_movement_at: row.last_movement_at ?? null,
    created_at: row.created_at,
    updated_at: row.updated_at,
  };
}

const SELECT_PART = `
  SELECT p.*,
         (SELECT MAX(t.created_at) FROM inventory_transactions t WHERE t.part_id = p.id) AS last_movement_at
    FROM inventory_parts p`;

/**
 * Which garage's stock the signed-in user works with: a garage owner's own
 * garage (they can change it), or the garage an active mechanic works at
 * (read only). Returns { garageId, canManage } or { error: [status, body] }.
 */
async function inventoryScope(conn, auth) {
  if (auth.role === 'garage_owner') {
    const garage = await ownerGarage(conn, auth);
    if (!garage) return { error: [409, { message: 'Create your garage profile first.' }] };
    return { garageId: garage.id, canManage: true };
  }
  const [rows] = await conn.query(
    'SELECT garage_id FROM garage_mechanics WHERE mechanic_user_id = ? AND is_active = 1 LIMIT 1',
    [auth.userId],
  );
  if (!rows.length) return { error: [403, { message: 'You are not working at a garage.' }] };
  return { garageId: rows[0].garage_id, canManage: false };
}

/**
 * Parts of a garage, A-Z. filter: 'low' (low or out of stock), 'listed' (in the shop), 'archived', or
 * anything else for every active part. search matches the name, code or supplier.
 */
async function listParts(conn, garageId, { search = '', filter = 'all' } = {}) {
  const where = ['p.garage_id = ?'];
  const params = [garageId];
  if (filter === 'archived') where.push('p.is_active = 0');
  else where.push('p.is_active = 1');
  if (filter === 'listed') where.push('p.is_listed = 1');
  if (filter === 'low') where.push('(p.quantity_on_hand <= 0 OR (p.minimum_quantity > 0 AND p.quantity_on_hand <= p.minimum_quantity))');
  const q = String(search || '').trim();
  if (q) {
    where.push('(p.name LIKE ? OR p.sku LIKE ? OR p.supplier_name LIKE ?)');
    const like = `%${q.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
    params.push(like, like, like);
  }
  const [rows] = await conn.query(`${SELECT_PART} WHERE ${where.join(' AND ')} ORDER BY p.name, p.id`, params);
  const photos = await photosFor(conn, rows.map((r) => r.id));
  return rows.map((r) => toPart(r, photos.get(r.id)));
}

async function loadPart(conn, garageId, partId) {
  const [rows] = await conn.query(`${SELECT_PART} WHERE p.id = ? AND p.garage_id = ? LIMIT 1`, [partId, garageId]);
  if (!rows.length) return null;
  const photos = await photosFor(conn, [rows[0].id]);
  return toPart(rows[0], photos.get(rows[0].id));
}

/** Counts for the dashboard and the low-stock alert (active parts only). */
async function inventorySummary(conn, garageId) {
  const [[row]] = await conn.query(
    `SELECT COUNT(*) AS parts,
            COALESCE(SUM(quantity_on_hand <= 0), 0) AS out_of_stock,
            COALESCE(SUM(quantity_on_hand > 0 AND minimum_quantity > 0 AND quantity_on_hand <= minimum_quantity), 0) AS low_stock,
            COALESCE(SUM(quantity_on_hand * COALESCE(unit_cost, 0)), 0) AS stock_value
       FROM inventory_parts WHERE garage_id = ? AND is_active = 1`,
    [garageId],
  );
  return {
    parts: Number(row.parts),
    low_stock: Number(row.low_stock),
    out_of_stock: Number(row.out_of_stock),
    stock_value: round2(Number(row.stock_value)),
  };
}

/** A part's movements, newest first. */
async function loadMovements(conn, partId, limit = 50) {
  const [rows] = await conn.query(
    `SELECT t.*, b.booking_code, o.order_code, u.full_name AS recorded_by
       FROM inventory_transactions t
       LEFT JOIN bookings b ON b.id = t.booking_id
       LEFT JOIN orders o ON o.id = t.order_id
       LEFT JOIN users u ON u.id = t.recorded_by_user_id
      WHERE t.part_id = ?
      ORDER BY t.id DESC
      LIMIT ?`,
    [partId, limit],
  );
  return rows.map((r) => ({
    id: r.id,
    type: r.transaction_type,
    quantity: Number(r.quantity),
    quantity_after: Number(r.quantity_after),
    unit_cost: num(r.unit_cost),
    supplier_name: r.supplier_name,
    note: r.note,
    booking_id: r.booking_id,
    booking_code: r.booking_code,
    order_id: r.order_id,
    order_code: r.order_code,
    recorded_by: r.recorded_by,
    created_at: r.created_at,
  }));
}

const unitLabel = (qty, unit) => `${qty} ${unit}`;

/**
 * Changes a part's stock inside the caller's transaction and logs it.
 * change: the signed amount (+ in, - out); for an adjustment pass
 * countedQuantity instead. A stock-in with a cost or supplier also updates
 * the part's current cost and supplier.
 * Returns { transactionId, quantityAfter } or { error: [status, body] }.
 */
async function moveStock(conn, { garageId, partId, type, change, countedQuantity, unitCost, supplierName, note, bookingId, orderId, userId }) {
  const [rows] = await conn.query(
    'SELECT * FROM inventory_parts WHERE id = ? AND garage_id = ? FOR UPDATE',
    [partId, garageId],
  );
  const part = rows[0];
  if (!part) return { error: [404, { message: 'Part not found.' }] };
  if (!part.is_active && type !== 'adjustment') {
    return { error: [409, { message: 'This part is archived. Restore it to move stock.' }] };
  }
  const onHand = Number(part.quantity_on_hand);
  const delta = type === 'adjustment' ? round2(countedQuantity - onHand) : round2(change);
  const after = round2(onHand + delta);
  if (after < 0) {
    const left = `Only ${unitLabel(onHand, part.unit)} in stock.`;
    return { error: [409, { message: left, errors: { quantity: left } }] };
  }
  if (delta === 0) {
    return { error: [400, { message: 'Nothing to change.', errors: { counted_quantity: `The stock is already ${unitLabel(onHand, part.unit)}.` } }] };
  }
  await conn.query(
    `UPDATE inventory_parts
        SET quantity_on_hand = ?,
            unit_cost = COALESCE(?, unit_cost),
            supplier_name = COALESCE(?, supplier_name)
      WHERE id = ?`,
    [after, unitCost ?? null, supplierName ?? null, part.id],
  );
  const [result] = await conn.query(
    `INSERT INTO inventory_transactions
       (part_id, booking_id, order_id, recorded_by_user_id, transaction_type, quantity, quantity_after, unit_cost, supplier_name, note)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [part.id, bookingId ?? null, orderId ?? null, userId ?? null, type, delta, after, unitCost ?? null, supplierName ?? null, note ?? null],
  );
  return { transactionId: result.insertId, quantityAfter: after };
}

/** Net parts taken from stock for a booking (used minus returned), A-Z. */
async function partsUsedOn(conn, bookingId) {
  const [rows] = await conn.query(
    `SELECT p.id AS part_id, p.name, p.sku, p.unit, p.selling_price, -SUM(t.quantity) AS used,
            MAX(t.created_at) AS last_at
       FROM inventory_transactions t
       JOIN inventory_parts p ON p.id = t.part_id
      WHERE t.booking_id = ?
      GROUP BY p.id
     HAVING used > 0
      ORDER BY p.name`,
    [bookingId],
  );
  return rows.map((r) => ({
    part_id: r.part_id,
    name: r.name,
    sku: r.sku,
    unit: r.unit,
    quantity: round2(Number(r.used)),
    selling_price: num(r.selling_price),
    last_at: r.last_at,
  }));
}

module.exports = {
  inventoryScope,
  inventorySummary,
  listParts,
  loadMovements,
  loadPart,
  moveStock,
  partsUsedOn,
  stockStatus,
  toPart,
};
