import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { CATALOG } from './accessories.js';
import { FACES } from './age.js';
import { decodeImage } from './studio/places.js';
import { createMembership, migrateMembership } from './membership.js';
import { createRollyPay, migrateRollyPay } from './rollypay.js';

// Everyone has these faces; the rest are bought.
export const FREE_FACES = [':D', ':)'];
export const FACE_PRICES = {
  ':3': { pieces: 10, orbs: 120 },
  ':P': { pieces: 8, orbs: 100 },
  ';)': { pieces: 8, orbs: 100 },
  ':O': { pieces: 8, orbs: 100 },
  xD: { pieces: 12, orbs: 150 },
  'B)': { pieces: 25 },
  '^_^': { pieces: 12, orbs: 150 },
  owo: { pieces: 19 },
  uwu: { pieces: 19 },
  '>_<': { pieces: 15, orbs: 180 },
  'T_T': { pieces: 10, orbs: 120 },
  '-_-': { pieces: 8, orbs: 100 },
  ':|': { pieces: 6, orbs: 80 },
  '<3': { pieces: 15 },
  '>:)': { pieces: 15, orbs: 180 },
};

export const DAILY_ORBS = 15;
// A gamepass sale: the place's creator gets this share of the price as pieces
// (the platform keeps 5%).
export const CREATOR_SHARE = 0.95;
const QUESTS_PER_DAY = 3;
const MAX_PASSES_PER_PLACE = 30;
const PASS_IMAGE_BYTES = 1024 * 1024;

// Daily quests: three of these each day, a different mix per player.
export const QUESTS = [
  { id: 'playground10', kind: 'time_playground', target: 600, reward: 25, go: { type: 'place', id: 'playground' } },
  { id: 'friend', kind: 'with_friend', target: 1, reward: 30, go: { type: 'friends' } },
  { id: 'places3', kind: 'places', target: 3, reward: 25, go: { type: 'discover' } },
  { id: 'play30', kind: 'time', target: 1800, reward: 30, go: { type: 'discover' } },
  { id: 'like', kind: 'like', target: 1, reward: 10, go: { type: 'discover' } },
  { id: 'emotes5', kind: 'emote', target: 5, reward: 15, go: { type: 'place', id: 'playground' } },
];

/** The day in Moscow time (daily rewards and quests reset at midnight there). */
export const dayOf = (t = Date.now()) => new Date(t + 3 * 3600 * 1000).toISOString().slice(0, 10);

function hashNum(s) {
  return crypto.createHash('sha1').update(s).digest().readUInt32BE(0);
}

/** Price of an item: { pieces } or { orbs }, null when it's free. */
export function priceOf(kind, id) {
  if (kind === 'face') return FREE_FACES.includes(id) ? null : FACE_PRICES[id] || { pieces: 8, orbs: 100 };
  const it = CATALOG.items.find((i) => i.id === id);
  return it?.price || null;
}

