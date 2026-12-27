const express = require('express');
const cors = require('cors');
const config = require('./config');
const { initDatabase } = require('./db');
const authRoutes = require('./routes/auth');
const vehicleRoutes = require('./routes/vehicles');
const garageRoutes = require('./routes/garages');
const serviceRoutes = require('./routes/services');
const bookingRoutes = require('./routes/bookings');
const adminRoutes = require('./routes/admin');
const inventoryRoutes = require('./routes/inventory');
const productRoutes = require('./routes/products');
const chatRoutes = require('./routes/chats');
const orderRoutes = require('./routes/orders');
const roadsideRoutes = require('./routes/roadside');

const app = express();

app.use(cors());
app.use(express.json({ limit: '100kb' }));

app.get('/api/health', (req, res) => res.json({ status: 'ok' }));
// Product photos. File names are random and only JPEG/PNG/WebP is saved.
app.use('/uploads', express.static(config.uploadDir, {
  maxAge: '7d',
  setHeaders: (res) => res.set('X-Content-Type-Options', 'nosniff'),
}));
app.use('/api/auth', authRoutes);
app.use('/api/vehicles', vehicleRoutes);
app.use('/api/garages', garageRoutes);
app.use('/api/services', serviceRoutes);
app.use('/api/bookings', bookingRoutes);
app.use('/api/admin', adminRoutes);
app.use('/api/inventory', inventoryRoutes);
app.use('/api/products', productRoutes);
app.use('/api/chats', chatRoutes);
app.use('/api/orders', orderRoutes);
app.use('/api/roadside', roadsideRoutes);

app.use((req, res) => res.status(404).json({ message: 'Not found.' }));

// Express 5 forwards errors thrown in async handlers here.
app.use((err, req, res, _next) => {
  if (err.type === 'entity.parse.failed') {
    return res.status(400).json({ message: 'Request body must be valid JSON.' });
  }
  if (err.type === 'entity.too.large') {
    return res.status(413).json({
      message: req.path.endsWith('/photos') ? 'That photo is too large. Pick one under 5 MB.' : 'The request is too large.',
    });
  }
  console.error(err);
  return res.status(500).json({ message: 'Something went wrong on the server. Please try again.' });
});

async function start() {
  try {
    await initDatabase();
  } catch (err) {
    console.error('\nCould not connect to MySQL:', err.code || err.message);
    console.error('-> Open the XAMPP Control Panel and click "Start" next to MySQL,');
    console.error('   then check DB_HOST / DB_PORT / DB_USER / DB_PASSWORD in backend/.env.\n');
    process.exit(1);
  }

  // Free the stock held by unpaid online orders, even when nobody opens the orders page.
  setInterval(() => orderRoutes.expireUnpaid().catch((err) => console.error(err)), 60000).unref();

  // Listen on all interfaces so the Android emulator (10.0.2.2) and phones
  // on the same Wi-Fi can reach the API.
  app.listen(config.port, '0.0.0.0', () => {
    console.log(`Smart Vehicle Service API running on http://localhost:${config.port}`);
    console.log(`Database: ${config.db.database} @ ${config.db.host}:${config.db.port}`);
  });
}

start();
