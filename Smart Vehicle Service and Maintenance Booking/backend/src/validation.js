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

/** What is wrong with a new password, or null. */
function newPasswordError(password) {
  if (password.length < 8) return 'Password must be at least 8 characters.';
  if (!/[A-Za-z]/.test(password) || !/\d/.test(password)) {
    return 'Password must include at least one letter and one number.';
  }
  if (password.length > 72) return 'Password must be 72 characters or fewer.';
  return null;
}

/** What is wrong with a normalised email address, or null. */
function emailError(email) {
  if (!EMAIL_RE.test(email)) return 'Enter a valid email address.';
  return email.length > 190 ? 'Email is too long.' : null;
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

  const emailProblem = emailError(email);
  if (emailProblem) errors.email = emailProblem;

  if (!phone) errors.phone = 'Enter your mobile number.';
  else if (!BD_PHONE_RE.test(phone)) errors.phone = 'Enter an 11-digit mobile number, e.g. 01712345678.';

  const passwordProblem = newPasswordError(password);
  if (passwordProblem) errors.password = passwordProblem;

  if (!SELF_REGISTER_ROLES.includes(role)) errors.role = 'Choose Customer or Garage owner.';

  return { errors, value: { fullName, email, phone, password, role } };
}

/** The new password form: { identifier, code, password }. */
function validatePasswordReset(body) {
  const errors = {};
  const identifier = String(body.identifier || '').trim();
  const code = String(body.code || '').replace(/\s/g, '');
  const password = String(body.password || '');

  if (!identifier) errors.identifier = 'Enter your email or phone number.';
  if (!/^\d{6}$/.test(code)) errors.code = 'Enter the 6-digit code from the email.';
  const passwordProblem = newPasswordError(password);
  if (passwordProblem) errors.password = passwordProblem;

  return { errors, value: { identifier, code, password } };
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
  const hasLat = body.latitude !== undefined && body.latitude !== null && body.latitude !== '';
  const hasLng = body.longitude !== undefined && body.longitude !== null && body.longitude !== '';
  const latitude = hasLat ? Number(body.latitude) : null;
  const longitude = hasLng ? Number(body.longitude) : null;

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

  if (hasLat !== hasLng) errors.location = 'Set the location on the map.';
  else if (hasLat && !(Number.isFinite(latitude) && Number.isFinite(longitude)
    && Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180)) {
    errors.location = 'That location is not valid. Pick it on the map again.';
  }

  return {
    errors,
    value: {
      latitude: hasLat ? Math.round(latitude * 1e7) / 1e7 : null,
      longitude: hasLng ? Math.round(longitude * 1e7) / 1e7 : null,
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

// --- Inspection & quotation -------------------------------------------------

const FINDING_CONDITIONS = ['good', 'attention', 'urgent'];
const QUOTE_ITEM_TYPES = ['labor', 'part', 'fee'];

const round2 = (n) => Math.round(n * 100) / 100;
const text = (v) => String(v ?? '').trim();

/** Validates an inspection report: summary, odometer and checklist findings. */
function validateInspection(body) {
  const errors = {};
  const summary = text(body.summary);
  const odometer = optionalInt(body.odometer_km);
  const list = Array.isArray(body.findings) ? body.findings : [];

  if (summary.length < 5) errors.summary = 'Describe what you found (at least 5 characters).';
  else if (summary.length > 2000) errors.summary = 'Keep the summary under 2000 characters.';
  if (odometer !== undefined && (!Number.isInteger(odometer) || odometer < 0 || odometer > 2000000)) {
    errors.odometer_km = 'Enter the odometer reading in km (0 - 2,000,000).';
  }
  if (body.findings !== undefined && !Array.isArray(body.findings)) errors.findings = 'Send a list of findings.';
  if (list.length > 40) errors.findings = 'Add at most 40 checklist items.';

  const findings = list.slice(0, 40).map((f, i) => {
    const item = {
      itemName: text(f && f.item_name),
      condition: text(f && f.condition),
      notes: text(f && f.notes) || null,
      recommendedAction: text(f && f.recommended_action) || null,
    };
    if (!item.itemName || item.itemName.length > 120) errors[`findings.${i}`] = 'Each item needs a name (max 120 characters).';
    else if (!FINDING_CONDITIONS.includes(item.condition)) errors[`findings.${i}`] = 'Choose Good, Needs attention or Urgent.';
    else if ((item.notes || '').length > 500 || (item.recommendedAction || '').length > 500) {
      errors[`findings.${i}`] = 'Keep notes under 500 characters.';
    }
    return item;
  });

  return { errors, value: { summary, odometerKm: odometer ?? null, findings } };
}

/**
 * Validates a quotation and works out its totals on the server (the app's
 * numbers are never trusted). Tax is a percentage of the subtotal.
 */
function validateQuotation(body) {
  const errors = {};
  const list = Array.isArray(body.items) ? body.items : [];
  const taxPercent = body.tax_percent === undefined || body.tax_percent === '' ? 0 : Number(body.tax_percent);
  const minutes = optionalInt(body.estimated_minutes);
  const validDays = body.valid_days === undefined || body.valid_days === '' ? 7 : Number(body.valid_days);
  const note = text(body.garage_note);

  if (!list.length) errors.items = 'Add at least one line (labour, part or fee).';
  else if (list.length > 50) errors.items = 'Add at most 50 lines.';

  const items = list.slice(0, 50).map((it, i) => {
    const type = text(it && it.item_type);
    const description = text(it && it.description);
    const quantity = Number(it && it.quantity);
    const unitPrice = Number(it && it.unit_price);
    if (!QUOTE_ITEM_TYPES.includes(type)) errors[`items.${i}`] = 'Choose Labour, Part or Fee.';
    else if (description.length < 2 || description.length > 255) errors[`items.${i}`] = 'Describe the line (2 - 255 characters).';
    else if (!Number.isFinite(quantity) || quantity <= 0 || quantity > 10000) errors[`items.${i}`] = 'Quantity must be more than 0.';
    else if (!Number.isFinite(unitPrice) || unitPrice < 0 || unitPrice > 1000000) errors[`items.${i}`] = 'Enter a price between 0 and 1,000,000.';
    const q = round2(quantity);
    const p = round2(unitPrice);
    return { type, description, quantity: q, unitPrice: p, lineTotal: round2(q * p) };
  });

  if (!Number.isFinite(taxPercent) || taxPercent < 0 || taxPercent > 100) errors.tax_percent = 'Tax must be 0 - 100%.';
  if (minutes !== undefined && (!Number.isInteger(minutes) || minutes < 5 || minutes > 43200)) {
    errors.estimated_minutes = 'Estimated time must be 5 minutes to 30 days.';
  }
  if (!Number.isInteger(validDays) || validDays < 1 || validDays > 30) errors.valid_days = 'Valid for 1 - 30 days.';
  if (note.length > 1000) errors.garage_note = 'Keep the note under 1000 characters.';

  const sum = (type) => round2(items.filter((i) => i.type === type).reduce((a, i) => a + i.lineTotal, 0));
  const laborTotal = sum('labor');
  const partsTotal = sum('part');
  const otherCharges = sum('fee');
  const subtotal = round2(laborTotal + partsTotal + otherCharges);
  const tax = round2((subtotal * (Number.isFinite(taxPercent) ? taxPercent : 0)) / 100);

  return {
    errors,
    value: {
      items,
      laborTotal,
      partsTotal,
      otherCharges,
      taxPercent: round2(taxPercent),
      taxAmount: tax,
      grandTotal: round2(subtotal + tax),
      estimatedMinutes: minutes ?? null,
      validDays,
      garageNote: note || null,
    },
  };
}

// --- Mechanics & repair tracking ---------------------------------------------

/** A garage owner adding a mechanic account: same rules as sign-up, plus a specialty. */
function validateMechanic(body) {
  const { errors, value } = validateRegistration({ ...body, role: 'customer' });
  delete errors.role;
  const specialty = String(body.specialty || '').trim().replace(/\s+/g, ' ');
  if (specialty.length > 100) errors.specialty = 'Keep the specialty under 100 characters.';
  return { errors, value: { ...value, role: 'mechanic', specialty: specialty || null } };
}

/** A progress note on a repair: message and an optional 0-100 percentage. */
function validateRepairUpdate(body) {
  const errors = {};
  const message = String(body.message || '').trim();
  const raw = body.progress_percent;
  const progress = raw === undefined || raw === null || raw === '' ? null : Number(raw);
  if (message.length < 3) errors.message = 'Describe the progress (at least 3 characters).';
  else if (message.length > 1000) errors.message = 'Keep the update under 1000 characters.';
  if (progress !== null && (!Number.isInteger(progress) || progress < 0 || progress > 100)) {
    errors.progress_percent = 'Progress must be a whole number from 0 to 100.';
  }
  return { errors, value: { message, progress } };
}

// --- Invoices & payments ------------------------------------------------------

const PAYMENT_METHODS = ['cash', 'card', 'mobile_banking'];

/**
 * The garage's final invoice: lines like a quotation, an optional discount
 * (taken off before tax), tax %, days until due and a note. Totals are worked
 * out here; the app's numbers are never trusted.
 */
function validateInvoice(body) {
  const quote = validateQuotation({ items: body.items, tax_percent: body.tax_percent, valid_days: 1 });
  const errors = {};
  for (const [k, v] of Object.entries(quote.errors)) if (k === 'items' || k.startsWith('items.') || k === 'tax_percent') errors[k] = v;
  const subtotal = round2(quote.value.items.reduce((a, i) => a + i.lineTotal, 0));
  const discount = body.discount_amount === undefined || body.discount_amount === '' || body.discount_amount === null ? 0 : Number(body.discount_amount);
  const dueDays = body.due_days === undefined || body.due_days === '' || body.due_days === null ? 0 : Number(body.due_days);
  const notes = text(body.notes);
  const warranty = body.warranty_months === undefined || body.warranty_months === '' || body.warranty_months === null
    ? 0
    : Number(body.warranty_months);

  if (!Number.isInteger(warranty) || warranty < 0 || warranty > 60) errors.warranty_months = 'Warranty is 0 - 60 months.';
  if (!Number.isFinite(discount) || discount < 0) errors.discount_amount = 'Discount must be 0 or more.';
  else if (discount > subtotal) errors.discount_amount = 'The discount cannot be more than the subtotal.';
  if (!Number.isInteger(dueDays) || dueDays < 0 || dueDays > 30) errors.due_days = 'Due within 0 - 30 days.';
  if (notes.length > 1000) errors.notes = 'Keep the note under 1000 characters.';

  const discounted = round2(subtotal - (Number.isFinite(discount) ? Math.min(Math.max(discount, 0), subtotal) : 0));
  const taxAmount = round2((discounted * quote.value.taxPercent) / 100);
  return {
    errors,
    value: {
      items: quote.value.items,
      subtotal,
      discount: round2(subtotal - discounted),
      taxPercent: quote.value.taxPercent,
      taxAmount,
      total: round2(discounted + taxAmount),
      dueDays,
      notes: notes || null,
      warrantyMonths: Number.isInteger(warranty) && warranty > 0 ? warranty : null,
    },
  };
}

/** A payment the garage received at the counter. `balance` is what is still owed. */
function validatePayment(body, balance) {
  const errors = {};
  const amount = Number(body.amount);
  const method = text(body.method);
  const reference = text(body.transaction_reference);
  const note = text(body.note);
  if (!Number.isFinite(amount) || amount <= 0) errors.amount = 'Enter the amount received.';
  else if (round2(amount) > round2(balance)) errors.amount = `That is more than the ${round2(balance)} still owed.`;
  if (!PAYMENT_METHODS.includes(method)) errors.method = 'Choose cash, card or mobile banking.';
  if (reference.length > 120) errors.transaction_reference = 'Keep the reference under 120 characters.';
  if (method === 'mobile_banking' && !reference) errors.transaction_reference = 'Enter the transaction ID from the bKash/Nagad message.';
  if (note.length > 500) errors.note = 'Keep the note under 500 characters.';
  return { errors, value: { amount: round2(amount), method, reference: reference || null, note: note || null } };
}

// --- Reviews & ratings ------------------------------------------------------

/** A customer's review: 1-5 whole stars and an optional comment. */
function validateReview(body) {
  const errors = {};
  const rating = Number(body.rating);
  const comment = String(body.comment ?? '').trim();
  if (!Number.isInteger(rating) || rating < 1 || rating > 5) errors.rating = 'Choose from 1 to 5 stars.';
  if (comment.length > 1000) errors.comment = 'Keep the review under 1000 characters.';
  return { errors, value: { rating, comment: comment || null } };
}

/** The garage's public reply to a review. */
function validateReviewReply(body) {
  const errors = {};
  const reply = String(body.reply ?? '').trim();
  if (reply.length < 2) errors.reply = 'Write a reply.';
  else if (reply.length > 1000) errors.reply = 'Keep the reply under 1000 characters.';
  return { errors, value: { reply } };
}

// --- Service history & maintenance reminders ---------------------------------

const MAX_KM = 2000000;

/** "YYYY-MM-DD" -> that day at local midnight, or null if not a real date. */
function parseDay(value) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(value || ''));
  if (!m) return null;
  const d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  return d.getMonth() === Number(m[2]) - 1 && d.getDate() === Number(m[3]) ? d : null;
}

function today() {
  const d = new Date();
  d.setHours(0, 0, 0, 0);
  return d;
}

const blank = (v) => v === undefined || v === null || v === '';

/**
 * A service the customer logs themselves (done outside the app): what, when,
 * where, the odometer, the cost, a warranty end date and notes.
 */
function validateHistoryEntry(body) {
  const errors = {};
  const title = text(body.title).replace(/\s+/g, ' ');
  const notes = text(body.notes);
  const garageName = text(body.garage_name).replace(/\s+/g, ' ');
  const day = parseDay(body.service_date);
  const warranty = blank(body.warranty_until) ? null : parseDay(body.warranty_until);
  const odometer = blank(body.odometer_km) ? null : Number(body.odometer_km);
  const cost = blank(body.cost) ? null : Number(body.cost);

  if (title.length < 2) errors.title = 'Say what was done, e.g. Oil change.';
  else if (title.length > 150) errors.title = 'Keep it under 150 characters.';
  if (!day) errors.service_date = 'Choose the date of the service.';
  else if (day > today()) errors.service_date = 'The service date cannot be in the future.';
  else if (day.getFullYear() < 1950) errors.service_date = 'Choose a date after 1950.';
  if (odometer !== null && (!Number.isInteger(odometer) || odometer < 0 || odometer > MAX_KM)) {
    errors.odometer_km = 'Enter the odometer in km (0 - 2,000,000).';
  }
  if (cost !== null && (!Number.isFinite(cost) || cost < 0 || cost > 10000000)) errors.cost = 'Enter the cost in BDT.';
  if (garageName.length > 150) errors.garage_name = 'Keep the garage name under 150 characters.';
  if (!blank(body.warranty_until) && !warranty) errors.warranty_until = 'Choose a valid date.';
  else if (warranty && day && warranty < day) errors.warranty_until = 'The warranty ends after the service date.';
  if (notes.length > 1000) errors.notes = 'Keep the notes under 1000 characters.';

  return {
    errors,
    value: {
      title,
      notes: notes || null,
      garageName: garageName || null,
      serviceDate: body.service_date,
      odometerKm: odometer,
      cost: cost === null ? null : round2(cost),
      warrantyUntil: warranty ? body.warranty_until : null,
    },
  };
}

/**
 * A maintenance reminder: due on a date, at a mileage, or both (whichever
 * comes first). [mileageKm] is the vehicle's current reading, if known.
 * Repeating reminders schedule the next one when marked done.
 */
function validateReminder(body, mileageKm) {
  const errors = {};
  const title = text(body.title).replace(/\s+/g, ' ');
  const notes = text(body.notes);
  const day = blank(body.due_date) ? null : parseDay(body.due_date);
  const dueKm = blank(body.due_odometer_km) ? null : Number(body.due_odometer_km);
  const repeatMonths = blank(body.repeat_months) ? null : Number(body.repeat_months);
  const repeatKm = blank(body.repeat_km) ? null : Number(body.repeat_km);
  const latest = today();
  latest.setFullYear(latest.getFullYear() + 10);

  if (title.length < 2) errors.title = 'Say what is due, e.g. Oil change.';
  else if (title.length > 120) errors.title = 'Keep it under 120 characters.';
  if (!blank(body.due_date) && !day) errors.due_date = 'Choose a valid date.';
  else if (day && day < today()) errors.due_date = 'Choose today or a later date.';
  else if (day && day > latest) errors.due_date = 'Choose a date within 10 years.';
  if (dueKm !== null && (!Number.isInteger(dueKm) || dueKm < 0 || dueKm > MAX_KM)) {
    errors.due_odometer_km = 'Enter the mileage in km (0 - 2,000,000).';
  } else if (dueKm !== null && mileageKm != null && dueKm <= mileageKm) {
    errors.due_odometer_km = `The vehicle is already at ${mileageKm.toLocaleString('en-US')} km.`;
  }
  if (blank(body.due_date) && dueKm === null && !errors.due_odometer_km) {
    errors.due_date = 'Set a date, a mileage, or both.';
  }
  if (repeatMonths !== null && (!Number.isInteger(repeatMonths) || repeatMonths < 1 || repeatMonths > 60)) {
    errors.repeat_months = 'Repeat every 1 - 60 months.';
  } else if (repeatMonths !== null && !day && !errors.due_date) {
    errors.repeat_months = 'Set a due date to repeat by months.';
  }
  if (repeatKm !== null && (!Number.isInteger(repeatKm) || repeatKm < 100 || repeatKm > 100000)) {
    errors.repeat_km = 'Repeat every 100 - 100,000 km.';
  } else if (repeatKm !== null && dueKm === null && !errors.due_odometer_km) {
    errors.repeat_km = 'Set a due mileage to repeat by km.';
  }
  if (notes.length > 500) errors.notes = 'Keep the notes under 500 characters.';

  return {
    errors,
    value: {
      title,
      notes: notes || null,
      dueDate: day ? body.due_date : null,
      dueOdometerKm: dueKm,
      repeatMonths,
      repeatKm,
    },
  };
}

// --- Inventory -------------------------------------------------------------------

const MAX_STOCK = 100000;

/** A positive or zero amount with at most 2 decimals (e.g. 4.5 litres), or NaN. */
function stockAmount(value) {
  if (blank(value)) return null;
  const n = Number(value);
  return Number.isFinite(n) && Math.abs(n * 100 - Math.round(n * 100)) < 1e-6 ? round2(n) : NaN;
}

function money(value) {
  if (blank(value)) return null;
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 && n <= 10000000 ? round2(n) : NaN;
}

/**
 * A part in the garage's stock list. [creating] also reads opening_quantity,
 * the stock already on the shelf.
 */
// Shop categories for listed parts (the app shows a label for each).
const PRODUCT_CATEGORIES = [
  'spare_parts', 'oils_fluids', 'tyres_wheels', 'batteries', 'electrical', 'accessories', 'car_care', 'other',
];

function validatePart(body, { creating = false, wasListed = false } = {}) {
  const errors = {};
  const name = text(body.name).replace(/\s+/g, ' ');
  const sku = text(body.sku).replace(/\s+/g, '').toUpperCase();
  const unit = (text(body.unit) || 'piece').toLowerCase();
  const minimum = stockAmount(body.minimum_quantity);
  const unitCost = money(body.unit_cost);
  const sellingPrice = money(body.selling_price);
  const supplierName = text(body.supplier_name).replace(/\s+/g, ' ');
  const supplierPhone = normalisePhone(body.supplier_phone);
  const opening = creating ? stockAmount(body.opening_quantity) : null;
  const salePrice = money(body.sale_price);
  const category = text(body.category);
  const description = text(body.description);
  const listed = body.is_listed === undefined ? wasListed : body.is_listed;

  if (name.length < 2) errors.name = 'Enter the part name, e.g. Front brake pads.';
  else if (name.length > 160) errors.name = 'Keep the name under 160 characters.';
  if (sku.length > 60) errors.sku = 'Keep the code under 60 characters.';
  else if (sku && !/^[A-Z0-9._/-]+$/.test(sku)) errors.sku = 'Use letters, numbers and - . / _ only.';
  if (unit.length > 20) errors.unit = 'Keep the unit short, e.g. piece or litre.';
  if (Number.isNaN(minimum) || (minimum !== null && (minimum < 0 || minimum > MAX_STOCK))) {
    errors.minimum_quantity = 'Enter 0 - 100,000 (up to 2 decimals).';
  }
  if (Number.isNaN(unitCost)) errors.unit_cost = 'Enter the cost in BDT.';
  if (Number.isNaN(sellingPrice)) errors.selling_price = 'Enter the price in BDT.';
  if (supplierName.length > 150) errors.supplier_name = 'Keep it under 150 characters.';
  if (supplierPhone && !BD_PHONE_RE.test(supplierPhone)) errors.supplier_phone = 'Enter an 11-digit mobile number.';
  if (Number.isNaN(opening) || (opening !== null && (opening < 0 || opening > MAX_STOCK))) {
    errors.opening_quantity = 'Enter 0 - 100,000 (up to 2 decimals).';
  }
  if (body.is_active !== undefined && typeof body.is_active !== 'boolean') errors.is_active = 'Must be true or false.';
  if (body.is_listed !== undefined && typeof body.is_listed !== 'boolean') errors.is_listed = 'Must be true or false.';
  else if (listed && !errors.selling_price && !(sellingPrice > 0)) {
    errors.selling_price = 'Set a price to show this part in the shop.';
  }
  if (Number.isNaN(salePrice)) errors.sale_price = 'Enter the sale price in BDT.';
  else if (salePrice !== null && !errors.selling_price) {
    if (sellingPrice === null) errors.sale_price = 'Set the normal price first.';
    else if (salePrice <= 0 || salePrice >= sellingPrice) errors.sale_price = 'The sale price must be below the normal price.';
  }
  if (category && !PRODUCT_CATEGORIES.includes(category)) errors.category = 'Choose a category.';
  if (description.length > 2000) errors.description = 'Keep the description under 2,000 characters.';

  return {
    errors,
    value: {
      name,
      sku: sku || null,
      unit,
      minimumQuantity: minimum ?? 0,
      unitCost,
      sellingPrice,
      supplierName: supplierName || null,
      supplierPhone: supplierPhone || null,
      openingQuantity: opening ?? 0,
      isActive: body.is_active,
      isListed: Boolean(listed),
      salePrice,
      category: category || null,
      description: description || null,
    },
  };
}

const MOVEMENT_TYPES = ['stock_in', 'stock_out', 'adjustment'];

/**
 * A stock movement: stock_in / stock_out { quantity }, or adjustment
 * { counted_quantity } (what was found on the shelf; a reason is required).
 * Returns the signed change once [onHand] is known: see stockChange.
 */
function validateMovement(body) {
  const errors = {};
  const type = text(body.type);
  const note = text(body.note);
  const supplier = text(body.supplier_name).replace(/\s+/g, ' ');
  const unitCost = money(body.unit_cost);
  let quantity = null;
  let counted = null;

  if (!MOVEMENT_TYPES.includes(type)) errors.type = 'Choose stock in, stock out or adjustment.';
  if (type === 'adjustment') {
    counted = stockAmount(body.counted_quantity);
    if (counted === null || Number.isNaN(counted) || counted < 0 || counted > MAX_STOCK) {
      errors.counted_quantity = 'Enter the quantity you counted.';
    }
    if (!note) errors.note = 'Say why the count changed, e.g. damaged or recount.';
  } else if (type) {
    quantity = stockAmount(body.quantity);
    if (quantity === null || Number.isNaN(quantity) || quantity <= 0 || quantity > MAX_STOCK) {
      errors.quantity = 'Enter a quantity above 0 (up to 2 decimals).';
    }
  }
  if (Number.isNaN(unitCost)) errors.unit_cost = 'Enter the cost in BDT.';
  if (supplier.length > 150) errors.supplier_name = 'Keep it under 150 characters.';
  if (note.length > 255) errors.note = 'Keep the note under 255 characters.';

  return {
    errors,
    value: {
      type,
      quantity,
      countedQuantity: counted,
      unitCost: type === 'stock_in' ? unitCost : null,
      supplierName: type === 'stock_in' ? supplier || null : null,
      note: note || null,
    },
  };
}

/** Parts used on a job, or returned from it: { part_id, quantity, note }. */
function validatePartUsage(body) {
  const errors = {};
  const partId = Number(body.part_id);
  const quantity = stockAmount(body.quantity);
  const note = text(body.note);
  if (!Number.isInteger(partId) || partId <= 0) errors.part_id = 'Choose a part.';
  if (quantity === null || Number.isNaN(quantity) || quantity <= 0 || quantity > MAX_STOCK) {
    errors.quantity = 'Enter a quantity above 0 (up to 2 decimals).';
  }
  if (note.length > 255) errors.note = 'Keep the note under 255 characters.';
  return { errors, value: { partId, quantity, note: note || null } };
}

module.exports = {
  optionalInt,
  PRODUCT_CATEGORIES,
  validateMovement,
  validatePart,
  validatePartUsage,
  validateHistoryEntry,
  validateReminder,
  validateReview,
  validateReviewReply,
  validateInvoice,
  validatePayment,
  PAYMENT_METHODS,
  validateMechanic,
  validateRepairUpdate,
  validateInspection,
  validateQuotation,
  FINDING_CONDITIONS,
  validateRegistration,
  validateLogin,
  validatePasswordReset,
  emailError,
  validateVehicle,
  validateGarage,
  validateGarageServices,
  validateService,
  normaliseEmail,
  normalisePhone,
  SELF_REGISTER_ROLES,
  VEHICLE_TYPES,
};
