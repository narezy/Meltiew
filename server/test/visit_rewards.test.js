import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { WebSocket } from 'ws';
import { openDb } from '../src/db.js';
import { createEconomy } from '../src/economy.js';
import { startServer } from '../src/index.js';
import { PlaceStore } from '../src/studio/places.js';
import { LATEST_CLIENT } from '../src/version.js';

const DAY = 86_400_000;
const ROOT = 'p1234567890';
const SUB = 'p1234567891';
const OTHER = 'p1234567892';
const UTC = Date.UTC(2026, 8, 29);

class TestHttpError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

function unit(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meltiew-reward-unit-'));
  const file = path.join(dir, 'test.sqlite');
  let db, economy, store, services;
  function reopen() {
    economy?.stop();
    db?.close();
    db = openDb(file);
    store = new PlaceStore(db, dir);
    economy = createEconomy({ db, hub: { sessions: () => [] }, mediaDir: store.mediaDir, HttpError: TestHttpError });
    services = { economy, communities: { membership: () => null }, HttpError: TestHttpError };
  }
  reopen();
  t.after(() => {
    economy.stop();
    db.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });
  const addUser = db.prepare('INSERT INTO users (username, pass_hash, display_name, created_at) VALUES (?, ?, ?, ?)');
  const mkUser = (name) => Number(addUser.run(name, 'fixture', name, UTC).lastInsertRowid);
  const a = mkUser('maker');
  const b = mkUser('visitor');
  const c = mkUser('custodian');
  const addPlace = db.prepare(`INSERT INTO places (id, name, name_ru, description, description_ru, author_username,
    cover, created_at, kind, owner_id, parent_id, visits) VALUES (?, ?, ?, '', '', 'maker', '', ?, 'studio', ?, ?, ?)`);
  addPlace.run(ROOT, 'Root', 'Root', UTC, a, '', 83);
  addPlace.run(SUB, 'Sub', 'Sub', UTC, a, ROOT, 0);
  addPlace.run(OTHER, 'Other', 'Other', UTC, a, '', 0);
  return {
    a, b, c, reopen,
    get db() { return db; },
    get services() { return services; },
    record: (...args) => store.recordVisitReward(...args),
    status: (id = ROOT, actor = a) => store.visitRewards.status(id, actor, services),
    claim: (id = ROOT, actor = a) => store.visitRewards.claim(id, actor, services),
  };
}

test('UTC uniqueness is by root and user, persists on reopen, ignores old stats, and carries odd visits', (t) => {
  const f = unit(t);
  f.db.prepare('INSERT INTO place_players (place_id, user_id, visits, first_at, last_at) VALUES (?, ?, 13, ?, ?)').run(ROOT, f.b, UTC, UTC);
  assert.deepEqual(f.status(), {
    place_id: ROOT, unique_visits: 0, claimed_visits: 0, available_pieces: 0, carry_visits: 0,
    destination: 'wallet', community_id: null, history: [], payout: 0, wallet: { pieces: 0, orbs: 0 },
  });
  assert.equal(f.record('playground', f.a, UTC), false);
  assert.equal(f.record('local-editor', f.a, UTC), false);
  assert.equal(f.record(ROOT, 0, UTC), false);
  assert.equal(f.record(ROOT, 1000, UTC), false);
  assert.equal(f.record(ROOT, f.a, Number.NaN), false);
  const beforeMoscowMidnight = UTC + 21 * 3_600_000 - 1;
  assert.equal(f.record(ROOT, f.a, beforeMoscowMidnight), true);
  assert.equal(f.record(SUB, f.a, beforeMoscowMidnight + 1), false);
  assert.equal(f.record(OTHER, f.a, beforeMoscowMidnight + 1), true);
  assert.equal(f.record(SUB, f.b, UTC + DAY - 1), true);
  assert.equal(f.claim(SUB).payout, 1);
  assert.equal(f.status(SUB).place_id, ROOT);
  assert.equal(f.claim().payout, 0);

  f.reopen();
  assert.equal(f.record(ROOT, f.a, UTC + DAY - 1), false);
  assert.equal(f.record(ROOT, f.a, new Date(UTC + DAY)), true);
  assert.equal(f.status().carry_visits, 1);
  assert.equal(f.claim().payout, 0);
  assert.equal(f.record(SUB, f.a, UTC + 2 * DAY), true);
  assert.equal(f.record(ROOT, f.a, UTC), false, 'an expired day cannot be counted anew after pruning');
  const state = f.claim();
  assert.equal(state.payout, 1);
  assert.equal(state.unique_visits, 4);
  assert.equal(state.claimed_visits, 4);
  assert.equal(state.available_pieces, 0);
  assert.equal(state.carry_visits, 0);
  assert.equal(state.wallet.pieces, 2);
  assert.deepEqual(state.history.map((item) => [item.visits, item.pieces]), [[2, 1], [2, 1]]);
  assert.ok(state.history.every((item) => Number.isSafeInteger(item.claimed_at)));
  assert.equal(f.db.prepare('SELECT visits FROM places WHERE id = ?').get(ROOT).visits, 83);
  assert.equal(f.db.prepare('SELECT visits FROM place_players WHERE place_id = ? AND user_id = ?').get(ROOT, f.b).visits, 13);
});

