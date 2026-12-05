# Video Script – Smart Vehicle Service & Maintenance Booking

**Length:** about 9–10 minutes. It has 3 parts: **features demo → code base → next plan**.
**Screen:** the Android emulator for the demo, and VS Code or Android Studio for the code.

---

## Before you record (checklist)

1. Open the XAMPP Control Panel and **Start MySQL**.
2. Open Command Prompt window 1 and start the API. Leave this window open:
   ```
   cd /d "E:\Projects\CSE 489\Smart Vehicle Service and Maintenance Booking\backend"
   npm run seed:demo
   npm start
   ```
3. Open Command Prompt window 2 and run the app:
   ```
   cd /d "E:\Projects\CSE 489\Smart Vehicle Service and Maintenance Booking\mobile"
   flutter run
   ```
4. Keep the demo logins from `backend/scripts/seed-demo.js` ready: one vehicle owner and one garage owner.
5. Open phpMyAdmin (http://localhost/phpmyadmin) in a browser tab. You will show the tables filling up.
6. Make sure you are signed out of the app before you start recording.

---

## Part 0 – Introduction (0:00 – 0:40)

**Show:** the app's sign-in screen.

**Say:**
> "Assalamu Alaikum. This is our CSE 489 project, **Smart Vehicle Service & Maintenance Booking**.
> Car owners in Bangladesh usually book a garage by phone. They don't know the price or the free time slots, and they can't see the status of the work.
> Our app connects **vehicle owners** with **garages**. A customer can find a garage, see its services and prices, book a free time slot and track the booking. The garage owner manages the requests from the same app.
> In this video I will show the features we have built, explain the code base, and then our plan for the next phase."

---

## Part 1 – Architecture in one minute (0:40 – 1:40)

**Show:** this diagram (put it on a slide, or open the README):

```
Flutter app (Android)  ──HTTP + JSON──►  Node.js / Express REST API  ──SQL──►  MySQL (XAMPP)
  Provider state                           JWT auth, bcrypt                  7 tables
  Secure token storage                     validation, transactions
```

**Say:**
- "The **front end is Flutter** (Dart). We test it on the Android emulator from Android Studio."
- "The **back end is a Node.js Express REST API**. It stores data in **MySQL**, which runs from XAMPP."
- "Passwords are hashed with **bcrypt**. After login the server gives a **JWT token**, which the app keeps in the Android Keystore through `flutter_secure_storage`."
- "The database and tables are **created automatically** when the server starts, from `schema.sql`."

---

## Part 2 – Feature demo (1:40 – 5:30)

### Feature 1 – Registration & Login (requirement)

**Do:**
1. Tap **Create account**. First press **Create account** with the fields empty to show the validation messages.
2. Choose the role **Vehicle owner**. Fill in the name, email and phone (`017…`), a password and the confirm password, and tick the terms box.
3. Enter an email that already exists to show the error *"email already exists"* under the email field.
4. Create the account. You land on **Home**.
5. Sign out (top-right icon, then confirm). Sign in again with the **phone number** instead of the email.
6. Close the app and open it again: you are **still signed in**.

**Say:** "There are two account types. The **same validation rules** run in the app and on the server. Sign-in works with either email or phone. The session survives an app restart because the token is stored securely."

**Show in phpMyAdmin:** the `users` table. Point out that `password_hash` is a bcrypt hash, not the real password.

### Feature 2 – My Vehicles

**Do:** **Vehicles** tab → **Add vehicle** → choose the type, then enter the registration number, make, model, year and mileage → **Save**. Edit the mileage. Go back to **Home** to show the vehicle card.

**Say:** "Customers can add, edit and remove their vehicles. Registration numbers are saved in capitals and must be unique. Each customer only sees their own vehicles."

### Feature 3 – Garage profile, services & Find a garage

**Do (garage owner):**
1. Sign in as the garage owner and open the **My garage** tab.
2. **Create garage profile**: enter the name, phone, address, area, and pick the opening hours with the time picker.
3. It shows the badge **Pending verification**.
4. **Manage services**: tick some services and enter a price and duration for each.

**Do (customer):**
1. Sign in as the customer and open the **Garages** tab.
2. Search by area (e.g. "Dhanmondi") and filter with a service chip.
3. Open a garage: show the contact details, opening hours and the service menu with prices.

**Say:** "Garage owners build their own profile and service menu from a shared catalogue of services. Customers can search by name or area and filter by service. Verified garages are listed first."

### Feature 4 – Service booking with conflict prevention

**Do (customer):**
1. Open a garage and tap **Book a service**.
2. Choose the service, the vehicle and a date (the next 14 days).
3. Point out that the **time slots** are only inside opening hours. Past or full slots are disabled.
4. Add a problem note and send the request. A **booking code** (`SVS-2026-…`) appears with the status **Pending**.
5. Show the **Bookings** tab (Upcoming / History) and the next booking on **Home**.

**Do (garage owner):**
1. Home shows **"1 new booking request"**.
2. Open the request → **Accept**, then **Start service**, then **Mark completed**.
3. Show the **timeline** (who changed the status, when, and the note).
4. Optional: create a second request and **Reject** it with a reason.

**Say:**
- "Slots are 30 minutes apart. A garage can take at most 2 cars at the same time. A vehicle can't be double-booked."
- "The booking runs in a **database transaction that locks the garage row**, so two customers can't take the last slot at the same time."
- "The status rules are enforced on the server. A customer can only cancel. Only the garage can accept, start or complete."

**Show in phpMyAdmin:** the `bookings` and `booking_status_history` tables.

---

## Part 3 – Code base walkthrough (5:30 – 8:00)

**Show:** the project tree.

```
Smart Vehicle Service and Maintenance Booking/
├── backend/                    Node.js + Express API
│   ├── sql/schema.sql          7 tables + 10 seed services
│   ├── scripts/seed-demo.js    demo accounts
│   └── src/
│       ├── server.js           app setup, routes, error handler
│       ├── db.js               creates DB/tables, connection pool
│       ├── config.js           .env settings
│       ├── validation.js       shared input rules
│       ├── middleware/auth.js  requireAuth (JWT), requireRole
│       └── routes/             auth, vehicles, garages, services, bookings
└── mobile/                     Flutter app
    ├── lib/
    │   ├── main.dart           Providers + AuthGate
    │   ├── config/             API base URL (10.0.2.2 for emulator)
    │   ├── models/             AppUser, Vehicle, Garage, Booking
    │   ├── services/           ApiClient + one API class per feature
    │   ├── state/              AuthController, VehiclesController, BookingsController
    │   ├── screens/            auth, home, vehicles, garages, garage_owner, bookings
    │   ├── widgets/            shared UI (cards, status pill, auth shell)
    │   └── utils/validators.dart
    └── test/                   35 widget and unit tests
```

**Open these files and explain them in one or two sentences each:**

| File | What to point out |
|---|---|
| `backend/sql/schema.sql` | Foreign keys, unique keys, the booking status enum, indexes for slot lookups |
| `backend/src/routes/auth.js` | `bcrypt.hash` on register, `bcrypt.compare` + `jwt.sign` on login, the same error message for a wrong email or a wrong password |
| `backend/src/middleware/auth.js` | Reads the `Bearer` token; `requireRole('customer')` protects routes |
| `backend/src/routes/bookings.js` | `SELECT … FOR UPDATE` inside a transaction; capacity and overlap check; the `TRANSITIONS` table of allowed status changes |
| `mobile/lib/main.dart` | `MultiProvider`; `AuthGate` picks between the splash, sign-in and main screens |
| `mobile/lib/services/api_client.dart` | Adds the token to every request, turns errors into `ApiException`, signs out automatically on a 401 |
| `mobile/lib/state/bookings_controller.dart` | `ChangeNotifier`; the UI rebuilds when bookings change |
| `mobile/lib/screens/bookings/book_service_screen.dart` | Service → vehicle → date → slot steps |

**Testing:** run this in the terminal:
```
cd mobile
flutter analyze
flutter test
```
**Say:** "The analyzer reports no issues and all 35 tests pass. The tests use fake APIs, so they run without the server."

---

## Part 4 – Next working plan (8:00 – 9:30)

**Show:** a slide with this table.

**Say:** "So far we have built 4 features: registration and login, vehicles, garage profiles and discovery, and booking. The database schema already contains the tables for the next phase. Our plan, in order:"

| # | Next feature | What it adds | Tables (already designed) |
|---|---|---|---|
| 1 | **Admin panel** | Admin login; verify, reject or suspend garages (today this is done by hand in phpMyAdmin) | `garages.status`, `verified_by` |
| 2 | **Inspection & quotation** | The garage inspects the car, adds findings and parts, and sends a quotation; the customer **approves or rejects** it before work starts | `inspections`, `inspection_findings`, `quotations`, `quotation_items` |
| 3 | **Mechanic assignment & live repair updates** | Assign a mechanic, post progress updates with photos, then *Ready for pickup* → *Delivered* | `mechanic_assignments`, `repair_updates` |
| 4 | **Invoice & payment** | A digital invoice from the approved quotation; record a cash or bKash payment | `invoices`, `invoice_items`, `payments` |
| 5 | **Reviews & ratings** | The customer rates the garage after delivery; this updates the garage's average rating | `reviews` |
| 6 | **Service history & maintenance reminders** | A full service record per vehicle; reminders for the next oil change or service | `service_history`, `maintenance_reminders` |
| 7 | **Extras** (if time allows) | A map with the garage location (lat/long are already stored), push notifications, a spare-parts inventory | `inventory_parts`, `inventory_transactions` |

**Say:** "The booking status enum already includes *inspection*, *quotation_pending*, *approved*, *ready_for_pickup* and *delivered*. So the next features extend the same booking flow instead of starting from scratch."

---

## Part 5 – Closing (9:30 – 10:00)

**Say:**
> "To sum up: we have built secure registration and login, vehicle management, garage profiles with service menus and search, and a full booking workflow with conflict prevention and a status timeline. The full flow is backed by a Node.js API and a MySQL database.
> Next we will add the admin panel, inspection and quotation approval, live repair updates, invoices and payment, and reviews. Thank you."

---

### Recording tips
- Record at 1080p. Zoom the code editor to about 130% so the code is readable.
- In the demo, don't show any password in plain text (keep the eye icon off).
- If you go over time, shorten Part 3 to 4 files: `schema.sql`, `bookings.js`, `main.dart` and `api_client.dart`.
