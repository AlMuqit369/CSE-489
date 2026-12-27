const crypto = require('crypto');
const config = require('./config');
const { getPool } = require('./db');
const { sendMail } = require('./mailer');

// 6-digit codes emailed to an account's address, to set a new password
// ("password_reset") or to prove the address is theirs ("verify_email"). Only a
// keyed hash is stored. A code works once, for CODE_MINUTES and MAX_TRIES wrong
// guesses, only for the address it was sent to, and a new one replaces it.
const CODE_MINUTES = 15;
const MAX_TRIES = 5;

const EMAILS = {
  password_reset: {
    subject: 'Your Smart Vehicle password reset code',
    intro: 'Your code to set a new password is',
    outro: "If you didn't ask for it, ignore this email: your password has not changed.",
  },
  verify_email: {
    subject: 'Your Smart Vehicle verification code',
    intro: 'Your code to verify your email address is',
    outro: "If you didn't create a Smart Vehicle account, ignore this email.",
  },
};

const hashCode = (user, purpose, code) => crypto
  .createHmac('sha256', config.jwtSecret)
  .update(`${purpose}:${user.id}:${user.email}:${code}`)
  .digest('hex');

/** Emails a new code to an active account (a users row). Does nothing for an unknown one. */
async function sendCode(user, purpose) {
  if (!user || !user.is_active) return;
  const code = String(crypto.randomInt(1000000)).padStart(6, '0');
  await getPool().query(
    `INSERT INTO email_codes (user_id, purpose, code_hash, tries, expires_at)
     VALUES (?, ?, ?, 0, NOW() + INTERVAL ? MINUTE)
     ON DUPLICATE KEY UPDATE code_hash = VALUES(code_hash), tries = 0, expires_at = VALUES(expires_at)`,
    [user.id, purpose, hashCode(user, purpose, code), CODE_MINUTES],
  );
  const { subject, intro, outro } = EMAILS[purpose];
  await sendMail({
    to: user.email,
    subject,
    text: [
      `Hello ${user.full_name},`,
      '',
      `${intro} ${code}`,
      `It works for ${CODE_MINUTES} minutes.`,
      '',
      `Never share this code. ${outro}`,
    ].join('\n'),
  });
}

/** Sends in the background, so the request doesn't wait for the mail server. */
function sendCodeLater(user, purpose) {
  sendCode(user, purpose).catch((err) => console.error(`Could not send a ${purpose} code:`, err.message));
}

/**
 * Checks and uses up a code inside the caller's transaction. A wrong guess is
 * counted, so commit even when this returns false.
 */
async function useCode(conn, user, purpose, code) {
  const key = [user.id, purpose];
  const [[sent]] = await conn.query(
    'SELECT code_hash, tries, expires_at > NOW() AS is_valid FROM email_codes WHERE user_id = ? AND purpose = ? FOR UPDATE',
    key,
  );
  if (!sent || !sent.is_valid || sent.tries >= MAX_TRIES) return false;
  if (!crypto.timingSafeEqual(Buffer.from(sent.code_hash), Buffer.from(hashCode(user, purpose, code)))) {
    await conn.query('UPDATE email_codes SET tries = tries + 1 WHERE user_id = ? AND purpose = ?', key);
    return false;
  }
  await conn.query('DELETE FROM email_codes WHERE user_id = ? AND purpose = ?', key);
  return true;
}

module.exports = { sendCodeLater, useCode };
