import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PlaceVM, RUNTIME_SOURCE, SCHEMA } from '../src/studio/vm.js';
import { templatePlace, validateMelt } from '../src/studio/places.js';

const v = (x, y, z) => ({ $v3: [x, y, z] });
const service = (m, name) => m.tree.k.find(node => node.c === name);
const leaf = (c, n, p = {}, k = []) => ({ c, n, p, k });
const script = (m, source) => { service(m, 'ServerScriptService').k = [leaf('Script', 'Spec', { Source: source })]; };
const lines = ops => ops.filter(op => op.o === 'print');
const findNew = (ops, name) => ops.find(op => op.o === 'new' && op.n === name);

function printed(ops, message) {
  const logs = lines(ops);
  assert.deepEqual(logs.filter(line => line.level === 'error'), []);
  assert.ok(logs.some(line => line.msg === message), JSON.stringify(logs));
}

async function makeVM(t) {
  const vm = await PlaceVM.create();
  t.after(() => vm.close());
  return vm;
}

test('server and app ship identical Luau and schema', () => {
  assert.equal(readFileSync(new URL('../../client/studio/runtime/runtime.luau', import.meta.url), 'utf8'), RUNTIME_SOURCE);
  assert.deepEqual(JSON.parse(readFileSync(new URL('../../client/studio/runtime/classes.json', import.meta.url), 'utf8')), SCHEMA);
});

test('named and generic attribute signals preserve values, clone state and VM-local privacy', async t => {
  const vm = await makeVM(t);
  const melt = templatePlace('Attributes');
  script(melt, `
    local item = workspace.Baseplate
    local signal = item:GetAttributeChangedSignal("Open")
    assert(signal == item:GetAttributeChangedSignal("Open"))
    assert(signal ~= item:GetAttributeChangedSignal("Offset"))
    local changes, count, legacy = {}, 0, 0
    local c = signal:Connect(function(...)
      assert(select("#", ...) == 0)
      count += 1
    end)
    item.AttributeChanged:Connect(function(...)
      assert(select("#", ...) == 1)
      table.insert(changes, ...)
    end)
    item.Changed:Connect(function()
      legacy += 1
    end)
    item:SetAttribute("Open", false)
    item:SetAttribute("Open", false)
    assert(count == 1 and #changes == 1 and legacy == 2)
    assert(item:GetAttributes().Open == false)
    local offset = Vector3.new(1, 2, 3)
    item:SetAttribute("Offset", offset)
    item:SetAttribute("Offset", Vector3.new(1, 2, 3))
    offset.X = 30
    local detached = item:GetAttributes()
    detached.Offset.Y = 50
    detached.Open = true
    assert(item:GetAttribute("Offset") == Vector3.new(1, 2, 3))
    assert(item:GetAttribute("Open") == false)
    local copy = item:Clone()
    assert(copy:GetAttribute("Open") == false)
    assert(copy:GetAttribute("Offset") == Vector3.new(1, 2, 3))
    copy:SetAttribute("Open", true)
    assert(item:GetAttribute("Open") == false)
    item:SetAttribute("Open", nil)
    item:SetAttribute("Open", nil)
    assert(item:GetAttributes().Open == nil)
    assert(count == 2 and #changes == 3 and legacy == 6)
    assert(changes[1] == "Open" and changes[2] == "Offset" and changes[3] == "Open")
    item:SetAttribute("PrivateFixture", "LOCAL_ONLY_MARKER")
    item:Destroy()
    assert(not c.Connected)
    print("attribute parity passed")
  `);
  const ops = [...vm.init({ role: 'server', place: validateMelt(melt), seed: 1 }), ...vm.start()];
  printed(ops, 'attribute parity passed');
  assert.ok(!JSON.stringify([...ops, ...vm.snapshot()]).includes('LOCAL_ONLY_MARKER'));
});

test('descendant events report actual membership changes and preserve removal timing', async t => {
  const vm = await makeVM(t);
  const melt = templatePlace('Hierarchy');
  script(melt, `
    local old = Instance.new("Folder", workspace)
    local to = Instance.new("Folder", workspace)
    local branch = Instance.new("Folder", old)
    local twig = Instance.new("Folder", branch)
    local leaf = Instance.new("Part", twig)
    local removed, added = {}, {}
    local rootAdded = 0
    local rootRemoved = 0
    workspace.DescendantAdded:Connect(function() rootAdded += 1 end)
    workspace.DescendantRemoving:Connect(function() rootRemoved += 1 end)
    old.DescendantRemoving:Connect(function(node)
      assert(node:IsDescendantOf(old))
      assert(not pcall(function() node.Parent = workspace end))
      table.insert(removed, node)
    end)
    to.DescendantAdded:Connect(function(node)
      assert(node:IsDescendantOf(to))
      table.insert(added, node)
    end)
    local ancestry = 0
    leaf.AncestryChanged:Connect(function(node, parent)
      assert(node == branch and (parent == to or parent == nil))
      ancestry += 1
    end)
    branch.Parent = to
    assert(#added == 3 and #removed == 3)
    assert(added[1] == branch and added[2] == twig and added[3] == leaf)
    assert(removed[1] == branch and removed[2] == twig and removed[3] == leaf)
    assert(rootAdded == 0 and rootRemoved == 0 and ancestry == 1)
    branch.Parent = nil
    assert(rootRemoved == 3 and rootAdded == 0 and ancestry == 2)
    print("hierarchy parity passed")
  `);
  printed([...vm.init({ role: 'server', place: validateMelt(melt) }), ...vm.start()], 'hierarchy parity passed');
});

