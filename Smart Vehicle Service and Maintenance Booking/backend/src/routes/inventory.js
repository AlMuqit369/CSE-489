const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { validateMovement, validatePart } = require('../validation');
const {
  inventoryScope,
  inventorySummary,
  listParts,
  loadMovements,
  loadPart,
  moveStock,
} = require('../inventoryData');

// Spare-parts inventory. The garage owner manages their garage's parts and
// stock; the garage's mechanics can look parts up (to record parts used on a
// job, see POST /api/bookings/:id/parts).
const router = express.Router();
router.use(requireAuth, requireRole('garage_owner', 'mechanic'));

const fieldErrors = (res, errors) => res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
const DUPLICATE_SKU = { message: 'Another part already uses this code.', errors: { sku: 'Another part already uses this code.' } };

/** Sets req.scope, or answers with the error. */
async function withScope(req, res, { manage = false } = {}) {
  const scope = await inventoryScope(getPool(), req.auth);
  if (scope.error) {
    res.status(scope.error[0]).json(scope.error[1]);
    return null;
  }
  if (manage && !scope.canManage) {
    res.status(403).json({ message: 'Only the garage owner can change the inventory.' });
    return null;
  }
  return scope;
}

// GET /api/inventory/summary   { parts, low_stock, out_of_stock, stock_value }
router.get('/summary', async (req, res) => {
  const scope = await withScope(req, res);
  if (!scope) return undefined;
  return res.json({ summary: await inventorySummary(getPool(), scope.garageId) });
});

// GET /api/inventory?search=pads&filter=all|low|archived   { parts, summary, can_manage }
router.get('/', async (req, res) => {
  const scope = await withScope(req, res);
  if (!scope) return undefined;
  const db = getPool();
  const filter = ['low', 'archived'].includes(req.query.filter) ? req.query.filter : 'all';
  const [parts, summary] = await Promise.all([
    listParts(db, scope.garageId, { search: req.query.search, filter }),
    inventorySummary(db, scope.garageId),
  ]);
  return res.json({ parts, summary, can_manage: scope.canManage });
});

// POST /api/inventory
// body: { name, sku, unit, minimum_quantity, unit_cost, selling_price, supplier_name, supplier_phone, opening_quantity }
router.post('/', async (req, res) => {
  const scope = await withScope(req, res, { manage: true });
  if (!scope) return undefined;
  const { errors, value } = validatePart(req.body || {}, { creating: true });
  if (Object.keys(errors).length) return fieldErrors(res, errors);

  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const [result] = await conn.query(
      `INSERT INTO inventory_parts
         (garage_id, sku, name, unit, minimum_quantity, unit_cost, selling_price, supplier_name, supplier_phone)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [scope.garageId, value.sku, value.name, value.unit, value.minimumQuantity, value.unitCost, value.sellingPrice,
        value.supplierName, value.supplierPhone],
    );
    if (value.openingQuantity > 0) {
      await moveStock(conn, {
        garageId: scope.garageId,
        partId: result.insertId,
        type: 'stock_in',
        change: value.openingQuantity,
        unitCost: value.unitCost,
        supplierName: value.supplierName,
        note: 'Opening stock',
        userId: req.auth.userId,
      });
    }
    await conn.commit();
    return res.status(201).json({ part: await loadPart(conn, scope.garageId, result.insertId) });
  } catch (err) {
    await conn.rollback();
    if (err.code === 'ER_DUP_ENTRY') return res.status(409).json(DUPLICATE_SKU);
    throw err;
  } finally {
    conn.release();
  }
});

// GET /api/inventory/:id   { part, movements (newest 50) }
router.get('/:id', async (req, res) => {
  const scope = await withScope(req, res);
  if (!scope) return undefined;
  const db = getPool();
  const part = await loadPart(db, scope.garageId, req.params.id);
  if (!part) return res.status(404).json({ message: 'Part not found.' });
  return res.json({ part, movements: await loadMovements(db, part.id), can_manage: scope.canManage });
});

// PUT /api/inventory/:id   same body as POST (no opening_quantity), plus is_active to archive/restore.
// The quantity changes only through movements.
router.put('/:id', async (req, res) => {
  const scope = await withScope(req, res, { manage: true });
  if (!scope) return undefined;
  const db = getPool();
  const part = await loadPart(db, scope.garageId, req.params.id);
  if (!part) return res.status(404).json({ message: 'Part not found.' });
  const { errors, value } = validatePart(req.body || {});
  if (Object.keys(errors).length) return fieldErrors(res, errors);
  try {
    await db.query(
      `UPDATE inventory_parts
          SET sku = ?, name = ?, unit = ?, minimum_quantity = ?, unit_cost = ?, selling_price = ?,
              supplier_name = ?, supplier_phone = ?, is_active = ?
        WHERE id = ?`,
      [value.sku, value.name, value.unit, value.minimumQuantity, value.unitCost, value.sellingPrice,
        value.supplierName, value.supplierPhone, value.isActive ?? part.is_active, part.id],
    );
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') return res.status(409).json(DUPLICATE_SKU);
    throw err;
  }
  return res.json({ part: await loadPart(db, scope.garageId, part.id) });
});

// DELETE /api/inventory/:id   archives the part (its movements are kept; PUT is_active: true restores it).
router.delete('/:id', async (req, res) => {
  const scope = await withScope(req, res, { manage: true });
  if (!scope) return undefined;
  const [result] = await getPool().query(
    'UPDATE inventory_parts SET is_active = 0 WHERE id = ? AND garage_id = ?',
    [req.params.id, scope.garageId],
  );
  if (!result.affectedRows) return res.status(404).json({ message: 'Part not found.' });
  return res.status(204).end();
});

// POST /api/inventory/:id/movements
// body: { type: stock_in, quantity, unit_cost, supplier_name, note }
//     | { type: stock_out, quantity, note }
//     | { type: adjustment, counted_quantity, note (required) }
router.post('/:id/movements', async (req, res) => {
  const scope = await withScope(req, res, { manage: true });
  if (!scope) return undefined;
  const { errors, value } = validateMovement(req.body || {});
  if (Object.keys(errors).length) return fieldErrors(res, errors);

  const conn = await getPool().getConnection();
  try {
    await conn.beginTransaction();
    const moved = await moveStock(conn, {
      garageId: scope.garageId,
      partId: req.params.id,
      type: value.type,
      change: value.type === 'stock_out' ? -value.quantity : value.quantity,
      countedQuantity: value.countedQuantity,
      unitCost: value.unitCost,
      supplierName: value.supplierName,
      note: value.note,
      userId: req.auth.userId,
    });
    if (moved.error) {
      await conn.rollback();
      return res.status(moved.error[0]).json(moved.error[1]);
    }
    await conn.commit();
    const part = await loadPart(conn, scope.garageId, req.params.id);
    return res.status(201).json({ part, movements: await loadMovements(conn, part.id) });
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
});

module.exports = router;
