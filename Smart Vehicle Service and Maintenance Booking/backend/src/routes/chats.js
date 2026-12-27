const express = require('express');
const { getPool } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { GARAGE_OPEN } = require('../garageData');

// Customer <-> shop chat. A customer starts one conversation per shop (garage
// or branch), optionally about a product; the shop's owner answers from any of
// their branches. The app polls for new messages (no sockets needed).
const router = express.Router();
router.use(requireAuth, requireRole('customer', 'garage_owner'));

const MAX_BODY = 2000;
const PAGE = 50;

const isCustomer = (auth) => auth.role === 'customer';
const readColumn = (side) => (side === 'customer' ? 'customer_last_read_id' : 'garage_last_read_id');
const otherReadColumn = (side) => (side === 'customer' ? 'garage_last_read_id' : 'customer_last_read_id');

/** WHERE part limiting conversations to the signed-in user's: [sql, params]. */
function scope(auth) {
  return isCustomer(auth)
    ? ['c.customer_user_id = ?', [auth.userId]]
    : ['c.garage_id IN (SELECT id FROM garages WHERE owner_user_id = ?)', [auth.userId]];
}

const CONVERSATION_SELECT = (side) => `
  SELECT c.*, g.name AS garage_name, g.area AS garage_area, IF(${GARAGE_OPEN}, 'verified', 'closed') AS garage_status,
         g.business_phone, g.whatsapp_number, u.full_name AS customer_name,
         m.body AS last_body, m.sender_user_id AS last_sender, m.product_id AS last_product,
         (SELECT COUNT(*) FROM chat_messages x
           WHERE x.conversation_id = c.id AND x.id > c.${readColumn(side)}
             AND (x.sender_user_id IS NULL OR x.sender_user_id <> ?)) AS unread
    FROM conversations c
    JOIN garages g ON g.id = c.garage_id
    JOIN users u ON u.id = c.customer_user_id
    LEFT JOIN chat_messages m ON m.id = c.last_message_id`;

function toConversation(row, auth) {
  return {
    id: row.id,
    garage: {
      id: row.garage_id,
      name: row.garage_name,
      area: row.garage_area,
      is_open: row.garage_status === 'verified',
      // The shop's numbers are public; the customer's are not shared.
      business_phone: row.business_phone,
      whatsapp_number: row.whatsapp_number,
    },
    customer: { id: row.customer_user_id, name: row.customer_name },
    last_message: row.last_message_id
      ? {
        body: row.last_body,
        from_me: row.last_sender === auth.userId,
        has_product: row.last_product !== null,
        created_at: row.last_message_at,
      }
      : null,
    unread: Number(row.unread || 0),
    last_message_at: row.last_message_at,
  };
}

/** The conversation if the user is in it: { row, side } or null. */
async function findConversation(db, auth, id) {
  const side = isCustomer(auth) ? 'customer' : 'garage';
  const [where, params] = scope(auth);
  const [rows] = await db.query(`${CONVERSATION_SELECT(side)} WHERE c.id = ? AND ${where} LIMIT 1`, [
    auth.userId, id, ...params,
  ]);
  return rows.length ? { row: rows[0], side } : null;
}

/** Product cards for messages: Map(partId -> { id, name, final_price, photo_url, available }). */
async function productCards(db, ids) {
  const unique = [...new Set(ids.filter((id) => id !== null))];
  const cards = new Map();
  if (!unique.length) return cards;
  const [rows] = await db.query(
    `SELECT p.id, p.name, p.selling_price, p.sale_price, p.is_listed, p.is_active, ${GARAGE_OPEN} AS garage_open,
            (SELECT ph.file_name FROM product_photos ph WHERE ph.part_id = p.id ORDER BY ph.sort_order, ph.id LIMIT 1) AS photo
       FROM inventory_parts p JOIN garages g ON g.id = p.garage_id
      WHERE p.id IN (?)`,
    [unique],
  );
  for (const r of rows) {
    const price = r.selling_price === null ? null : Number(r.selling_price);
    cards.set(r.id, {
      id: r.id,
      name: r.name,
      final_price: r.sale_price === null ? price : Number(r.sale_price),
      photo_url: r.photo ? `/uploads/products/${r.photo}` : null,
      available: Boolean(r.is_listed && r.is_active && r.garage_open && price > 0),
    });
  }
  return cards;
}

