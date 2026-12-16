import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import WebSocket from 'ws';
import { startServer } from '../src/index.js';
import { PlaceVM, SCHEMA } from '../src/studio/vm.js';
import { templatePlace, validateMelt } from '../src/studio/places.js';
import { LATEST_CLIENT } from '../src/version.js';

const sampleScript = `
local Players = game:GetService("Players")
Players.PlayerAdded:Connect(function(player)
  local function update()
    print(player.Name .. ":plus=" .. tostring(player.HasMeltiewPlus))
    player:SetAttribute("CanUsePlusTrail", player.HasMeltiewPlus)
  end
  assert(type(player.HasMeltiewPlus) == "boolean")
  local settable = pcall(function() player.HasMeltiewPlus = true end)
  assert(not settable)
  update()
  player:GetPropertyChangedSignal("HasMeltiewPlus"):Connect(update)
end)
`;

function modelWithObserver() {
  const melt = templatePlace('Membership fixture');
  const scripts = melt.tree.k.find(node => node.c === 'ServerScriptService');
  scripts.k = [{ c: 'Script', n: 'CheckMembership', p: { Source: sampleScript } }];
  return melt;
}

function output(ops) {
  const logs = ops.filter(x => x.o === 'print');
  assert.deepEqual(logs.filter(x => x.level === 'error'), []);
  return logs.map(x => x.msg);
}

test('the only place-script entitlement is a read-only replicated boolean', async t => {
  const vm = await PlaceVM.create();
  t.after(() => vm.close());
  assert.deepEqual(SCHEMA.classes.Player.props.HasMeltiewPlus.type, 'bool');
  assert.equal(SCHEMA.classes.Player.props.HasMeltiewPlus.readonly, true);
  assert.equal(SCHEMA.classes.Player.props.HasMeltiewPlus.default, false);
  vm.init({ role: 'server', place: validateMelt(modelWithObserver()) });
  vm.start();
  const free = vm.dispatch([{ e: 'player_add', userId: 1, name: 'free_player' }]);
  assert.deepEqual(output(free), ['free_player:plus=false']);
  const paid = vm.dispatch([{ e: 'player_add', userId: 2, name: 'plus_player', meltiew_plus: true }]);
  assert.deepEqual(output(paid), ['plus_player:plus=true']);
  const row = paid.find(x => x.o === 'new' && x.c === 'Player');
  assert.equal(row.p.HasMeltiewPlus, true);
  const ended = vm.dispatch([{ e: 'player_plus', userId: 2, active: false }]);
  assert.deepEqual(output(ended), ['plus_player:plus=false']);
  assert.ok(ended.some(x => x.o === 'set' && x.id === row.id && x.k === 'HasMeltiewPlus' && x.v === false));
  assert.deepEqual(output(vm.dispatch([{ e: 'player_plus', userId: 2, active: false }])), []);
  assert.ok(!JSON.stringify([...free, ...paid, ...ended, ...vm.snapshot()]).match(/expires_at|provider_id|pay_url|wallet|price_minor/));
});

async function peer(t, base, token) {
  const url = new URL('/ws', base);
  url.protocol = 'ws:';
  url.searchParams.set('token', token);
  url.searchParams.set('v', LATEST_CLIENT);
  url.searchParams.set('luau', '1');
  const ws = new WebSocket(url);
  const queued = [];
  const waiting = new Set();
  ws.on('message', raw => {
    const m = JSON.parse(String(raw));
    const consumer = [...waiting].find(w => w.accept(m));
    if (consumer) {
      waiting.delete(consumer);
      clearTimeout(consumer.timeout);
      consumer.resolve(m);
    } else queued.push(m);
  });
  t.after(async () => {
    for (const w of waiting) {
      clearTimeout(w.timeout);
      w.reject(new Error('connection disposed'));
    }
    if (ws.readyState === WebSocket.CLOSED) return;
    const closed = once(ws, 'close');
    ws.close();
    await closed;
  });
  await once(ws, 'open');
  return {
    send: m => ws.send(JSON.stringify(m)),
    next(accept, reason) {
      const i = queued.findIndex(accept);
      if (i >= 0) return Promise.resolve(queued.splice(i, 1)[0]);
      return new Promise((resolve, reject) => {
        const w = { accept, resolve, reject, timeout: setTimeout(() => {
          waiting.delete(w);
          reject(new Error('missing websocket event: ' + reason));
        }, 5000) };
        waiting.add(w);
      });
    },
  };
}

