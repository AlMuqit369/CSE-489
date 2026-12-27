# Smart Vehicle Service & Maintenance Booking

Flutter mobile app + Node.js/Express API + MySQL (XAMPP).

```
Smart Vehicle Service and Maintenance Booking/
├── backend/   Express REST API → MySQL
├── mobile/    Flutter app (Android / iOS / web)
└── docs/      Project document, design pack, schema (DBML/PDF),
               video script and slides, AI usage declaration
```

Build output (`mobile/build`, `.dart_tool`), `node_modules` and `.env` are not
in the repository. They are recreated by `flutter run` and `npm install`.

> The folder uses "and" instead of "&": an "&" in the path breaks the Android
> Gradle build on Windows.

## Features done so far

**Registration & Login**
- Create account as **Vehicle owner** or **Garage owner** (full name, email, BD phone, password, confirm, terms).
- **Email verification**: signing up emails a 6-digit code. It can be entered later from the card on Home, sent again, or sent to a corrected address if the first was mistyped. Until then people can look around, but not order, book, ask for roadside help or open a shop. Accounts made before this feature, demo accounts, and mechanics added by their garage count as verified.
- Sign in with **email or phone** + password.
- Passwords hashed with **bcrypt**; sessions use a **JWT** stored in the Android Keystore / iOS Keychain (`flutter_secure_storage`).
- **Forgot password?** on the sign-in page emails a 6-digit code to the account's address. The code sets a new password, signs in, and signs out every other device.
- Stays signed in after restarting the app (`GET /api/auth/me`); sign out with confirmation.
- Same validation rules in the app and the API; server errors (e.g. "email already exists") appear under the right field.

**Feature 2 – My Vehicles** (customer → *Vehicles* tab)
- Add, edit and remove vehicles: registration number, make, model, year, type, mileage.
- Registration numbers are unique and saved in capitals; each customer only sees their own vehicles.
- The Home tab shows the first vehicle like the mockup's "MY VEHICLE" card, with its next reminder (Feature 10).

**Feature 3 – Garage profile, services & Find a garage**
- Garage owner (*My garage* tab): create/edit the garage profile (name, phones, email, address, area, opening hours) and pick services from the catalogue with a starting price, duration and show/hide switch.
- Customer (*Garages* tab): search by garage name or area, filter by service, see "from" prices, and open a garage's details (contact, hours, service menu).
- New garages show **Pending verification** to their owner and are hidden from customers until an admin verifies them (Feature 5).

| Method | Endpoint | Who |
|--------|----------|-----|
| GET/POST | `/api/vehicles` | customer |
| PUT/DELETE | `/api/vehicles/:id` | customer (own vehicles) |
| GET | `/api/services` | signed in |
| GET/PUT | `/api/garages/mine` | garage owner |
| PUT | `/api/garages/mine/services` | garage owner |
| GET | `/api/garages?search=&service_id=` | signed in |
| GET | `/api/garages/:id` | signed in |

**Feature 4 – Service booking**
- Customer: garage details → **Book a service** → choose service, vehicle, date (next 14 days) and a free time slot → add a problem note → request. Track it in the *Bookings* tab (Upcoming / History); the next one shows on Home. Cancel while pending or confirmed.
- Garage owner: *Bookings* tab (Requests / Upcoming / History) → **Accept** or **Reject** (with reason) → **Start service** → **Mark completed**. Home shows the number of new requests.
- Every change is recorded in a status timeline (who, when, note).
- Conflict prevention: slots every 30 min inside opening hours (default 09:00–18:00), no past times, a vehicle can't have two overlapping bookings, and at most `BOOKING_SLOT_CAPACITY` (default 2) cars per time window. Booking runs in a database transaction that locks the garage row, so two customers can't take the last place at once.
- The service name and price are copied into the booking, so later price changes don't alter it. Vehicles with bookings can't be deleted (history is kept).

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/bookings/availability?garage_id=&service_id=&date=YYYY-MM-DD` | signed in |
| POST | `/api/bookings` | customer |
| GET | `/api/bookings` | customer (own) / garage owner (their garage) |
| GET | `/api/bookings/:id` | that customer or garage owner |
| POST | `/api/bookings/:id/status` `{status, note}` | per role, see below |

Status rules: customer `pending|confirmed → cancelled`; garage owner `pending → confirmed|rejected`, `confirmed → inspection|in_progress|cancelled`, `inspection|quotation_pending → cancelled`, `approved → in_progress|cancelled`, `in_progress → completed`. Simple jobs at the listed price can still go straight from `confirmed` to `in_progress`.

**Feature 5 – Admin panel** (sign in with an admin account)
- *Home*: garages waiting for verification, platform totals (garages, customers, garage owners, deactivated accounts, bookings, services) and the latest admin actions, with a full **Activity log**.
- *Garages*: the verification queue (oldest first) and all garages by status. Open one to see its profile, owner, services and history, then **Verify**, **Reject** (reason required), **Suspend** (reason required) or **Reinstate**.
- Only **verified** garages appear in search and can take bookings. The owner sees the admin's reason; editing a rejected garage sends it back to the queue. Suspending hides a garage but does not cancel its existing bookings.
- *Users*: search and filter accounts, deactivate (reason required) or reactivate them. A deactivated user is signed out at once, because the API checks the account on every request. Admin accounts can't be switched off.
- *Services*: add, rename and hide catalogue services. A hidden service disappears for customers and can't be booked; garages that offer it keep their price.
- Every admin action is saved in the `audit_logs` table (who, what, when, reason).

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/admin/overview` | admin |
| GET | `/api/admin/garages?status=&search=` | admin |
| GET | `/api/admin/garages/:id` | admin |
| POST | `/api/admin/garages/:id/status` `{status, note}` | admin |
| GET | `/api/admin/users?role=&status=&search=` | admin |
| POST | `/api/admin/users/:id/active` `{is_active, note}` | admin |
| GET/POST | `/api/admin/services` | admin |
| PUT | `/api/admin/services/:id` `{name, description, is_active}` | admin |
| GET | `/api/admin/audit-logs?target_type=` | admin |

