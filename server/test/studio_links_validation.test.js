import assert from 'node:assert/strict';
import { test } from 'node:test';
import { once } from 'node:events';
import { startServer } from '../src/index.js';
import { validateMelt } from '../src/studio/places.js';
import { LATEST_CLIENT } from '../src/version.js';

function fixture(endpoints) {
  const beam = { c: 'Beam', n: 'Cable', p: { ...endpoints, Width0: 0.25 } };
  const left = { c: 'Part', n: 'Post', k: [{ c: 'Attachment', n: 'Tip' }] };
  const right = { c: 'Part', n: 'Post', k: [{ c: 'Attachment', n: 'Tip' }] };
  const tree = { c: 'DataModel', k: [{ c: 'Workspace', k: [beam, left, right] }] };
  return { format: 'melt', version: 1, tree };
}

test('place links persist to distinct forward attachments with duplicate names', () => {
  const original = fixture({ Attachment0: { $ref: 4 }, Attachment1: { $ref: 6 } });
  const clean = validateMelt(original);
  assert.equal(clean.version, 1);
  assert.deepEqual(clean.tree.k[0].k[0].p, original.tree.k[0].k[0].p);
  assert.deepEqual(validateMelt(structuredClone(clean)), clean);
});

test('missing, wrongly typed and noncanonical place links are not persisted', () => {
  for (const v of [{ $ref: 3 }, { $ref: 7 }, { $ref: -1 }, { $ref: 4.5 }, { $ref: '4' }, { $i: 'e4' }, { $ref: 4, extra: true }]) {
    const clean = validateMelt(fixture({ Attachment0: v, Attachment1: { $ref: 6 } }));
    assert.deepEqual(clean.tree.k[0].k[0].p, { Attachment1: { $ref: 6 }, Width0: 0.25 });
  }
});


test('an earlier editor can save legacy places, but cannot discard new objects', async (t) => {
  const app = startServer({ port: 0, host: '127.0.0.1', dbFile: ':memory:' });
  t.after(() => app.close());
  await once(app.server, 'listening');
  const base = `http://127.0.0.1:${app.server.address().port}`;
  let token = '';
  async function call(method, route, body, links = false) {
    const headers = { 'content-type': 'application/json', 'x-client': 'app', 'x-client-version': LATEST_CLIENT };
    if (token) headers.authorization = 'Bearer ' + token;
    if (links) headers['x-meltiew-studio'] = 'links-v1';
    const res = await fetch(base + route, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    return { status: res.status, data: await res.json() };
  }
  const register = await call('POST', '/api/register', { username: 'link_preview_melly', password: 'testing123', birthdate: '2000-01-01' });
  assert.equal(register.status, 200);
  token = register.data.token;

  const legacy = await call('POST', '/api/studio/places', { name: 'Historic place' });
  assert.equal(legacy.status, 200);
  const oldPath = '/api/studio/places/' + legacy.data.place.id;
  const oldRead = await call('GET', oldPath);
  assert.equal(oldRead.status, 200);
  assert.equal((await call('PUT', oldPath, { melt: oldRead.data.melt })).status, 200);

  const linked = await call('POST', '/api/studio/places', { name: 'Cable yard', melt: fixture({ Attachment0: { $ref: 4 }, Attachment1: { $ref: 6 } }) }, true);
  assert.equal(linked.status, 200);
  const newPath = '/api/studio/places/' + linked.data.place.id;
  assert.equal((await call('GET', newPath)).status, 412);
  const refused = await call('PUT', newPath, { melt: oldRead.data.melt, force: true });
  assert.equal(refused.status, 412);
  assert.equal(refused.data.error, 'studio_place_needs_links');

  const current = await call('GET', newPath, undefined, true);
  assert.equal(current.status, 200);
  const beam = current.data.melt.tree.k[0].k[0];
  assert.deepEqual(beam.p.Attachment0, { $ref: 4 });
  assert.deepEqual(beam.p.Attachment1, { $ref: 6 });
  assert.equal((await call('PUT', newPath, { melt: current.data.melt }, true)).status, 200);
});
