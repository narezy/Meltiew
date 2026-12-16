extends Node

const BeamTool := preload("res://scripts/studio/editor/beam_tool.gd")
var failures := 0


func _ready() -> void:
	var doc := EditDoc.new()
	doc.load_melt({})
	var world := doc.tree.service("Workspace")
	var one := doc.insert("Part", world, {"Size": Vector3(2, 4, 2)}, "West Post")
	var two := doc.insert("Part", world, {}, "East Post")
	var existing := doc.insert("Attachment", two, {"Position": Vector3(0.2, 0.7, 0)}, "Existing Socket")
	var other := doc.insert("Folder", world)
	doc.select([one, other])
	_check(not BeamTool.can_connect(doc), "non-spatial selection not eligible")
	_check(BeamTool.connect_selection(doc) == "", "invalid selection not changed")
	doc.select([one, existing])
	_check(BeamTool.can_connect(doc), "part plus valid existing attachment")
	var beam := BeamTool.connect_selection(doc)
	var first: String = doc.tree.prop(beam, "Attachment0").get("$i", "")
	var second: String = doc.tree.prop(beam, "Attachment1").get("$i", "")
	_check(doc.tree.parent_of(first) == one and doc.tree.prop(first, "Position") == Vector3(0, 2, 0), "new socket on top of first part")
	_check(second == existing and doc.tree.kids(two).size() == 1, "existing attachment reused")
	_check(doc.tree.parent_of(beam) == world and doc.primary() == beam, "beam inserted and selected")
	doc.undo()
	_check(not doc.tree.has(beam) and not doc.tree.has(first) and doc.tree.has(existing), "one undo removes the generated beam and socket only")
	doc.redo()
	_check(doc.tree.has(beam) and doc.tree.has(first) and doc.tree.prop(beam, "Attachment1").get("$i") == existing, "redo restores links to both sockets")
	var reopened := EditDoc.new()
	reopened.load_melt(JSON.parse_string(JSON.stringify(doc.to_melt())))
	var loaded_world := reopened.tree.service("Workspace")
	var loaded_beam := reopened.tree.child_of_class(loaded_world, "Beam")
	var loaded_west := reopened.tree.child_named(loaded_world, "West Post")
	var loaded_east := reopened.tree.child_named(loaded_world, "East Post")
	var loaded_first := reopened.tree.child_of_class(loaded_west, "Attachment")
	var loaded_second := reopened.tree.child_of_class(loaded_east, "Attachment")
	_check(reopened.tree.prop(loaded_beam, "Attachment0") == {"$i": loaded_first}, "generated socket link survives Save/reopen")
	_check(reopened.tree.prop(loaded_beam, "Attachment1") == {"$i": loaded_second}, "existing socket link survives Save/reopen")
	doc._undo.clear()
	doc._redo.clear()
	if failures:
		printerr("Beam authoring: ", failures, " failures")
	else:
		print("Beam authoring passed")
	get_tree().quit(1 if failures else 0)


func _check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", label)
