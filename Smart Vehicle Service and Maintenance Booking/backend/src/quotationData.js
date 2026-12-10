// Loads a booking's inspection report and quotations for the API responses.

const num = (v) => (v == null ? null : Number(v));

/** A "sent" quotation past its valid_until date is shown (and treated) as expired. */
function effectiveStatus(row, now = new Date()) {
  if (row.status === 'sent' && row.valid_until && new Date(row.valid_until) < now) return 'expired';
  return row.status;
}

async function loadInspection(conn, bookingId) {
  const [rows] = await conn.query(
    `SELECT i.*, u.full_name AS inspected_by
       FROM inspections i LEFT JOIN users u ON u.id = i.inspected_by_user_id
      WHERE i.booking_id = ? LIMIT 1`,
    [bookingId],
  );
  const row = rows[0];
  if (!row) return null;
  const [findings] = await conn.query(
    'SELECT * FROM inspection_findings WHERE inspection_id = ? ORDER BY sort_order, id',
    [row.id],
  );
  return {
    id: row.id,
    summary: row.summary,
    odometer_km: row.odometer_km,
    inspected_at: row.inspected_at,
    inspected_by: row.inspected_by,
    findings: findings.map((f) => ({
      item_name: f.item_name,
      condition: f.item_condition,
      notes: f.notes,
      recommended_action: f.recommended_action,
    })),
  };
}

/** All quotation versions for a booking, newest first, with their lines. */
async function loadQuotations(conn, bookingId) {
  const [rows] = await conn.query(
    `SELECT q.*, u.full_name AS created_by
       FROM quotations q LEFT JOIN users u ON u.id = q.created_by_user_id
      WHERE q.booking_id = ? ORDER BY q.version DESC`,
    [bookingId],
  );
  if (!rows.length) return [];
  const [items] = await conn.query(
    'SELECT * FROM quotation_items WHERE quotation_id IN (?) ORDER BY sort_order, id',
    [rows.map((r) => r.id)],
  );
  const now = new Date();
  return rows.map((q) => ({
    id: q.id,
    version: q.version,
    status: effectiveStatus(q, now),
    labor_total: num(q.labor_total),
    parts_total: num(q.parts_total),
    other_charges: num(q.other_charges),
    subtotal: Math.round((num(q.labor_total) + num(q.parts_total) + num(q.other_charges)) * 100) / 100,
    tax_percent: num(q.tax_percent),
    tax_amount: num(q.tax_amount),
    grand_total: num(q.grand_total),
    estimated_minutes: q.estimated_minutes,
    valid_until: q.valid_until,
    garage_note: q.garage_note,
    customer_response_note: q.customer_response_note,
    created_by: q.created_by,
    sent_at: q.sent_at,
    responded_at: q.responded_at,
    items: items
      .filter((i) => i.quotation_id === q.id)
      .map((i) => ({
        item_type: i.item_type,
        description: i.description,
        quantity: num(i.quantity),
        unit_price: num(i.unit_price),
        line_total: num(i.line_total),
      })),
  }));
}

module.exports = { effectiveStatus, loadInspection, loadQuotations };
