const { it } = require('node:test');
const assert = require('node:assert/strict');
const net = require('node:net');

// A tiny SMTP server that keeps the message it is given.
function smtpServer() {
  let message = '';
  const server = net.createServer((socket) => {
    let inData = false;
    socket.write('220 test\r\n');
    socket.on('data', (chunk) => {
      const text = chunk.toString();
      if (inData) {
        message += text;
        if (message.endsWith('\r\n.\r\n')) {
          inData = false;
          socket.write('250 ok\r\n');
        }
      } else if (/^DATA/i.test(text)) {
        inData = true;
        socket.write('354 go on\r\n');
      } else if (/^QUIT/i.test(text)) socket.end('221 bye\r\n');
      else socket.write('250 ok\r\n');
    });
    socket.on('error', () => {});
  });
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => resolve({ server, port: server.address().port, message: () => message }));
  });
}

it('sends email through the SMTP server in .env', async () => {
  const smtp = await smtpServer();
  Object.assign(process.env, { SMTP_HOST: '127.0.0.1', SMTP_PORT: String(smtp.port), SMTP_USER: '', MAIL_FROM: 'Shop <app@example.test>' });
  const { sendMail } = require('../src/mailer');
  await sendMail({ to: 'someone@example.test', subject: 'Your code', text: 'The code is 123456' });
  smtp.server.close();
  assert.match(smtp.message(), /To: someone@example\.test/);
  assert.match(smtp.message(), /Subject: Your code/);
  assert.match(smtp.message(), /The code is 123456/);
});
