class_name StudioExplorer
extends VBoxContainer
## Explorer: the place's objects as a tree. Select, rename (double-click),
## drag to reparent, right-click for Insert/Duplicate/Delete/Group.

signal open_script(id: String)
signal context_insert_requested(parent: String)

const Style = preload("res://scripts/studio/editor/studio_style.gd")
const INSERT_BUTTON := 1

var doc: EditDoc
var _tree: Tree
var _search: LineEdit
var _insert_item: TreeItem
var _hovered_id := ""
var _reveal_id := ""
var _rebuild_version := 0
var _items := {}  # id -> TreeItem
var _collapsed := {}  # id -> bool
var _dirty := true
var _syncing := false
var _menu: PopupMenu
var _menu_target := ""
var _filter := ""  # search: only objects whose name or class has this, and what they're in
var _keep := {}  # while searching: ids shown


func setup(d: EditDoc) -> void:
	doc = d
	add_theme_constant_override("separation", 0)
	var header := Style.panel(Style.HEADER, 9, 0, true)
	var head := Style.dock_header(L.t("st_explorer"), "explorer")
	header.add_child(head)
	add_child(header)
	var add := Style.button("", "plus", L.t("st_explorer_add_child") + " (Ctrl+I)")
	add.name = "ExplorerInsert"
	add.custom_minimum_size = Vector2(30, 26)
	add.pressed.connect(func(): context_insert_requested.emit(doc.primary()))
	head.add_child(add)

	var search_row := Style.panel(Style.DOCK, 8, 6)
	_search = UI.input(L.t("st_explorer_search"))
	_search.custom_minimum_size.y = 29
	_search.add_theme_font_size_override("font_size", 15)
	_search.clear_button_enabled = true
	_search.accessibility_name = L.t("st_explorer_search")
	_search.text_changed.connect(func(t: String):
		_filter = t.strip_edges().to_lower()
		_dirty = true)
	search_row.add_child(_search)
	add_child(search_row)
	_tree = Tree.new()
	_tree.name = "InstanceTree"
	_tree.accessibility_name = L.t("st_explorer")
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_MULTI
	_tree.allow_rmb_select = true
	_tree.add_theme_font_size_override("font_size", 15)
	var tree_shell := Style.panel(Style.DOCK, 5, 0)
	tree_shell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree_shell.add_child(_tree)
	add_child(tree_shell)
	_tree.multi_selected.connect(func(_i, _c, _s):
		if not _syncing:
			_selection_from_tree.call_deferred())
	_tree.item_activated.connect(_on_activated)
	_tree.item_edited.connect(_on_edited)
	_tree.item_collapsed.connect(func(item: TreeItem):
		if _filter == "":
			_collapsed[item.get_metadata(0)] = item.collapsed)
	_tree.item_mouse_selected.connect(func(pos, button):
		if button == MOUSE_BUTTON_RIGHT:
			_open_menu(_tree.get_item_at_position(pos)))
	_tree.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseMotion:
			var item := _tree.get_item_at_position(event.position)
			_hovered_id = str(item.get_metadata(0)) if item else ""
			_update_insert_button())
	_tree.mouse_exited.connect(func():
		_hovered_id = ""
		_update_insert_button())
	_tree.button_clicked.connect(func(item, _column, id, mouse_button):
		if id == INSERT_BUTTON and mouse_button == MOUSE_BUTTON_LEFT:
			context_insert_requested.emit(str(item.get_metadata(0))))
	_tree.empty_clicked.connect(func(_pos, button):
		if button == MOUSE_BUTTON_LEFT:
			doc.select([]))
	_tree.set_drag_forwarding(_get_drag, _can_drop, _drop)

	_menu = PopupMenu.new()
	_menu.theme = theme
	add_child(_menu)
	_menu.id_pressed.connect(_on_menu)
	doc.selection_changed.connect(_selection_to_tree)
	_bind()


## Listens to the current tree (a new one comes with every opened place).
func _bind() -> void:
	doc.tree.added.connect(func(_id): _dirty = true)
	doc.tree.removed.connect(func(_id, _p): _dirty = true)
	doc.tree.reparented.connect(func(_id, _o): _dirty = true)
	doc.tree.changed.connect(func(id, key):
		if key == "Name":
			if _filter != "":
				_dirty = true
			elif _items.has(id):
				_items[id].set_text(0, doc.tree.name_of(id)))
	_dirty = true


