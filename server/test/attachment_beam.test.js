import { test } from 'node:test';
import assert from 'node:assert/strict';
import { templatePlace, validateMelt } from '../src/studio/places.js';
import { PlaceVM, SCHEMA } from '../src/studio/vm.js';

function fixture() {
  const place = templatePlace('Beam links');
  const ws = place.tree.k.find((n) => n.c === 'Workspace');
  ws.k = [
    { c: 'Beam', n: 'Ribbon', p: { Attachment0: { $ref: 4 }, Attachment1: { $ref: 6 }, Width0: 0.75 } },
    { c: 'Part', n: 'Left', k: [{ c: 'Attachment', n: 'Socket', p: { Position: { $v3: [0, 2, 0] } } }] },
    { c: 'Part', n: 'Right', k: [{ c: 'Attachment', n: 'Socket', p: { Orientation: { $v3: [0, 90, 0] } } }] },
  ];
  return place;
}

test('v1 Beam links are typed file indices, not wire ids or names', () => {
  assert.equal(SCHEMA.classes.Beam.props.Attachment0.ref_class, 'Attachment');
  const saved = validateMelt(fixture());
  assert.equal(saved.version, 1);
  assert.deepEqual(saved.tree.k[0].k[0].p, { Attachment0: { $ref: 4 }, Attachment1: { $ref: 6 }, Width0: 0.75 });

  for (const invalid of [{ $i: '4' }, { $ref: -4 }, { $ref: 4.5 }, { $ref: 7 }, { $ref: '4' }, { $ref: 4, extra: true }, { $ref: 3 }]) {
    const place = fixture();
    place.tree.k[0].k[0].p.Attachment0 = invalid;
    assert.equal(validateMelt(place).tree.k[0].k[0].p.Attachment0, undefined, JSON.stringify(invalid));
  }
});

test('server Luau and a joining client resolve forward Beam endpoints', async () => {
  const place = fixture();
  place.tree.k.find((n) => n.c === 'ServerScriptService').k[0].p.Source = [
    'local beam = workspace.Ribbon',
    'assert(beam.Attachment0 == workspace.Left.Socket)',
    'assert(beam.Attachment1 == workspace.Right.Socket)',
    'assert(beam.Attachment0.Position == Vector3.new(0, 2, 0))',
    'local ok = pcall(function() beam.Attachment0 = workspace.Left end)',
    'assert(not ok and beam.Attachment0 == workspace.Left.Socket)',
    'local clone = beam:Clone()',
    'clone.Name = "A linked clone"',
    'clone.Parent = workspace',
    'assert(clone.Attachment1 == workspace.Right.Socket)',
    'beam.Width1 = 0.9',
    'print("links ready")',
  ].join('\n');

  const server = await PlaceVM.create({ timeLimit: 0.5 });
  const client = await PlaceVM.create({ timeLimit: 0.5 });
  try {
    server.init({ role: 'server', place: validateMelt(place) });
    assert.deepEqual(server.start().filter((o) => o.o === 'print').map((o) => o.msg), ['links ready']);
    const snapshot = server.snapshot();
    const of = (ops, name) => ops.find((o) => o.o === 'new' && o.n === name);
    const left = of(snapshot, 'Left');
    const right = of(snapshot, 'Right');
    const a0 = snapshot.find((o) => o.c === 'Attachment' && o.parent === left.id);
    const a1 = snapshot.find((o) => o.c === 'Attachment' && o.parent === right.id);
    const ribbon = of(snapshot, 'Ribbon');
    assert.ok(snapshot.indexOf(ribbon) < snapshot.indexOf(a0) && snapshot.indexOf(ribbon) < snapshot.indexOf(a1));
    assert.deepEqual(ribbon.p.Attachment0, { $i: a0.id });
    assert.deepEqual(ribbon.p.Attachment1, { $i: a1.id });

    client.init({ role: 'client', userId: 7 });
    const halfway = snapshot.indexOf(a0);
    client.dispatch(snapshot.slice(0, halfway));
    assert.equal(of(client.snapshot(), 'Ribbon').p?.Attachment0, undefined);
    client.dispatch(snapshot.slice(halfway));
    client.start();
    const local = of(client.snapshot(), 'Ribbon');
    assert.deepEqual(local.p.Attachment0, { $i: a0.id });
    assert.deepEqual(local.p.Attachment1, { $i: a1.id });
    assert.equal(local.p.Width1, 0.9);
    assert.deepEqual(of(client.snapshot(), 'A linked clone').p.Attachment1, { $i: a1.id });
    client.dispatch([{ o: 'del', id: a1.id }]);
    assert.equal(of(client.snapshot(), 'Ribbon').p.Attachment1, undefined);
  } finally {
    client.close();
    server.close();
  }
});
