import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { copyFileSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { request } from 'node:http';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { crc32, deflateSync } from 'node:zlib';

const root = fileURLToPath(new URL('../', import.meta.url));
const host = '127.0.0.1';
const username = 'preview_melly';
const tilePng = 'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAMUlEQVR4nGP4+uoXSYjh66tfL65iQV9f/VrSdgITjWogNpRIjgesJuGKn1ENS4gIJQBlIXOt10K89QAAAABJRU5ErkJggg==';
const { values } = parseArgs({ options: {
  port: { type: 'string', default: '0' },
  client: { type: 'string' },
  check: { type: 'boolean' },
  menu: { type: 'boolean' },
  'plus-demo': { type: 'boolean' },
  lang: { type: 'string' },
  help: { type: 'boolean', short: 'h' },
} });

function makeWebsite(dir) {
  const source = join(root, 'server', 'public');
  mkdirSync(dir);
  for (const name of ['app.js', 'style.css', 'languages.js', 'shop.js', 'img', 'models', 'docs']) {
    cpSync(join(source, name), join(dir, name), { recursive: true });
  }
  copyFileSync(join(root, 'client', 'assets', 'fonts', 'Nunito.ttf'), join(dir, 'preview-nunito.ttf'));
  writeFileSync(join(dir, 'preview.css'), '@font-face{font-family:Nunito;src:url(/preview-nunito.ttf);font-weight:200 1000;font-display:swap}\n');
  writeFileSync(join(dir, 'preview.js'), [
    'document.addEventListener("click", (event) => {',
    '  const target = event.target instanceof Element ? event.target.closest("[data-play], a[href]") : null;',
    '  if (!target || (!target.hasAttribute("data-play") && new URL(target.href, location.href).origin === location.origin)) return;',
    '  event.preventDefault();',
    '  event.stopImmediatePropagation();',
    '  alert("This is an isolated local preview. To play, run the local client command printed in your terminal.");',
    '}, true);',
  ].join('\n'));
  const html = readFileSync(join(source, 'index.html'), 'utf8')
    .replace(/<link\b[^>]*href=["'](?:https?:)?\/\/[^>]*>\s*/gi, '')
    .replace(/<script\s+type=["']importmap["'][^>]*>[\s\S]*?<\/script>\s*/i, '')
    .replace('</head>', '<link rel="stylesheet" href="/preview.css">\n<script src="/preview.js" defer></script>\n</head>');
  writeFileSync(join(dir, 'index.html'), html);
}

function localRequest(port, route, { method = 'GET', body, token } = {}) {
  const data = body === undefined ? null : Buffer.from(JSON.stringify(body));
  const headers = { 'x-client': 'web', 'x-lang': 'en' };
  if (data) Object.assign(headers, { 'content-type': 'application/json', 'content-length': data.length });
  if (token) headers.authorization = 'Bearer ' + token;
  return new Promise((resolveResponse, reject) => {
    const req = request({ host, port, path: route, method, headers, agent: false }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('error', reject);
      res.on('end', () => resolveResponse({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks) }));
    });
    req.on('error', reject);
    req.setTimeout(8000, () => req.destroy(new Error('The local preview server did not respond.')));
    req.end(data);
  });
}

async function api(port, route, options) {
  const response = await localRequest(port, route, options);
  const data = JSON.parse(response.body);
  if (response.status < 200 || response.status >= 300) {
    throw new Error((options?.method || 'GET') + ' ' + route + ': ' + response.status + ' ' + (data.error || 'failed'));
  }
  return data;
}

const v3 = (x, y, z) => ({ $v3: [x, y, z] });

async function seed(port, templatePlace, password) {
  const { token } = await api(port, '/api/register', { method: 'POST', body: {
    username, password, display_name: 'Preview Melly', birthdate: '2000-01-01',
  } });
  const { asset } = await api(port, '/api/assets', { method: 'POST', token, body: { name: 'Courtyard Tile', image: tilePng } });
  const melt = templatePlace('Preview Courtyard');
  melt.meta.description = 'Climb to the deck, inspect the tiled wall, or edit the curved cable and its two sockets in Studio.';
  const westSocket = { c: 'Attachment', n: 'Cable Socket', p: { Position: v3(0, 1.2, 0), Orientation: v3(0, 0, -25) }, k: [
    { c: 'PointLight', n: 'Deck Lantern', p: { Color: { $c3: '#ffe2bb' }, Brightness: 1.1, Range: 7 } },
  ] };
  const eastSocket = { c: 'Attachment', n: 'Cable Socket', p: { Position: v3(0, 1.2, 0), Orientation: v3(0, 0, 25) } };
  const cable = { c: 'Beam', n: 'Canopy Cable', p: {
    Width0: 0.18, Width1: 0.18, CurveSize0: 1.8, CurveSize1: 1.8, Segments: 16,
    Color: { $c3: '#9282b2' }, ColorEnd: { $c3: '#baa9cb' },
  } };
  melt.tree.k.find((n) => n.c === 'Workspace').k.push(
    cable,
    { c: 'Part', n: 'West Post', p: { Size: v3(0.25, 2.4, 0.25), Position: v3(-2.5, 7.2, -8.5), Material: 'Wood' }, k: [westSocket] },
    { c: 'Part', n: 'East Post', p: { Size: v3(0.25, 2.4, 0.25), Position: v3(2.5, 7.2, -8.5), Material: 'Wood' }, k: [eastSocket] },
    { c: 'Part', n: 'Deck', p: { Size: v3(6, 0.5, 4), Position: v3(0, 5.75, -7), Material: 'Wood', Color: { $c3: '#cda888' } } },
    { c: 'Ladder', n: 'Deck Ladder', p: { Position: v3(0, 3, -4.85), Color: { $c3: '#b89cff' } } },
    { c: 'Part', n: 'Tiled Wall', p: { Size: v3(5, 4, 0.5), Position: v3(-4.75, 2, -5.5) }, k: [
      { c: 'Texture', n: 'Courtyard Tiles', p: { Texture: asset.ref, Face: 'Back', StudsPerTileU: 1, StudsPerTileV: 1 } },
    ] },
  );
  const positions = new Map();
  function visit(node) {
    positions.set(node, positions.size + 1);
    for (const child of node.k || []) visit(child);
  }
  for (const child of melt.tree.k) visit(child);
  cable.p.Attachment0 = { $ref: positions.get(westSocket) };
  cable.p.Attachment1 = { $ref: positions.get(eastSocket) };
  const { place } = await api(port, '/api/studio/places', { method: 'POST', token, body: { name: melt.meta.name, melt } });
  await api(port, '/api/studio/places/' + place.id, { method: 'PATCH', token, body: { visibility: 'public' } });
  await api(port, '/api/studio/places', { method: 'POST', token, body: { name: 'Studio Draft' } });
  return { place, asset, token };
}

function shirtArt(colors, mark) {
  const width = 1024, height = 768, stride = width * 4 + 1;
  const raw = Buffer.alloc(stride * height);
  const rgba = colors.map(value => Buffer.from(value + 'ff', 'hex'));
  function fill(x, y, w, h, color) {
    for (let py = y; py < y + h; py++) {
      const row = py * stride + 1;
      raw.fill(rgba[color], row + x * 4, row + (x + w) * 4);
    }
  }
  for (const [x, y, w, d] of [[16, 16, 159, 75], [16, 382, 80, 73], [512, 16, 80, 73]]) {
    fill(x, y + d, 2 * (w + d), 192, 0);
    fill(x + d, y, w, d, 0);
    fill(x + d, y + 192 + d, w, d, 0);
    fill(x, y + d + 108, 2 * (w + d), 9, 1);
    fill(x, y + d + 124, 2 * (w + d), 4, 1);
  }
  fill(106, 122, 18, 18, 1);
  for (let i = 0; i < mark; i++) fill(113 + i * 5, 147, 2, 6, 1);
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header[8] = 8;
  header[9] = 6;
  function chunk(name, data) {
    const head = Buffer.alloc(8);
    head.writeUInt32BE(data.length);
    head.write(name, 4, 'ascii');
    const checksum = Buffer.alloc(4);
    checksum.writeUInt32BE(crc32(data, crc32(head.subarray(4))));
    return Buffer.concat([head, data, checksum]);
  }
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', header), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]).toString('base64');
}

function seedPreviewMembership(db, userId, addUtcMonths) {
  const starts = Date.now();
  const id = 'preview-plus-' + userId;
  db.exec('BEGIN IMMEDIATE');
  try {
    db.prepare(`INSERT INTO payments
      (id,user_id,pack_id,pieces,amount,status,created_at,paid_at,purpose,amount_minor)
      VALUES (?,?,'month',0,'100.00','paid',?,?,'plus',10000)`).run(id, userId, starts, starts);
    db.prepare(`INSERT INTO plus_grants
      (payment_id,user_id,plan,granted_at,starts_at,expires_at)
      VALUES (?,?,'month',?,?,?)`).run(id, userId, starts, starts, addUtcMonths(starts, 1));
    db.exec('COMMIT');
  } catch (error) {
    db.exec('ROLLBACK');
    throw error;
  }
}

async function nativeVisit(port, token, placeId, version) {
  const url = new URL('ws://' + host + ':' + port + '/ws');
  url.searchParams.set('token', token);
  url.searchParams.set('v', version);
  url.searchParams.set('luau', '1');
  const ws = new WebSocket(url);
  let timeout;
  try {
    await new Promise((ok, reject) => {
      timeout = setTimeout(() => reject(new Error('The local example visit did not join.')), 8000);
      ws.addEventListener('open', () => ws.send(JSON.stringify({ t: 'join', server: 'auto', game: placeId })), { once: true });
      ws.addEventListener('message', ({ data }) => {
        if (typeof data !== 'string') return;
        const m = JSON.parse(data);
        if (m.t === 'welcome') ok();
        if (m.t === 'error' || m.t === 'kicked') reject(new Error('Local example visit failed: ' + String(m.code || m.t)));
      });
      ws.addEventListener('error', () => reject(new Error('The local preview game could not start.')), { once: true });
    });
  } finally {
    clearTimeout(timeout);
    if (ws.readyState === WebSocket.OPEN) {
      const ended = new Promise((ok) => ws.addEventListener('close', ok, { once: true }));
      ws.close();
      await ended;
    } else if (ws.readyState === WebSocket.CONNECTING) ws.close();
  }
}

async function nativeFixtures(port, db, fixtures, password, { withRemodels, membership, plusDemo, version }) {
  const seller = await api(port, '/api/register', { method: 'POST', body: {
    username: 'signal_forge', password, display_name: 'Signal Forge', birthdate: '1997-02-28',
  } });
  const primary = await api(port, '/api/me', { token: fixtures.token });
  const mint = db.prepare('UPDATE users SET pieces = ?, orbs = ? WHERE id = ?');
  mint.run(48, 225, primary.user.id);
  mint.run(70, 300, seller.user.id);
  const put = async (method, route, body, token = fixtures.token) => api(port, route, { method, token, body });
  const community = await put('POST', '/api/communities', {
    name: 'Signal Forge', description: 'A sandbox team for testing rooms, roles and shared places.', currency: 'orbs', color: '#b49bd1',
  }, seller.token);
  const group = await put('POST', '/api/communities', {
    name: 'Courtyard Builders', description: 'The local crew behind Preview Courtyard.', currency: 'orbs', color: '#a68673',
  });
  const wardrobe = [];
  for (const [name, description, price, colors, mark] of [
    ['Signal Crew', 'Graphite work shirt with sandstone stripes.', 0, ['39383e', 'cfaa88'], 1],
    ['Field Jacket', 'Warm clay with off-white stripes on the sleeves.', 28, ['784c41', 'd4c3a9'], 2],
    ['Night Shift', 'Slate-purple uniform with blue reflector bands.', 75, ['45414e', '87b0bf'], 3],
  ]) {
    const { item } = await put('POST', '/api/studio/clothing', {
      name, description, price, currency: 'pieces', image: shirtArt(colors, mark),
    }, seller.token);
    wardrobe.push(item.id);
  }
  await put('POST', '/api/clothing/' + wardrobe[0] + '/buy');
  await put('PUT', '/api/me/clothing', { worn: [wardrobe[0]] });
  await put('POST', '/api/shop/buy', { kind: 'face', id: ':P', currency: 'pieces' });
  const appearance = { face: ':P', bio: 'A disposable account for the local Meltiew preview.', colors: { torso: '#ab94c4' } };
  if (withRemodels) {
    const galleryIds = ['cap', 'catears', 'headphones', 'flower', 'sunglasses', 'scarf', 'backpack', 'wings'];
    const record = db.prepare("INSERT OR IGNORE INTO owned_items (user_id, kind, item_id, source, created_at) VALUES (?, 'accessory', ?, 'preview', ?)");
    for (const id of galleryIds) record.run(primary.user.id, id, Date.now());
    appearance.accessories = ['cap', 'catears', 'scarf', 'backpack'];
    fixtures.galleryIds = galleryIds;
    fixtures.wearing = appearance.accessories;
  }
  await put('PATCH', '/api/me', appearance);
  await put('POST', '/api/friends/request', { user_id: primary.user.id }, seller.token);
  await put('POST', '/api/friends/accept', { user_id: seller.user.id });
  Object.assign(fixtures, { seller: seller.user.id, wardrobe, groups: [group.community.id, community.community.id] });
  if (membership) {
    seedPreviewMembership(db, seller.user.id, membership.addUtcMonths);
    if (plusDemo) seedPreviewMembership(db, primary.user.id, membership.addUtcMonths);
    const workshop = await put('POST', '/api/studio/places',
      { name: 'Courtyard Workshop', community_id: group.community.id });
    await put('PATCH', '/api/studio/places/' + workshop.place.id, { visibility: 'public' });
    for (const id of [fixtures.place.id, workshop.place.id]) {
      await nativeVisit(port, fixtures.token, id, version);
      await nativeVisit(port, seller.token, id, version);
    }
    fixtures.membership = { active: plusDemo, workshop: workshop.place.id };
  }
}


async function check(port, bound, password, { place, asset, wardrobe, groups, seller, galleryIds, wearing, membership }) {
  assert.equal(bound.address, host);
  const health = await api(port, '/api/health');
  assert.equal(health.email_signup, false);
  assert.equal(health.users, wardrobe ? 2 : 1);
  const mail = await localRequest(port, '/api/email/code', { method: 'POST', body: {} });
  assert.equal(JSON.parse(mail.body).error, 'mail_off');
  const login = await api(port, '/api/login', { method: 'POST', body: { username, password } });
  assert.equal(login.user.username, username);
  const { places } = await api(port, '/api/studio/places', { token: login.token });
  assert.equal(places.length, membership ? 3 : 2);
  assert.equal(places.find((p) => p.id === place.id)?.visibility, 'public');
  assert.equal(places.find((p) => p.name === 'Studio Draft')?.visibility, 'private');
  const { melt } = await api(port, '/api/studio/places/' + place.id, { token: login.token });
  const sequence = [];
  function visit(node) {
    sequence.push(node);
    for (const child of node.k || []) visit(child);
  }
  for (const child of melt.tree.k) visit(child);
  const beam = sequence.find(node => node.c === 'Beam' && node.n === 'Canopy Cable');
  assert.ok(beam);
  const first = sequence[beam.p.Attachment0.$ref - 1];
  const second = sequence[beam.p.Attachment1.$ref - 1];
  assert.equal(first.c, 'Attachment');
  assert.equal(second.c, 'Attachment');
  assert.notEqual(first, second);
  const fixture = await localRequest(port, asset.url);
  assert.equal(fixture.status, 200);
  assert.equal(fixture.body.toString('base64'), tilePng);
  if (wardrobe) {
    const appearance = await api(port, '/api/me', { token: login.token });
    assert.equal(appearance.user.face, ':P');
    assert.deepEqual(appearance.user.clothes, [wardrobe[0]]);
    assert.equal(appearance.user.wallet.pieces, membership?.active ? 50 : 40);
    assert.ok(appearance.user.wallet.orbs >= 125);
    if (galleryIds) {
      assert.deepEqual(appearance.user.accessories, wearing);
      assert.ok(galleryIds.every(id => appearance.user.owned.accessories.includes(id)));
      const { items: accessories } = await api(port, '/api/accessories');
      assert.equal(accessories.length, 18);
      assert.ok(accessories.every(item => item.parts.length && item.render.revision === 1 && item.render.parts.length));
    }
    const { items } = await api(port, '/api/clothing', { token: login.token });
    assert.deepEqual(items.map(i => i.id).sort(), wardrobe.slice().sort());
    assert.equal(items.find(i => i.id === wardrobe[0])?.owned, true);
    assert.equal(items.find(i => i.id === wardrobe[1])?.owned, false);
    assert.equal((await api(port, '/api/communities/mine', { token: login.token })).communities[0]?.id, groups[0]);
    assert.equal((await api(port, '/api/communities?q=Signal', { token: login.token })).communities[0]?.id, groups[1]);
    assert.equal((await api(port, '/api/friends', { token: login.token })).friends[0]?.id, seller);
    if (membership) {
      const paid = await api(port, '/api/me/plus', { token: login.token });
      assert.equal(paid.active, membership.active);
      assert.equal(paid.checkout_enabled, false);
      assert.equal(paid.daily.granted, membership.active ? 12 : 2);
      assert.equal(paid.daily.limit, membership.active ? 12 : 2);
      assert.deepEqual(paid.plans.map(p => p.price_minor), [10000, 70000]);
      assert.equal(paid.renewal, 'manual');
      const own = await api(port, '/api/studio/places/' + place.id + '/visit-rewards', { token: login.token });
      const shared = await api(port, '/api/studio/places/' + membership.workshop + '/visit-rewards', { token: login.token });
      assert.equal(own.destination, 'wallet');
      assert.equal(shared.destination, 'community_bank');
      assert.equal(own.available_pieces, 1);
      assert.equal(shared.available_pieces, 1);
    }
  }
  const page = await localRequest(port, '/place/' + place.id);
  assert.equal(page.status, 200);
  assert.ok(page.body.includes('/preview.js'));
  assert.ok(!page.body.includes('https://'));
  assert.match(page.headers['content-security-policy'], /connect-src 'self' ws:\/\/127\.0\.0\.1:/);
}

function quote(s) {
  return "'" + s.replaceAll("'", "'\\''") + "'";
}

async function openNativeMenu(app, binary, profile, url, token, stopped) {
  const paths = Object.fromEntries(['home', 'data', 'config', 'cache', 'state'].map(name => [name, join(profile, name)]));
  for (const dir of Object.values(paths)) mkdirSync(dir, { recursive: true, mode: 0o700 });
  const sessionDir = join(paths.data, 'godot', 'app_userdata', 'Meltiew');
  mkdirSync(sessionDir, { recursive: true, mode: 0o700 });
  writeFileSync(join(sessionDir, 'session.cfg'), '[auth]\n\ntoken=' + JSON.stringify(token) + '\n', { mode: 0o600, flag: 'wx' });
  if (values.lang) writeFileSync(join(sessionDir, 'settings.cfg'), '[settings]\n\nlang=' + JSON.stringify(values.lang) + '\n', { mode: 0o600, flag: 'wx' });
  const env = {
    ...process.env,
    HOME: paths.home,
    XDG_DATA_HOME: paths.data,
    XDG_CONFIG_HOME: paths.config,
    XDG_CACHE_HOME: paths.cache,
    XDG_STATE_HOME: paths.state,
  };
  if (!env.XAUTHORITY && process.env.HOME && env.DISPLAY) env.XAUTHORITY = join(process.env.HOME, '.Xauthority');

  let sawMenu;
  const menuReady = new Promise(resolveMenu => { sawMenu = resolveMenu; });
  const observe = (req, res) => {
    if (req.method === 'GET' && req.url?.split('?')[0] === '/api/places' && req.headers['x-client'] === 'app') {
      res.once('finish', () => { if (res.statusCode === 200) sawMenu(); });
    }
  };
  if (values.check) app.server.prependListener('request', observe);

  const args = ['--xr-mode', 'off'];
  if (values.check) args.push('--headless');
  args.push('--', '--vr-tried', '--server=' + url);
  const child = spawn(binary, args, { cwd: dirname(binary), env, stdio: 'inherit' });
  const ended = new Promise((resolveExit, reject) => {
    child.once('error', reject);
    child.once('exit', (code, signal) => resolveExit({ code, signal }));
  });
  let timer;
  try {
    if (values.check) {
      await Promise.race([
        menuReady,
        ended.then(({ code, signal }) => { throw new Error('Client exited before Home: ' + (signal || code)); }),
        new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('Client did not load Home in 20 seconds.')), 20000); }),
      ]);
      console.log('Verified native Meltiew Home with an isolated local demo profile.');
    } else {
      console.log('Opening the native Meltiew menu with a temporary local demo profile. Close the app to stop this preview.');
      const result = await Promise.race([ended, stopped.then(() => null)]);
      if (result && result.code !== 0 && !['SIGINT', 'SIGTERM'].includes(result.signal)) {
        throw new Error('Native client exited with ' + (result.signal || result.code));
      }
    }
  } finally {
    clearTimeout(timer);
    app.server.off('request', observe);
    if (child.pid && child.exitCode === null && child.signalCode === null) {
      child.kill('SIGTERM');
      const hardStop = setTimeout(() => child.kill('SIGKILL'), 2500);
      try { await ended.catch(() => {}); } finally { clearTimeout(hardStop); }
    }
  }
}