test('payout ledgers stay with the original beneficiary and bank/money writes roll back atomically', (t) => {
  const f = unit(t);
  const community = Number(f.db.prepare(`INSERT INTO communities (name, name_lc, owner_id, created_at)
    VALUES ('Fixture Guild', 'fixture guild', ?, ?)`).run(f.c, UTC).lastInsertRowid);
  const transfer = (communityId) => f.db.prepare('UPDATE places SET community_id = ? WHERE id = ?').run(communityId, ROOT);
  const bank = () => f.db.prepare('SELECT bank FROM communities WHERE id = ?').get(community).bank;
  assert.equal(f.record(ROOT, f.a, UTC), true);
  assert.equal(f.record(SUB, f.b, UTC), true);
  assert.equal(f.status().available_pieces, 1);
  transfer(community);
  assert.throws(() => f.claim(), { status: 403, code: 'forbidden' });
  assert.equal(f.status(SUB, f.c).available_pieces, 0);
  assert.equal(f.record(ROOT, f.a, UTC), false);
  assert.equal(f.record(SUB, f.b, UTC + DAY), true);
  assert.equal(f.record(ROOT, f.c, UTC + DAY), true);
  const trigger = `CREATE TEMP TRIGGER fixture_abort_reward_claim BEFORE INSERT ON place_visit_reward_claims
    BEGIN SELECT RAISE(ABORT, 'fixture after credit'); END`;
  f.db.exec(trigger);
  assert.throws(() => f.claim(ROOT, f.c), /fixture after credit/);
  assert.equal(bank(), 0);
  assert.equal(f.db.prepare('SELECT COUNT(*) AS n FROM community_bank_log').get().n, 0);
  assert.equal(f.status(ROOT, f.c).available_pieces, 1);
  f.db.exec('DROP TRIGGER fixture_abort_reward_claim');
  const deposited = f.claim(SUB, f.c);
  assert.equal(deposited.community_id, community);
  assert.equal(deposited.payout, 1);
  assert.equal(deposited.bank, 1);
  assert.equal(deposited.wallet.pieces, 0);
  assert.equal(deposited.destination, 'community_bank');
  assert.equal(f.claim(ROOT, f.c).payout, 0);
  assert.equal(bank(), 1);
  transfer(null);
  assert.throws(() => f.status(ROOT, f.c), { status: 403, code: 'forbidden' });
  assert.equal(f.status().available_pieces, 1);
  assert.deepEqual(f.status().history, []);
  f.db.exec(trigger);
  assert.throws(() => f.claim(), /fixture after credit/);
  assert.equal(f.status().wallet.pieces, 0);
  assert.equal(f.status().claimed_visits, 0);
  assert.equal(f.db.prepare("SELECT COUNT(*) AS n FROM wallet_log WHERE reason = 'visit_reward'").get().n, 0);
  f.db.exec('DROP TRIGGER fixture_abort_reward_claim');
  assert.equal(f.claim().wallet.pieces, 1);
  assert.equal(bank(), 1);
  transfer(community);
  f.db.prepare('UPDATE communities SET deleted = 1 WHERE id = ?').run(community);
  assert.throws(() => f.claim(ROOT, f.c), { status: 404, code: 'no_place' });
  assert.equal(f.record(ROOT, f.b, UTC + 2 * DAY), false);
});

test('claim history is bounded in the response while earlier audit rows and balances remain', (t) => {
  const f = unit(t);
  for (let day = 0; day < 23; day++) {
    assert.equal(f.record(ROOT, f.a, UTC + day * DAY), true);
    assert.equal(f.record(ROOT, f.b, UTC + day * DAY), true);
    assert.equal(f.claim().payout, 1);
  }
  const state = f.status();
  assert.equal(state.wallet.pieces, 23);
  assert.equal(state.claimed_visits, 46);
  assert.equal(state.history.length, 20);
  assert.deepEqual(state.history.map((row) => row.id), Array.from({ length: 20 }, (_, i) => 23 - i));
  assert.equal(f.db.prepare('SELECT COUNT(*) AS n FROM place_visit_reward_visitors').get().n, 4);
  assert.equal(f.db.prepare('SELECT COUNT(*) AS n FROM place_visit_reward_claims').get().n, 23);
});

