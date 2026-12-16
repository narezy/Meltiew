const DAY_MS = 86_400_000;

export const PLUS_PLANS = Object.freeze([
  Object.freeze({ id: 'month', price_minor: 10_000, currency: 'RUB', months: 1 }),
  Object.freeze({ id: 'year', price_minor: 70_000, currency: 'RUB', months: 12 }),
]);

export function plusPlan(id) {
  return PLUS_PLANS.find((plan) => plan.id === id);
}

export function addUtcMonths(now, months) {
  const date = new Date(now);
  const day = date.getUTCDate();
  date.setUTCDate(1);
  date.setUTCMonth(date.getUTCMonth() + months);
  const last = new Date(date);
  last.setUTCMonth(last.getUTCMonth() + 1, 0);
  date.setUTCDate(Math.min(day, last.getUTCDate()));
  return date.getTime();
}

export function migrateMembership(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS plus_grants (
      payment_id TEXT PRIMARY KEY NOT NULL REFERENCES payments(id) ON DELETE CASCADE,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      plan TEXT NOT NULL CHECK (plan IN ('month', 'year')),
      granted_at INTEGER NOT NULL,
      starts_at INTEGER NOT NULL,
      expires_at INTEGER NOT NULL CHECK (expires_at > starts_at),
      revoked_at INTEGER
    );
    CREATE INDEX IF NOT EXISTS plus_grants_user_expiry
      ON plus_grants(user_id, expires_at) WHERE revoked_at IS NULL;
    CREATE TABLE IF NOT EXISTS daily_pieces (
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      day TEXT NOT NULL,
      granted INTEGER NOT NULL CHECK (granted BETWEEN 0 AND 12),
      PRIMARY KEY (user_id, day)
    );
  `);
}

export function createMembership({ db, tx, change, wallet, checkoutEnabled }) {
  const q = {
    expiry: db.prepare(`
      SELECT CASE WHEN MIN(starts_at) <= ? THEN MAX(expires_at) ELSE 0 END AS expiry
      FROM plus_grants WHERE user_id = ? AND revoked_at IS NULL AND expires_at > ?
    `),
    tail: db.prepare('SELECT MAX(expires_at) AS expiry FROM plus_grants WHERE user_id = ? AND revoked_at IS NULL'),
    grant: db.prepare(`
      INSERT INTO plus_grants (payment_id, user_id, plan, granted_at, starts_at, expires_at)
      VALUES (?, ?, ?, ?, ?, ?)
    `),
    paymentGrant: db.prepare('SELECT user_id FROM plus_grants WHERE payment_id = ? AND revoked_at IS NULL'),
    revoke: db.prepare('UPDATE plus_grants SET revoked_at = ? WHERE payment_id = ? AND revoked_at IS NULL'),
    current: db.prepare(`
      SELECT MAX(expires_at) AS expiry FROM plus_grants
      WHERE user_id = ? AND revoked_at IS NULL AND starts_at <= ? AND expires_at > ?
    `),
    queued: db.prepare(`
      SELECT payment_id, plan, granted_at FROM plus_grants
      WHERE user_id = ? AND revoked_at IS NULL AND starts_at >= ?
      ORDER BY starts_at, granted_at, payment_id
    `),
    reschedule: db.prepare('UPDATE plus_grants SET starts_at = ?, expires_at = ? WHERE payment_id = ?'),
    daily: db.prepare('SELECT granted FROM daily_pieces WHERE user_id = ? AND day = ?'),
    dailySet: db.prepare(`
      INSERT INTO daily_pieces (user_id, day, granted) VALUES (?, ?, ?)
      ON CONFLICT (user_id, day) DO UPDATE SET granted = excluded.granted
    `),
  };
  const plans = PLUS_PLANS.map(({ id, price_minor, currency }) => ({ id, price_minor, currency }));

  function plusExpiry(userId, now = Date.now()) {
    return q.expiry.get(now, userId, now).expiry || 0;
  }

  function isPlus(userId, now = Date.now()) {
    return plusExpiry(userId, now) > 0;
  }

  function grant(userId, paymentId, plan, now) {
    const starts = Math.max(now, q.tail.get(userId).expiry || 0);
    q.grant.run(paymentId, userId, plan.id, now, starts, addUtcMonths(starts, plan.months));
  }

  function revoke(paymentId, now) {
    const grant = q.paymentGrant.get(paymentId);
    if (!grant) return;
    q.revoke.run(now, paymentId);
    let at = Math.max(now, q.current.get(grant.user_id, now, now).expiry || 0);
    for (const queued of q.queued.all(grant.user_id, now + 1)) {
      const starts = Math.max(at, queued.granted_at);
      at = addUtcMonths(starts, plusPlan(queued.plan).months);
      q.reschedule.run(starts, at, queued.payment_id);
    }
  }

  function dailyStatus(userId, now, active) {
    const day = new Date(now).toISOString().slice(0, 10);
    return {
      day, granted: q.daily.get(userId, day)?.granted || 0,
      limit: active ? 12 : 2,
      next_at: (Math.floor(now / DAY_MS) + 1) * DAY_MS,
    };
  }

  function claimDailyPieces(userId, now = Date.now()) {
    return tx(() => {
      const daily = dailyStatus(userId, now, isPlus(userId, now));
      const delta = Math.max(0, daily.limit - daily.granted);
      if (delta > 0) {
        change(userId, 'pieces', delta, 'daily_pieces', daily.day);
        daily.granted += delta;
        q.dailySet.run(userId, daily.day, daily.granted);
      }
      return { ...daily, delta };
    });
  }

  function plusStatus(userId, now = Date.now()) {
    const expiry = plusExpiry(userId, now);
    const active = expiry > 0;
    return {
      active, expires_at: expiry || null, renewal: 'manual', checkout_enabled: checkoutEnabled(),
      plans, daily: dailyStatus(userId, now, active), wallet: wallet(userId),
    };
  }

  return { plusStatus, isPlus, plusExpiry, claimDailyPieces, grant, revoke };
}