async function main() {
  const port = Number(values.port);
  if (!/^\d{1,5}$/.test(values.port) || (port !== 0 && (port < 1024 || port > 65535))) {
    throw new Error('Use --port=0 for an automatic port, or a port from 1024 to 65535.');
  }
  for (const name of Object.keys(process.env)) {
    if (name.startsWith('MELTIEW_') || name.startsWith('ROLLYPAY_')) delete process.env[name];
  }

  const dir = mkdtempSync(join(tmpdir(), 'meltiew-preview-'));
  let app;
  let stop;
  const stopped = new Promise((done) => { stop = done; });
  try {
    const publicDir = join(dir, 'public');
    makeWebsite(publicDir);
    process.env.MELTIEW_PUBLIC = publicDir;
    const { startServer } = await import('../server/src/index.js');
    const { templatePlace } = await import('../server/src/studio/places.js');
    const { LATEST_CLIENT } = await import('../server/src/version.js');
    const { LANGUAGE_CODES } = await import('../server/src/languages.js');
    if (values.lang && (!values.menu || !LANGUAGE_CODES.has(values.lang))) throw new Error('Use --lang with --menu and a supported language code, e.g. --lang=ru.');
    app = startServer({ port, host, dbFile: join(dir, 'server', 'preview.db'), owner: 'no preview owner' });
    process.once('SIGINT', stop);
    process.once('SIGTERM', stop);
    await once(app.server, 'listening');
    const bound = app.server.address();
    const url = 'http://' + host + ':' + bound.port;
    const policy = [
      "default-src 'self'", "base-uri 'self'", "connect-src 'self' ws://" + host + ':' + bound.port,
      "style-src 'self' 'unsafe-inline'", "img-src 'self' data: blob:", "media-src 'self' blob:",
      "form-action 'self'", "object-src 'none'", "frame-ancestors 'none'",
    ].join('; ');
    app.server.prependListener('request', (_req, res) => res.setHeader('content-security-policy', policy));

    const exported = rev => join(root, 'client', 'export', LATEST_CLIENT + rev + '-linux', 'Meltiew.x86_64');
    const binary = values.client ? resolve(values.client) : (['-r5', '-r4', '-r3', '-r2'].map(exported).find(path => existsSync(path)) || exported('-r2'));
    const withMembership = binary === exported('-r5') || values['plus-demo'];
    const withRemodels = withMembership || binary === exported('-r4');
    const password = 'preview-' + randomBytes(9).toString('base64url');
    const fixtures = await seed(bound.port, templatePlace, password);
    if (values.menu || withMembership) {
      const membership = withMembership ? await import('../server/src/membership.js') : undefined;
      await nativeFixtures(bound.port, app.db, fixtures, password, {
        withRemodels, membership, plusDemo: values['plus-demo'] === true, version: LATEST_CLIENT,
      });
    }
    if (values.check) await check(bound.port, bound, password, fixtures);
    if (values.check && !values.menu) {
      const subjects = withMembership ? 'sign-in, Plus, visit rewards and Studio assets' : 'sign-in, places, beam links and tiled image';
      console.log('Verified local-only website, ' + subjects + ' on ' + url + '.');
      return;
    }

    const profile = join(dir, 'client');
    if (values.menu) {
      await openNativeMenu(app, binary, profile, url, fixtures.token, stopped);
      return;
    }
    for (const name of ['data', 'config', 'cache']) mkdirSync(join(profile, name), { recursive: true });
    console.log('\nWebsite sign-in: ' + url + '/login');
    console.log('Demo username: ' + username + ' | password: ' + password);
    console.log('Place: ' + url + '/place/' + fixtures.place.id);
    if (withMembership) console.log('Pieces and Meltiew+: ' + url + '/plus');
    console.log('\nLinux client (run in another terminal, with an export from this checkout):');
    console.log(['XDG_DATA_HOME=' + quote(join(profile, 'data')), 'XDG_CONFIG_HOME=' + quote(join(profile, 'config')),
      'XDG_CACHE_HOME=' + quote(join(profile, 'cache')), quote(binary), '--xr-mode off --', '--vr-tried', '--server=' + url].join(' '));
    console.log('\nWebsite Play and external resources are disabled in this preview. Sign into the local client manually.');
    console.log('Preview files: ' + dir + '\nPress Ctrl+C here to stop the server. Each run gets a new preview folder.');
    await stopped;
  } finally {
    process.off('SIGINT', stop);
    process.off('SIGTERM', stop);
    if (app) await app.close();
    if (values.check || values.menu) rmSync(dir, { recursive: true, force: true });
  }
}

if (values.help) {
  console.log('Usage: node tools/preview.mjs [--port=7351] [--client=/path/to/Meltiew.x86_64] [--menu] [--lang=ru] [--plus-demo] [--check]\n'
    + 'Requires Node 22.13+ and the existing server dependencies. Starts a fresh, loopback-only demo.\n'
    + '--client selects the Linux executable. --menu opens the local native Home screen without a browser or manual login.\n'
    + '--plus-demo makes the disposable demo account a synthetic member without payment.\n'
    + '--check verifies the local server; with --menu it verifies Home headlessly and exits.');
} else {
  try {
    await main();
  } catch (error) {
    console.error('Preview failed: ' + error.message);
    process.exitCode = 1;
  }
}