Garage status rules: `pending → verified|rejected`, `verified → suspended`, `suspended → verified`, `rejected → verified`.

**Feature 6 – Inspection & quotation**
- Garage owner: on a confirmed booking tap **Start inspection** → **Write inspection report**: odometer reading, a checklist (Engine, Brakes, Tyres, Battery, … plus your own items) marked *Good / Needs attention / Urgent* with notes and recommended actions, and a summary for the customer. The odometer reading also updates the vehicle's mileage.
- Then **Send quotation**: lines of labour, parts and fees (quantity × price), tax %, time needed and how many days it stays valid. Totals update as you type; the API works them out again and stores them, so the app's numbers are never trusted.
- Customer: sees the report and the itemised quotation on the booking and can **Approve**, **Ask for changes** (with a note; the booking goes back to the garage) or **Decline** (cancels the booking). An expired or replaced quotation can't be approved.
- Every version is kept (*Earlier versions*), and the booking list and Home show the quoted price.
- **Extra work**: during an approved repair the garage can **Quote extra work** with a new version. The repair waits for the customer; approving or declining both send it back to the repair, at the new or the old price.
- The repair can only start after the customer approves. Each step appears in the booking timeline.

| Method | Endpoint | Who |
|--------|----------|-----|
| PUT | `/api/bookings/:id/inspection` `{summary, odometer_km, findings:[{item_name, condition, notes, recommended_action}]}` | garage owner, while in inspection |
| POST | `/api/bookings/:id/quotations` `{items:[{item_type, description, quantity, unit_price}], tax_percent, estimated_minutes, valid_days, garage_note}` | garage owner, after the report |
| POST | `/api/bookings/:id/quotations/:quotationId/respond` `{action: approve\|revise\|reject, note}` | that customer |

`GET /api/bookings/:id` now also returns `inspection`, `quotations` (newest first), `can_edit_inspection`, `can_send_quotation` and `respondable_quotation_id`.

**Feature 7 – Mechanic assignment & repair tracking**
- Garage owner: **My garage → Mechanics** lists the staff with their open and finished jobs. **Add mechanic** creates their sign-in (name, phone, email, password, specialty). The switch removes a mechanic (they can no longer sign in or get jobs) or brings them back; someone with open jobs must have them reassigned first.
- On a booking (confirmed up to in progress) the owner taps **Assign mechanic**, picks one and can leave a note. **Change mechanic** moves the job; the old mechanic loses access. The booking list shows who is on each job.
- Mechanic: signs in to **Home** and **Jobs** (*New / Working / Done*). A new job is **accepted**, or **declined** with a reason (the owner then picks someone else). After accepting they can start and write the inspection, start the repair once the customer approves the price, **post progress updates** (a note and a 0–100 % slider) and **mark the work completed**. Prices stay with the owner. Mechanics see the customer's name but not their phone number.
- Customer: sees **Your mechanic** (name only) and the **Repair progress** bar with every update; the booking card shows "60% done".
- After the work is completed the owner marks the car **Ready for pickup**, then **Delivered** once the invoice is paid (Feature 8). Jobs without a mechanic still work as before.

| Method | Endpoint | Who |
|--------|----------|-----|
| GET/POST | `/api/garages/mine/mechanics` `{full_name, email, phone, password, specialty}` | garage owner |
| PUT | `/api/garages/mine/mechanics/:userId` `{is_active, specialty}` | garage owner |
| POST | `/api/bookings/:id/assignment` `{mechanic_user_id, note}` | garage owner |
| POST | `/api/bookings/:id/assignment/respond` `{action: accept\|decline, note}` | the assigned mechanic |
| POST | `/api/bookings/:id/updates` `{message, progress_percent}` | garage owner or the working mechanic |

