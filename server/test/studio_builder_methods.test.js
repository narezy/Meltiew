import { test } from 'node:test';
import assert from 'node:assert/strict';
import { PlaceVM } from '../src/studio/vm.js';
import { templatePlace, validateMelt } from '../src/studio/places.js';

test('Studio Luau translates nested geometry and returns independent attribute keys', async (t) => {
  const vm = await PlaceVM.create();
  t.after(() => vm.close());
  const melt = templatePlace('Workshop');
  melt.tree.k.find(n => n.c === 'Workspace').k.push({
    c: 'Model', n: 'Bridge', k: [
      { c: 'Part', n: 'Deck', p: { Position: { $v3: [0, 1, 0] } } },
      { c: 'Model', n: 'Nested', k: [{ c: 'Text3D', n: 'Sign', p: { Position: { $v3: [1, 2, 3] } } }] },
    ],
  });
  melt.tree.k.find(n => n.c === 'ServerScriptService').k = [{ c: 'Script', n: 'Builder', p: { Source: `
    local bridge = workspace.Bridge
    assert(next(bridge:GetAttributes()) == nil)
    bridge:SetAttribute("Quality", 2)
    bridge:SetAttribute("Enabled", false)
    local attrs = bridge:GetAttributes()
    assert(attrs.Quality == 2 and attrs.Enabled == false)
    attrs.Quality = 9
    assert(bridge:GetAttribute("Quality") == 2)
    bridge:SetAttribute("Quality", nil)
    assert(bridge:GetAttributes().Quality == nil)
    bridge:TranslateBy(Vector3.new(10, -1, 2))
    print("workshop passed")
  ` } }];
  const output = [...vm.init({ role: 'server', place: validateMelt(melt), seed: 1 }), ...vm.start(), ...vm.step(0.05)];
  const items = vm.snapshot();
  assert.ok(output.some(o => o.o === 'print' && o.msg === 'workshop passed'), JSON.stringify(output.filter(o => o.o === 'print')));
  assert.deepEqual(items.find(o => o.n === 'Deck').p.Position.$v3, [10, 0, 2]);
  assert.deepEqual(items.find(o => o.n === 'Sign').p.Position.$v3, [11, 1, 5]);
  assert.deepEqual(items.find(o => o.n === 'Baseplate').p.Position.$v3, [0, -0.5, 0]);
});
