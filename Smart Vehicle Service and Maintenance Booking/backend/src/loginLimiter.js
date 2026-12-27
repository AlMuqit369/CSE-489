// Slows down password and emailed-code guessing by counting tries in memory.
// The counts reset when the server restarts; an API running on several servers
// would need a shared store (e.g. Redis) instead.
const WINDOW_MINUTES = Number(process.env.LOGIN_BLOCK_MINUTES) || 15;
const MAX_FAILURES = Number(process.env.LOGIN_MAX_FAILURES) || 5;
const MAX_PER_ADDRESS = MAX_FAILURES * 10;
const WINDOW_MS = WINDOW_MINUTES * 60000;
const DAY_MS = 24 * 60 * 60000;

const counters = new Map(); // key -> { count, resetAt }

function current(key, now) {
  const entry = counters.get(key);
  if (entry && entry.resetAt > now) return entry;
  counters.delete(key);
  return null;
}

/**
 * Counts one try against every limit ([key, max, windowMs]), unless one of
 * them is used up. Returns the seconds left until it opens again, or 0.
 */
function countTry(limits) {
  const now = Date.now();
  for (const [key, max] of limits) {
    const entry = current(key, now);
    if (entry && entry.count >= max) return Math.ceil((entry.resetAt - now) / 1000);
  }
  for (const [key, , windowMs] of limits) {
    const entry = current(key, now);
    if (entry) entry.count += 1;
    else counters.set(key, { count: 1, resetAt: now + windowMs });
  }
  return 0;
}

const accountKey = (address, account) => `login:${address}:${account}`;

/**
 * Failed sign-ins: MAX_FAILURES per account and address, and MAX_PER_ADDRESS so
 * one machine can't try many accounts. Counting per address too means a
 * stranger can't lock someone else out of their own phone.
 *
 * The try is counted before the password is checked, so many requests sent at
 * once can't all slip through. Returns { blockedSeconds } when there were too
 * many failures, or { succeeded } to call when the password was right.
 */
function startAttempt(address, account) {
  const addressKey = `login:${address}`;
  const blockedSeconds = countTry([
    [accountKey(address, account), MAX_FAILURES, WINDOW_MS],
    [addressKey, MAX_PER_ADDRESS, WINDOW_MS],
  ]);
  if (blockedSeconds) return { blockedSeconds };
  return {
    succeeded() {
      counters.delete(accountKey(address, account));
      const entry = counters.get(addressKey);
      if (entry) entry.count = Math.max(0, entry.count - 1);
    },
  };
}

/** After a password reset the owner can sign in again straight away. */
function forgetFailures(address, accounts) {
  for (const account of accounts) counters.delete(accountKey(address, account));
}

/** Emailed codes sent: few per account, so its inbox can't be flooded or its codes guessed. */
const countCodeRequest = (address, account) => countTry([
  [`code:${account}`, 3, WINDOW_MS],
  [`code-day:${account}`, 10, DAY_MS],
  [`code-from:${address}`, 20, WINDOW_MS],
]);

/** Emailed codes tried from one address (each code also has its own limit). */
const countCodeTry = (address) => countTry([[`code-try:${address}`, 30, WINDOW_MS]]);

// Forget old counts so the map can't grow for ever.
setInterval(() => {
  const now = Date.now();
  for (const key of counters.keys()) current(key, now);
}, WINDOW_MS).unref();

module.exports = { startAttempt, forgetFailures, countCodeRequest, countCodeTry };
