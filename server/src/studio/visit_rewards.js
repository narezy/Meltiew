const DAY_MS = 86_400_000;
const DEDUPE_DAYS = 2;
const HISTORY_LIMIT = 20;
const MAX_COUNT = Number.MAX_SAFE_INTEGER;
const REASON = 'visit_reward';

export function migrateVisitRewards(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS place_visit_reward_days (
      place_id TEXT PRIMARY KEY NOT NULL REFERENCES places(id) ON DELETE CASCADE,
      newest_day INTEGER NOT NULL CHECK (newest_day >= 0)
    ) STRICT, WITHOUT ROWID;
    CREATE TABLE IF NOT EXISTS place_visit_reward_visitors (
      place_id TEXT NOT NULL REFERENCES place_visit_reward_days(place_id) ON DELETE CASCADE,
      day INTEGER NOT NULL CHECK (day >= 0),
      user_id INTEGER NOT NULL,
      PRIMARY KEY (place_id, day, user_id)
    ) STRICT, WITHOUT ROWID;
    CREATE TABLE IF NOT EXISTS place_visit_reward_balances (
      place_id TEXT NOT NULL REFERENCES places(id) ON DELETE CASCADE,
      destination TEXT NOT NULL CHECK (destination IN ('wallet', 'community_bank')),
      beneficiary_id INTEGER NOT NULL CHECK (beneficiary_id > 0),
      unique_visits INTEGER NOT NULL CHECK (unique_visits BETWEEN 0 AND ${MAX_COUNT}),
      claimed_visits INTEGER NOT NULL DEFAULT 0
        CHECK (claimed_visits BETWEEN 0 AND unique_visits AND claimed_visits % 2 = 0),
      PRIMARY KEY (place_id, destination, beneficiary_id)
    ) STRICT, WITHOUT ROWID;
    CREATE TABLE IF NOT EXISTS place_visit_reward_claims (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      place_id TEXT NOT NULL REFERENCES places(id) ON DELETE CASCADE,
      destination TEXT NOT NULL CHECK (destination IN ('wallet', 'community_bank')),
      beneficiary_id INTEGER NOT NULL CHECK (beneficiary_id > 0),
      actor_id INTEGER NOT NULL,
      pieces INTEGER NOT NULL CHECK (pieces BETWEEN 1 AND ${Math.floor(MAX_COUNT / 2)}),
      claimed_at INTEGER NOT NULL
    ) STRICT;
    CREATE INDEX IF NOT EXISTS place_visit_reward_claims_recent
      ON place_visit_reward_claims(place_id, destination, beneficiary_id, id DESC);
  `);
}

export function createVisitRewards(db) {
  const q = {
    place: db.prepare("SELECT id, parent_id, owner_id, community_id FROM places WHERE id = ? AND kind = 'studio' AND deleted = 0 AND owner_id > 0"),
    user: db.prepare('SELECT banned FROM users WHERE id = ?'),
    community: db.prepare('SELECT id, owner_id, bank FROM communities WHERE id = ? AND deleted = 0'),
    newestDay: db.prepare('SELECT newest_day FROM place_visit_reward_days WHERE place_id = ?'),
    advanceDay: db.prepare(`INSERT INTO place_visit_reward_days (place_id, newest_day) VALUES (?, ?)
      ON CONFLICT(place_id) DO UPDATE SET newest_day = excluded.newest_day`),
    pruneVisitors: db.prepare('DELETE FROM place_visit_reward_visitors WHERE place_id = ? AND day < ?'),
    seeVisitor: db.prepare(`INSERT INTO place_visit_reward_visitors (place_id, day, user_id) VALUES (?, ?, ?)
      ON CONFLICT(place_id, day, user_id) DO NOTHING`),
    balance: db.prepare(`SELECT unique_visits, claimed_visits FROM place_visit_reward_balances
      WHERE place_id = ? AND destination = ? AND beneficiary_id = ?`),
    addVisit: db.prepare(`INSERT INTO place_visit_reward_balances (place_id, destination, beneficiary_id, unique_visits)
      VALUES (?, ?, ?, 1)
      ON CONFLICT(place_id, destination, beneficiary_id) DO UPDATE SET unique_visits = unique_visits + 1`),
    claim: db.prepare(`UPDATE place_visit_reward_balances SET claimed_visits = claimed_visits + ?
      WHERE place_id = ? AND destination = ? AND beneficiary_id = ? AND claimed_visits = ?`),
    creditBank: db.prepare('UPDATE communities SET bank = bank + ? WHERE id = ? AND deleted = 0 AND bank BETWEEN 0 AND ?'),
    bankLog: db.prepare('INSERT INTO community_bank_log (community_id, delta, reason, ref, user_id, created_at) VALUES (?, ?, ?, ?, ?, ?)'),
    claimLog: db.prepare(`INSERT INTO place_visit_reward_claims (place_id, destination, beneficiary_id, actor_id, pieces, claimed_at)
      VALUES (?, ?, ?, ?, ?, ?)`),
    history: db.prepare(`SELECT id, pieces, pieces * 2 AS visits, claimed_at FROM place_visit_reward_claims
      WHERE place_id = ? AND destination = ? AND beneficiary_id = ? ORDER BY id DESC LIMIT ${HISTORY_LIMIT}`),
  };

  function transaction(write, fn) {
    db.exec(write ? 'BEGIN IMMEDIATE' : 'BEGIN');
    try {
      const result = fn();
      db.exec('COMMIT');
      return result;
    } catch (error) {
      try {
        db.exec('ROLLBACK');
      } catch {}
      throw error;
    }
  }

  function target(placeId) {
    if (typeof placeId !== 'string') return null;
    const requested = q.place.get(placeId);
    if (!requested) return null;
    const place = requested.parent_id ? q.place.get(requested.parent_id) : requested;
    if (!place || place.parent_id) return null;
    if (place.community_id != null) {
      const community = q.community.get(place.community_id);
      if (!community) return null;
      return { place, community, destination: 'community_bank', key: [place.id, 'community_bank', community.id] };
    }
    if (!q.user.get(place.owner_id)) return null;
    return { place, community: null, destination: 'wallet', key: [place.id, 'wallet', place.owner_id] };
  }

  function authorized(placeId, actorId, { communities, HttpError }) {
    const reward = target(placeId);
    if (!reward) throw new HttpError(404, 'no_place');
    const { place, community } = reward;
    const allowed = community
      ? community.owner_id === actorId || communities.membership(community.id, actorId)?.perms.has('bank')
      : place.owner_id === actorId;
    if (!allowed) throw new HttpError(403, 'forbidden');
    return reward;
  }

  function view(reward, actorId, economy, payout = 0) {
    const { place, community, destination, key } = reward;
    const { unique_visits = 0, claimed_visits = 0 } = q.balance.get(...key) || {};
    const unclaimed = unique_visits - claimed_visits;
    return {
      place_id: place.id,
      unique_visits,
      claimed_visits,
      available_pieces: Math.floor(unclaimed / 2),
      carry_visits: unclaimed % 2,
      destination,
      community_id: community?.id ?? null,
      history: q.history.all(...key),
      payout,
      wallet: economy.wallet(actorId),
      ...(community ? { bank: q.community.get(community.id).bank } : {}),
    };
  }

  return {
    record(placeId, userId, now = Date.now()) {
      const at = now instanceof Date ? now.getTime() : now;
      if (!Number.isSafeInteger(userId) || userId < 1 || !Number.isSafeInteger(at) || at < 0) return false;
      const day = Math.floor(at / DAY_MS);
      return transaction(true, () => {
        const reward = target(placeId);
        if (!reward || q.user.get(userId)?.banned !== 0) return false;
        const id = reward.place.id;
        const newest = q.newestDay.get(id)?.newest_day;
        if (newest != null && day < newest - (DEDUPE_DAYS - 1)) return false;
        if (newest == null || day > newest) {
          q.advanceDay.run(id, day);
          q.pruneVisitors.run(id, day - (DEDUPE_DAYS - 1));
        }
        if (q.seeVisitor.run(id, day, userId).changes !== 1) return false;
        q.addVisit.run(...reward.key);
        return true;
      });
    },
    status(placeId, actorId, services) {
      return transaction(false, () => view(authorized(placeId, actorId, services), actorId, services.economy));
    },
    claim(placeId, actorId, services) {
      return transaction(true, () => {
        const { economy } = services;
        const reward = authorized(placeId, actorId, services);
        const { place, community, key } = reward;
        const balance = q.balance.get(...key);
        const payout = balance ? Math.floor((balance.unique_visits - balance.claimed_visits) / 2) : 0;
        if (!payout) return view(reward, actorId, economy);
        const at = Date.now();
        if (q.claim.run(payout * 2, ...key, balance.claimed_visits).changes !== 1) throw new Error('visit reward balance changed');
        if (community) {
          if (q.creditBank.run(payout, community.id, MAX_COUNT - payout).changes !== 1) throw new Error('visit reward bank credit failed');
          q.bankLog.run(community.id, payout, REASON, place.id, actorId, at);
        } else {
          const pieces = economy.wallet(place.owner_id).pieces;
          if (!Number.isSafeInteger(pieces) || pieces < 0 || pieces > MAX_COUNT - payout) throw new Error('visit reward wallet balance out of range');
          economy.change(place.owner_id, 'pieces', payout, REASON, place.id);
        }
        q.claimLog.run(...key, actorId, payout, at);
        return view(reward, actorId, economy, payout);
      });
    },
  };
}
