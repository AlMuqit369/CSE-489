// Loads a booking's current invoice (with lines and payments) for the API responses.

const num = (v) => (v == null ? null : Number(v));
const round2 = (n) => Math.round(n * 100) / 100;

/** The invoice that is not void (a booking has at most one), or null. */
async function loadInvoice(conn, bookingId) {
  const [rows] = await conn.query(
    `SELECT i.*, u.full_name AS created_by
       FROM invoices i LEFT JOIN users u ON u.id = i.created_by_user_id
      WHERE i.booking_id = ? AND i.status <> 'void'
      ORDER BY i.id DESC LIMIT 1`,
    [bookingId],
  );
  const inv = rows[0];
  if (!inv) return null;
  const [[items], [payments]] = await Promise.all([
    conn.query('SELECT * FROM invoice_items WHERE invoice_id = ? ORDER BY sort_order, id', [inv.id]),
    conn.query(
      `SELECT p.*, u.full_name AS recorded_by
         FROM payments p LEFT JOIN users u ON u.id = p.recorded_by_user_id
        WHERE p.invoice_id = ? ORDER BY p.id DESC`,
      [inv.id],
    ),
  ]);
  const total = num(inv.total_amount);
  const paid = num(inv.amount_paid);
  return {
    id: inv.id,
    invoice_number: inv.invoice_number,
    status: inv.status,
    quotation_id: inv.quotation_id,
    subtotal: num(inv.subtotal),
    discount_amount: num(inv.discount_amount),
    tax_percent: num(inv.tax_percent),
    tax_amount: num(inv.tax_amount),
    total_amount: total,
    amount_paid: paid,
    balance: round2(total - paid),
    notes: inv.notes,
    warranty_months: inv.warranty_months == null ? null : Number(inv.warranty_months),
    created_by: inv.created_by,
    issued_at: inv.issued_at,
    due_at: inv.due_at,
    paid_at: inv.paid_at,
    items: items.map((i) => ({
      item_type: i.item_type,
      description: i.description,
      quantity: num(i.quantity),
      unit_price: num(i.unit_price),
      line_total: num(i.line_total),
    })),
    payments: payments.map((p) => ({
      id: p.id,
      channel: p.channel,
      method: p.method,
      status: p.status,
      amount: num(p.amount),
      transaction_reference: p.transaction_reference,
      note: p.note,
      recorded_by: p.recorded_by,
      paid_at: p.paid_at,
      created_at: p.created_at,
    })),
  };
}

/**
 * What a new invoice starts from: the lines and tax of the latest approved
 * quotation, or the booked service at its listed price when there was none.
 */
async function invoiceDraft(conn, row) {
  const [quotes] = await conn.query(
    "SELECT * FROM quotations WHERE booking_id = ? AND status = 'approved' ORDER BY version DESC LIMIT 1",
    [row.id],
  );
  const q = quotes[0];
  if (!q) {
    return {
      quotation_id: null,
      tax_percent: 0,
      items: [{ item_type: 'labor', description: row.service_name, quantity: 1, unit_price: num(row.starting_price) }],
    };
  }
  const [items] = await conn.query('SELECT * FROM quotation_items WHERE quotation_id = ? ORDER BY sort_order, id', [q.id]);
  return {
    quotation_id: q.id,
    tax_percent: num(q.tax_percent),
    items: items.map((i) => ({
      item_type: i.item_type,
      description: i.description,
      quantity: num(i.quantity),
      unit_price: num(i.unit_price),
    })),
  };
}

module.exports = { loadInvoice, invoiceDraft };
