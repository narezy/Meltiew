import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { request } from 'node:http';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

const root = fileURLToPath(new URL('../', import.meta.url));
const { values } = parseArgs({ options: {
  godot: { type: 'string', default: 'godot' },
  project: { type: 'string', default: join(root, 'client') },
  lang: { type: 'string', default: 'en' },
  resolution: { type: 'string', default: '1024x910' },
} });

async function run() {
  const clean = { ...process.env };
  for (const key of Object.keys(clean)) {
    if (key.startsWith('MELTIEW_') || key.startsWith('ROLLYPAY_')) {
      delete process.env[key];
      delete clean[key];
    }
  }
  const dir = mkdtempSync(join(tmpdir(), 'meltiew-shop-test-'));
  let app;
  try {
    const { startServer } = await import('../server/src/index.js');
    app = startServer({ host: '127.0.0.1', port: 0, dbFile: join(dir, 'shop.db'), owner: 'no preview owner' });
    await once(app.server, 'listening');
    const base = 'http://127.0.0.1:' + app.server.address().port;
    const call = async (path, token, body) => {
      const headers = { 'x-client': 'web', 'content-type': 'application/json' };
      if (token) headers.authorization = 'Bearer ' + token;
      return new Promise((resolveResponse, reject) => {
        const req = request(base + path, { method: body === undefined ? 'GET' : 'POST', headers, agent: false }, (res) => {
          const chunks = [];
          res.on('data', (chunk) => chunks.push(chunk));
          res.on('error', reject);
          res.on('end', () => {
            try {
              const data = JSON.parse(Buffer.concat(chunks));
              if (res.statusCode < 200 || res.statusCode >= 300) throw new Error(path + ' ' + res.statusCode + ': ' + data.error);
              resolveResponse(data);
            } catch (error) {
              reject(error);
            }
          });
        });
        req.setTimeout(8000, () => req.destroy(new Error('Local fixture request timed out.')));
        req.on('error', reject);
        req.end(body === undefined ? '' : JSON.stringify(body));
      });
    };
    const register = (username, display_name) => call('/api/register', '', {
      username, display_name, password: 'synthetic-shop-only', birthdate: '2000-01-01',
    });
    const buyer = await register('shopbuyer', 'QA Buyer');
    const maker = await register('shopmaker', 'QA Maker');
    const give = app.db.prepare('UPDATE users SET pieces = ?, orbs = ? WHERE id = ?');
    give.run(60, 500, buyer.user.id);
    give.run(100, 500, maker.user.id);
    const image = readFileSync(join(root, 'client', 'assets', 'clothing_template.png')).toString('base64');
    const { item: free } = await call('/api/studio/clothing', maker.token, {
      name: 'QA Linen Shirt', description: 'A synthetic test shirt.', price: 0, currency: 'pieces', image,
    });
    const { image: imageName } = app.db.prepare('SELECT image FROM clothing WHERE id = ?').get(free.id);
    const insert = app.db.prepare('INSERT INTO clothing (kind, name, description, creator_id, price, image, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)');
    const late = insert.run('shirt', 'QA Distant Stitch', '', maker.user.id, 7, imageName, 1, 1).lastInsertRowid;
    for (let i = 0; i < 41; i++) insert.run('shirt', 'Fixture Shirt ' + i, '', maker.user.id, 5, imageName, i + 2, i + 2);
    const fixture = join(dir, 'fixture.json');
    writeFileSync(fixture, JSON.stringify({ token: buyer.token, lang: values.lang, free_id: free.id, late_id: Number(late) }), { mode: 0o600 });
    const args = ['--headless', '--audio-driver', 'Dummy', '--xr-mode', 'off', '--resolution', values.resolution,
      '--path', resolve(values.project), 'res://tools/shop_catalog_test.tscn', '--', '--server=' + base, '--shop-fixture=' + fixture];
    const child = spawn(values.godot, args, { stdio: 'inherit', env: { ...clean,
      HOME: dir, XDG_DATA_HOME: join(dir, 'data'), XDG_CONFIG_HOME: join(dir, 'config'), XDG_CACHE_HOME: join(dir, 'cache'),
    } });
    const timer = setTimeout(() => child.kill('SIGTERM'), 120000);
    try {
      const [code] = await once(child, 'exit');
      process.exitCode = code === 0 ? 0 : 1;
    } finally {
      clearTimeout(timer);
    }
  } finally {
    if (app) await app.close();
    rmSync(dir, { recursive: true, force: true });
  }
}

await run();
