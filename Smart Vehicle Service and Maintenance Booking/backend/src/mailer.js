const nodemailer = require('nodemailer');

// Sends email through the SMTP server set in .env (SMTP_HOST, ...). Without one,
// development prints the email in this terminal instead, so the feature can be
// tried without an email account. Production never prints it.
const {
  SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASSWORD, MAIL_FROM,
} = process.env;
const port = Number(SMTP_PORT) || 587;

const transport = SMTP_HOST
  ? nodemailer.createTransport({
    host: SMTP_HOST,
    port,
    secure: port === 465,
    // Never send the password over an unencrypted connection.
    requireTLS: Boolean(SMTP_USER) && port !== 465,
    auth: SMTP_USER ? { user: SMTP_USER, pass: SMTP_PASSWORD } : undefined,
    connectionTimeout: 15000,
  })
  : null;

async function sendMail({ to, subject, text }) {
  if (transport) {
    await transport.sendMail({ from: MAIL_FROM || SMTP_USER, to, subject, text });
  } else if (process.env.NODE_ENV === 'production') {
    throw new Error('SMTP_HOST is not set in .env, so no email can be sent.');
  } else {
    console.log(`\n--- Email (not sent: SMTP_HOST is not set in .env) ---\nTo: ${to}\nSubject: ${subject}\n\n${text}\n---\n`);
  }
}

module.exports = { sendMail };