test('model extents encompass rotated nested BaseParts in world axes', async t => {
  const vm = await makeVM(t);
  const melt = templatePlace('Extents');
  service(melt, 'Workspace').k.push(leaf('Model', 'Fixture', {}, [
    leaf('Part', 'Left', { Position: v(1, 3, -2), Size: v(4, 2, 2), Rotation: v(0, 90, 0) }),
    leaf('Model', 'Submodel', {}, [
      leaf('Part', 'Right', { Position: v(9, 1, 6), Size: v(2, 4, 2), Rotation: v(0, 0, 90) }),
      leaf('Text3D', 'OutlierText', { Position: v(900, 600, 800) }),
    ]),
  ]));
  script(melt, `
    local model = workspace.Fixture
    local expected = Vector3.new(11, 4, 11)
    assert((model:GetExtentsSize() - expected).Magnitude < 0.00001)
    model:TranslateBy(Vector3.new(37, -5, 200))
    assert((model:GetExtentsSize() - expected).Magnitude < 0.00001)
    assert(Instance.new("Model"):GetExtentsSize() == Vector3.new(0, 0, 0))
    print("extents parity passed")
  `);
  printed([...vm.init({ role: 'server', place: validateMelt(melt) }), ...vm.start()], 'extents parity passed');
});

