import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { startServer } from '../src/index.js';
import { LATEST_CLIENT } from '../src/version.js';

test('saved places are private, idempotent and shared across web and app', async (t) => {
  const app = startServer({ port: 0, host: '127.0.0.1', dbFile: ':memory:' });
  t.after(() => app.close());
  await once(app.server, 'listening');
  const base = `http://127.0.0.1:${app.server.address().port}`;
  async function call(method, path, { token, body, client = 'app' } = {}) {
    const headers = { 'content-type': 'application/json', 'x-client': client };
    if (client === 'app') headers['x-client-version'] = LATEST_CLIENT;
    if (token) headers.authorization = 'Bearer ' + token;
    const r = await fetch(base + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    return { status: r.status, data: await r.json() };
  }
  async function register(username) {
    const result = await call('POST', '/api/register', { body: { username, password: 'testing123', birthdate: '2000-01-01' } });
    assert.equal(result.status, 200);
    return result.data.token;
  }
  const a = await register('saved_maker');
  const b = await register('saved_reader');

  assert.equal((await call('GET', '/api/me/saved')).status, 401);
  assert.deepEqual((await call('GET', '/api/me/saved', { token: a })).data.places, []);
  const add = await call('PUT', '/api/places/playground/saved', { token: a });
  assert.deepEqual(add, { status: 200, data: { saved: true } });
  assert.equal((await call('PUT', '/api/places/playground/saved', { token: a, client: 'web' })).status, 200);
  assert.deepEqual((await call('GET', '/api/me/saved', { token: a, client: 'web' })).data.places.map(p => p.id), ['playground']);
  assert.deepEqual((await call('GET', '/api/me/saved', { token: b })).data.places, []);
  assert.equal((await call('GET', '/api/places/playground', { token: a, client: 'web' })).data.place.saved, true);
  assert.equal((await call('GET', '/api/places/playground', { token: b, client: 'web' })).data.place.saved, false);

  const created = await call('POST', '/api/studio/places', { token: a, body: { name: 'Temporary workshop' } });
  assert.equal(created.status, 200);
  const id = created.data.place.id;
  assert.equal((await call('PUT', `/api/places/${id}/saved`, { token: b })).status, 404);
  assert.equal((await call('PATCH', `/api/studio/places/${id}`, { token: a, body: { visibility: 'public' } })).status, 200);
  assert.equal((await call('PUT', `/api/places/${id}/saved`, { token: b })).status, 200);
  assert.deepEqual((await call('GET', '/api/me/saved', { token: b, client: 'web' })).data.places.map(p => p.id), [id]);
  assert.equal((await call('PATCH', `/api/studio/places/${id}`, { token: a, body: { visibility: 'private' } })).status, 200);
  assert.deepEqual((await call('GET', '/api/me/saved', { token: b })).data.places, []);
  assert.deepEqual((await call('DELETE', `/api/places/${id}/saved`, { token: b })).data, { saved: false });
  assert.deepEqual((await call('DELETE', '/api/places/playground/saved', { token: a, client: 'web' })).data, { saved: false });
  assert.equal((await call('GET', '/api/places/playground', { token: a })).data.place.saved, false);
});
