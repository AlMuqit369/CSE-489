const fs = require('fs/promises');
const path = require('path');
const crypto = require('crypto');
const config = require('./config');
const { GARAGE_OPEN } = require('./garageData');

// Shop listings are inventory parts with is_listed set. This file has what the
// inventory (owner) side and the public catalogue (customers) share: photos,
// prices with a discount, and the customer-facing product shape.

const MAX_PHOTOS = 6;
const PHOTO_DIR = 'products';
const FEW_LEFT = 5; // at or below this, customers see "Only N left"

const photoUrl = (fileName) => `/uploads/${PHOTO_DIR}/${fileName}`;

/** Photos for the given part ids, cover first: Map(partId -> [{ id, url }]). */
async function photosFor(conn, partIds) {
  const grouped = new Map(partIds.map((id) => [id, []]));
  if (!partIds.length) return grouped;
  const [rows] = await conn.query(
    'SELECT id, part_id, file_name FROM product_photos WHERE part_id IN (?) ORDER BY sort_order, id',
    [partIds],
  );
  for (const r of rows) grouped.get(r.part_id)?.push({ id: r.id, url: photoUrl(r.file_name) });
  return grouped;
}

/** Whole-number percent off, or null when there is no sale price. */
function discountPercent(price, salePrice) {
  if (price === null || salePrice === null || !(price > 0) || salePrice >= price) return null;
  return Math.round(((price - salePrice) / price) * 100);
}

/** JPEG, PNG or WebP from the first bytes; returns the file extension or null. */
function imageType(buffer) {
  if (!Buffer.isBuffer(buffer) || buffer.length < 12) return null;
  if (buffer[0] === 0xff && buffer[1] === 0xd8 && buffer[2] === 0xff) return 'jpg';
  if (buffer.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return 'png';
  if (buffer.toString('ascii', 0, 4) === 'RIFF' && buffer.toString('ascii', 8, 12) === 'WEBP') return 'webp';
  return null;
}

/** Saves the image under a random name; returns the file name. */
async function savePhotoFile(buffer, extension) {
  const dir = path.join(config.uploadDir, PHOTO_DIR);
  await fs.mkdir(dir, { recursive: true });
  const fileName = `${crypto.randomUUID()}.${extension}`;
  await fs.writeFile(path.join(dir, fileName), buffer);
  return fileName;
}

async function removePhotoFile(fileName) {
  try {
    await fs.unlink(path.join(config.uploadDir, PHOTO_DIR, path.basename(fileName)));
  } catch (err) {
    if (err.code !== 'ENOENT') throw err;
  }
}

const num = (v) => (v === null || v === undefined ? null : Number(v));

/**
 * A listed part as customers see it: price and sale price, stock in words
 * (never the cost, supplier or exact count), photos and the shop.
 * row: inventory_parts columns plus g_* garage columns (see PRODUCT_SELECT).
 */
function toProduct(row, photos = []) {
  const price = num(row.selling_price);
  const salePrice = num(row.sale_price);
  const onHand = Number(row.quantity_on_hand);
  return {
    id: row.id,
    name: row.name,
    description: row.description,
    category: row.category,
    unit: row.unit,
    price,
    sale_price: salePrice,
    final_price: salePrice ?? price,
    discount_percent: discountPercent(price, salePrice),
    in_stock: onHand > 0,
    few_left: onHand > 0 && onHand <= FEW_LEFT ? onHand : null,
    photos,
    garage: {
      id: row.garage_id,
      name: row.g_name,
      area: row.g_area,
      address: row.g_address,
      business_phone: row.g_business_phone,
      whatsapp_number: row.g_whatsapp_number,
      latitude: num(row.g_latitude),
      longitude: num(row.g_longitude),
      distance_km: row.distance_km == null ? null : Math.round(Number(row.distance_km) * 10) / 10,
      average_rating: Number(row.g_average_rating),
      review_count: Number(row.g_review_count || 0),
      offers_delivery: Boolean(row.g_offers_delivery),
      delivery_fee: Number(row.g_delivery_fee || 0),
      delivery_radius_km: row.g_delivery_radius_km == null ? null : Number(row.g_delivery_radius_km),
    },
    updated_at: row.updated_at,
  };
}

const PRODUCT_SELECT = `
  p.*, g.name AS g_name, g.area AS g_area, g.address AS g_address, g.business_phone AS g_business_phone,
  g.whatsapp_number AS g_whatsapp_number, g.latitude AS g_latitude, g.longitude AS g_longitude,
  g.average_rating AS g_average_rating, g.review_count AS g_review_count,
  g.offers_delivery AS g_offers_delivery, g.delivery_fee AS g_delivery_fee, g.delivery_radius_km AS g_delivery_radius_km`;

// What customers can see: listed, not archived, priced, at an open garage.
const PRODUCT_VISIBLE = `p.is_listed = 1 AND p.is_active = 1 AND p.selling_price > 0 AND ${GARAGE_OPEN}`;

module.exports = {
  MAX_PHOTOS,
  PRODUCT_SELECT,
  PRODUCT_VISIBLE,
  discountPercent,
  imageType,
  photosFor,
  removePhotoFile,
  savePhotoFile,
  toProduct,
};
