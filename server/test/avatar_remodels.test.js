import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import { CATALOG, cleanWorn } from '../src/accessories.js';
import { priceOf } from '../src/economy.js';

const stock = JSON.parse(readFileSync(new URL('../src/accessories.json', import.meta.url), 'utf8'));
const visual = JSON.parse(readFileSync(new URL('../src/accessory_remodels.json', import.meta.url), 'utf8'));
const allowed = new Set(['box', 'prism', 'sphere', 'cylinder', 'cone', 'torus', 'capsule', 'extrude', 'tube', 'loft', 'group']);
const walk = parts => parts.flatMap(part => part.shape === 'group' ? [part, ...walk(part.parts)] : [part]);

test('all bundled cosmetics retain the original catalogue wire data and economy', () => {
  assert.equal(visual.revision, 1);
  assert.equal(CATALOG.max_worn, stock.max_worn);
  assert.deepEqual(CATALOG.slots, stock.slots);
  assert.equal(CATALOG.items.length, 18);
  assert.deepEqual(Object.keys(visual.models).sort(), stock.items.map(i => i.id).sort());
  for (const i of CATALOG.items) {
    const original = stock.items.find(x => x.id === i.id);
    const { render, ...existing } = i;
    assert.deepEqual(existing, original);
    assert.deepEqual(priceOf('accessory', i.id), original.price ?? null);
    assert.equal(render.revision, 1);
    assert.deepEqual(render.parts, visual.models[i.id]);
    assert.notDeepEqual(render.parts, original.parts);
    for (const p of walk(render.parts)) {
      assert.ok(allowed.has(p.shape), i.id + ' uses a supported shape');
      if (p.pos) assert.ok(p.pos.length === 3 && p.pos.every(Number.isFinite));
    }
  }
  assert.deepEqual(cleanWorn(['cap', 'headphones', 'crown', 'heartglasses', 'wings']), ['headphones', 'crown', 'heartglasses', 'wings']);
});

test('native and local website use identical authored data', () => {
  const bundled = readFileSync(new URL('../../client/assets/accessory_remodels.json', import.meta.url));
  assert.deepEqual(bundled, readFileSync(new URL('../src/accessory_remodels.json', import.meta.url)));
  assert.deepEqual(readFileSync(new URL('../../client/assets/accessories.json', import.meta.url)),
    readFileSync(new URL('../src/accessories.json', import.meta.url)));
});

class Vector3 {
  constructor(x, y, z) { Object.assign(this, { x, y, z }); }
  cross(v) {
    const { x, y, z } = this;
    this.x = y*v.z-z*v.y;
    this.y = z*v.x-x*v.z;
    this.z = x*v.y-y*v.x;
    return this;
  }
  normalize() {
    const l = Math.hypot(this.x,this.y,this.z) || 1;
    this.x/=l; this.y/=l; this.z/=l;
    return this;
  }
}
class BufferGeometry {
  constructor() { this.attributes = {}; }
  setAttribute(name, a) { this.attributes[name] = a; return this; }
  setIndex(indices) { this.indices = indices; return this; }
}
class Float32BufferAttribute {
  constructor(data, n) { this.data = data; this.itemSize = n; }
}

test('web renderer builds correctly wound, finite beveled lofts for the actual catalog', () => {
  const source = readFileSync(new URL('../public/app.js', import.meta.url), 'utf8');
  const a = source.indexOf('function loftGeometry(THREE, p)');
  const b = source.indexOf('// A flat outline', a);
  assert.ok(a >= 0 && b > a);
  const fn = runInNewContext(source.slice(a,b) + '\nloftGeometry');
  const THREE = { Vector3, BufferGeometry, Float32BufferAttribute };
  let sampled = 0;
  for (const item of CATALOG.items) {
    for (const p of walk(item.render.parts).filter(p => p.shape === 'loft')) {
      const g = fn(THREE, p);
      assert.ok(g, item.id);
      const positions = g.attributes.position.data;
      const normals = g.attributes.normal.data;
      assert.equal(positions.length, normals.length);
      assert.ok(positions.length >= p.rings.length * 8 * 3);
      assert.ok(positions.every(Number.isFinite));
      assert.ok(normals.every(Number.isFinite));
      assert.ok(g.indices.length > 0 && g.indices.every(x => Number.isInteger(x) && x >= 0 && x < positions.length/3));
      const world = i => positions.slice(i*3,i*3+3);
      for (let i=0; i<g.indices.length; i+=3) {
        const [x,y,z] = g.indices.slice(i,i+3);
        const u = world(x), v = world(y), w = world(z), n = normals.slice(x*3,x*3+3);
        const tangent = new Vector3(v[0]-u[0],v[1]-u[1],v[2]-u[2]);
        tangent.cross(new Vector3(w[0]-u[0],w[1]-u[1],w[2]-u[2]));
        assert.ok(tangent.x*n[0]+tangent.y*n[1]+tangent.z*n[2] >= -0.003, item.id + ' flips a display face');
      }
      sampled++;
    }
  }
  assert.ok(sampled > 25);
});
