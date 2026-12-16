extends Node

const STUDIO := preload("res://scenes/studio.tscn")
const AXES := [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]

var _failed := false


func _ready() -> void:
	_run.call_deferred()


func _part(part_name: String, position: Vector3) -> Dictionary:
	return {"c": "Part", "n": part_name, "p": {
		"Position": SValue.encode(position),
		"Size": SValue.encode(Vector3(2, 4, 6)),
		"Rotation": SValue.encode(Vector3(10, 45, 20)),
		"Anchored": true,
	}}


func _run() -> void:
	Session.studio_place_id = "studio-actions-test"
	Session.studio_melt = {"meta": {"name": "Studio actions test"}, "tree": {"k": [
		{"c": "Workspace", "n": "Workspace", "k": [
			{"c": "Model", "n": "Grouped", "k": [
				_part("Left", Vector3(-18, 1, 7)),
				{"c": "Folder", "n": "Nested", "k": [_part("Right", Vector3(-10, 5, 7))]},
			]},
			_part("Middle", Vector3(4, 11, -5)),
			_part("Far", Vector3(42, 4, -21)),
			_part("Extra", Vector3(16, 6, 12)),
		]},
		{"c": "StarterGui", "n": "StarterGui", "k": [
			{"c": "ScreenGui", "n": "Hud", "k": [{"c": "Frame", "n": "UiFrame"}]},
		]},
	]}}
	var studio := STUDIO.instantiate()
	add_child(studio)
	await get_tree().process_frame
	var doc: EditDoc = studio.doc
	var edit: PopupMenu = studio._menus["edit"].get_popup()
	var arrange := edit.get_node(str(edit.get_item_submenu(edit.get_item_index(50)))) as PopupMenu
	_check(arrange != null, "Edit exposes an Arrange submenu")
	var ws := doc.tree.service("Workspace")
	var grouped := doc.tree.child_named(ws, "Grouped")
	var nested := doc.tree.child_named(grouped, "Nested")
	var left := doc.tree.child_named(grouped, "Left")
	var right := doc.tree.child_named(nested, "Right")
	var middle := doc.tree.child_named(ws, "Middle")
	var far := doc.tree.child_named(ws, "Far")
	var extra := doc.tree.child_named(ws, "Extra")
	var hud := doc.tree.child_named(doc.tree.service("StarterGui"), "Hud")
	var frame := doc.tree.child_named(hud, "UiFrame")
	var leaves := [left, right, middle, far, extra]
	var starts := {}
	for id in leaves:
		starts[id] = doc.tree.prop(id, "Position")
	var model_center: Vector3 = (starts[left] + starts[right]) * 0.5
	var centers := {grouped: model_center, middle: starts[middle], far: starts[far], extra: starts[extra]}
	var original := doc.to_melt()

	doc.select([grouped, left, nested, right, middle, extra, far, frame, left])
	_check(doc.selection_position_groups().size() == 4, "nested selections and GUI are not additional 3D groups")
	for axis in AXES:
		arrange.id_pressed.emit(axis + 1)
		var expected := starts.duplicate()
		var target: float = starts[far][axis]
		for id in [left, right]:
			expected[id][axis] += target - model_center[axis]
		for id in [middle, extra]:
			expected[id][axis] = target
		_positions(doc, expected, "align axis %d" % axis)
		_check(doc.dirty and doc.can_undo(), "align creates an undoable edit")
		var aligned := doc.to_melt()
		doc.align_selection(axis)
		doc.undo()
		_check(doc.to_melt() == original and not doc.can_undo(), "align is one undo step; repeating is a no-op")
		doc.redo()
		_check(doc.to_melt() == aligned, "redo restores alignment")
		doc.undo()

	var order := {
		Vector3.AXIS_X: [grouped, middle, extra, far],
		Vector3.AXIS_Y: [grouped, far, extra, middle],
		Vector3.AXIS_Z: [far, middle, grouped, extra],
	}
	for axis in AXES:
		arrange.id_pressed.emit(axis + 4)
		var expected := starts.duplicate()
		var ordered: Array = order[axis]
		var first: float = centers[ordered.front()][axis]
		var last: float = centers[ordered.back()][axis]
		for i in range(1, ordered.size() - 1):
			var id: String = ordered[i]
			var target := lerpf(first, last, float(i) / (ordered.size() - 1))
			if id == grouped:
				for member in [left, right]:
					expected[member][axis] += target - model_center[axis]
			else:
				expected[id][axis] = target
		_positions(doc, expected, "even spacing axis %d" % axis)
		var spaced := doc.to_melt()
		doc.undo()
		_check(doc.to_melt() == original and not doc.can_undo(), "distribute is one undo step")
		doc.redo()
		_check(doc.to_melt() == spaced, "redo restores distribution")
		doc.undo()

	doc.select([grouped, left, frame])
	doc.distribute_selection(Vector3.AXIS_X)
	doc.align_selection(-1)
	_check(doc.to_melt() == original and not doc.can_undo() and doc.can_redo(), "ineligible actions preserve redo and the saved document")
	var view: StudioViewport = studio.view
	view.stretch = false
	doc.select([grouped, left, middle, far, extra])
	for viewport_size in [Vector2i(640, 320), Vector2i(320, 640)]:
		view.vp.size = viewport_size
		await get_tree().process_frame
		arrange.id_pressed.emit(0)
		await get_tree().process_frame
		var visible := view.vp.get_visible_rect().grow(-1.0)
		for id in leaves:
			var visual := view.scene.mesh_of(id)
			var bounds := visual.mesh.get_aabb()
			for i in 8:
				var p := visual.global_transform * bounds.get_endpoint(i)
				var screen := view.cam.unproject_position(p)
				if view.cam.is_position_behind(p) or not visible.has_point(screen):
					_check(false, "framing %s at %s: %s projects to %s outside %s (camera %s / %s)" % [doc.tree.name_of(id), viewport_size, p, screen, visible, view.cam.global_position, view.cam.get_camera_transform().origin])
					break
	var camera := view.cam.global_transform
	doc.select([frame])
	view.focus_selection()
	_check(view.cam.global_transform == camera and doc.to_melt() == original, "framing GUI alone changes neither camera nor world")

	doc.load_melt(original)
	studio.queue_free()
	await get_tree().process_frame
	if not _failed:
		print("Studio actions passed")
	get_tree().quit(1 if _failed else 0)


func _positions(doc: EditDoc, expected: Dictionary, label: String) -> void:
	for id in expected:
		var actual: Vector3 = doc.tree.prop(id, "Position")
		var wanted: Vector3 = expected[id]
		_check(actual.is_equal_approx(wanted), "%s: %s expected %s, got %s" % [label, doc.tree.name_of(id), wanted, actual])


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