`GET /api/bookings` returns a mechanic's jobs; bookings now include `mechanic {id, full_name, assignment_status}` and `progress_percent`, and the details add `repair_updates`, `can_assign_mechanic`, `can_respond_assignment` and `can_post_update`. New status steps: mechanic `confirmed → inspection`, `approved → in_progress`, `in_progress → completed`; owner `completed → ready_for_pickup|delivered`, `ready_for_pickup → delivered`.

**Feature 8 – Invoices & payments**
- Garage owner: once the work is **completed**, tap **Create invoice**. It starts from the quotation the customer approved (or the booked service at its listed price), and you can add or change lines, give a **discount** (taken off before VAT), set VAT %, the due date and a note. The API works out the totals and numbers the invoice `INV-2026-00001`.
- **Record payment** for money received at the garage: cash, card or mobile banking (bKash/Nagad needs the transaction ID; an ID can't be used twice). Part-payments are allowed; the invoice shows *Part paid* and the balance.
- An unpaid invoice can be **voided** with a reason and a corrected one issued. Once money has been paid it can't be voided.
- Customer: sees the invoice (total due, lines, VAT) and picks **Mobile banking**, **Card** or **Cash at garage**, as in the design. Online payment goes through a **sandbox gateway**: test mode only, no card or account details are asked for and no money moves. The sandbox can also *simulate a decline*; the failed attempt is kept and nothing is charged.
- When the balance reaches 0 the invoice becomes a **Receipt** with every payment and its reference. **Delivered** only appears once the invoice is paid.
- The booking list and Home show "৳5,250 due" or "Paid". Every invoice and payment appears in the timeline. Mechanics don't see billing.

| Method | Endpoint | Who |
|--------|----------|-----|
| POST | `/api/bookings/:id/invoice` `{items, tax_percent, discount_amount, due_days, warranty_months, notes}` (no `items`: copies the approved quotation) | garage owner, once completed |
| POST | `/api/bookings/:id/invoice/void` `{reason}` | garage owner, nothing paid yet |
| POST | `/api/bookings/:id/payments` `{amount, method: cash\|card\|mobile_banking, transaction_reference, note}` | garage owner |
| POST | `/api/bookings/:id/invoice/pay` `{method: card\|mobile_banking, simulate: success\|failure}` | that customer (sandbox) |

Bookings now include `invoice_status`, `invoice_total` and `invoice_balance`; the details add `invoice` (lines and payments), `invoice_draft`, `can_create_invoice`, `can_void_invoice`, `can_record_payment` and `can_pay_online`.

**Feature 9 – Reviews & ratings**
- Customer: once the vehicle is **delivered**, the booking shows **Rate your service**. Tap a star (1–5) and optionally write a comment. One review per booking; it can be **edited for 30 days**. Reviews show the first name and initial only ("Demo C.").
- The garage's **average rating** and **review count** are recomputed on every review or edit. They appear on the garage card in *Find a garage* ("★ 4.5 · 12 reviews", or "New · no reviews yet") and in the garage header, as in the design. Search results are sorted by rating.
- Garage details show a **star breakdown** (5★ … 1★ bars) and the latest three reviews; **See all** opens every review, newest first, with a star filter and paging.
- Garage owner: *My garage → Customer reviews* lists every review with **Reply** / **Edit reply**; the reply also appears on the booking and under the review on the public profile.
- The booking list shows the stars given, and the timeline records "Rated the garage 4 stars" and rating changes.

| Method | Endpoint | Who |
|--------|----------|-----|
| POST | `/api/bookings/:id/review` `{rating: 1-5, comment}` | that customer, once delivered |
| PUT | `/api/bookings/:id/review` `{rating, comment}` | that customer, within 30 days |
| PUT | `/api/bookings/:id/review/reply` `{reply}` | the garage owner |
| GET | `/api/garages/:id/reviews?offset=0&limit=20&stars=5` | anyone signed in (the owner also gets each review's `booking_id`) |

Garages now include `review_count`. Bookings include `review_rating`; the details add `review`, `can_review`, `can_edit_review` and `can_reply_review`.

**Feature 10 – Service history & maintenance reminders** (customer → *Vehicles* → tap a vehicle)
- Each vehicle has a page with its **mileage** (with **Update**; it can only go up), its **reminders** and its **service history**.
- **Service history**: when a booking is **delivered**, the API adds it automatically: the service, garage, date, odometer from the inspection report, the paid total, the invoice lines and the **warranty** the garage set on the invoice (0–60 months). Bookings delivered before this feature are added on the next API start-up. Booked entries can't be changed; the customer can also **log services done elsewhere** (what, when, where, odometer, cost, warranty end, notes) and edit or delete those. *View all* shows the whole history with the total spent and how many are under warranty.
- **Reminders**: due on a **date**, at a **mileage**, or both (whichever comes first), with quick picks (Oil change, Tyre rotation, Registration renewal …) and "in 1/3/6 months, 1 year". They can **repeat** every N months and/or N km. The API marks each one **Overdue**, **Soon** (within 14 days or 500 km) or **Planned** and lists the most urgent first.
- **Mark done** asks for the odometer reading, raises the vehicle's mileage, can add the job to the service history, and for repeating reminders sets the next one from that day and reading.
- The *Vehicles* list shows "2 due" and the next reminder; the Home "MY VEHICLE" card shows the next reminder too. After delivery the booking offers **Set a reminder** for the next service (prefilled, 6 months ahead). There are no push notifications yet: due reminders show inside the app.

| Method | Endpoint | Who |
|--------|----------|-----|
| PATCH | `/api/vehicles/:id/mileage` `{mileage_km}` | the owner (can't go down) |
| GET | `/api/vehicles/:id/history` | the owner, newest first |
| POST | `/api/vehicles/:id/history` `{title, service_date, odometer_km, garage_name, cost, warranty_until, notes}` | the owner |
| PUT / DELETE | `/api/vehicles/:id/history/:entryId` | the owner, entries they logged only |
| GET | `/api/vehicles/:id/reminders` → `{vehicle, reminders, completed}` | the owner |
| POST | `/api/vehicles/:id/reminders` `{title, due_date, due_odometer_km, repeat_months, repeat_km, notes}` | the owner |
| PUT / DELETE | `/api/vehicles/:id/reminders/:reminderId` | the owner (PUT: active ones only) |
| POST | `/api/vehicles/:id/reminders/:reminderId/complete` `{odometer_km, add_to_history}` | the owner |

Vehicles now include `last_service_date`, `next_reminder` and `due_reminders`. Invoices take and return `warranty_months`.

**Feature 11 – Inventory management** (garage owner → *Inventory* tab)
- A spare-parts catalogue per garage: name, code (SKU, unique per garage), unit, **alert level** (minimum stock), cost and price each, and the **supplier** with their phone. Search by name, code or supplier; filter **All**, **Needs restock** or **Archived**.
- Each part has **Stock in** (quantity, cost each, supplier: these update the part), **Stock out** and **Count** (set the counted amount; a reason is required). Every movement is kept as a ledger line with the change, the stock left, who recorded it and when.
- **Low-stock alerts**: a part is *Low stock* at or below its alert level and *Out of stock* at 0. The Inventory tab shows the counts and the stock value at cost; Home shows "N parts need restocking" and opens that list.
- **Parts used on a job**: on a booking from *approved* to *ready for pickup*, the owner or the mechanic working on it can **Use a part** from stock or **Return** unused ones. This is for stock keeping only: the bill still comes from the approved quotation.
- Stock can never go below zero. Each change locks the part's row (`SELECT … FOR UPDATE`) and writes the new quantity and the ledger line in one database transaction, so two people taking the last unit at once can't both succeed. Archiving hides a part but keeps its history; mechanics can see the stock but not change the catalogue.

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/inventory?search=&filter=all\|low\|archived` → `{parts, summary, can_manage}` | the owner; a mechanic of the garage (read only) |
| GET | `/api/inventory/summary` → `{parts, low_stock, out_of_stock, stock_value}` | the same |
| POST | `/api/inventory` `{name, sku, unit, minimum_quantity, unit_cost, selling_price, supplier_name, supplier_phone, opening_quantity}` | the owner |
| GET | `/api/inventory/:id` → `{part, movements}` | the owner; a mechanic of the garage |
| PUT | `/api/inventory/:id` (details and `is_active`; not the quantity) | the owner |
| DELETE | `/api/inventory/:id` (archives) | the owner |
| POST | `/api/inventory/:id/movements` `{type: stock_in\|stock_out\|adjustment, quantity, counted_quantity, unit_cost, supplier_name, note}` | the owner |
| POST | `/api/bookings/:id/parts` `{part_id, quantity, note}` | the owner; the mechanic working on it |
| POST | `/api/bookings/:id/parts/return` `{part_id, quantity, note}` | the same, up to what was taken |

Booking details for garage staff now include `parts_used` and `can_use_parts`.

**Feature 12 – Shop map, nearby search & branches**
- Maps are free: **OpenStreetMap** tiles through `flutter_map` (no API key or billing), the phone's GPS through `geolocator`, distances worked out by the API (haversine), and **Directions** open Google Maps with a link.
- **Garage owners** pin their garage on a map (move the map under the pin, or *Use my location*). New garages must be pinned; customers then see the distance and get directions.
- **Branches**: an owner can **open a new branch** at another location from *My garage*. Each new branch waits for an **admin to verify it**, like the first garage; later edits to a verified branch go live without approval. *Switch* picks the branch to work on: its profile, services, mechanics, bookings and inventory are kept separately (the app sends the branch as the `X-Garage-Id` header).
- **Customers** (*Garages* tab): **Near me** asks for location only when tapped, then lists garages **nearest first** with "2.5 km away", and filters *Within 2 / 5 / 10 km*. If GPS is off or not allowed, they **pick the place on the map** instead. A **List / Map** switch shows the garages as pins; tapping a pin shows the garage card.
- **Garage details** show the distance, a small map, and **Call**, **WhatsApp** (opens a chat with a greeting) and **Directions** buttons.

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/garages?search=&service_id=&lat=&lng=&max_km=&sort=distance\|rating` (each garage has `distance_km` when `lat`/`lng` are sent) | signed-in users |
| GET | `/api/garages/:id?lat=&lng=` | signed-in users |
| GET | `/api/garages/mine/branches` | garage owner |
| POST | `/api/garages/mine/branches` (same fields as the profile; `latitude`/`longitude` required) → pending branch | garage owner |
| PUT | `/api/garages/mine` (now takes `latitude`, `longitude`; edits the branch in `X-Garage-Id`) | garage owner |

Owner endpoints (`/garages/mine/*`, `/bookings`, `/inventory`) work on the branch named by the `X-Garage-Id` header, or the owner's first garage without it. Older databases drop the old one-garage-per-owner rule on the next API start.

**Feature 13 – Shop: parts for sale with photos and discounts**
- **Garage owners** sell parts from their inventory: *Edit* a part, turn on **Show in the shop**, pick a category, and add a **sale price** (the app shows "10% off") and a description. Listing needs a price but **no admin approval**; only verified garages' products are shown. On the part's page, **add up to 6 photos** (gallery, or camera on a phone); tap one to make it the cover or remove it. The inventory list marks listed parts ("In the shop · 7% off") and has an *In the shop* filter.
- **Customers** get a **Shop** tab (also *Shop parts & accessories* on Home): search, categories, *On sale*, sort (newest, price, biggest discount) and **Near me** for the nearest shops first with "2.8 km away". Stock is shown as *In stock*, *Only 3 left* or *Out of stock* (never the cost, supplier or exact count). A product page has the photos, price and discount, description and the shop, with **WhatsApp** (a message naming the product and price), **Call** and **Directions**. A garage's page lists its products.
- Photos are saved in `backend/uploads/products` (ignored by git; set `UPLOAD_DIR` to move it) and served at `/uploads/...`. Only JPEG, PNG and WebP up to 5 MB are accepted, checked by their content; the app shrinks photos to 1600 px before uploading.

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/products?search=&category=&garage_id=&on_sale=1&lat=&lng=&max_km=&sort=nearest\|newest\|price_low\|price_high\|discount` | signed-in users |
| GET | `/api/products/:id?lat=&lng=` | signed-in users |
| POST/PUT | `/api/inventory`, `/api/inventory/:id` now also take `is_listed`, `sale_price`, `category`, `description` | garage owner |
| GET | `/api/inventory?filter=listed` | garage owner |
| POST | `/api/inventory/:id/photos` (body: the image, `Content-Type: image/jpeg\|png\|webp`) | garage owner |
| PUT | `/api/inventory/:id/photos/:photoId/cover` | garage owner |
| DELETE | `/api/inventory/:id/photos/:photoId` | garage owner |

**Feature 14 – Chat between customers and shops**
- **Customers** tap **Message the shop** on a product page (the product is attached as a card: "Is this available?") or on a garage's page. Each shop or branch has one conversation per customer. WhatsApp and Call stay available in the chat's top bar.
- **Garage owners** see every customer's chat for **all their branches** in one list (each row names the branch), from the *Customer messages* tile on Home. The customer's phone number is not shared in the chat.
- Both see a **Messages** icon on Home with an **unread badge** (checked every 30 s). An open chat checks for new messages every 4 s, shows **Seen** under your last message once the other side has read it, and loads earlier messages 50 at a time. A product card that was taken off the shop says *No longer in the shop*.
- Customers can only write to verified shops; if a shop is suspended, the chat stays readable and the owner can still answer.

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/chats` → conversations (newest first) with unread counts | customer, garage owner |
| GET | `/api/chats/unread` | customer, garage owner |
| POST | `/api/chats` `{garage_id, body?, product_id?}` → opens the chat with a shop, sending the first message if given | customer |
| GET | `/api/chats/:id/messages?after=&before=` → newest 50, older with `before`, only newer with `after`; marks the chat read | customer, garage owner |
| POST | `/api/chats/:id/messages` `{body, product_id?}` (1–2000 characters; the product must be listed by that shop) | customer, garage owner |

**Feature 15 – Shop orders: cart, pickup or delivery, payment and receipt**
- **Customers** tap **Add to cart** on a product (the cart icon is on the Shop tab and product pages). The cart groups items by shop; each shop is checked out on its own. At checkout they choose **pickup** or **home delivery** (only if the shop delivers: its fee is added, and if it delivers only up to some km, the address must be pinned on the map within that range), give a phone number and a note, and pay **cash** (at the shop or to the rider) or **online now** through the **sandbox** gateway (mobile banking or card; no real money, and "Simulate a decline" leaves the order unpaid to try again). *My orders* on Home lists active, completed and cancelled orders. The order page shows progress (Placed → Confirmed → Ready / On the way → Picked up / Delivered), every update, and once paid it is the **receipt** (items with discounts, delivery fee, total, payment method, transaction number and times). Customers can cancel until the shop confirms; after that they message the shop.
- **Garage owners** see *N new shop orders to confirm* on Home and handle orders from all branches: **Confirm**, **Mark ready for pickup** or **Send out for delivery**, record **Cash received**, then **Mark picked up / delivered** (only once paid). They can cancel with a reason the customer sees. In *My garage → Home delivery* they turn delivery on, set the fee (0 = free) and an optional range in km, per branch, with no admin approval.
- **Stock**: the items are taken from the shop's inventory when the order is placed (in one transaction, so two customers cannot both buy the last one) and put back if it is cancelled; the part's stock history says "Sold in order ORD-…". A cancelled order that was paid online is refunded (sandbox). Prices and names are copied into the order, so the receipt never changes.

| Method | Endpoint | Who |
|--------|----------|-----|
| POST | `/api/orders` `{garage_id, items: [{product_id, quantity}], fulfilment: pickup\|delivery, delivery_address, delivery_latitude, delivery_longitude, contact_phone, payment_method: cash\|online, note, client_request_id}` (`client_request_id` is optional: sending the same one again returns the first order) | customer |
| GET | `/api/orders?status=active\|completed\|cancelled` → orders and counts (`new`, `active`) | customer, garage owner |
| GET | `/api/orders/:id` → items, history and what you can do next | customer, garage owner |
| POST | `/api/orders/:id/status` `{status: confirmed\|ready\|out_for_delivery\|completed\|cancelled, reason}` | garage owner (customer: cancel while placed) |
| POST | `/api/orders/:id/cash-received` | garage owner |
| POST | `/api/orders/:id/pay` `{method: card\|mobile_banking, simulate: success\|failure}` (sandbox) | customer |
| PUT | `/api/garages/mine/delivery` `{offers_delivery, delivery_fee, delivery_radius_km}` | garage owner |

**Feature 16 – Roadside help: the shop comes to a car that broke down**
- **Customers** whose car can't reach a shop tap **Car broke down? Get roadside help** on Home, choose what's wrong (flat tyre, battery, won't start, out of fuel, overheating, locked out, accident / towing, other), share their location (GPS, or pick it on the map), add a landmark, the vehicle and a note. Before sending they see which shops can come, how far away they are and each shop's **call-out fee**. Every shop in range gets the request; the first to accept takes it. The request page refreshes by itself and shows who is coming, the ETA and distance, both on a map, with **Call** and **Message** buttons. Customers can cancel until the shop arrives. When the job is done they see the bill and pay **online (sandbox)** or in cash. Past requests are under the history icon.
- **Garage owners** see *N roadside requests near you* on Home. A request shows the problem, landmark, car and distance from each of their branches; the customer's phone and number plate are shown only once they accept. They choose the branch and how many minutes they need, then **Accept** (or **Not this one** to hide it). They move the job on (**I'm on the way** → **I've arrived** → **Finish the job** with the total charged, what was done and whether cash was paid), get **Directions** and **Call** the customer. If they can't come after all, they give a reason and the request goes back to the other shops. In *My garage → Roadside help* each branch turns this on and sets its range (km) and call-out fee, with no admin approval (the branch must be on the map).
- **Matching**: a shop sees a request if it is verified, offers roadside help, and the car is within its range. Accepting locks the request, so two shops cannot both take it, and a customer has only one request open at a time.
- **Nobody answers**: the request page says when it will close. After 10 minutes with no shop it lists the nearby shops with a **Call** button for each. If no shop accepts within **30 minutes** (set `ROADSIDE_EXPIRE_MINUTES` to change it), the request closes as *No shop accepted*, and **Ask for help again** reopens the form filled in with the same problem, place and landmark. The 30 minutes start again when a shop drops a job; accepted jobs never close this way.

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/roadside/nearby?lat=&lng=` → shops that can come, nearest first | customer |
| POST | `/api/roadside` `{problem, latitude, longitude, location_note, description, vehicle_id, contact_phone}` | customer |
| GET | `/api/roadside?status=active\|done` → requests and counts (`open`, `active`) | customer, garage owner |
| GET | `/api/roadside/:id` → details, history and what you can do next | customer, garage owner |
| POST | `/api/roadside/:id/accept` `{garage_id, eta_minutes}` | garage owner |
| POST | `/api/roadside/:id/decline` | garage owner |
| POST | `/api/roadside/:id/status` `{status: on_the_way\|arrived\|completed\|open\|cancelled, amount, work_note, cash_received, reason}` | garage owner (customer: cancel) |
| POST | `/api/roadside/:id/cash-received` | garage owner |
| POST | `/api/roadside/:id/pay` `{method: card\|mobile_banking, simulate: success\|failure}` (sandbox) | customer |
| PUT | `/api/garages/mine/roadside` `{offers_roadside, roadside_radius_km, roadside_fee}` | garage owner |

**Feature 17 – Admin approves new services that shops ask for**
- **Garage owners** pick their services from the admin's catalogue. If what they do is not in it, they tap **Request a new service** at the bottom of *My garage → Services & prices* and send the name, what it includes, their price and duration. *Your requests* shows each one as waiting, approved (and under which name) or rejected with the admin's reason; a waiting request can be withdrawn. A name already in the catalogue is refused with a hint to tick it instead.
- **Admins** see *N new services to approve* on Home, and the requests at the top of the **Services** tab (shop, area, price, duration). **Approve** adds it to the catalogue (the name and description can be tidied first) or, with **Already listed**, matches it to a service that exists under another name; either way the shop then offers it at the price it asked with, and customers can find the shop by it. **Reject** needs a reason, which the shop sees. Every answer is in the activity log.
- Only new kinds of service need approval: a shop changing its own prices, durations or which services it shows does not.

| Method | Endpoint | Who |
|--------|----------|-----|
| GET | `/api/garages/mine/service-requests` | garage owner |
| POST | `/api/garages/mine/service-requests` `{name, description, starting_price, estimated_minutes}` | garage owner |
| POST | `/api/garages/mine/service-requests/:id/withdraw` | garage owner |
| GET | `/api/admin/service-requests?status=pending\|approved\|rejected\|withdrawn` → requests and the pending count | admin |
| POST | `/api/admin/service-requests/:id/approve` `{name, description, note}` or `{service_id, note}` | admin |
| POST | `/api/admin/service-requests/:id/reject` `{note}` | admin |

## 1. Start MySQL (XAMPP)

1. Install XAMPP from https://www.apachefriends.org/download.html
2. Open **XAMPP Control Panel** → click **Start** next to **MySQL**.

That's it: the API creates the `smart_vehicle_service` database and all its
tables on its first start, and adds new columns to an older database. (To create
them by hand instead, import `backend/sql/schema.sql` in phpMyAdmin at
http://localhost/phpmyadmin.)

## 2. Run the API

```powershell
cd backend
copy .env.example .env      # first time only; edit JWT_SECRET
npm install                 # first time, and after an update
npm start
```

You should see `Smart Vehicle Service API running on http://localhost:3000`.
Check it in a browser: http://localhost:3000/api/health → `{"status":"ok"}`.

| Method | Endpoint             | Body                                                   |
|--------|----------------------|--------------------------------------------------------|
| POST   | `/api/auth/register` | `full_name, email, phone, password, role`              |
| POST   | `/api/auth/login`    | `identifier` (email or phone), `password`              |
| POST   | `/api/auth/forgot-password` | `identifier` (email or phone) → emails a code; same answer if there is no such account |
| POST   | `/api/auth/reset-password` | `identifier`, `code`, `password` → new password, signed in |
| POST   | `/api/auth/verify-email` | `code` → the address is verified (signed in) |
| POST   | `/api/auth/verify-email/send` | `email` (optional: corrects the address) → emails a new code (signed in) |
| GET    | `/api/auth/me`       | header `Authorization: Bearer <token>`                 |

`role` is `customer` or `garage_owner`. Mechanic and admin accounts are not
self-registered: garage owners add their mechanics in the app. Create an admin with:

```powershell
cd backend
npm run create:admin -- "Full Name" admin@example.com 01912345678 "StrongPass1"
```

### Demo accounts

```powershell
cd backend
npm run seed:demo
```

Creates a vehicle-owner account, two garage-owner accounts, a **mechanic** on
the verified garage's staff and an **admin** account. It also adds a **verified** garage with 4 priced services,
a second verified **branch** of it in Uttara (car wash), a garage that is **waiting for verification**
(all three pinned on the map), one vehicle, and 5 spare parts in
the verified garage's inventory (one low, one out of stock). Four parts and a car shampoo
at the Uttara branch are **listed in the shop** (three on sale; add photos in the app), so you can sign
in and book, or review the garage as the admin, right away.
The logins (email or phone + password) are listed at the top of
`backend/scripts/seed-demo.js`. Running it again resets those passwords.

### Dhaka demo data

For a fuller demonstration, add a realistic Dhaka marketplace on top of the demo accounts:

```powershell
cd backend
npm run seed:dhaka
```

This runs `seed:demo` first. It then adds the following:
- **8 verified shops** at real Dhaka locations: Tejgaon, Mirpur 10, Gulshan 2, Bashundhara R/A,
  Motijheel, Dholaikhal (Old Dhaka), Mohakhali and Badda. Each has its own services, prices,
  opening hours, delivery and roadside settings.
- **2 waiting for approval:** a new shop in Jatrabari, and a new Mirpur DOHS branch of Tejgaon Auto Hub.
- **22 shop listings** of real products.
- **4 customers** with Dhaka-registered cars (Axio, Premio, Vezel, Noah).
- **12 finished bookings with reviews,** so shops show ratings, plus **2 upcoming bookings.**

The logins are listed at the top of `backend/scripts/seed-dhaka.js` (password `Demo1234`).
The script is safe to run again.

**What is real and what is not.** The shop names, people and phone numbers (`017000001xx`/`2xx`) are
made up, so the Call and WhatsApp buttons never reach a real business. The places and map positions,
the car models, and the product brands are real. Product prices are what Bangladeshi online shops listed
(checked December 2026; some listings are older, so prices may have moved):

| Product | Price used (৳) | Source |
|---|---|---|
| Mobil Super Friction Fighter 5W-30, 4 L | 3,060 (sale 2,907) | [Othoba](https://othoba.com/mobil-super-friction-fighter-5w-30-synthetic-technology-car-engine-oil-4-liter-mobil-mjl-bd-517875) |
| Mobil 1 5W-30, 4 L | 7,440 (sale 7,190) | [Othoba](https://othoba.com/mobil-1-5w-30-full-synthetic-car-engine-oil-4-liter-mobil-mjl-bd-517882) |
| Shell Helix HX3 20W-50, 1 L | 440 | [BikeBD](https://www.bikebd.com/motorcycle/shell-helix-hx3-20w50) |
| Hamko NS40ZL 35Ah battery | 5,500 | [BDStall](https://www.bdstall.com/details/hamko-ns40zl-35amp-premium-low-maintenance-battery-95352/) |
| Hamko NS60L 45Ah battery | 8,000 | [BDStall](https://www.bdstall.com/listingDetail/index/12996) |
| Dunlop 185/65 R15 tyre | 10,200 | [Rahimafrooz eStore](https://www.estore.rahimafrooz.com/18565r15) |
| Brembo front brake pads P83106N | 6,000 (sale 5,500) | [Oil House](https://oilhouse.com.bd/product/brembo-front-brake-pad-p83106n-for-toyota/) |
| Motocare snow foam 500 ml / 5 L | 250 / 850 | [BikeBD](https://bikebd.com/motorcycle/premium-snow-foam-car-bike-wash-shampoo-500-ml) |
| Flamingo foam cleaner | 350 | [BikeBD](https://www.bikebd.com/motorcycle/flamingo-foam-cleaner) |

The car wash prices (express ৳600, premium ৳1,400) follow a Dhaka car-care service reported by
[The Business Standard](https://www.tbsnews.net/features/panorama/naspro-disinfecting-company-turned-car-servicing-company-742646).
Other service prices are typical estimates, because Dhaka garages rarely publish their rates.
The shops' cost prices (what they pay) are also estimates.

**Reliability and security rules**
- **Orders are never placed twice**: the app sends a request id with each checkout. If the answer is lost and the customer tries again, the API returns the order it already placed.
- **Unpaid online orders** close after **30 minutes** (`ORDER_PAY_MINUTES`) and their stock goes back on sale. Once the shop confirms an order it stays open, and the shop can cancel it.
- **One car, one place**: a vehicle cannot be booked at two garages for the same time, even if both requests arrive at the same moment.
- **Parts of a cancelled job** go back in stock by themselves if the repair had not started. If it had, some may be fitted to the car, so the garage returns the rest from the booking page.
- **Deactivating a garage owner** takes their shops offline: customers can't find them, order, book, message or send them roadside requests until the account is active again.
- **Sign-in** is blocked for 15 minutes after 5 wrong passwords for an account from the same address (`LOGIN_MAX_FAILURES`, `LOGIN_BLOCK_MINUTES`).
- **Emailed codes** (password reset and email verification) work once, for 15 minutes and 5 wrong guesses. Only a keyed hash is stored, and at most 3 are sent per account in 15 minutes (10 a day).

**Sending the emails**: set `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD` and `MAIL_FROM` in
`backend/.env` (for Gmail: `smtp.gmail.com`, `587`, your address and an *app password*), then restart the API.
While `SMTP_HOST` is empty, the code is printed in the terminal running the API, which is enough for a demo
with the `@demo.test` accounts, as those have no real inbox.

## 3. Run the app (Android Studio)

1. Open the `mobile` folder in Android Studio (Flutter plugin installed).
2. Start an Android emulator from Device Manager.
3. Press **Run**.

The emulator reaches your PC's API at `http://10.0.2.2:3000/api` automatically.

**Real phone on the same Wi-Fi:** find your PC's IP (`ipconfig` → IPv4), allow
Node.js through Windows Firewall, then run:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.0.105:3000/api
```

## Tests

```powershell
cd mobile
flutter analyze
flutter test
```

The API tests need MySQL running. They start the API on a free port with their own
temporary database (`svs_test_...`) and drop it afterwards, so your data is not touched.

```powershell
cd backend
npm test
```
