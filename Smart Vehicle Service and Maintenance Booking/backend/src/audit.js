/**
 * Records an admin action in audit_logs. Pass the transaction connection when
 * the change itself runs in a transaction, so both are saved or neither is.
 */
async function logAction(conn, { actorId, action, targetType, targetId = null, targetLabel = null, note = null }) {
  await conn.query(
    `INSERT INTO audit_logs (actor_user_id, action, target_type, target_id, target_label, note)
     VALUES (?, ?, ?, ?, ?, ?)`,
    [actorId, action, targetType, targetId, targetLabel ? String(targetLabel).slice(0, 190) : null, note],
  );
}

/** Reads a short free-text reason from a request body (max 500 characters). */
function readNote(body) {
  return String((body || {}).note || '').trim().slice(0, 500) || null;
}

module.exports = { logAction, readNote };