export function createEconomy({ db, hub, mediaDir, HttpError, bad, cleanText, requireAuth, requireStaff, authenticate, writeLimiter, log = () => {} }) {
  fs.mkdirSync(path.join(mediaDir, 'passes'), { recursive: true });

  const q = {
    user: db.prepare('SELECT * FROM users WHERE id = ?'),
    addPieces: db.prepare('UPDATE users SET pieces = pieces + ? WHERE id = ? AND pieces + ? >= 0'),
    addOrbs: db.prepare('UPDATE users SET orbs = orbs + ? WHERE id = ? AND orbs + ? >= 0'),
    forcePieces: db.prepare('UPDATE users SET pieces = MAX(0, pieces + ?) WHERE id = ?'),
    log: db.prepare('INSERT INTO wallet_log (user_id, currency, delta, reason, ref, created_at) VALUES (?, ?, ?, ?, ?, ?)'),
    history: db.prepare('SELECT currency, delta, reason, ref, created_at FROM wallet_log WHERE user_id = ? ORDER BY id DESC LIMIT 50'),
    owned: db.prepare('SELECT kind, item_id FROM owned_items WHERE user_id = ?'),
    owns: db.prepare('SELECT 1 FROM owned_items WHERE user_id = ? AND kind = ? AND item_id = ?'),
    give: db.prepare('INSERT OR IGNORE INTO owned_items (user_id, kind, item_id, source, created_at) VALUES (?, ?, ?, ?, ?)'),
    daily: db.prepare('UPDATE users SET daily_day = ? WHERE id = ? AND daily_day != ?'),
    quest: db.prepare('SELECT * FROM quest_progress WHERE user_id = ? AND day = ? AND quest_id = ?'),
    questRow: db.prepare('INSERT OR IGNORE INTO quest_progress (user_id, day, quest_id, progress, claimed) VALUES (?, ?, ?, 0, 0)'),
    questAdd: db.prepare('UPDATE quest_progress SET progress = MIN(?, progress + ?) WHERE user_id = ? AND day = ? AND quest_id = ?'),
    questAtLeast: db.prepare('UPDATE quest_progress SET progress = MAX(progress, ?) WHERE user_id = ? AND day = ? AND quest_id = ?'),
    questClaim: db.prepare('UPDATE quest_progress SET claimed = 1 WHERE user_id = ? AND day = ? AND quest_id = ? AND claimed = 0 AND progress >= ?'),
    questPlace: db.prepare('INSERT OR IGNORE INTO quest_places (user_id, day, place_id) VALUES (?, ?, ?)'),
    questPlaces: db.prepare('SELECT COUNT(*) AS n FROM quest_places WHERE user_id = ? AND day = ?'),
    config: db.prepare('SELECT value FROM config WHERE key = ?'),
    setConfig: db.prepare('INSERT INTO config (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value'),
    place: db.prepare('SELECT * FROM places WHERE id = ? AND deleted = 0'),
    communityLive: db.prepare('SELECT id FROM communities WHERE id = ? AND deleted = 0'),
    bankAdd: db.prepare('UPDATE communities SET bank = bank + ? WHERE id = ?'),
    bankLog: db.prepare('INSERT INTO community_bank_log (community_id, delta, reason, ref, user_id, created_at) VALUES (?, ?, ?, ?, ?, ?)'),
    passes: db.prepare('SELECT * FROM gamepasses WHERE place_id = ? AND deleted = 0 ORDER BY price, id'),
    pass: db.prepare('SELECT * FROM gamepasses WHERE id = ? AND deleted = 0'),
    passCount: db.prepare('SELECT COUNT(*) AS n FROM gamepasses WHERE place_id = ? AND deleted = 0'),
    passInsert: db.prepare('INSERT INTO gamepasses (place_id, name, description, price, image, created_at) VALUES (?, ?, ?, ?, ?, ?)'),
    passUpdate: db.prepare('UPDATE gamepasses SET name = ?, description = ?, price = ?, image = ? WHERE id = ?'),
    passDelete: db.prepare('UPDATE gamepasses SET deleted = 1 WHERE id = ?'),
    passSold: db.prepare('UPDATE gamepasses SET sales = sales + 1 WHERE id = ?'),
    passOwner: db.prepare('SELECT 1 FROM gamepass_owners WHERE pass_id = ? AND user_id = ?'),
    passGive: db.prepare('INSERT OR IGNORE INTO gamepass_owners (pass_id, user_id, created_at) VALUES (?, ?, ?)'),
    passesOwned: db.prepare('SELECT o.pass_id FROM gamepass_owners o JOIN gamepasses g ON g.id = o.pass_id WHERE o.user_id = ? AND g.place_id = ?'),
  };

  // --- wallet ---------------------------------------------------------------------

  function tx(fn) {
    db.exec('BEGIN IMMEDIATE');
    try {
      const out = fn();
      db.exec('COMMIT');
      return out;
    } catch (e) {
      db.exec('ROLLBACK');
      throw e;
    }
  }

  /** Adds (or takes, if negative) currency; throws not_enough if the balance would go below zero. */
  function change(userId, currency, delta, reason, ref = '') {
    delta = Math.trunc(delta);
    if (!delta) return;
    // The platform owner's pieces never run out: spending them takes nothing.
    if (currency === 'pieces' && delta < 0 && q.user.get(userId)?.role === 'owner') {
      q.log.run(userId, currency, delta, reason, String(ref), Date.now());
      return;
    }
    const stmt = currency === 'pieces' ? q.addPieces : q.addOrbs;
    if (stmt.run(delta, userId, delta).changes !== 1) throw new HttpError(402, currency === 'pieces' ? 'not_enough_pieces' : 'not_enough_orbs');
    q.log.run(userId, currency, delta, reason, String(ref), Date.now());
  }

  function wallet(userId) {
    const u = q.user.get(userId);
    return { pieces: u?.pieces || 0, orbs: u?.orbs || 0, ...(u?.role === 'owner' ? { infinite: true } : {}) };
  }

  function ownedOf(userId) {
    const out = { accessories: [], faces: [...FREE_FACES] };
    for (const r of q.owned.all(userId)) {
      if (r.kind === 'accessory') out.accessories.push(r.item_id);
      else if (r.kind === 'face' && !out.faces.includes(r.item_id)) out.faces.push(r.item_id);
    }
    return out;
  }

  const owns = (userId, kind, id) => (kind === 'face' && FREE_FACES.includes(id)) || !!q.owns.get(userId, kind, id);

  /** First visit of the day: a few orbs. Returns how many were given (0 if already today). */
  function claimDaily(userId) {
    const day = dayOf();
    if (q.daily.run(day, userId, day).changes !== 1) return 0;
    change(userId, 'orbs', DAILY_ORBS, 'daily', day);
    return DAILY_ORBS;
  }

  // --- quests ---------------------------------------------------------------------

  function questsOf(userId, day = dayOf()) {
    const pool = [...QUESTS];
    const picked = [];
    let seed = hashNum(`${userId}:${day}`);
    while (picked.length < QUESTS_PER_DAY && pool.length) {
      picked.push(pool.splice(seed % pool.length, 1)[0]);
      seed = Math.floor(seed / 7) + 13;
    }
    return picked;
  }

  function questView(userId) {
    const day = dayOf();
    return questsOf(userId, day).map((qq) => {
      const row = q.quest.get(userId, day, qq.id);
      const progress = qq.kind === 'places' ? q.questPlaces.get(userId, day).n : row?.progress || 0;
      return { id: qq.id, target: qq.target, reward: qq.reward, progress: Math.min(progress, qq.target), claimed: !!row?.claimed, go: qq.go };
    });
  }

  /** Something that counts towards quests happened. */
  function progress(userId, kind, amount = 1, placeId = '') {
    const day = dayOf();
    for (const qq of questsOf(userId, day)) {
      if (qq.kind !== kind) continue;
      q.questRow.run(userId, day, qq.id);
      if (kind === 'places') {
        if (placeId) q.questPlace.run(userId, day, placeId);
        q.questAtLeast.run(Math.min(q.questPlaces.get(userId, day).n, qq.target), userId, day, qq.id);
      } else {
        q.questAdd.run(qq.target, amount, userId, day, qq.id);
      }
    }
  }

  // Once a minute: playtime for everyone in a game, and "played with a friend".
  const minute = setInterval(() => {
    try {
      for (const s of hub.sessions()) {
        for (const id of s.players) {
          progress(id, 'time', 60);
          if (s.game === 'playground') progress(id, 'time_playground', 60);
          if (s.players.length > 1) {
            const friends = s.friendsOf(id);
            if (s.players.some((o) => o !== id && friends.has(o))) progress(id, 'with_friend', 1);
          }
        }
      }
    } catch (e) {
      log(`quest tick failed: ${e.message}`);
    }
  }, 60_000);
  minute.unref();

  function debitLegacy(pay, reason, now) {
    const debit = Math.min(wallet(pay.user_id).pieces, pay.pieces);
    if (debit > 0) q.forcePieces.run(-debit, pay.user_id);
    q.log.run(pay.user_id, 'pieces', -debit, reason, pay.id, now);
  }

  const membership = createMembership({ db, tx, change, wallet, checkoutEnabled: () => pay.checkoutEnabled() });
  const pay = createRollyPay({ db, tx, HttpError, bad, hub, wallet, change, debitLegacy, membership, log });

  // --- gamepasses -----------------------------------------------------------------

  const passView = (p, userId) => ({
    id: p.id,
    place_id: p.place_id,
    name: p.name,
    description: p.description,
    price: p.price,
    image: p.image ? `/api/passes/${p.id}/image?v=${encodeURIComponent(p.image)}` : '',
    sales: p.sales,
    owned: userId ? !!q.passOwner.get(p.id, userId) : false,
  });

  function ownPlace(req, placeId) {
    const auth = requireAuth(req);
    const row = q.place.get(placeId);
    if (!row || row.kind !== 'studio') throw new HttpError(404, 'no_place');
    if (!hub.canEditPlace?.(auth.user, row) && row.owner_id !== auth.user.id && auth.user.role !== 'owner' && auth.user.role !== 'admin') {
      throw new HttpError(403, 'forbidden');
    }
    return { ...auth, row };
  }

  function savePassImage(b64) {
    const img = decodeImage(b64, PASS_IMAGE_BYTES, 1024);
    if (!img) throw bad('bad_image');
    const name = crypto.randomBytes(8).toString('hex') + '.' + img.ext;
    fs.writeFileSync(path.join(mediaDir, 'passes', name), img.buf);
    return name;
  }

  function cleanPrice(v) {
    const n = Math.floor(Number(v));
    if (!Number.isFinite(n) || n < 1 || n > 100000) throw bad('bad_price');
    return n;
  }

  function buyPass(user, passId) {
    const pass = q.pass.get(passId);
    if (!pass) throw new HttpError(404, 'no_pass');
    if (q.passOwner.get(pass.id, user.id)) return { already: true };
    const place = q.place.get(pass.place_id);
    if (!place) throw new HttpError(404, 'no_place');
    tx(() => {
      change(user.id, 'pieces', -pass.price, 'gamepass', pass.id);
      q.passGive.run(pass.id, user.id, Date.now());
      q.passSold.run(pass.id);
      const share = Math.floor(pass.price * CREATOR_SHARE);
      // A community's place: the sale goes to the community's bank, to be paid out from there.
      const community = place.community_id ? q.communityLive.get(place.community_id) : null;
      if (community) {
        q.bankAdd.run(share, community.id);
        q.bankLog.run(community.id, share, 'gamepass_sale', String(pass.id), user.id, Date.now());
      } else if (place.owner_id && place.owner_id !== user.id) change(place.owner_id, 'pieces', share, 'gamepass_sale', pass.id);
    });
    hub.passBought?.(user.id, pass.place_id, pass.id);
    return { already: false };
  }

  // --- support / legal --------------------------------------------------------------

  const LEGAL_KEYS = ['operator_name', 'operator_inn', 'support_email', 'support_telegram'];
  const legal = () => Object.fromEntries(LEGAL_KEYS.map((k) => [k, q.config.get(k)?.value || '']));

  // --- routes -----------------------------------------------------------------------

  const isOwner = (u) => u.role === 'owner';

  const routes = {
    'GET /api/shop': (req) => {
      const auth = authenticate(req);
      const uid = auth?.user.id;
      const owned = uid ? ownedOf(uid) : { accessories: [], faces: [...FREE_FACES] };
      return {
        accessories: CATALOG.items.map((it) => ({ id: it.id, name: it.name, slot: it.slot, price: it.price || null, owned: owned.accessories.includes(it.id) })),
        faces: FACES.map((f) => ({ id: f, price: priceOf('face', f), owned: owned.faces.includes(f) })),
        packs: [],
        payments: false,
        wallet: uid ? wallet(uid) : null,
      };
    },

    'POST /api/shop/buy': (req, body) => {
      const { user } = requireAuth(req);
      if (!writeLimiter.allow('buy:' + user.id)) throw new HttpError(429, 'slow_down');
      const kind = body.kind === 'face' ? 'face' : 'accessory';
      const id = String(body.id || '');
      if (kind === 'face' ? !FACES.includes(id) : !CATALOG.items.some((i) => i.id === id)) throw new HttpError(404, 'no_item');
      const price = priceOf(kind, id);
      if (!price || owns(user.id, kind, id)) return { wallet: wallet(user.id), owned: ownedOf(user.id) };
      // Everything has a price in pieces; some items can be taken for orbs instead.
      const currency = body.currency === 'orbs' ? 'orbs' : body.currency === 'pieces' ? 'pieces' : price.pieces ? 'pieces' : 'orbs';
      if (!price[currency]) throw bad('not_for_' + currency);
      tx(() => {
        change(user.id, currency, -price[currency], 'buy_' + kind, id);
        q.give.run(user.id, kind, id, 'shop', Date.now());
      });
      return { wallet: wallet(user.id), owned: ownedOf(user.id) };
    },

    'GET /api/me/wallet': (req) => {
      const { user } = requireAuth(req);
      return { wallet: wallet(user.id), history: q.history.all(user.id) };
    },

    'GET /api/quests': (req) => {
      const { user } = requireAuth(req);
      return { quests: questView(user.id), daily_orbs: DAILY_ORBS, wallet: wallet(user.id) };
    },

    'POST /api/quests/:id/claim': (req, _b, _u, params) => {
      const { user } = requireAuth(req);
      const day = dayOf();
      const qq = questsOf(user.id, day).find((x) => x.id === params.id);
      if (!qq) throw new HttpError(404, 'no_quest');
      const view = questView(user.id).find((x) => x.id === qq.id);
      if (view.claimed) return { quests: questView(user.id), wallet: wallet(user.id) };
      if (view.progress < qq.target) throw bad('quest_not_done');
      tx(() => {
        // "places" keeps its count elsewhere; make sure the row exists before claiming.
        q.questRow.run(user.id, day, qq.id);
        q.questAtLeast.run(view.progress, user.id, day, qq.id);
        if (q.questClaim.run(user.id, day, qq.id, qq.target).changes === 1) change(user.id, 'orbs', qq.reward, 'quest', qq.id);
      });
      return { quests: questView(user.id), wallet: wallet(user.id) };
    },

    'GET /api/me/plus': (req) => {
      const { user } = requireAuth(req);
      return membership.plusStatus(user.id);
    },

    'POST /api/pay/plus': (req, body) => {
      const { user } = requireAuth(req);
      if (!writeLimiter.allow('pay:' + user.id)) throw new HttpError(429, 'slow_down');
      return pay.createPlus(user, body.plan);
    },

    'GET /api/pay/packs': () => ({ packs: [], payments: false }),

    'POST /api/pay': (req) => {
      requireAuth(req);
      throw new HttpError(410, 'piece_packs_retired');
    },

    'GET /api/pay/:id': (req, _b, _u, params) => {
      const { user } = requireAuth(req);
      return pay.status(user.id, params.id);
    },

    'POST /api/payments/rollypay/callback': (req, body) => pay.callback(req, body),

    // Gamepasses
    'GET /api/places/:id/passes': (req, _b, _u, params) => {
      const uid = authenticate(req)?.user.id;
      return { passes: q.passes.all(params.id).map((p) => passView(p, uid)) };
    },

    'POST /api/studio/places/:id/passes': (req, body, _u, params) => {
      const { row } = ownPlace(req, params.id);
      if (q.passCount.get(row.id).n >= MAX_PASSES_PER_PLACE) throw bad('too_many_passes');
      const name = cleanText(body.name, 50);
      if (name.length < 2) throw bad('bad_name');
      const image = body.image ? savePassImage(body.image) : '';
      const info = q.passInsert.run(row.id, name, cleanText(body.description, 300), cleanPrice(body.price), image, Date.now());
      return { pass: passView(q.pass.get(Number(info.lastInsertRowid)), null) };
    },

    'PATCH /api/studio/places/:id/passes/:pid': (req, body, _u, params) => {
      const { row } = ownPlace(req, params.id);
      const pass = q.pass.get(Number(params.pid));
      if (!pass || pass.place_id !== row.id) throw new HttpError(404, 'no_pass');
      const name = body.name !== undefined ? cleanText(body.name, 50) : pass.name;
      if (name.length < 2) throw bad('bad_name');
      const image = body.image ? savePassImage(body.image) : pass.image;
      q.passUpdate.run(name, body.description !== undefined ? cleanText(body.description, 300) : pass.description,
        body.price !== undefined ? cleanPrice(body.price) : pass.price, image, pass.id);
      return { pass: passView(q.pass.get(pass.id), null) };
    },

    'DELETE /api/studio/places/:id/passes/:pid': (req, _b, _u, params) => {
      const { row } = ownPlace(req, params.id);
      const pass = q.pass.get(Number(params.pid));
      if (!pass || pass.place_id !== row.id) throw new HttpError(404, 'no_pass');
      q.passDelete.run(pass.id);
      return { ok: true };
    },

    'GET /api/passes/:pid/image': (_req, _b, _u, params) => {
      const pass = db.prepare('SELECT image FROM gamepasses WHERE id = ?').get(Number(params.pid));
      if (!pass?.image || !/^[0-9a-f]{16}\.(png|jpg)$/.test(pass.image)) throw new HttpError(404, 'not_found');
      const file = path.join(mediaDir, 'passes', pass.image);
      if (!fs.existsSync(file)) throw new HttpError(404, 'not_found');
      return { __raw: { type: pass.image.endsWith('.png') ? 'image/png' : 'image/jpeg', cache: 'public, max-age=86400', body: fs.readFileSync(file) } };
    },

    'POST /api/passes/:pid/buy': (req, _b, _u, params) => {
      const { user } = requireAuth(req);
      if (!writeLimiter.allow('buy:' + user.id)) throw new HttpError(429, 'slow_down');
      buyPass(user, Number(params.pid));
      const pass = q.pass.get(Number(params.pid));
      return { pass: passView(pass, user.id), wallet: wallet(user.id) };
    },

    // Legal pages
    'GET /api/legal': () => legal(),

    // Admin
    'GET /api/admin/payments': (req) => {
      const { user } = requireStaff(req);
      const c = pay.config();
      return {
        payments: pay.recent(),
        totals: pay.totals(),
        config: isOwner(user) ? {
          api_key_set: !!c.apiKey, secret_set: !!c.secret, test: c.test, site: c.site,
          callback: `${c.site}/api/payments/rollypay/callback`, plus_enabled: c.plusEnabled,
          checkout_enabled: pay.checkoutEnabled(),
        } : null,
        legal: legal(),
      };
    },

    // Keys and the legal details are set from the admin panel (owner only).
    'POST /api/admin/payments/config': (req, body) => {
      const { user } = requireStaff(req);
      if (!isOwner(user)) throw new HttpError(403, 'forbidden');
      if (body.plus_enabled !== undefined && typeof body.plus_enabled !== 'boolean') throw bad('bad_plus_config');
      if (typeof body.plus_enabled === 'boolean') q.setConfig.run('rollypay_plus_enabled', body.plus_enabled ? '1' : '0');
      if (typeof body.api_key === 'string' && body.api_key.trim()) q.setConfig.run('rollypay_api_key', body.api_key.trim());
      if (typeof body.secret === 'string' && body.secret.trim()) q.setConfig.run('rollypay_secret', body.secret.trim());
      if (body.test !== undefined) q.setConfig.run('rollypay_test', body.test ? '1' : '0');
      if (typeof body.site === 'string' && /^https?:\/\/[^\s/]+$/.test(body.site.trim())) q.setConfig.run('site_url', body.site.trim());
      for (const k of LEGAL_KEYS) if (typeof body[k] === 'string') q.setConfig.run(k, cleanText(body[k], 200));
      return { ok: true };
    },

    // Give (or take, with a negative number) pieces or orbs to anyone.
    'POST /api/admin/wallet': (req, body) => {
      const { user } = requireStaff(req);
      if (!isOwner(user)) throw new HttpError(403, 'forbidden');
      const target = body.username ? db.prepare('SELECT * FROM users WHERE username = ?').get(String(body.username)) : q.user.get(Number(body.user_id));
      if (!target) throw new HttpError(404, 'no_user');
      const currency = body.currency === 'orbs' ? 'orbs' : 'pieces';
      change(target.id, currency, Number(body.delta) || 0, 'admin', user.username);
      return { wallet: wallet(target.id) };
    },
  };

  return {
    routes,
    change,
    wallet,
    ownedOf,
    owns,
    claimDaily,
    claimDailyPieces: membership.claimDailyPieces,
    plusStatus: membership.plusStatus,
    isPlus: membership.isPlus,
    plusExpiry: membership.plusExpiry,
    progress,
    passesOwned: (userId, placeId) => q.passesOwned.all(userId, placeId).map((r) => r.pass_id),
    passesInfo: (placeId) => q.passes.all(placeId).map((p) => ({ id: p.id, name: p.name, price: p.price })),
    stop: () => clearInterval(minute),
  };
}

