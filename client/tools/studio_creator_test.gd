extends Node

const StudioScene := preload("res://scenes/studio.tscn")

var _failed := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var filename := "user://studio-creator-" + Crypto.new().generate_random_bytes(8).hex_encode() + ".melt"
	var path := ProjectSettings.globalize_path(filename)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not _check(file != null, "temporary local fixture can be written"):
		get_tree().quit(1)
		return
	file.store_string(JSON.stringify(_fixture()))
	file.close()
	if not _check(StudioLocal.open_document(path) == OK, "open a real local .melt"):
		get_tree().quit(1)
		return
	var studio = StudioScene.instantiate()
	add_child(studio)
	await get_tree().process_frame
	await get_tree().process_frame
	var doc: EditDoc = studio.doc
	var world := doc.tree.service("Workspace")
	var model := doc.tree.child_named(world, "Rigging")
	var west := doc.tree.child_named(model, "West post")
	var east := doc.tree.child_named(model, "East post")
	var insert_menu: PopupMenu = studio._menus["insert"].get_popup()
	doc.select([model])
	insert_menu.id_pressed.emit(1001)
	_search_insert(studio, "attachment")
	_check(studio._insert_results.item_count == 0, "Insert Child hides Attachment under a Model")
	studio._quick_insert.hide()

	doc.select([west])
	var east_item: TreeItem = studio.explorer._items[east]
	studio.explorer._tree.button_clicked.emit(east_item, 0, 1, MOUSE_BUTTON_LEFT)
	_check(studio._insert_destination.text.contains("East post") and doc.primary() == west, "Explorer row plus pins the clicked parent without changing selection")
	_search_insert(studio, "Attachment 3D")
	_insert_enter(studio)
	var end := doc.primary()
	_check(doc.tree.cls(end) == "Attachment" and doc.tree.parent_of(end) == east, "Enter inserts into the pinned part")
	_check(doc.tree.prop(end, "Position") == Vector3.ZERO, "Attachment begins in its parent's local coordinates")
	doc.set_prop(end, "Name", "East socket")

	doc.select([west])
	insert_menu.id_pressed.emit(1001)
	_search_insert(studio, "Attachment")
	_insert_enter(studio)
	var start := doc.primary()
	doc.set_prop(start, "Name", "West socket")
	_check(doc.tree.parent_of(start) == west and doc.selection_position_groups().is_empty(), "attachment is not treated as a world-transformable part")

	studio.explorer._search.text = "can't be shown"
	studio.explorer._search.text_changed.emit(studio.explorer._search.text)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not studio.explorer._items.has(start), "filter hides the selected attachment")
	studio.size.x = 780
	studio._refresh_layout()
	studio._menus["view"].get_popup().id_pressed.emit(4)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(studio._left_dock.visible and studio.explorer._items.has(start) and studio.explorer._search.text.is_empty(), "Reveal opens the compact Explorer and clears a filter hiding the selection")

	doc.select([model])
	insert_menu.id_pressed.emit(1000)
	_search_insert(studio, "Beam")
	_insert_enter(studio)
	var beam := doc.primary()
	_check(doc.tree.cls(beam) == "Beam" and doc.tree.parent_of(beam) == model, "Quick Insert still chooses a smart Beam parent")
	await get_tree().process_frame
	await get_tree().process_frame
	var first := studio.props.find_child("PickAttachment0", true, false) as Button
	var second := studio.props.find_child("PickAttachment1", true, false) as Button
	var clear := studio.props.find_child("ClearAttachment1", true, false) as Button
	if not _check(first != null and second != null and clear != null, "Beam exposes actual typed reference controls"):
		_finish(studio, path)
		return

	first.pressed.emit()
	var chooser = studio.props._reference_picker
	_search_reference(chooser, "spare socket")
	_check(chooser.results.item_count == 0 and chooser.get_ok_button().disabled, "references outside Workspace are ineligible")
	_search_reference(chooser, "West socket")
	_check(chooser.results.item_count == 1, "find a matching attachment by path")
	chooser.search.text_submitted.emit(chooser.search.text)
	_check(_target(doc, beam, "Attachment0") == start, "first endpoint committed by picker Enter")

	second.pressed.emit()
	_search_reference(chooser, "West socket")
	_check(chooser.results.item_count == 0, "same attachment can't fill both endpoints")
	_search_reference(chooser, "East socket")
	_check(chooser.results.item_count == 1, "second path found")
	chooser.search.text_submitted.emit(chooser.search.text)
	await get_tree().process_frame
	_check(_target(doc, beam, "Attachment1") == end and second.tooltip_text.contains("East socket"), "second endpoint and its full path are displayed")
	clear.pressed.emit()
	_check(_target(doc, beam, "Attachment1") == "", "Clear unlinks the endpoint")
	doc.undo()
	_check(_target(doc, beam, "Attachment1") == end, "undo restores the precise endpoint")

	doc.select([west, east])
	var edit_menu: PopupMenu = studio._menus["edit"].get_popup()
	var arrange := edit_menu.get_item_submenu_node(edit_menu.get_item_index(50))
	arrange.about_to_popup.emit()
	_check(not arrange.is_item_disabled(arrange.get_item_index(7)), "Arrange enables Connect with Beam for two parts")
	arrange.id_pressed.emit(7)
	var connected := doc.primary()
	var west_socket := _target(doc, connected, "Attachment0")
	var east_socket := _target(doc, connected, "Attachment1")
	_check(doc.tree.cls(connected) == "Beam" and doc.tree.parent_of(west_socket) == west and doc.tree.parent_of(east_socket) == east, "Connect creates two local sockets and a real Beam")
	doc.undo()
	_check(not doc.tree.has(connected) and not doc.tree.has(west_socket) and not doc.tree.has(east_socket), "one Undo removes all of Connect")
	doc.redo()
	_check(_target(doc, connected, "Attachment0") == west_socket and _target(doc, connected, "Attachment1") == east_socket, "Redo reconnects the original sockets")

	doc.select([west])
	await get_tree().process_frame
	await get_tree().process_frame
	var view: StudioViewport = studio.view
	var initial := view.scene.attachment_transform(west_socket)
	_check(view.scene.attachment_node(west_socket) != null, "connected socket has a real Studio anchor")
	_check(_edit_component(studio.props, "Position X", "-1"), "move the selected part through the real Inspector field")
	await get_tree().process_frame
	var moved := view.scene.attachment_transform(west_socket)
	_check(moved.origin.is_equal_approx(initial.origin + Vector3(2, 0, 0)), "moving a part moves its beam endpoint")
	_check(_edit_component(studio.props, "Rotation Z", "30"), "rotate the part through the real Inspector field")
	await get_tree().process_frame
	var rotated := view.scene.attachment_transform(west_socket)
	_check(not rotated.basis.is_equal_approx(moved.basis) and not rotated.origin.is_equal_approx(moved.origin), "rotating a part rotates the attached beam endpoint")
	doc.undo()
	await get_tree().process_frame
	_check(view.scene.attachment_transform(west_socket).is_equal_approx(moved), "Undo restores endpoint before rotation")
	doc.undo()
	await get_tree().process_frame
	_check(view.scene.attachment_transform(west_socket).is_equal_approx(initial), "Undo restores endpoint before move")
	doc.redo()
	doc.redo()
	await get_tree().process_frame
	_check(view.scene.attachment_transform(west_socket).is_equal_approx(rotated), "Redo restores moved and rotated endpoint")

	var saved: bool = await studio.save()
	var disk := FileAccess.get_file_as_string(path)
	_check(saved and not doc.dirty and disk.contains('"$ref"') and not disk.contains('"$i"'), "actual local Save emits portable file references")

	doc.select([west, east, beam])
	doc.duplicate_selection()
	if _check(doc.selection.size() == 3, "duplicate preserves three roots"):
		var west_copy: String = doc.selection[0]
		var east_copy: String = doc.selection[1]
		var beam_copy: String = doc.selection[2]
		_check(_target(doc, beam_copy, "Attachment0") == doc.tree.child_named(west_copy, "West socket") and _target(doc, beam_copy, "Attachment1") == doc.tree.child_named(east_copy, "East socket"), "two-pass duplicate remaps references across copied roots")
	doc.undo()
	doc.select([beam])
	doc.copy_selection()
	doc.paste(model)
	_check(_target(doc, doc.primary(), "Attachment0") == start and _target(doc, doc.primary(), "Attachment1") == end, "same-document paste preserves live external endpoints")
	doc.undo()

	doc.load_melt({})
	studio.queue_free()
	await get_tree().process_frame
	if not _check(StudioLocal.open_document(path) == OK, "reopen the actual saved .melt"):
		_finish(null, path)
		return
	var reopened_studio = StudioScene.instantiate()
	add_child(reopened_studio)
	await get_tree().process_frame
	await get_tree().process_frame
	var reopened: EditDoc = reopened_studio.doc
	var reopened_world := reopened.tree.service("Workspace")
	var reopened_model := reopened.tree.child_named(reopened_world, "Rigging")
	var reopened_beam := reopened.tree.child_named(reopened_model, "Beam")
	var left_ref := _target(reopened, reopened_beam, "Attachment0")
	var right_ref := _target(reopened, reopened_beam, "Attachment1")
	_check(reopened.tree.name_of(left_ref) == "West socket" and reopened.tree.name_of(right_ref) == "East socket", "save/reopen restores both real targets")
	var reopened_link := reopened.tree.child_named(reopened_world, "Beam")
	var renewed_socket := _target(reopened, reopened_link, "Attachment0")
	var renewed_view: StudioViewport = reopened_studio.view
	_check(renewed_view.scene.attachment_node(renewed_socket) != null and renewed_view.scene.attachment_transform(renewed_socket).is_equal_approx(rotated), "save/reopen restores the quick-connected Beam's moved and rotated anchor")

	var transfer := EditDoc.new()
	var snapshot := reopened.to_melt()
	transfer.load_melt(snapshot)
	var transfer_model := transfer.tree.child_named(transfer.tree.service("Workspace"), "Rigging")
	transfer.select([transfer.tree.child_named(transfer_model, "Beam")])
	transfer.copy_selection()
	transfer.load_melt(snapshot)
	transfer.paste(transfer_model)
	_check(_target(transfer, transfer.primary(), "Attachment0") == "" and _target(transfer, transfer.primary(), "Attachment1") == "", "cross-document paste cannot bind colliding external IDs")
	transfer.load_melt({})
	_finish(reopened_studio, path)


