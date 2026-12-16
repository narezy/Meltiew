import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { templatePlace, validateMelt } from '../src/studio/places.js';
import { PlaceVM, SCHEMA } from '../src/studio/vm.js';

test('placeables use the same schema in Studio and the server', () => {
  const packed = readFileSync(new URL('../../client/studio/runtime/classes.json', import.meta.url), 'utf8');
  assert.deepEqual(JSON.parse(packed), SCHEMA);
  assert.equal(SCHEMA.classes.Ladder.base, 'BasePart');
  assert.equal(SCHEMA.classes.Texture.base, 'Decal');
});

test('placeable objects keep edited properties in version 1 and run in Luau', async () => {
  const melt = templatePlace('Placeable objects');
  const workspace = melt.tree.k.find((n) => n.c === 'Workspace');
  const wall = {
    c: 'Part', n: 'Wall', k: [{
      c: 'Texture', n: 'Tile', p: {
        Texture: 'asset://tiles', Face: 'Front', StudsPerTileU: 3, StudsPerTileV: 4, OffsetStudsU: -1,
        Color3: { $c3: '#ffccaa' }, Extra: true,
      },
    }],
  };
  workspace.k.push(wall, { c: 'Ladder', n: 'Ladder', p: { RungSpacing: 0.8, Position: { $v3: [0, 3, -4] } } });
  melt.tree.k.find((n) => n.c === 'ServerScriptService').k[0].p.Source = [
    'local ladder = workspace.Ladder',
    'assert(ladder:IsA("BasePart") and ladder.Climbable and ladder.Anchored)',
    'assert(ladder.RungSpacing == 0.8)',
    'ladder.RungSpacing = 1.15',
    'local tile = workspace.Wall.Tile',
    'assert(tile:IsA("Decal") and tile.Face == Enum.NormalId.Front)',
    'assert(tile.StudsPerTileU == 3 and tile.StudsPerTileV == 4 and tile.OffsetStudsU == -1)',
    'tile.OffsetStudsV = 0.5',
    'local spawned = Instance.new("Ladder", workspace)',
    'spawned.Name = "SpawnedLadder"',
    'local created = Instance.new("Texture", workspace.Wall)',
    'created.Name = "SpawnedTexture"',
    'created.StudsPerTileU = 0',
    'assert(created.StudsPerTileU == 0.05)',
    'print("placeable objects ready")',
  ].join('\n');

  const saved = validateMelt(JSON.parse(JSON.stringify(melt)));
  assert.equal(saved.format, 'melt');
  assert.equal(saved.version, 1);
  const savedWorkspace = saved.tree.k.find((n) => n.c === 'Workspace');
  const { Extra: _extra, ...expectedProps } = wall.k[0].p;
  assert.deepEqual(savedWorkspace.k.find((n) => n.n === 'Wall').k[0].p, expectedProps);
  assert.deepEqual(savedWorkspace.k.find((n) => n.n === 'Ladder').p, { RungSpacing: 0.8, Position: { $v3: [0, 3, -4] } });

  const vm = await PlaceVM.create({ timeLimit: 0.5 });
  try {
    vm.init({ role: 'server', place: saved, seed: 1 });
    const output = vm.start().filter((o) => o.o === 'print').map((o) => o.msg);
    assert.deepEqual(output, ['placeable objects ready']);
    const snapshot = vm.snapshot();
    const byName = (name) => snapshot.find((o) => o.n === name);
    assert.equal(byName('Ladder').p.RungSpacing, 1.15);
    assert.equal(byName('Tile').parent, byName('Wall').id);
    assert.equal(byName('Tile').p.OffsetStudsV, 0.5);
    assert.equal(byName('SpawnedLadder').c, 'Ladder');
    assert.equal(byName('SpawnedTexture').p.StudsPerTileU, 0.05);
  } finally {
    vm.close();
  }
});

test('legacy .marp block and decal still validate without a migration', () => {
  const old = {
    format: 'marp', version: 1,
    tree: { c: 'DataModel', k: [{
      c: 'Workspace', k: [{
        c: 'Part', n: 'Old block', p: { Shape: 'Block' },
        k: [{ c: 'Decal', n: 'Old decal', p: { Texture: 'asset://old', Face: 'Top' } }],
      }],
    }] },
  };
  const clean = validateMelt(old);
  assert.equal(clean.version, 1);
  assert.deepEqual(clean.tree, old.tree);
});
