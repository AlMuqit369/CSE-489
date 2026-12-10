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
  is_active     BOOLEAN      NOT NULL DEFAULT TRUE,
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_users_email (email),
  UNIQUE KEY uq_users_phone (phone)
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
  average_rating  DECIMAL(3,2)  NOT NULL DEFAULT 0,
  created_at      DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at      DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_garages_owner (owner_user_id), -- MVP: one garage per owner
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
