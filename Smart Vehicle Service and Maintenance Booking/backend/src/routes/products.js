const express = require('express');
const { getPool } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { point, DISTANCE_SQL } = require('../garageData');
const {
  PRODUCT_SELECT, PRODUCT_VISIBLE, photosFor, toProduct,
} = require('../productData');
const { PRODUCT_CATEGORIES } = require('../validation');

// The shop: parts that verified garages listed for sale, with photos, price,
// discount and the shop's distance. Customers contact the shop (call or
// WhatsApp) from a product; ordering comes next.
const router = express.Router();
router.use(requireAuth);

const SORTS = ['nearest', 'newest', 'price_low', 'price_high', 'discount'];
const FINAL_PRICE = 'COALESCE(p.sale_price, p.selling_price)';

// GET /api/products?search=&category=&garage_id=&lat=&lng=&max_km=&on_sale=1&sort=nearest|newest|price_low|price_high|discount
// With lat/lng each product's shop gets distance_km, and the default order is nearest first (else newest).
router.get('/', async (req, res) => {
  const here = point(req.query);
  const search = String(req.query.search || '').trim();
  const category = PRODUCT_CATEGORIES.includes(req.query.category) ? req.query.category : null;
  const garageId = Number.parseInt(req.query.garage_id, 10) || null;
  const maxKm = Number(req.query.max_km) > 0 ? Number(req.query.max_km) : null;
  let sort = SORTS.includes(req.query.sort) ? req.query.sort : here ? 'nearest' : 'newest';
  if (sort === 'nearest' && !here) sort = 'newest';

  const where = [PRODUCT_VISIBLE];
  const params = [];
  if (search) {
    const like = `%${search.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
    where.push('(p.name LIKE ? OR p.description LIKE ? OR g.name LIKE ?)');
    params.push(like, like, like);
  }
  if (category) {
    where.push('p.category = ?');
    params.push(category);
  }
  if (garageId) {
    where.push('p.garage_id = ?');
    params.push(garageId);
  }
  if (req.query.on_sale === '1' || req.query.on_sale === 'true') where.push('p.sale_price IS NOT NULL');
  const distance = here ? `, IF(g.latitude IS NULL, NULL, ${DISTANCE_SQL}) AS distance_km` : '';
  const distanceParams = here ? [here.lat, here.lat, here.lng] : [];
  if (here && maxKm) {
    where.push(`g.latitude IS NOT NULL AND ${DISTANCE_SQL} <= ?`);
    params.push(here.lat, here.lat, here.lng, maxKm);
  }

  const inStockFirst = 'p.quantity_on_hand <= 0';
  const order = {
    nearest: `distance_km IS NULL, distance_km, ${inStockFirst}, p.name`,
    newest: `${inStockFirst}, p.created_at DESC, p.id DESC`,
    price_low: `${FINAL_PRICE}, p.name`,
    price_high: `${FINAL_PRICE} DESC, p.name`,
    discount: `(p.selling_price - ${FINAL_PRICE}) / p.selling_price DESC, ${inStockFirst}, p.name`,
  }[sort];

  const db = getPool();
  const [rows] = await db.query(
    `SELECT ${PRODUCT_SELECT} ${distance}
       FROM inventory_parts p JOIN garages g ON g.id = p.garage_id
      WHERE ${where.join(' AND ')}
      ORDER BY ${order}
      LIMIT 200`,
    [...distanceParams, ...params],
  );
  const photos = await photosFor(db, rows.map((r) => r.id));
  return res.json({ products: rows.map((r) => toProduct(r, photos.get(r.id))), sort });
});

// GET /api/products/:id?lat=&lng=   { product }
router.get('/:id', async (req, res) => {
  const here = point(req.query);
  const db = getPool();
  const [rows] = await db.query(
    `SELECT ${PRODUCT_SELECT} ${here ? `, IF(g.latitude IS NULL, NULL, ${DISTANCE_SQL}) AS distance_km` : ''}
       FROM inventory_parts p JOIN garages g ON g.id = p.garage_id
      WHERE p.id = ? AND ${PRODUCT_VISIBLE}
      LIMIT 1`,
    [...(here ? [here.lat, here.lat, here.lng] : []), req.params.id],
  );
  if (!rows.length) return res.status(404).json({ message: 'This product is no longer in the shop.' });
  const photos = await photosFor(db, [rows[0].id]);
  return res.json({ product: toProduct(rows[0], photos.get(rows[0].id)) });
});

module.exports = router;
