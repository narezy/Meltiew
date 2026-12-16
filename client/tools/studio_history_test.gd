extends Node

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_rename()
	_test_undo_move()
	await _test_export_result()
	print("Studio history and export: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _expect(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAILED: ", label)


func _test_rename() -> void:
	var doc := EditDoc.new()
	doc.load_melt({})
	var part := doc.insert("Part", doc.tree.service("Workspace"), {}, "Alley")
	doc.mark_saved()
	var revision := doc.revision
	doc.set_prop(part, "Name", "Alley")
	_expect(doc.revision == revision and not doc.dirty, "setting the current name is a no-op")
	doc.set_prop(part, "Name", "Instance")
	_expect(doc.tree.name_of(part) == "Instance" and doc.revision > revision, "rename to Instance is recorded")
	revision = doc.revision
	doc.set_prop(part, "Name", "Bridge")
	_expect(doc.tree.name_of(part) == "Bridge" and doc.revision > revision, "edits still advance revision while dirty")
	doc.undo()
	_expect(doc.tree.name_of(part) == "Instance", "undo restores the prior name")
	doc.undo()
	_expect(doc.tree.name_of(part) == "Alley", "undo restores the original custom name")
	doc.redo()
	_expect(doc.tree.name_of(part) == "Instance", "redo reapplies the name")
	doc.redo()
	_expect(doc.tree.name_of(part) == "Bridge", "redo reapplies the later name")
	doc.load_melt({})


func _test_undo_move() -> void:
	var doc := EditDoc.new()
	doc.load_melt({})
	var workspace := doc.tree.service("Workspace")
	var first := doc.insert("Part", workspace, {}, "First")
	var second := doc.insert("Part", workspace, {}, "Second")
	var third := doc.insert("Part", workspace, {}, "Third")
	var folder := doc.insert("Folder", workspace)
	var original := [first, second, third, folder]
	doc.move(second, folder)
	_expect(doc.tree.kids(folder) == [second], "move reparents the child")
	doc.undo()
	_expect(doc.tree.kids(workspace) == original, "undo places the child at its original index")
	doc.redo()
	_expect(doc.tree.kids(workspace) == [first, third, folder], "redo moves the child out again")
	doc.undo()

	doc.select([second, first])
	doc.group_selection()
	var group := doc.primary()
	_expect(doc.tree.kids(group) == [second, first], "group preserves action order")
	doc.undo()
	_expect(doc.tree.kids(workspace) == original, "undo group restores original sibling order")
	doc.redo()
	var grouped := doc.tree.kids(workspace).duplicate()
	doc.ungroup(group)
	_expect(not doc.tree.has(group), "ungroup removes the model")
	doc.undo()
	_expect(doc.tree.kids(workspace) == grouped and doc.tree.kids(group) == [second, first], "undo ungroup restores both orders")
	doc.load_melt({})


func _test_export_result() -> void:
	var native := DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
	_expect(not native, "run the test with --headless")
	if native:
		return
	var prefix := "user://studio-history-test-" + Crypto.new().generate_random_bytes(8).hex_encode()
	var data := "studio history regression".to_utf8_buffer()
	var completed: Array[String] = []
	var callback := func(path: String): completed.append(path)
	var good_path := prefix + ".melt"
	await _choose_path(good_path, data, callback)
	_expect(completed == [good_path], "a successful write reports exactly one export")
	_expect(FileAccess.get_file_as_bytes(good_path) == data, "the exported file contains the supplied bytes")
	if FileAccess.file_exists(good_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(good_path))

	var missing_path := prefix.path_join("missing.melt")
	await _choose_path(missing_path, data, callback)
	_expect(completed == [good_path] and not FileAccess.file_exists(missing_path), "a failed write does not report an export")
	await _choose_path("", data, callback)
	_expect(completed == [good_path], "canceling does not report an export")


func _choose_path(path: String, data: PackedByteArray, callback: Callable) -> void:
	var root := get_tree().root
	var count := root.get_child_count()
	StudioFiles.save_file("place.melt", ["*.melt"], data, callback)
	var dialog: FileDialog
	if root.get_child_count() > count:
		dialog = root.get_child(root.get_child_count() - 1) as FileDialog
	_expect(dialog != null, "the fallback file picker opens")
	if dialog == null:
		return
	if path == "":
		dialog.canceled.emit()
	else:
		dialog.file_selected.emit(path)
	await get_tree().process_frame
