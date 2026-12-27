-- Smart Vehicle Service & Maintenance Booking
-- All tables (matches docs/smart_vehicle_service_schema.dbml).
--
-- The API creates this automatically on start-up, so importing this file is
-- optional. To create it by hand: open phpMyAdmin (http://localhost/phpmyadmin),
-- choose the "Import" tab and select this file.

CREATE DATABASE IF NOT EXISTS smart_vehicle_service
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE smart_vehicle_service;

CREATE TABLE IF NOT EXISTS users (
  id            INT          NOT NULL AUTO_INCREMENT,
  full_name     VARCHAR(120) NOT NULL,
  email         VARCHAR(190) NOT NULL,
  phone         VARCHAR(30)  NULL,
  password_hash VARCHAR(255) NOT NULL,
  role          ENUM('customer', 'garage_owner', 'mechanic', 'admin') NOT NULL DEFAULT 'customer',
  email_verified_at DATETIME NULL, -- NULL until the emailed code is entered
  is_active     BOOLEAN      NOT NULL DEFAULT TRUE,
  token_version INT          NOT NULL DEFAULT 0, -- raised to sign out every device
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_users_email (email),
  UNIQUE KEY uq_users_phone (phone)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Emailed codes: forgot password and email verification -------------
-- One code per account and purpose; a new one replaces it.

CREATE TABLE IF NOT EXISTS email_codes (
  user_id    INT         NOT NULL,
  purpose    ENUM('password_reset', 'verify_email') NOT NULL,
  code_hash  CHAR(64)    NOT NULL, -- keyed hash; the code itself is only in the email
  tries      TINYINT     NOT NULL DEFAULT 0, -- wrong guesses
  expires_at DATETIME    NOT NULL,
  created_at DATETIME    NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, purpose),
  CONSTRAINT fk_email_codes_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: My Vehicles -------------------------------------------------------

CREATE TABLE IF NOT EXISTS vehicles (
  id                  INT          NOT NULL AUTO_INCREMENT,
  owner_user_id       INT          NOT NULL,
  registration_number VARCHAR(30)  NOT NULL,
  make                VARCHAR(80)  NOT NULL,
  model               VARCHAR(100) NOT NULL,
  model_year          SMALLINT     NULL,
  vehicle_type        ENUM('sedan', 'suv', 'hatchback', 'motorcycle', 'pickup', 'van', 'truck', 'other') NOT NULL,
  mileage_km          INT          NULL,
  document_url        VARCHAR(500) NULL,
  created_at          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_vehicles_registration (registration_number),
  KEY idx_vehicles_owner (owner_user_id),
  CONSTRAINT fk_vehicles_owner FOREIGN KEY (owner_user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Garage profile, services & discovery ------------------------------

CREATE TABLE IF NOT EXISTS garages (
  id              INT           NOT NULL AUTO_INCREMENT,
  owner_user_id   INT           NOT NULL,
  name            VARCHAR(160)  NOT NULL,
  description     TEXT          NULL,
  business_phone  VARCHAR(30)   NOT NULL,
  email           VARCHAR(190)  NULL,
  whatsapp_number VARCHAR(30)   NULL,
  address         VARCHAR(255)  NOT NULL,
  area            VARCHAR(100)  NULL,
  latitude        DECIMAL(10,7) NULL,
  longitude       DECIMAL(10,7) NULL,
  opening_hours   JSON          NULL,
  status          ENUM('pending', 'verified', 'rejected', 'suspended') NOT NULL DEFAULT 'pending',
  status_note     VARCHAR(500)  NULL, -- admin's reason for a rejection or suspension
  verified_by     INT           NULL,
  verified_at     DATETIME      NULL,
  average_rating  DECIMAL(3,2)  NOT NULL DEFAULT 0, -- kept up to date from reviews
  review_count    INT           NOT NULL DEFAULT 0,
  -- Home delivery of shop orders: the shop decides whether it delivers, its
  -- fee and how far (NULL = no distance limit). Changing it needs no approval.
  offers_delivery    BOOLEAN       NOT NULL DEFAULT FALSE,
  delivery_fee       DECIMAL(10,2) NOT NULL DEFAULT 0,
  delivery_radius_km DECIMAL(5,1)  NULL,
  -- Roadside help: the shop goes out to cars that cannot reach it, within
  -- roadside_radius_km, for a call-out fee (the work is charged on top).
  offers_roadside    BOOLEAN       NOT NULL DEFAULT FALSE,
  roadside_radius_km DECIMAL(5,1)  NOT NULL DEFAULT 10,
  roadside_fee       DECIMAL(10,2) NOT NULL DEFAULT 0,
  created_at      DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at      DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_garages_owner (owner_user_id), -- an owner can run several branches; each is approved on its own
  KEY idx_garages_location (latitude, longitude),
  CONSTRAINT fk_garages_owner FOREIGN KEY (owner_user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_garages_verified_by FOREIGN KEY (verified_by) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS services (
  id          INT          NOT NULL AUTO_INCREMENT,
  name        VARCHAR(100) NOT NULL,
  description TEXT         NULL,
  is_active   BOOLEAN      NOT NULL DEFAULT TRUE,
  PRIMARY KEY (id),
  UNIQUE KEY uq_services_name (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS garage_services (
  id                INT           NOT NULL AUTO_INCREMENT,
  garage_id         INT           NOT NULL,
  service_id        INT           NOT NULL,
  starting_price    DECIMAL(10,2) NOT NULL,
  estimated_minutes INT           NULL,
  is_available      BOOLEAN       NOT NULL DEFAULT TRUE,
  PRIMARY KEY (id),
  UNIQUE KEY uq_garage_service (garage_id, service_id),
  CONSTRAINT fk_gs_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE,
  CONSTRAINT fk_gs_service FOREIGN KEY (service_id) REFERENCES services (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Service booking ---------------------------------------------------

CREATE TABLE IF NOT EXISTS bookings (
  id                INT           NOT NULL AUTO_INCREMENT,
  booking_code      VARCHAR(24)   NOT NULL,
  customer_user_id  INT           NOT NULL,
  garage_id         INT           NOT NULL,
  vehicle_id        INT           NOT NULL,
  garage_service_id INT           NULL,
  -- Copied at booking time so the record stays correct if the garage later
  -- changes or removes the service.
  service_name      VARCHAR(100)  NOT NULL,
  starting_price    DECIMAL(10,2) NOT NULL,
  scheduled_start   DATETIME      NOT NULL,
  scheduled_end     DATETIME      NOT NULL,
  issue_description TEXT          NULL,
  status            ENUM('pending', 'confirmed', 'inspection', 'quotation_pending', 'approved', 'in_progress',
                         'completed', 'ready_for_pickup', 'delivered', 'rejected', 'cancelled')
                    NOT NULL DEFAULT 'pending',
  created_at        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_bookings_code (booking_code),
  KEY idx_bookings_garage_slot (garage_id, scheduled_start, status),
  KEY idx_bookings_customer (customer_user_id, scheduled_start),
  KEY idx_bookings_vehicle (vehicle_id, scheduled_start),
  CONSTRAINT fk_bookings_customer FOREIGN KEY (customer_user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_bookings_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE,
  CONSTRAINT fk_bookings_vehicle FOREIGN KEY (vehicle_id) REFERENCES vehicles (id) ON DELETE CASCADE,
  CONSTRAINT fk_bookings_garage_service FOREIGN KEY (garage_service_id) REFERENCES garage_services (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS booking_status_history (
  id                 INT          NOT NULL AUTO_INCREMENT,
  booking_id         INT          NOT NULL,
  changed_by_user_id INT          NULL,
  old_status         VARCHAR(30)  NULL,
  new_status         VARCHAR(30)  NOT NULL,
  note               VARCHAR(500) NULL,
  changed_at         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_history_booking (booking_id, changed_at),
  CONSTRAINT fk_history_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE CASCADE,
  CONSTRAINT fk_history_user FOREIGN KEY (changed_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Inspection & quotation -------------------------------------------

-- One inspection report per booking, written by the garage before quoting.
CREATE TABLE IF NOT EXISTS inspections (
  id                   INT          NOT NULL AUTO_INCREMENT,
  booking_id           INT          NOT NULL,
  inspected_by_user_id INT          NULL,
  summary              TEXT         NOT NULL,
  odometer_km          INT          NULL,
  evidence_urls        JSON         NULL, -- photos, once uploads are added
  inspected_at         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_inspections_booking (booking_id),
  CONSTRAINT fk_inspections_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE CASCADE,
  CONSTRAINT fk_inspections_user FOREIGN KEY (inspected_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS inspection_findings (
  id                 INT          NOT NULL AUTO_INCREMENT,
  inspection_id      INT          NOT NULL,
  item_name          VARCHAR(120) NOT NULL,
  item_condition     ENUM('good', 'attention', 'urgent') NOT NULL,
  notes              VARCHAR(500) NULL,
  recommended_action VARCHAR(500) NULL,
  sort_order         INT          NOT NULL DEFAULT 0,
  PRIMARY KEY (id),
  KEY idx_findings_inspection (inspection_id, sort_order),
  CONSTRAINT fk_findings_inspection FOREIGN KEY (inspection_id) REFERENCES inspections (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Every quotation version is kept. Only the latest "sent" one can be answered.
CREATE TABLE IF NOT EXISTS quotations (
  id                     INT           NOT NULL AUTO_INCREMENT,
  booking_id             INT           NOT NULL,
  version                INT           NOT NULL,
  created_by_user_id     INT           NULL,
  status                 ENUM('draft', 'sent', 'revision_requested', 'approved', 'rejected', 'expired')
                         NOT NULL DEFAULT 'sent',
  labor_total            DECIMAL(10,2) NOT NULL DEFAULT 0,
  parts_total            DECIMAL(10,2) NOT NULL DEFAULT 0,
  other_charges          DECIMAL(10,2) NOT NULL DEFAULT 0,
  tax_percent            DECIMAL(5,2)  NOT NULL DEFAULT 0,
  tax_amount             DECIMAL(10,2) NOT NULL DEFAULT 0,
  grand_total            DECIMAL(10,2) NOT NULL,
  estimated_minutes      INT           NULL,
  valid_until            DATETIME      NULL,
  garage_note            VARCHAR(1000) NULL,
  -- Booking status to go back to if the customer turns down a quotation for
  -- extra work (an earlier quotation was already approved).
  resume_status          VARCHAR(30)   NULL,
  customer_response_note VARCHAR(1000) NULL,
  responded_by_user_id   INT           NULL,
  sent_at                DATETIME      NULL,
  responded_at           DATETIME      NULL,
  created_at             DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_quotation_version (booking_id, version),
  CONSTRAINT fk_quotations_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE CASCADE,
  CONSTRAINT fk_quotations_creator FOREIGN KEY (created_by_user_id) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT fk_quotations_responder FOREIGN KEY (responded_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS quotation_items (
  id           INT           NOT NULL AUTO_INCREMENT,
  quotation_id INT           NOT NULL,
  item_type    ENUM('labor', 'part', 'fee') NOT NULL,
  description  VARCHAR(255)  NOT NULL,
  quantity     DECIMAL(10,2) NOT NULL DEFAULT 1,
  unit_price   DECIMAL(10,2) NOT NULL,
  line_total   DECIMAL(10,2) NOT NULL,
  sort_order   INT           NOT NULL DEFAULT 0,
  PRIMARY KEY (id),
  KEY idx_items_quotation (quotation_id, sort_order),
  CONSTRAINT fk_items_quotation FOREIGN KEY (quotation_id) REFERENCES quotations (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Mechanic assignment & repair tracking -----------------------------

-- Mechanics work for one garage. The garage owner creates their accounts.
CREATE TABLE IF NOT EXISTS garage_mechanics (
  id               INT          NOT NULL AUTO_INCREMENT,
  garage_id        INT          NOT NULL,
  mechanic_user_id INT          NOT NULL,
  specialty        VARCHAR(100) NULL,
  is_active        TINYINT(1)   NOT NULL DEFAULT 1,
  added_at         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_garage_mechanics_user (mechanic_user_id),
  KEY idx_garage_mechanics_garage (garage_id, is_active),
  CONSTRAINT fk_gm_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE,
  CONSTRAINT fk_gm_user FOREIGN KEY (mechanic_user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Who works on a booking. History is kept: a reassigned job keeps the old row
-- as "removed", a refused one as "declined".
CREATE TABLE IF NOT EXISTS mechanic_assignments (
  id                  INT          NOT NULL AUTO_INCREMENT,
  booking_id          INT          NOT NULL,
  mechanic_user_id    INT          NOT NULL,
  assigned_by_user_id INT          NULL,
  status              ENUM('assigned', 'accepted', 'declined', 'completed', 'removed') NOT NULL DEFAULT 'assigned',
  note                VARCHAR(500) NULL,
  response_note       VARCHAR(500) NULL,
  assigned_at         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  responded_at        DATETIME     NULL,
  completed_at        DATETIME     NULL,
  PRIMARY KEY (id),
  KEY idx_assign_booking (booking_id, status),
  KEY idx_assign_mechanic (mechanic_user_id, status),
  CONSTRAINT fk_assign_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE CASCADE,
  CONSTRAINT fk_assign_mechanic FOREIGN KEY (mechanic_user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_assign_by FOREIGN KEY (assigned_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Progress notes the customer can follow while the car is being repaired.
CREATE TABLE IF NOT EXISTS repair_updates (
  id                 INT           NOT NULL AUTO_INCREMENT,
  booking_id         INT           NOT NULL,
  updated_by_user_id INT           NULL,
  status             VARCHAR(30)   NOT NULL, -- booking status when posted
  message            VARCHAR(1000) NOT NULL,
  progress_percent   TINYINT       NULL,
  evidence_urls      JSON          NULL, -- photos, once uploads are added
  created_at         DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_updates_booking (booking_id, created_at),
  CONSTRAINT fk_updates_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE CASCADE,
  CONSTRAINT fk_updates_user FOREIGN KEY (updated_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Invoices & payments -----------------------------------------------

-- The final bill, issued by the garage once the work is done. A booking has
-- at most one invoice that is not void; voiding an unpaid invoice lets the
-- garage issue a corrected one. Totals are worked out by the API.
CREATE TABLE IF NOT EXISTS invoices (
  id                 INT           NOT NULL AUTO_INCREMENT,
  booking_id         INT           NOT NULL,
  quotation_id       INT           NULL, -- the approved quotation it was built from
  invoice_number     VARCHAR(30)   NOT NULL,
  status             ENUM('issued', 'partially_paid', 'paid', 'void') NOT NULL DEFAULT 'issued',
  subtotal           DECIMAL(10,2) NOT NULL,
  discount_amount    DECIMAL(10,2) NOT NULL DEFAULT 0,
  tax_percent        DECIMAL(5,2)  NOT NULL DEFAULT 0,
  tax_amount         DECIMAL(10,2) NOT NULL DEFAULT 0,
  total_amount       DECIMAL(10,2) NOT NULL,
  amount_paid        DECIMAL(10,2) NOT NULL DEFAULT 0,
  notes              VARCHAR(1000) NULL,
  warranty_months    TINYINT       NULL, -- the garage's warranty on this work, copied to the service history
  void_reason        VARCHAR(500)  NULL,
  created_by_user_id INT           NULL,
  issued_at          DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  due_at             DATETIME      NULL,
  paid_at            DATETIME      NULL,
  voided_at          DATETIME      NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_invoices_number (invoice_number),
  KEY idx_invoices_booking (booking_id, status),
  CONSTRAINT fk_invoices_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE CASCADE,
  CONSTRAINT fk_invoices_quotation FOREIGN KEY (quotation_id) REFERENCES quotations (id) ON DELETE SET NULL,
  CONSTRAINT fk_invoices_creator FOREIGN KEY (created_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS invoice_items (
  id          INT           NOT NULL AUTO_INCREMENT,
  invoice_id  INT           NOT NULL,
  item_type   ENUM('labor', 'part', 'fee') NOT NULL,
  description VARCHAR(255)  NOT NULL,
  quantity    DECIMAL(10,2) NOT NULL DEFAULT 1,
  unit_price  DECIMAL(10,2) NOT NULL,
  line_total  DECIMAL(10,2) NOT NULL,
  sort_order  INT           NOT NULL DEFAULT 0,
  PRIMARY KEY (id),
  KEY idx_invoice_items_invoice (invoice_id, sort_order),
  CONSTRAINT fk_invoice_items_invoice FOREIGN KEY (invoice_id) REFERENCES invoices (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Money received against an invoice: recorded by the garage (cash, card or
-- mobile banking at the counter) or paid by the customer through the sandbox
-- gateway (test mode only, no real money). Failed attempts are kept too.
CREATE TABLE IF NOT EXISTS payments (
  id                    INT           NOT NULL AUTO_INCREMENT,
  invoice_id            INT           NOT NULL,
  recorded_by_user_id   INT           NULL,
  channel               ENUM('at_garage', 'online_sandbox') NOT NULL DEFAULT 'at_garage',
  method                ENUM('cash', 'card', 'mobile_banking') NOT NULL,
  status                ENUM('pending', 'succeeded', 'failed', 'refunded') NOT NULL DEFAULT 'pending',
  amount                DECIMAL(10,2) NOT NULL,
  transaction_reference VARCHAR(120)  NULL,
  note                  VARCHAR(500)  NULL,
  paid_at               DATETIME      NULL,
  created_at            DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_payments_reference (transaction_reference),
  KEY idx_payments_invoice (invoice_id, status),
  CONSTRAINT fk_payments_invoice FOREIGN KEY (invoice_id) REFERENCES invoices (id) ON DELETE CASCADE,
  CONSTRAINT fk_payments_user FOREIGN KEY (recorded_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Reviews & ratings -------------------------------------------------
-- After the car is delivered the customer rates the garage (1-5 stars) and
-- may leave a comment. One review per booking; the garage can reply once
-- (and edit its reply). garages.average_rating / review_count are recomputed
-- whenever a review is written or changed.

CREATE TABLE IF NOT EXISTS reviews (
  id               INT           NOT NULL AUTO_INCREMENT,
  booking_id       INT           NOT NULL,
  garage_id        INT           NOT NULL,
  customer_user_id INT           NOT NULL,
  rating           TINYINT       NOT NULL,
  comment          VARCHAR(1000) NULL,
  garage_reply     VARCHAR(1000) NULL,
  replied_at       DATETIME      NULL,
  created_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at       DATETIME      NULL, -- set when the customer edits the review
  PRIMARY KEY (id),
  UNIQUE KEY uq_reviews_booking (booking_id),
  KEY idx_reviews_garage (garage_id, created_at),
  CONSTRAINT chk_reviews_rating CHECK (rating BETWEEN 1 AND 5),
  CONSTRAINT fk_reviews_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE CASCADE,
  CONSTRAINT fk_reviews_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE,
  CONSTRAINT fk_reviews_customer FOREIGN KEY (customer_user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Service history & maintenance reminders --------------------------
-- A vehicle's maintenance record. Delivering a booking adds an entry
-- automatically (source 'booking'); the customer can also log services done
-- elsewhere (source 'manual'), and only those can be edited or removed.

CREATE TABLE IF NOT EXISTS service_history (
  id               INT           NOT NULL AUTO_INCREMENT,
  vehicle_id       INT           NOT NULL,
  booking_id       INT           NULL,
  garage_id        INT           NULL,
  garage_name      VARCHAR(150)  NULL, -- kept even if the garage is removed; free text for manual entries
  title            VARCHAR(150)  NOT NULL,
  notes            VARCHAR(1000) NULL,
  service_date     DATE          NOT NULL,
  odometer_km      INT           NULL,
  cost             DECIMAL(10,2) NULL,
  warranty_until   DATE          NULL,
  source           ENUM('booking', 'manual') NOT NULL DEFAULT 'manual',
  created_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_history_booking (booking_id),
  KEY idx_history_vehicle (vehicle_id, service_date),
  CONSTRAINT fk_service_history_vehicle FOREIGN KEY (vehicle_id) REFERENCES vehicles (id) ON DELETE CASCADE,
  CONSTRAINT fk_service_history_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE SET NULL,
  CONSTRAINT fk_service_history_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Something to do by a date and/or at a mileage (the customer enters the
-- mileage). Repeating reminders schedule the next one when marked done.
CREATE TABLE IF NOT EXISTS maintenance_reminders (
  id               INT           NOT NULL AUTO_INCREMENT,
  vehicle_id       INT           NOT NULL,
  title            VARCHAR(120)  NOT NULL,
  notes            VARCHAR(500)  NULL,
  due_date         DATE          NULL,
  due_odometer_km  INT           NULL,
  repeat_months    TINYINT       NULL,
  repeat_km        INT           NULL,
  status           ENUM('active', 'completed') NOT NULL DEFAULT 'active',
  completed_at     DATETIME      NULL,
  completed_odometer_km INT      NULL,
  created_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_reminders_vehicle (vehicle_id, status, due_date),
  CONSTRAINT chk_reminders_due CHECK (due_date IS NOT NULL OR due_odometer_km IS NOT NULL),
  CONSTRAINT fk_reminders_vehicle FOREIGN KEY (vehicle_id) REFERENCES vehicles (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Inventory management ---------------------------------------------

-- A garage's spare parts. quantity_on_hand only changes through
-- inventory_transactions, in the same database transaction.
CREATE TABLE IF NOT EXISTS inventory_parts (
  id               INT           NOT NULL AUTO_INCREMENT,
  garage_id        INT           NOT NULL,
  sku              VARCHAR(60)   NULL,
  name             VARCHAR(160)  NOT NULL,
  unit             VARCHAR(20)   NOT NULL DEFAULT 'piece',
  quantity_on_hand DECIMAL(10,2) NOT NULL DEFAULT 0,
  minimum_quantity DECIMAL(10,2) NOT NULL DEFAULT 0, -- at or below this: low stock
  unit_cost        DECIMAL(10,2) NULL,  -- what the garage pays
  selling_price    DECIMAL(10,2) NULL,  -- what the garage charges, for reference
  supplier_name    VARCHAR(150)  NULL,
  supplier_phone   VARCHAR(30)   NULL,
  is_active        BOOLEAN       NOT NULL DEFAULT TRUE, -- false once archived
  -- Shop listing: a listed part is shown to customers (with its photos) when
  -- the garage is verified. sale_price is a discounted price below selling_price.
  is_listed        BOOLEAN       NOT NULL DEFAULT FALSE,
  sale_price       DECIMAL(10,2) NULL,
  category         VARCHAR(30)   NULL,
  description      TEXT          NULL,
  created_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_parts_sku (garage_id, sku),
  KEY idx_parts_garage (garage_id, is_active, name),
  KEY idx_parts_listed (is_listed, is_active, category),
  CONSTRAINT chk_parts_quantity CHECK (quantity_on_hand >= 0),
  CONSTRAINT fk_parts_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Every stock movement. quantity is the signed change (+ in, - out);
-- quantity_after is the stock left, so the list reads like a ledger.
-- booking_id is set for parts used on (or returned from) a job.
CREATE TABLE IF NOT EXISTS inventory_transactions (
  id                  INT           NOT NULL AUTO_INCREMENT,
  part_id             INT           NOT NULL,
  booking_id          INT           NULL,
  recorded_by_user_id INT           NULL,
  transaction_type    ENUM('stock_in', 'stock_out', 'adjustment') NOT NULL,
  quantity            DECIMAL(10,2) NOT NULL,
  quantity_after      DECIMAL(10,2) NOT NULL,
  unit_cost           DECIMAL(10,2) NULL,
  supplier_name       VARCHAR(150)  NULL,
  note                VARCHAR(255)  NULL,
  order_id            INT           NULL, -- set for parts sold in a shop order (or put back when it is cancelled)
  created_at          DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_stock_part (part_id, created_at),
  KEY idx_stock_booking (booking_id),
  KEY idx_stock_order (order_id),
  CONSTRAINT fk_stock_part FOREIGN KEY (part_id) REFERENCES inventory_parts (id) ON DELETE CASCADE,
  CONSTRAINT fk_stock_booking FOREIGN KEY (booking_id) REFERENCES bookings (id) ON DELETE SET NULL,
  CONSTRAINT fk_stock_user FOREIGN KEY (recorded_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Photos of a part listed in the shop. The image file is in backend/uploads/products
-- (served at /uploads/products/<file_name>); the lowest sort_order is the cover.
CREATE TABLE IF NOT EXISTS product_photos (
  id          INT          NOT NULL AUTO_INCREMENT,
  part_id     INT          NOT NULL,
  file_name   VARCHAR(80)  NOT NULL,
  sort_order  INT          NOT NULL DEFAULT 0,
  created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_photos_part (part_id, sort_order, id),
  CONSTRAINT fk_photos_part FOREIGN KEY (part_id) REFERENCES inventory_parts (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Admin panel ------------------------------------------------------

-- Every admin action (verify a garage, deactivate a user, edit the service
-- catalogue) is recorded here.
CREATE TABLE IF NOT EXISTS audit_logs (
  id            INT          NOT NULL AUTO_INCREMENT,
  actor_user_id INT          NULL,
  action        VARCHAR(60)  NOT NULL,
  target_type   VARCHAR(30)  NOT NULL,
  target_id     INT          NULL,
  target_label  VARCHAR(190) NULL,
  note          VARCHAR(500) NULL,
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_audit_target (target_type, target_id, created_at),
  KEY idx_audit_created (created_at),
  CONSTRAINT fk_audit_actor FOREIGN KEY (actor_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Service catalogue, managed by admins in the app. INSERT IGNORE keeps re-runs safe.
INSERT IGNORE INTO services (name, description) VALUES
  ('General service',     'Routine check-up and servicing'),
  ('Oil & filter change', 'Engine oil and oil filter replacement'),
  ('Brake service',       'Brake inspection, pads and fluid'),
  ('Engine repair',       'Engine diagnosis and repair'),
  ('Tire service',        'Tire replacement, puncture repair and balancing'),
  ('Wheel alignment',     'Wheel alignment and balancing'),
  ('Battery service',     'Battery testing and replacement'),
  ('AC service',          'Air-conditioning check and gas refill'),
  ('Car wash',            'Exterior and interior cleaning'),
  ('Diagnostics',         'Computer diagnostics and fault scan');

-- Feature: Customer-shop chat -------------------------------------------------
-- One conversation per customer and shop (garage/branch). The *_last_read_id
-- columns are the newest message each side has seen, for unread counts and "Seen".
CREATE TABLE IF NOT EXISTS conversations (
  id                     INT       NOT NULL AUTO_INCREMENT,
  customer_user_id       INT       NOT NULL,
  garage_id              INT       NOT NULL,
  last_message_id        INT       NULL,
  last_message_at        DATETIME  NULL,
  customer_last_read_id  INT       NOT NULL DEFAULT 0,
  garage_last_read_id    INT       NOT NULL DEFAULT 0,
  created_at             DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_conversation (customer_user_id, garage_id),
  KEY idx_conversations_garage (garage_id, last_message_at),
  CONSTRAINT fk_conv_customer FOREIGN KEY (customer_user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_conv_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- A message; product_id attaches a product card (e.g. "Is this available?").
CREATE TABLE IF NOT EXISTS chat_messages (
  id               INT       NOT NULL AUTO_INCREMENT,
  conversation_id  INT       NOT NULL,
  sender_user_id   INT       NULL,
  body             TEXT      NOT NULL,
  product_id       INT       NULL,
  created_at       DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_messages_conversation (conversation_id, id),
  CONSTRAINT fk_msg_conversation FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE,
  CONSTRAINT fk_msg_sender FOREIGN KEY (sender_user_id) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT fk_msg_product FOREIGN KEY (product_id) REFERENCES inventory_parts (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Shop orders ---------------------------------------------------------
-- A customer orders listed products from one shop, for pickup or home delivery
-- (if the shop delivers), and pays cash (the shop marks it received) or online
-- through the SANDBOX gateway (test mode, no real money). Stock is taken when
-- the order is placed and put back if it is cancelled. Prices, names and the
-- delivery fee are copied into the order so the receipt never changes.

CREATE TABLE IF NOT EXISTS orders (
  id                 INT           NOT NULL AUTO_INCREMENT,
  order_code         VARCHAR(30)   NOT NULL,
  customer_user_id   INT           NOT NULL,
  garage_id          INT           NOT NULL,
  status             ENUM('placed', 'confirmed', 'ready', 'out_for_delivery', 'completed', 'cancelled') NOT NULL DEFAULT 'placed',
  fulfilment         ENUM('pickup', 'delivery') NOT NULL,
  delivery_address   VARCHAR(255)  NULL,
  delivery_latitude  DECIMAL(10,7) NULL,
  delivery_longitude DECIMAL(10,7) NULL,
  contact_phone      VARCHAR(30)   NOT NULL,
  customer_note      VARCHAR(500)  NULL,
  items_total        DECIMAL(10,2) NOT NULL,
  delivery_fee       DECIMAL(10,2) NOT NULL DEFAULT 0,
  total_amount       DECIMAL(10,2) NOT NULL,
  payment_method     ENUM('cash', 'online_sandbox') NOT NULL,
  payment_status     ENUM('unpaid', 'paid', 'refunded') NOT NULL DEFAULT 'unpaid',
  paid_via           ENUM('card', 'mobile_banking') NULL, -- online payments
  payment_reference  VARCHAR(120)  NULL,
  client_request_id  VARCHAR(64)   NULL, -- made by the app, so sending an order again doesn't place it twice
  paid_at            DATETIME      NULL,
  cancel_reason      VARCHAR(500)  NULL,
  cancelled_by       ENUM('customer', 'shop') NULL, -- NULL when closed because it wasn't paid in time
  created_at         DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at         DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  completed_at       DATETIME      NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_orders_code (order_code),
  UNIQUE KEY uq_orders_payment (payment_reference),
  UNIQUE KEY uq_orders_request (customer_user_id, client_request_id),
  KEY idx_orders_customer (customer_user_id, created_at),
  KEY idx_orders_garage (garage_id, status, created_at),
  CONSTRAINT fk_orders_customer FOREIGN KEY (customer_user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_orders_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS order_items (
  id             INT           NOT NULL AUTO_INCREMENT,
  order_id       INT           NOT NULL,
  part_id        INT           NULL,
  name           VARCHAR(160)  NOT NULL,
  unit           VARCHAR(20)   NOT NULL,
  unit_price     DECIMAL(10,2) NOT NULL, -- what the customer paid (the sale price if there was one)
  original_price DECIMAL(10,2) NOT NULL,
  quantity       INT           NOT NULL,
  line_total     DECIMAL(10,2) NOT NULL,
  PRIMARY KEY (id),
  KEY idx_order_items_order (order_id),
  CONSTRAINT fk_order_items_order FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
  CONSTRAINT fk_order_items_part FOREIGN KEY (part_id) REFERENCES inventory_parts (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS order_status_history (
  id                 INT          NOT NULL AUTO_INCREMENT,
  order_id           INT          NOT NULL,
  status             VARCHAR(30)  NOT NULL,
  note               VARCHAR(500) NULL,
  changed_by_user_id INT          NULL,
  created_at         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_order_history (order_id, id),
  CONSTRAINT fk_order_history_order FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
  CONSTRAINT fk_order_history_user FOREIGN KEY (changed_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: Roadside help ---------------------------------------------------------
-- A customer whose car cannot reach a shop shares their location and the
-- problem. Every verified shop that offers roadside help within its range sees
-- the request; the first to accept gets it (with an ETA), drives there, does
-- the work and records the amount. The customer pays cash (the shop marks it)
-- or online through the SANDBOX gateway (test mode, no real money).
--
--   open -> accepted -> on_the_way -> arrived -> completed
--   open | accepted | on_the_way -> cancelled (by the customer)
--   accepted | on_the_way -> open again if the shop has to drop it

CREATE TABLE IF NOT EXISTS roadside_requests (
  id                INT           NOT NULL AUTO_INCREMENT,
  request_code      VARCHAR(30)   NOT NULL,
  customer_user_id  INT           NOT NULL,
  vehicle_id        INT           NULL,
  problem           ENUM('flat_tyre', 'battery', 'wont_start', 'fuel', 'overheating', 'locked_out', 'accident', 'other') NOT NULL,
  description       VARCHAR(1000) NULL,
  latitude          DECIMAL(10,7) NOT NULL,
  longitude         DECIMAL(10,7) NOT NULL,
  location_note     VARCHAR(255)  NULL, -- landmark, road, which side
  contact_phone     VARCHAR(30)   NOT NULL,
  status            ENUM('open', 'accepted', 'on_the_way', 'arrived', 'completed', 'cancelled') NOT NULL DEFAULT 'open',
  garage_id         INT           NULL, -- the shop that accepted
  eta_minutes       SMALLINT      NULL,
  callout_fee       DECIMAL(10,2) NULL, -- the shop's fee when it accepted
  final_amount      DECIMAL(10,2) NULL, -- what the shop charged in total
  work_note         VARCHAR(500)  NULL, -- what the shop did
  payment_status    ENUM('unpaid', 'paid') NOT NULL DEFAULT 'unpaid',
  payment_method    ENUM('cash', 'online_sandbox') NULL,
  paid_via          ENUM('card', 'mobile_banking') NULL,
  payment_reference VARCHAR(120)  NULL,
  paid_at           DATETIME      NULL,
  cancel_reason     VARCHAR(500)  NULL,
  created_at        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  accepted_at       DATETIME      NULL,
  completed_at      DATETIME      NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_roadside_code (request_code),
  UNIQUE KEY uq_roadside_payment (payment_reference),
  KEY idx_roadside_customer (customer_user_id, created_at),
  KEY idx_roadside_status (status, created_at),
  KEY idx_roadside_garage (garage_id, status),
  CONSTRAINT fk_roadside_customer FOREIGN KEY (customer_user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_roadside_vehicle FOREIGN KEY (vehicle_id) REFERENCES vehicles (id) ON DELETE SET NULL,
  CONSTRAINT fk_roadside_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Shop owners who passed on an open request (it stops showing for them).
CREATE TABLE IF NOT EXISTS roadside_declines (
  request_id    INT      NOT NULL,
  owner_user_id INT      NOT NULL,
  created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (request_id, owner_user_id),
  CONSTRAINT fk_roadside_declines_request FOREIGN KEY (request_id) REFERENCES roadside_requests (id) ON DELETE CASCADE,
  CONSTRAINT fk_roadside_declines_owner FOREIGN KEY (owner_user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS roadside_history (
  id                 INT          NOT NULL AUTO_INCREMENT,
  request_id         INT          NOT NULL,
  status             VARCHAR(30)  NOT NULL,
  note               VARCHAR(500) NULL,
  changed_by_user_id INT          NULL,
  created_at         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_roadside_history (request_id, id),
  CONSTRAINT fk_roadside_history_request FOREIGN KEY (request_id) REFERENCES roadside_requests (id) ON DELETE CASCADE,
  CONSTRAINT fk_roadside_history_user FOREIGN KEY (changed_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Feature: New service requests ---------------------------------------------------
-- Shops pick their services from the admin's catalogue. When what they do is
-- not in it (e.g. "Ceramic coating"), they request it with their price; an
-- admin approves it (as a new catalogue service, or as one that already
-- exists under another name) and the shop then offers it at that price, or
-- rejects it with a reason the shop sees.
--
--   pending -> approved | rejected | withdrawn (by the shop)

CREATE TABLE IF NOT EXISTS service_requests (
  id                  INT           NOT NULL AUTO_INCREMENT,
  garage_id           INT           NOT NULL,
  requested_by_user_id INT          NULL,
  name                VARCHAR(100)  NOT NULL,
  description         VARCHAR(500)  NULL,
  starting_price      DECIMAL(10,2) NOT NULL,
  estimated_minutes   INT           NULL,
  status              ENUM('pending', 'approved', 'rejected', 'withdrawn') NOT NULL DEFAULT 'pending',
  service_id          INT           NULL, -- the catalogue service it became (or was matched to)
  admin_note          VARCHAR(500)  NULL, -- why it was rejected, or a note on approval
  reviewed_by_user_id INT           NULL,
  reviewed_at         DATETIME      NULL,
  created_at          DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_service_requests_status (status, created_at),
  KEY idx_service_requests_garage (garage_id, created_at),
  CONSTRAINT fk_service_requests_garage FOREIGN KEY (garage_id) REFERENCES garages (id) ON DELETE CASCADE,
  CONSTRAINT fk_service_requests_user FOREIGN KEY (requested_by_user_id) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT fk_service_requests_service FOREIGN KEY (service_id) REFERENCES services (id) ON DELETE SET NULL,
  CONSTRAINT fk_service_requests_reviewer FOREIGN KEY (reviewed_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