async function live(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meltiew-reward-websocket-'));
  const app = startServer({ port: 0, host: '127.0.0.1', dbFile: path.join(dir, 'test.sqlite') });
  const sockets = new Set();
  t.after(async () => {
    for (const ws of sockets) ws.terminate();
    await app.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });
  await once(app.server, 'listening');
  const port = app.server.address().port;
  const base = `http://127.0.0.1:${port}`;
  async function call(method, route, actor, body) {
    const headers = { 'content-type': 'application/json', 'x-client': 'app', 'x-client-version': LATEST_CLIENT };
    if (actor) headers.authorization = 'Bearer ' + actor.token;
    const r = await fetch(base + route, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    return { status: r.status, data: await r.json() };
  }
  async function register(username) {
    const r = await call('POST', '/api/register', null, { username, password: 'synthetic123', birthdate: '2000-01-01' });
    assert.equal(r.status, 200);
    return { id: r.data.user.id, token: r.data.token };
  }
  async function join(actor, game, { luau = true, server = 'auto' } = {}) {
    const ws = new WebSocket(`ws://127.0.0.1:${port}/ws?token=${actor.token}&v=${LATEST_CLIENT}&luau=${luau ? 1 : 0}`);
    sockets.add(ws);
    ws.once('close', () => sockets.delete(ws));
    async function firstReply() {
      const stopAt = Date.now() + 5000;
      const settled = await new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error('no join reply')), Math.max(1, stopAt - Date.now()));
        ws.on('message', (raw) => {
          const message = JSON.parse(raw.toString());
          if (message.t !== 'welcome' && message.t !== 'error') return;
          clearTimeout(timer);
          resolve(message);
        });
        ws.once('error', (err) => {
          clearTimeout(timer);
          reject(err);
        });
        ws.once('open', () => ws.send(JSON.stringify({ t: 'join', game, server })));
      });
      return settled;
    }
    try {
      return await firstReply();
    } finally {
      ws.close();
      if (ws.readyState !== WebSocket.CLOSED) await once(ws, 'close');
    }
  }
  const rewards = (placeId, actor, claim = false) => call(claim ? 'POST' : 'GET', `/api/studio/places/${placeId}/visit-rewards${claim ? '/claim' : ''}`, actor);
  const wallet = async (actor) => (await call('GET', '/api/me/wallet', actor)).data.wallet;
  return { app, call, register, join, rewards, wallet };
}

test('real GameHub joins credit an authenticated player once per root and HTTP claims succeed only once', { timeout: 20_000 }, async (t) => {
  const f = await live(t);
  const maker = await f.register('visit_maker');
  const visitor = await f.register('visit_guest');
  const other = await f.register('visit_other');
  const initialWallet = await f.wallet(maker);
  const made = await f.call('POST', '/api/studio/places', maker, { name: 'Daybreak Workshop' });
  assert.equal(made.status, 200);
  const root = made.data.place.id;
  const sub = (await f.call('POST', `/api/studio/places/${root}/subplaces`, maker, { name: '下层 workshop' })).data.place.id;

  assert.equal((await f.rewards(root, null)).data.error, 'unauthorized');
  assert.equal((await f.rewards(root, visitor)).data.error, 'forbidden');
  assert.equal((await f.rewards('playground', maker)).data.error, 'no_place');
  assert.equal((await f.rewards('playground', maker, true)).status, 404);
  assert.equal((await f.join(visitor, root)).code, 'not_found');
  assert.equal((await f.join(maker, root, { luau: false })).code, 'device');
  assert.equal((await f.join(maker, 'playground')).t, 'welcome');
  assert.equal((await f.rewards(root, maker)).data.unique_visits, 0);
  assert.equal((await f.call('PATCH', `/api/studio/places/${root}`, maker, { visibility: 'public' })).status, 200);

  assert.equal((await f.join(maker, root)).place.game_id, root);
  assert.equal((await f.join(maker, sub)).place.game_id, root);
  const odd = (await f.rewards(root, maker)).data;
  assert.equal(odd.unique_visits, 1);
  assert.equal(odd.carry_visits, 1);
  assert.equal(odd.available_pieces, 0);
  assert.equal((await f.rewards(root, maker, true)).data.payout, 0);
  assert.equal((await f.join(visitor, sub)).place.game_id, root);
  assert.equal((await f.join(other, root, { server: 'no-such-server' })).code, 'not_found');
  assert.equal((await f.rewards(root, maker)).data.available_pieces, 1);

  const claims = await Promise.all([f.rewards(root, maker, true), f.rewards(sub, maker, true), f.rewards(root, maker, true)]);
  assert.ok(claims.every((r) => r.status === 200));
  assert.deepEqual(claims.map((r) => r.data.payout).sort((a, b) => a - b), [0, 0, 1]);
  const claimed = claims.find((r) => r.data.payout === 1).data;
  assert.equal(claimed.place_id, root);
  assert.equal(claimed.claimed_visits, 2);
  assert.equal(claimed.wallet.pieces, initialWallet.pieces + 1);
  assert.equal(claimed.history.length, 1);
  assert.equal(claimed.history[0].pieces, 1);
  assert.equal((await f.rewards(root, visitor, true)).data.error, 'forbidden');

  const activity = (await f.call('GET', '/api/me/wallet', maker)).data.history.filter((row) => row.reason === 'visit_reward');
  assert.deepEqual(activity.map((row) => [row.currency, row.delta, row.ref]), [['pieces', 1, root]]);
  const stat = (await f.call('GET', `/api/studio/places/${root}/stats`, maker)).data.stats;
  assert.equal(stat.visits, 2);
  assert.equal(stat.unique_players, 2);
  assert.equal(stat.daily.reduce((sum, day) => sum + day.visits, 0), 3);
});