test('typed Beam endpoints persist, resolve forward across wire batches, and follow scope', async t => {
  const server = await makeVM(t);
  const client = await makeVM(t);
  const melt = templatePlace('Beam refs');
  const beam = leaf('Beam', 'Span');
  const bad = leaf('Beam', 'BadSpan');
  const scoped = leaf('Beam', 'ScopedSpan');
  const privateEndpoint = leaf('Attachment', 'ScriptChild');
  const anchorLeft = leaf('Attachment', 'AnchorLeft');
  const anchorRight = leaf('Attachment', 'AnchorRight');
  const right = leaf('Part', 'Right', { Position: v(8, 2, 0) }, [anchorRight]);
  service(melt, 'Workspace').k.push(leaf('Model', 'Bridge', {}, [
    beam, bad, leaf('Part', 'Left', { Position: v(0, 2, 0) }, [anchorLeft]), right, scoped,
  ]));
  service(melt, 'Workspace').k.push(leaf('Script', 'HiddenWorkspaceScript', {
    Source: 'print("existing Workspace Script ran")',
  }, [privateEndpoint]));
  const order = [];
  function descend(node) {
    for (const child of node.k || []) {
      order.push(child);
      descend(child);
    }
  }
  descend(melt.tree);
  beam.p.Attachment0 = { $ref: order.indexOf(anchorLeft) + 1 };
  beam.p.Attachment1 = { $ref: order.indexOf(anchorRight) + 1 };
  bad.p.Attachment0 = { $ref: order.indexOf(right) + 1 };
  bad.p.Attachment1 = { $i: '42' };
  scoped.p.Attachment0 = { $ref: order.indexOf(privateEndpoint) + 1 };
  const clean = validateMelt(melt);
  const root = service(clean, 'Workspace').k.find(node => node.n === 'Bridge');
  assert.deepEqual(root.k[0].p, beam.p);
  assert.equal(root.k[1].p, undefined);

  script(clean, `
    local bridge = workspace.Bridge
    local beam = bridge.Span
    assert(beam.Attachment0 == bridge.Left.AnchorLeft)
    assert(beam.Attachment1 == bridge.Right.AnchorRight)
    assert(bridge.BadSpan.Attachment0 == nil and bridge.BadSpan.Attachment1 == nil)
    local scriptChild = workspace.HiddenWorkspaceScript.ScriptChild
    assert(bridge.ScopedSpan.Attachment0 == scriptChild)
    task.delay(0.2, function() scriptChild.Parent = bridge.Right end)
    local clone = bridge:Clone()
    assert(clone.Span.Attachment0 == clone.Left.AnchorLeft)
    assert(clone.Span.Attachment0 ~= beam.Attachment0)
    assert(clone.Span.Attachment1 == clone.Right.AnchorRight)
    local valid = pcall(function() beam.Attachment1 = bridge.Right end)
    assert(not valid and beam.Attachment1 == bridge.Right.AnchorRight)
    workspace.Baseplate:SetAttribute("Privacy", "local server state")
    task.delay(0.1, function()
      local delayed = Instance.new("Attachment", game:GetService("ServerStorage"))
      delayed.Name = "LateAnchor"
      beam.Attachment1 = delayed
      task.wait(0.1)
      delayed.Parent = bridge.Right
      task.wait(0.1)
      delayed:Destroy()
      assert(beam.Attachment1 == nil)
    end)
    print("server Beam refs passed")
  `);
  service(clean, 'StarterPlayer').k[0].k = [leaf('LocalScript', 'Observer', { Source: `
    local model = workspace.Bridge
    local beam = model.Span
    assert(beam.Attachment0 == model.Left.AnchorLeft)
    assert(beam.Attachment1 == model.Right.AnchorRight)
    assert(model.ScopedSpan.Attachment0 == nil)
    assert(workspace:FindFirstChild("HiddenWorkspaceScript") == nil)
    assert(workspace.Baseplate:GetAttribute("Privacy") == nil)
    beam:GetPropertyChangedSignal("Attachment1"):Connect(function()
      local a = beam.Attachment1
      print(a and a.Name or "endpoint cleared")
    end)
    print("client Beam refs passed")
  ` })];
  const boot = [...server.init({ role: 'server', place: clean }), ...server.start()];
  printed(boot, 'server Beam refs passed');
  printed(boot, 'existing Workspace Script ran');
  server.dispatch([{ e: 'player_add', userId: 20, name: 'fixture', display: 'Fixture', lang: 'en' }]);
  const snapshot = server.snapshot();
  const span = findNew(snapshot, 'Span');
  const scopedSpan = findNew(snapshot, 'ScopedSpan');
  assert.equal(scopedSpan.p.Attachment0, undefined);
  assert.equal(findNew(snapshot, 'HiddenWorkspaceScript'), undefined);
  assert.equal(findNew(snapshot, 'ScriptChild'), undefined);
  const a = findNew(snapshot, 'AnchorLeft');
  const b = findNew(snapshot, 'AnchorRight');
  assert.ok(snapshot.indexOf(span) < snapshot.indexOf(a));
  assert.deepEqual(span.p.Attachment0, { $i: a.id });
  assert.deepEqual(span.p.Attachment1, { $i: b.id });
  assert.ok(!JSON.stringify(snapshot).includes('local server state'));

  client.init({ role: 'client', userId: 20 });
  const split = snapshot.indexOf(a);
  client.dispatch(snapshot.slice(0, split));
  const bindings = client.dispatch(snapshot.slice(split));
  assert.ok(bindings.some(op => op.o === 'set' && op.id === span.id && op.k === 'Attachment0' && op.v?.$i === a.id));
  printed(client.start(), 'client Beam refs passed');

  const hide = server.step(0.11);
  assert.equal(findNew(hide, 'LateAnchor'), undefined);
  const hiddenUpdate = hide.find(op => op.o === 'set' && op.id === span.id && op.k === 'Attachment1');
  assert.ok(hiddenUpdate && hiddenUpdate.v == null);
  printed(client.dispatch(hide), 'endpoint cleared');

  const publish = server.step(0.11);
  const late = findNew(publish, 'LateAnchor');
  const unhidden = findNew(publish, 'ScriptChild');
  assert.ok(late && unhidden);
  assert.ok(publish.some(op => op.o === 'set' && op.id === scopedSpan.id && op.k === 'Attachment0' && op.v?.$i === unhidden.id));
  assert.ok(publish.some(op => op.o === 'set' && op.id === span.id && op.k === 'Attachment1' && op.v?.$i === late.id));
  printed(client.dispatch(publish), 'LateAnchor');

  const destroy = server.step(0.11);
  assert.ok(destroy.some(op => op.o === 'del' && op.id === late.id));
  printed(client.dispatch(destroy), 'endpoint cleared');

  client.dispatch([{ o: 'set', id: span.id, k: 'Attachment1', v: { $i: 'future-attachment' } }]);
  printed(client.dispatch([{ o: 'set', id: span.id, k: 'Attachment1', v: { $i: b.id } }]), 'AnchorRight');
  const obsolete = client.dispatch([{ o: 'new', c: 'Attachment', n: 'StaleTarget', id: 'future-attachment', parent: findNew(snapshot, 'Right').id }]);
  assert.ok(!obsolete.some(op => op.o === 'set' && op.id === span.id && op.k === 'Attachment1'));
});
