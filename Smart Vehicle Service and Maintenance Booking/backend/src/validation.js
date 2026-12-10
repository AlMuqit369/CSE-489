// Input rules shared by the auth routes. The Flutter app applies the same
// rules (lib/utils/validators.dart) so users see errors before submitting.

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
// Bangladeshi mobile numbers after normalisePhone(): 01XXXXXXXXX (11 digits).
const BD_PHONE_RE = /^01[3-9]\d{8}$/;

// Roles a person may choose when signing up. Mechanics are added by a garage
// owner and admins are created directly in the database.
const SELF_REGISTER_ROLES = ['customer', 'garage_owner'];

function normaliseEmail(value) {
  return String(value || '').trim().toLowerCase();
}

/**
 * Returns the phone number in local 01XXXXXXXXX form, or '' if empty.
 * "+880 1712-345678" and "8801712345678" both become "01712345678".
 */
function normalisePhone(value) {
  const digits = String(value || '').replace(/[\s-]/g, '');
  if (!digits) return '';
  return digits.replace(/^\+?880(?=1)/, '0');
}

function validateRegistration(body) {
  const errors = {};
  const fullName = String(body.full_name || '').trim();
  const email = normaliseEmail(body.email);
  const phone = normalisePhone(body.phone);
  const password = String(body.password || '');
  const role = body.role || 'customer';

  if (fullName.length < 2) errors.full_name = 'Enter your full name.';
  else if (fullName.length > 120) errors.full_name = 'Name must be 120 characters or fewer.';

  if (!EMAIL_RE.test(email)) errors.email = 'Enter a valid email address.';
  else if (email.length > 190) errors.email = 'Email is too long.';

  if (!phone) errors.phone = 'Enter your mobile number.';
  else if (!BD_PHONE_RE.test(phone)) errors.phone = 'Enter an 11-digit mobile number, e.g. 01712345678.';

  if (password.length < 8) errors.password = 'Password must be at least 8 characters.';
  else if (!/[A-Za-z]/.test(password) || !/\d/.test(password)) {
    errors.password = 'Password must include at least one letter and one number.';
  } else if (password.length > 72) {
    errors.password = 'Password must be 72 characters or fewer.';
  }

  if (!SELF_REGISTER_ROLES.includes(role)) errors.role = 'Choose Customer or Garage owner.';

  return { errors, value: { fullName, email, phone, password, role } };
}

function validateLogin(body) {
  const errors = {};
  const identifier = String(body.identifier || '').trim();
  const password = String(body.password || '');

  if (!identifier) errors.identifier = 'Enter your email or phone number.';
  if (!password) errors.password = 'Enter your password.';

  return { errors, value: { identifier, password } };
}

// --- Vehicles ---------------------------------------------------------------

const VEHICLE_TYPES = ['sedan', 'suv', 'hatchback', 'motorcycle', 'pickup', 'van', 'truck', 'other'];

/** "dhaka metro ga  11-2345" -> "DHAKA METRO GA 11-2345" */
function normaliseRegistration(value) {
  return String(value || '').trim().replace(/\s+/g, ' ').toUpperCase();
}

/** Parses an optional whole number. Returns undefined if blank, NaN if invalid. */
function optionalInt(value) {
  if (value === undefined || value === null || String(value).trim() === '') return undefined;
  const n = Number(value);
  return Number.isInteger(n) ? n : NaN;
}

function validateVehicle(body) {
  const errors = {};
  const registrationNumber = normaliseRegistration(body.registration_number);
  const make = String(body.make || '').trim();
  const model = String(body.model || '').trim();
  const vehicleType = String(body.vehicle_type || '');
  const modelYear = optionalInt(body.model_year);
  const mileageKm = optionalInt(body.mileage_km);
  const maxYear = new Date().getFullYear() + 1;

  if (registrationNumber.length < 3) errors.registration_number = 'Enter the registration number.';
  else if (registrationNumber.length > 30) errors.registration_number = 'Registration number is too long.';

  if (!make) errors.make = 'Enter the make, e.g. Toyota.';
  else if (make.length > 80) errors.make = 'Make is too long.';

  if (!model) errors.model = 'Enter the model, e.g. Corolla.';
  else if (model.length > 100) errors.model = 'Model is too long.';

  if (!VEHICLE_TYPES.includes(vehicleType)) errors.vehicle_type = 'Choose a vehicle type.';

  if (modelYear !== undefined && (!Number.isInteger(modelYear) || modelYear < 1950 || modelYear > maxYear)) {
    errors.model_year = `Enter a year between 1950 and ${maxYear}.`;
  }
  if (mileageKm !== undefined && (!Number.isInteger(mileageKm) || mileageKm < 0 || mileageKm > 2000000)) {
    errors.mileage_km = 'Enter mileage in km (0 - 2,000,000).';
  }

  return {
    errors,
    value: {
      registrationNumber,
      make,
      model,
      vehicleType,
      modelYear: modelYear ?? null,
      mileageKm: mileageKm ?? null,
    },
  };
}