test('community place makers need bank authority; a bank-only member deposits to the existing community bank', { timeout: 20_000 }, async (t) => {
  const f = await live(t);
  const custodian = await f.register('reward_custodian');
  const maker = await f.register('community_builder');
  const treasury = await f.register('community_treasury');
  f.app.db.prepare('UPDATE users SET orbs = 200 WHERE id = ?').run(custodian.id);
  const created = await f.call('POST', '/api/communities', custodian, { name: 'Daybreak Guild', currency: 'orbs' });
  assert.equal(created.status, 200);
  const c = created.data.community;
  const makeRole = c.roles.find((r) => r.name === 'Builder');
  const roleReply = await f.call('POST', `/api/communities/${c.id}/roles`, custodian, { name: 'Treasurer', rank: 75, perms: ['bank'] });
  const bankRole = roleReply.data.community.roles.find((r) => r.name === 'Treasurer');
  for (const [member, role] of [[maker, makeRole], [treasury, bankRole]]) {
    assert.equal((await f.call('POST', `/api/communities/${c.id}/join`, member)).status, 200);
    assert.equal((await f.call('PATCH', `/api/communities/${c.id}/members/${member.id}`, custodian, { role_id: role.id })).status, 200);
  }
  const made = await f.call('POST', '/api/studio/places', maker, { name: 'Guild Workshop', community_id: c.id });
  assert.equal(made.status, 200);
  const id = made.data.place.id;
  const treasuryWallet = await f.wallet(treasury);
  const makerWallet = await f.wallet(maker);
  assert.equal((await f.call('GET', `/api/studio/places/${id}`, treasury)).status, 403);
  assert.equal((await f.call('GET', `/api/communities/${c.id}/places`, treasury)).data.places[0].id, id);
  assert.equal((await f.join(maker, id)).place.game_id, id);
  assert.equal((await f.join(treasury, id)).place.game_id, id);
  assert.equal((await f.rewards(id, maker)).data.error, 'forbidden');
  assert.equal((await f.rewards(id, maker, true)).data.error, 'forbidden');
  assert.equal((await f.rewards(id, custodian)).data.destination, 'community_bank');

  const payout = (await f.rewards(id, treasury, true)).data;
  assert.equal(payout.payout, 1);
  assert.equal(payout.bank, 1);
  assert.equal(payout.community_id, c.id);
  assert.deepEqual(payout.wallet, treasuryWallet);
  assert.deepEqual(await f.wallet(maker), makerWallet);
  const bank = (await f.call('GET', `/api/communities/${c.id}/bank`, treasury)).data;
  assert.equal(bank.bank, 1);
  assert.equal(bank.can_pay, true);
  assert.deepEqual(bank.log.map((row) => [row.delta, row.reason, row.ref]), [[1, 'visit_reward', id]]);
  assert.equal((await f.rewards(id, custodian, true)).data.payout, 0);

  const withdraw = await f.call('POST', `/api/communities/${c.id}/bank/pay`, treasury, { payouts: [{ user_id: maker.id, amount: 1 }] });
  assert.equal(withdraw.status, 200);
  assert.equal(withdraw.data.bank, 0);
  assert.equal((await f.wallet(maker)).pieces, makerWallet.pieces + 1);
});