/** Economy tables; runs with the other migrations, before any query is prepared. */
export function migrateEconomy(db) {
  const cols = new Set(db.prepare('PRAGMA table_info(users)').all().map((c) => c.name));
  if (!cols.has('pieces')) db.exec('ALTER TABLE users ADD COLUMN pieces INTEGER NOT NULL DEFAULT 0');
  if (!cols.has('orbs')) db.exec('ALTER TABLE users ADD COLUMN orbs INTEGER NOT NULL DEFAULT 0');
  if (!cols.has('daily_day')) db.exec("ALTER TABLE users ADD COLUMN daily_day TEXT NOT NULL DEFAULT ''");
  db.exec(`
    CREATE TABLE IF NOT EXISTS owned_items (
      user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      kind       TEXT NOT NULL,
      item_id    TEXT NOT NULL,
      source     TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      PRIMARY KEY (user_id, kind, item_id)
    );
    CREATE TABLE IF NOT EXISTS wallet_log (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      currency   TEXT NOT NULL,
      delta      INTEGER NOT NULL,
      reason     TEXT NOT NULL,
      ref        TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS wallet_log_user ON wallet_log(user_id, id);
    CREATE TABLE IF NOT EXISTS payments (
      id          TEXT PRIMARY KEY,
      user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      pack_id     TEXT NOT NULL,
      pieces      INTEGER NOT NULL,
      amount      TEXT NOT NULL,
      status      TEXT NOT NULL,
      provider_id TEXT,
      pay_url     TEXT,
      created_at  INTEGER NOT NULL,
      paid_at     INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS quest_progress (
      user_id  INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      day      TEXT NOT NULL,
      quest_id TEXT NOT NULL,
      progress INTEGER NOT NULL DEFAULT 0,
      claimed  INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (user_id, day, quest_id)
    );
    CREATE TABLE IF NOT EXISTS quest_places (
      user_id  INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      day      TEXT NOT NULL,
      place_id TEXT NOT NULL,
      PRIMARY KEY (user_id, day, place_id)
    );
    CREATE TABLE IF NOT EXISTS gamepasses (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      place_id    TEXT NOT NULL,
      name        TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '',
      price       INTEGER NOT NULL,
      image       TEXT NOT NULL DEFAULT '',
      sales       INTEGER NOT NULL DEFAULT 0,
      deleted     INTEGER NOT NULL DEFAULT 0,
      created_at  INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS gamepasses_place ON gamepasses(place_id);
    CREATE TABLE IF NOT EXISTS gamepass_owners (
      pass_id    INTEGER NOT NULL REFERENCES gamepasses(id),
      user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      created_at INTEGER NOT NULL,
      PRIMARY KEY (pass_id, user_id)
    );
    CREATE TABLE IF NOT EXISTS tickets (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id    INTEGER REFERENCES users(id) ON DELETE SET NULL,
      contact    TEXT NOT NULL DEFAULT '',
      subject    TEXT NOT NULL,
      body       TEXT NOT NULL,
      reply      TEXT NOT NULL DEFAULT '',
      status     TEXT NOT NULL DEFAULT 'open',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS datastore (
      place_id   TEXT NOT NULL,
      store      TEXT NOT NULL,
      key        TEXT NOT NULL,
      value      TEXT NOT NULL,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (place_id, store, key)
    );
  `);
  migrateRollyPay(db);
  migrateMembership(db);
  // Once, when the shop opened: everyone keeps what they were already wearing.
  const done = db.prepare("SELECT value FROM config WHERE key = 'economy_v1'").get();
  if (!done) {
    const now = Date.now();
    const give = db.prepare("INSERT OR IGNORE INTO owned_items (user_id, kind, item_id, source, created_at) VALUES (?, ?, ?, 'grandfathered', ?)");
    for (const u of db.prepare('SELECT id, accessories, hat, face FROM users').all()) {
      let worn = [];
      try {
        worn = JSON.parse(u.accessories || '[]');
      } catch {}
      if (!Array.isArray(worn)) worn = [];
      if (u.hat && u.hat !== 'none') worn.push(u.hat);
      for (const id of new Set(worn.map(String))) give.run(u.id, 'accessory', id, now);
      if (u.face && !FREE_FACES.includes(u.face)) give.run(u.id, 'face', u.face, now);
    }
    db.prepare("INSERT INTO config (key, value) VALUES ('economy_v1', ?)").run(String(now));
  }
}