## Studio swaps the whole tree when a place is opened.
func rebind() -> void:
	_items.clear()
	_collapsed.clear()
	_insert_item = null
	_hovered_id = ""
	_reveal_id = ""
	_bind()


func _process(_d: float) -> void:
	if _dirty:
		_dirty = false
		_rebuild()


static func icon_for(c: String) -> Texture2D:
	var r := StudioSchema.raw(c)
	var cat := "Service" if r.get("service", false) else str(r.get("category", "Logic"))
	if cat == "UI":
		cat = "GUI"
	var glyph := str(r.get("icon", ""))
	match glyph:
		"world", "sky":
			glyph = "world"
		"folder":
			glyph = "folder"
		"module", "script_local", "code":
			glyph = "code"
		"script":
			glyph = "script"
		"image", "smile":
			glyph = "image"
		"attachment", "beam":
			pass
		"bulb", "sun":
			glyph = "light"
		"music":
			glyph = "sound"
		"camera", "frame", "window", "grid", "scroll":
			glyph = "frame"
		_:
			glyph = {"3D": "cube", "GUI": "frame", "Script": "script", "Service": "folder"}.get(cat, "logic")
	return Style.icon(glyph, Style.MUTED)


static func object_path(tree: PlaceTree, id: String) -> String:
	var parts := PackedStringArray()
	while id != "" and id != PlaceTree.ROOT and tree.has(id):
		parts.insert(0, tree.name_of(id))
		id = tree.parent_of(id)
	return "  ›  ".join(parts)


func reveal_selection(clear_filter := true) -> void:
	var id := doc.primary()
	if id == "":
		return
	if clear_filter and _filter != "" and not _items.has(id):
		_search.clear()
		_filter = ""
	_reveal_id = id
	_dirty = true
	if clear_filter:
		_tree.grab_focus.call_deferred()


func _rebuild() -> void:
	_rebuild_version += 1
	var version := _rebuild_version
	_syncing = true
	var scroll := _tree.get_scroll()
	_insert_item = null
	_tree.clear()
	_items.clear()
	var root := _tree.create_item()
	_keep = {}
	if _filter != "":
		var t := doc.tree
		for id in t.descendants(PlaceTree.ROOT):
			if t.name_of(id).to_lower().contains(_filter) or t.cls(id).to_lower().contains(_filter):
				var cur: String = id
				while cur != "" and cur != PlaceTree.ROOT and not _keep.has(cur):
					_keep[cur] = true
					cur = t.parent_of(cur)
	for k in doc.tree.kids(PlaceTree.ROOT):
		_add(k, root)
	_selection_to_tree()
	_syncing = false
	await get_tree().process_frame
	if version != _rebuild_version:
		return
	var item: TreeItem = _items.get(_reveal_id)
	_reveal_id = ""
	if item:
		_tree.scroll_to_item(item, true)
	else:
		for c in _tree.get_children(true):
			if c is VScrollBar:
				c.value = scroll.y


func _add(id: String, parent: TreeItem) -> void:
	var t := doc.tree
	if _filter != "" and not _keep.has(id):
		return
	var item := _tree.create_item(parent)
	item.set_text(0, t.name_of(id))
	item.set_icon(0, icon_for(t.cls(id)))
	item.set_tooltip_text(0, t.cls(id))
	item.set_metadata(0, id)
	# Services start folded, except Workspace.
	var default_collapsed := parent == _tree.get_root() and t.cls(id) != "Workspace"
	item.collapsed = false if _filter != "" else _collapsed.get(id, default_collapsed)
	_items[id] = item
	for k in t.kids(id):
		_add(k, item)


func _selection_to_tree() -> void:
	_syncing = true
	_tree.deselect_all()
	for id in doc.selection:
		var item: TreeItem = _items.get(id)
		if item:
			var p := item.get_parent()
			while p:
				p.collapsed = false
				p = p.get_parent()
			item.select(0)
	_syncing = false
	_update_insert_button()


func _update_insert_button() -> void:
	var item: TreeItem = _items.get(_hovered_id if _items.has(_hovered_id) else doc.primary())
	if item == _insert_item:
		return
	if is_instance_valid(_insert_item) and _insert_item.get_button_count(0) > 0:
		_insert_item.erase_button(0, 0)
	_insert_item = item
	if item:
		item.add_button(0, Style.icon("plus", Style.TEXT), INSERT_BUTTON, false, L.t("st_explorer_add_child"))


