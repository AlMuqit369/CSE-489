// Slows down password guessing. Failed sign-ins are counted in memory:
//   - per account and address: MAX_FAILURES, then that account is blocked there
//   - per address: MAX_PER_ADDRESS, so one machine can't try many accounts
// Counting per address too means a stranger can't lock someone else out of
// their own phone. The counts reset when the server restarts; an API running
// on several servers would need a shared store (e.g. Redis) instead.
const WINDOW_MINUTES = Number(process.env.LOGIN_BLOCK_MINUTES) || 15;
const MAX_FAILURES = Number(process.env.LOGIN_MAX_FAILURES) || 5;
const MAX_PER_ADDRESS = MAX_FAILURES * 10;
const WINDOW_MS = WINDOW_MINUTES * 60000;

const counters = new Map(); // key -> { count, resetAt }

function current(key, now) {
  const entry = counters.get(key);
  if (entry && entry.resetAt > now) return entry;
  counters.delete(key);
  return null;
}

/**
 * Counts an attempt before the password is checked, so many requests sent at
 * once can't all slip through. Returns { blockedSeconds } when there were too
 * many failures, or { succeeded } to call when the password was right.
 */
function startAttempt(address, account) {
  const now = Date.now();
  const limits = [
    [`account:${address}:${account}`, MAX_FAILURES],
    [`address:${address}`, MAX_PER_ADDRESS],
  ];
  for (const [key, max] of limits) {
    const entry = current(key, now);
    if (entry && entry.count >= max) return { blockedSeconds: Math.ceil((entry.resetAt - now) / 1000) };
  }
  for (const [key] of limits) {
    const entry = current(key, now);
    if (entry) entry.count += 1;
    else counters.set(key, { count: 1, resetAt: now + WINDOW_MS });
  }
  return {
    succeeded() {
      counters.delete(limits[0][0]);
      const entry = counters.get(limits[1][0]);
      if (entry) entry.count = Math.max(0, entry.count - 1);
    },
  };
}

// Forget old counts so the map can't grow for ever.
setInterval(() => {
  const now = Date.now();
  for (const key of counters.keys()) current(key, now);
}, WINDOW_MS).unref();

module.exports = { startAttempt };