func _fixture() -> Dictionary:
	return {
		"format": "melt", "version": 1, "meta": {"name": "Creator workflow regression"},
		"tree": {"c": "DataModel", "k": [
			{"c": "Workspace", "n": "Workspace", "k": [{"c": "Model", "n": "Rigging", "k": [
				{"c": "Part", "n": "West post", "p": {"Position": {"$v3": [-3, 5, 0]}}},
				{"c": "Part", "n": "East post", "p": {"Position": {"$v3": [3, 5, 0]}}},
			]}]},
			{"c": "ReplicatedStorage", "n": "ReplicatedStorage", "k": [{"c": "Part", "n": "Spare post", "k": [
				{"c": "Attachment", "n": "Spare socket"},
			]}]},
		]},
	}


func _search_insert(studio, query: String) -> void:
	studio._insert_filter.text = query
	studio._insert_filter.text_changed.emit(query)


func _insert_enter(studio) -> void:
	_check(studio._insert_results.item_count == 1, "filtered insert has a single match")
	studio._insert_filter.text_submitted.emit(studio._insert_filter.text)


func _search_reference(chooser, query: String) -> void:
	chooser.search.text = query
	chooser.search.text_changed.emit(query)


func _edit_component(root: Node, field_name: String, value: String) -> bool:
	for child in root.find_children("*", "LineEdit", true, false):
		var field := child as LineEdit
		if field.accessibility_name == field_name:
			field.text = value
			field.text_submitted.emit(value)
			return true
	return false


func _target(doc: EditDoc, source: String, key: String) -> String:
	var reference: Variant = doc.tree.prop(source, key)
	return str(reference.get("$i", "")) if reference is Dictionary else ""


func _finish(studio: Node, path: String) -> void:
	if studio:
		studio.queue_free()
		await get_tree().process_frame
	DirAccess.remove_absolute(path)
	if _failed == 0:
		print("Studio creator workflow passed")
	get_tree().quit(1 if _failed else 0)


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failed += 1
		push_error(message)
	return condition