func _selection_from_tree() -> void:
	if _syncing:
		return
	var ids: Array = []
	var it := _tree.get_next_selected(null)
	while it:
		ids.append(it.get_metadata(0))
		it = _tree.get_next_selected(it)
	doc.select(ids)


func _on_activated() -> void:
	var item := _tree.get_selected()
	if item == null:
		return
	var id: String = item.get_metadata(0)
	if StudioSchema.is_a(doc.tree.cls(id), "LuaSourceContainer"):
		open_script.emit(id)
		return
	item.set_editable(0, true)
	_tree.edit_selected(true)


func _on_edited() -> void:
	var item := _tree.get_edited()
	if item:
		item.set_editable(0, false)
		var name := item.get_text(0).strip_edges()
		if name != "":
			doc.set_prop(item.get_metadata(0), "Name", name)


# --- drag & drop -------------------------------------------------------------------

func _get_drag(_at: Vector2) -> Variant:
	var ids: Array = doc.selection.filter(func(i): return doc._deletable(i))
	if ids.is_empty():
		return null
	var l := UI.label(", ".join(ids.map(func(i): return doc.tree.name_of(i))), 15, UI.TEXT, "bold")
	_tree.set_drag_preview(l)
	return {"studio_ids": ids}


func _can_drop(at: Vector2, data: Variant) -> bool:
	if not (data is Dictionary and data.has("studio_ids")):
		return false
	_tree.drop_mode_flags = Tree.DROP_MODE_ON_ITEM
	var item := _tree.get_item_at_position(at)
	return item != null


func _drop(at: Vector2, data: Variant) -> void:
	var item := _tree.get_item_at_position(at)
	if item == null:
		return
	var target: String = item.get_metadata(0)
	doc.begin_batch()
	for id in data.studio_ids:
		doc.move(id, target)
	doc.end_batch("Move")


# --- context menu ------------------------------------------------------------------

enum { M_RENAME, M_DUPLICATE, M_COPY, M_PASTE, M_DELETE, M_GROUP, M_UNGROUP, M_SCRIPT, M_INSERT }


func _open_menu(item: TreeItem) -> void:
	_menu_target = str(item.get_metadata(0)) if item else ""
	_menu.clear()
	_menu.add_icon_item(Style.icon("plus"), L.t("st_context_insert") + "   Ctrl+I", M_INSERT)
	_menu.add_separator()
	_menu.add_item(L.t("st_rename"), M_RENAME)
	if StudioSchema.is_a(doc.tree.cls(_menu_target), "LuaSourceContainer"):
		_menu.add_item(L.t("st_edit_script"), M_SCRIPT)
	_menu.add_item(L.t("st_duplicate") + "    Ctrl+D", M_DUPLICATE)
	_menu.add_item(L.t("st_copy") + "    Ctrl+C", M_COPY)
	_menu.add_item(L.t("st_paste_into") + "    Ctrl+V", M_PASTE)
	_menu.add_item(L.t("st_group") + "    Ctrl+G", M_GROUP)
	if doc.tree.cls(_menu_target) in ["Model", "Folder"]:
		_menu.add_item(L.t("st_ungroup"), M_UNGROUP)
	_menu.add_separator()
	_menu.add_item(L.t("st_delete") + "    Del", M_DELETE)
	_menu.position = Vector2i(get_screen_transform() * get_local_mouse_position())
	_menu.reset_size()
	_menu.popup()


func _on_menu(id: int) -> void:
	match id:
		M_INSERT:
			context_insert_requested.emit(_menu_target)
		M_RENAME:
			var item: TreeItem = _items.get(_menu_target)
			if item:
				item.select(0)
				item.set_editable(0, true)
				_tree.edit_selected(true)
		M_SCRIPT:
			open_script.emit(_menu_target)
		M_DUPLICATE:
			doc.duplicate_selection()
		M_COPY:
			doc.copy_selection()
		M_PASTE:
			doc.paste(_menu_target if _menu_target != "" else doc.tree.service("Workspace"))
		M_GROUP:
			doc.group_selection()
		M_UNGROUP:
			doc.ungroup(_menu_target)
		M_DELETE:
			doc.delete_selection()


static func insert_categories() -> Dictionary:
	var groups := StudioSchema.creatable()
	if groups.has("UI"):
		var gui: Array = groups.get("GUI", [])
		gui.append_array(groups["UI"])
		gui.sort()
		groups["GUI"] = gui
		groups.erase("UI")
	return groups