async function toMessages(db, rows, auth) {
  const cards = await productCards(db, rows.map((r) => r.product_id));
  return rows.map((r) => ({
    id: r.id,
    body: r.body,
    from_me: r.sender_user_id === auth.userId,
    sender_name: r.sender_name,
    product: r.product_id === null ? null : cards.get(r.product_id) || null,
    created_at: r.created_at,
  }));
}

/** Checks a message body and optional product (one the shop lists). */
async function validateMessage(db, body, garageId) {
  const errors = {};
  const text = String(body.body ?? '').trim();
  if (!text) errors.body = 'Type a message.';
  else if (text.length > MAX_BODY) errors.body = `Keep the message under ${MAX_BODY.toLocaleString('en')} characters.`;
  let productId = null;
  if (body.product_id !== undefined && body.product_id !== null) {
    productId = Number(body.product_id);
    const [rows] = Number.isInteger(productId)
      ? await db.query(
        'SELECT id FROM inventory_parts WHERE id = ? AND garage_id = ? AND is_listed = 1 AND is_active = 1',
        [productId, garageId],
      )
      : [[]];
    if (!rows.length) errors.product_id = 'That product is not in this shop.';
  }
  return { errors, text, productId };
}

async function insertMessage(db, conversation, side, auth, text, productId) {
  const [result] = await db.query(
    'INSERT INTO chat_messages (conversation_id, sender_user_id, body, product_id) VALUES (?, ?, ?, ?)',
    [conversation.id, auth.userId, text, productId],
  );
  await db.query(
    `UPDATE conversations SET last_message_id = ?, last_message_at = NOW(), ${readColumn(side)} = ? WHERE id = ?`,
    [result.insertId, result.insertId, conversation.id],
  );
  const [rows] = await db.query(
    `SELECT m.*, u.full_name AS sender_name FROM chat_messages m
       LEFT JOIN users u ON u.id = m.sender_user_id WHERE m.id = ?`,
    [result.insertId],
  );
  return (await toMessages(db, rows, auth))[0];
}

// GET /api/chats   newest first; conversations with no messages yet are left out.
router.get('/', async (req, res) => {
  const side = isCustomer(req.auth) ? 'customer' : 'garage';
  const [where, params] = scope(req.auth);
  const [rows] = await getPool().query(
    `${CONVERSATION_SELECT(side)} WHERE ${where} AND c.last_message_id IS NOT NULL
      ORDER BY c.last_message_at DESC, c.id DESC LIMIT 200`,
    [req.auth.userId, ...params],
  );
  const conversations = rows.map((r) => toConversation(r, req.auth));
  return res.json({ conversations, unread: conversations.reduce((n, c) => n + c.unread, 0) });
});

// GET /api/chats/unread   { unread }  total unread messages, for the badge.
router.get('/unread', async (req, res) => {
  const side = isCustomer(req.auth) ? 'customer' : 'garage';
  const [where, params] = scope(req.auth);
  const [[row]] = await getPool().query(
    `SELECT COUNT(*) AS unread FROM chat_messages x JOIN conversations c ON c.id = x.conversation_id
      WHERE ${where} AND x.id > c.${readColumn(side)} AND (x.sender_user_id IS NULL OR x.sender_user_id <> ?)`,
    [...params, req.auth.userId],
  );
  return res.json({ unread: Number(row.unread) });
});