// --- Garages ----------------------------------------------------------------

const TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;

function validateGarage(body) {
  const errors = {};
  const name = String(body.name || '').trim();
  const description = String(body.description || '').trim();
  const businessPhone = normalisePhone(body.business_phone);
  const email = normaliseEmail(body.email);
  const whatsapp = normalisePhone(body.whatsapp_number);
  const address = String(body.address || '').trim();
  const area = String(body.area || '').trim();
  const opensAt = String(body.opens_at || '').trim();
  const closesAt = String(body.closes_at || '').trim();

  if (name.length < 2) errors.name = 'Enter the garage name.';
  else if (name.length > 160) errors.name = 'Name is too long.';

  if (description.length > 2000) errors.description = 'Description must be 2000 characters or fewer.';

  if (!businessPhone) errors.business_phone = 'Enter the business phone number.';
  else if (!BD_PHONE_RE.test(businessPhone)) errors.business_phone = 'Enter an 11-digit mobile number, e.g. 01712345678.';

  if (email && !EMAIL_RE.test(email)) errors.email = 'Enter a valid email address.';
  if (whatsapp && !BD_PHONE_RE.test(whatsapp)) errors.whatsapp_number = 'Enter an 11-digit mobile number.';

  if (address.length < 5) errors.address = 'Enter the full address.';
  else if (address.length > 255) errors.address = 'Address is too long.';

  if (area.length > 100) errors.area = 'Area is too long.';

  if (opensAt && !TIME_RE.test(opensAt)) errors.opens_at = 'Use HH:MM (24-hour).';
  if (closesAt && !TIME_RE.test(closesAt)) errors.closes_at = 'Use HH:MM (24-hour).';
  if (!!opensAt !== !!closesAt) errors.closes_at = 'Set both opening and closing time.';
  else if (opensAt && closesAt && TIME_RE.test(opensAt) && TIME_RE.test(closesAt) && closesAt <= opensAt) {
    errors.closes_at = 'Closing time must be after opening time.';
  }

  return {
    errors,
    value: {
      name,
      description: description || null,
      businessPhone,
      email: email || null,
      whatsapp: whatsapp || null,
      address,
      area: area || null,
      openingHours: opensAt ? { opens_at: opensAt, closes_at: closesAt } : null,
    },
  };
}

/** Validates the list of services a garage offers. */
function validateGarageServices(body, activeServiceIds) {
  const list = Array.isArray(body.services) ? body.services : null;
  if (!list) return { errors: { services: 'Send a list of services.' }, value: [] };

  const errors = {};
  const seen = new Set();
  const value = [];

  list.forEach((item, i) => {
    const serviceId = Number(item && item.service_id);
    const price = Number(item && item.starting_price);
    const minutes = optionalInt(item && item.estimated_minutes);

    if (!activeServiceIds.has(serviceId)) errors[`services.${i}`] = 'Unknown service.';
    else if (seen.has(serviceId)) errors[`services.${i}`] = 'Service listed twice.';
    else if (!Number.isFinite(price) || price < 0 || price > 1000000) errors[`services.${i}`] = 'Enter a price between 0 and 1,000,000.';
    else if (minutes !== undefined && (!Number.isInteger(minutes) || minutes < 5 || minutes > 1440)) {
      errors[`services.${i}`] = 'Duration must be 5 - 1440 minutes.';
    }

    seen.add(serviceId);
    value.push({
      serviceId,
      startingPrice: Math.round(price * 100) / 100,
      estimatedMinutes: minutes ?? null,
      isAvailable: item && item.is_available === false ? 0 : 1,
    });
  });

  return { errors, value };
}

/** Validates a service catalogue entry created or edited by an admin. */
function validateService(body) {
  const errors = {};
  const name = String(body.name || '').trim().replace(/\s+/g, ' ');
  const description = String(body.description || '').trim();

  if (name.length < 2) errors.name = 'Enter the service name.';
  else if (name.length > 100) errors.name = 'Name must be 100 characters or fewer.';
  if (description.length > 500) errors.description = 'Keep the description under 500 characters.';

  return {
    errors,
    value: {
      name,
      description: description || null,
      isActive: body.is_active === undefined ? undefined : Boolean(body.is_active),
    },
  };
}

module.exports = {
  validateRegistration,
  validateLogin,
  validateVehicle,
  validateGarage,
  validateGarageServices,
  validateService,
  normaliseEmail,
  normalisePhone,
  SELF_REGISTER_ROLES,
  VEHICLE_TYPES,
};