test('an accepted real place join, live activation and expiry expose the same Plus state', { timeout: 15_000 }, async t => {
  const app = startServer({ port: 0, host: '127.0.0.1', dbFile: ':memory:', owner: 'no fixture owner' });
  let dispose;
  try {
    await once(app.server, 'listening');
    const base = `http://127.0.0.1:${app.server.address().port}`;
    async function call(method, route, body, token) {
      const res = await fetch(base + route, {
        method,
        headers: { 'content-type': 'application/json', 'x-client': 'app', 'x-client-version': LATEST_CLIENT,
          ...(token ? { authorization: `Bearer ${token}` } : {}) },
        body: body === undefined ? undefined : JSON.stringify(body),
      });
      const json = await res.json();
      assert.equal(res.status, 200, JSON.stringify(json));
      return json;
    }
    const artist = await call('POST', '/api/register', { username: 'sdk_visitor', password: 'synthetic123', birthdate: '2000-01-01' });
    const plus = await call('POST', '/api/register', { username: 'sdk_plus', password: 'synthetic123', birthdate: '2000-01-01' });
    const uid = plus.user.id;
    let expires = Date.now() + 60_000;
    const realReady = app.hub.economy.plusExpiry;
    const realIsPlus = app.hub.economy.isPlus;
    app.hub.economy.plusExpiry = (id, now = Date.now()) => id === uid && expires > now ? expires : 0;
    app.hub.economy.isPlus = (id, now) => app.hub.economy.plusExpiry(id, now) > 0;
    const publicUser = await call('GET', '/api/users/sdk_plus', undefined, artist.token);
    assert.equal(publicUser.user.meltiew_plus, true);
    for (const key of ['expires_at', 'wallet', 'payment', 'pay_url']) assert.ok(!(key in publicUser.user));
    const { place } = await call('POST', '/api/studio/places', { name: 'Plus fixture', melt: modelWithObserver() }, artist.token);
    await call('PATCH', '/api/studio/places/' + place.id, { visibility: 'public' }, artist.token);

    const finished = [];
    dispose = async () => { for (const close of finished) await close(); };
    const cleanup = { after(fn) { finished.push(fn); } };
    const viewer = await peer(cleanup, base, artist.token);
    const subscriber = await peer(cleanup, base, plus.token);
    assert.equal((await subscriber.next(m => m.t === 'hello', 'Plus hello')).you.meltiew_plus, true);
    viewer.send({ t: 'join', server: 'auto', game: place.id });
    const admitted = await viewer.next(m => m.t === 'welcome', 'free welcome');
    assert.equal(admitted.meltiew_plus, false);
    subscriber.send({ t: 'join', server: admitted.server.id, game: place.id });
    assert.equal((await subscriber.next(m => m.t === 'welcome', 'Plus welcome')).meltiew_plus, true);
    assert.equal((await viewer.next(m => m.t === 'join' && m.player.id === uid, 'new player')).player.meltiew_plus, true);

    const ops = (m, p) => m.t === 'r' && m.o.some(p);
    const born = await viewer.next(m => ops(m, o => o.o === 'new' && o.c === 'Player' && o.n === 'sdk_plus'), 'actual replicated player');
    const row = born.o.find(o => o.o === 'new' && o.c === 'Player' && o.n === 'sdk_plus');
    assert.equal(row.p.HasMeltiewPlus, true);

    subscriber.send({ t: 'chat', m: 'hello from the local fixture' });
    const chat = await viewer.next(m => m.t === 'chat' && m.id === uid, 'Plus chat badge');
    assert.equal(chat.meltiew_plus, true);
    expires = Date.now() + 60;
    app.hub.notifyMeltiewPlus(uid);
    assert.equal((await viewer.next(m => m.t === 'look' && m.player.id === uid, 'automatic expiry badge')).player.meltiew_plus, false);
    await viewer.next(m => ops(m, o => o.o === 'set' && o.id === row.id && o.k === 'HasMeltiewPlus' && o.v === false), 'automatic expiry runtime property');

    expires = Date.now() + 60_000;
    app.hub.notifyMeltiewPlus(uid);
    assert.equal((await subscriber.next(m => m.t === 'look' && m.player.id === uid && m.player.meltiew_plus, 'post-purchase activation')).player.meltiew_plus, true);
    await viewer.next(m => ops(m, o => o.o === 'set' && o.id === row.id && o.k === 'HasMeltiewPlus' && o.v === true), 'runtime activation');
    app.hub.economy.plusExpiry = realReady;
    app.hub.economy.isPlus = realIsPlus;
  } finally {
    if (dispose) await dispose();
    await app.close();
  }
});