// POST /api/chats   { garage_id, body?, product_id? }   customers only.
// Opens (or reopens) the conversation with a shop; with a body it also sends it.
router.post('/', async (req, res) => {
  if (!isCustomer(req.auth)) return res.status(403).json({ message: 'Only customers can start a chat with a shop.' });
  const db = getPool();
  const garageId = Number.parseInt(req.body?.garage_id, 10);
  const [garages] = Number.isInteger(garageId)
    ? await db.query(`SELECT g.id FROM garages g WHERE g.id = ? AND ${GARAGE_OPEN} LIMIT 1`, [garageId])
    : [[]];
  if (!garages.length) return res.status(404).json({ message: 'Shop not found.' });

  const hasBody = String(req.body?.body ?? '').trim() !== '';
  let message = null;
  const checked = hasBody ? await validateMessage(db, req.body, garageId) : null;
  if (checked && Object.keys(checked.errors).length) {
    return res.status(400).json({ message: 'Please fix the highlighted fields.', errors: checked.errors });
  }
  await db.query('INSERT IGNORE INTO conversations (customer_user_id, garage_id) VALUES (?, ?)', [req.auth.userId, garageId]);
  const [[{ id }]] = await db.query('SELECT id FROM conversations WHERE customer_user_id = ? AND garage_id = ?', [
    req.auth.userId, garageId,
  ]);
  if (checked) message = await insertMessage(db, { id }, 'customer', req.auth, checked.text, checked.productId);
  const found = await findConversation(db, req.auth, id);
  return res.status(hasBody ? 201 : 200).json({ conversation: toConversation(found.row, req.auth), message });
});

// GET /api/chats/:id/messages?after=ID | ?before=ID   (oldest first)
// Without after: the newest page (before=ID for older ones) with has_more.
// With after: only newer messages, for polling. Both mark the chat as read.
router.get('/:id/messages', async (req, res) => {
  const db = getPool();
  const found = await findConversation(db, req.auth, req.params.id);
  if (!found) return res.status(404).json({ message: 'Chat not found.' });
  const { row, side } = found;
  const after = Number.parseInt(req.query.after, 10);
  const before = Number.parseInt(req.query.before, 10);

  let rows;
  let hasMore = false;
  if (after >= 0) {
    [rows] = await db.query(
      `SELECT m.*, u.full_name AS sender_name FROM chat_messages m LEFT JOIN users u ON u.id = m.sender_user_id
        WHERE m.conversation_id = ? AND m.id > ? ORDER BY m.id LIMIT 200`,
      [row.id, after],
    );
  } else {
    [rows] = await db.query(
      `SELECT m.*, u.full_name AS sender_name FROM chat_messages m LEFT JOIN users u ON u.id = m.sender_user_id
        WHERE m.conversation_id = ? ${before > 0 ? 'AND m.id < ?' : ''} ORDER BY m.id DESC LIMIT ?`,
      [row.id, ...(before > 0 ? [before] : []), PAGE + 1],
    );
    hasMore = rows.length > PAGE;
    rows = rows.slice(0, PAGE).reverse();
  }
  if (row.last_message_id && row[readColumn(side)] < row.last_message_id) {
    await db.query(`UPDATE conversations SET ${readColumn(side)} = ? WHERE id = ?`, [row.last_message_id, row.id]);
    row.unread = 0;
  }
  return res.json({
    conversation: toConversation(row, req.auth),
    messages: await toMessages(db, rows, req.auth),
    has_more: hasMore,
    // My messages up to this id have been seen by the other side.
    seen_up_to: row[otherReadColumn(side)],
  });
});

// POST /api/chats/:id/messages   { body, product_id? }   201 { message }
router.post('/:id/messages', async (req, res) => {
  const db = getPool();
  const found = await findConversation(db, req.auth, req.params.id);
  if (!found) return res.status(404).json({ message: 'Chat not found.' });
  const { row, side } = found;
  if (side === 'customer' && row.garage_status !== 'verified') {
    return res.status(409).json({ message: 'This shop is not taking messages right now.' });
  }
  const { errors, text, productId } = await validateMessage(db, req.body || {}, row.garage_id);
  if (Object.keys(errors).length) return res.status(400).json({ message: 'Please fix the highlighted fields.', errors });
  return res.status(201).json({ message: await insertMessage(db, row, side, req.auth, text, productId) });
});

module.exports = router;
