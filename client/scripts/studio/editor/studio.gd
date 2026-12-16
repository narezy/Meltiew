extends Control
## Meltiew Studio: build places, script them in Luau, test and publish.
## Made for computers (mouse + keyboard); works on phones with a warning.
## Layout: top bar | Explorer | 3D view (or script tabs) + Output | Properties.

const AUTOSAVE_SEC := 120.0
const SNAPS := [0.0, 0.25, 0.5, 1.0, 2.0]
const DESKTOP_DENSITY := 0.92
const MOBILE_DENSITY := 0.85
const Style = preload("res://scripts/studio/editor/studio_style.gd")
const Placement = preload("res://scripts/studio/editor/studio_placement.gd")
const BeamTool = preload("res://scripts/studio/editor/beam_tool.gd")

var doc := EditDoc.new()
var place_id := ""
var explorer: StudioExplorer
var props: StudioProperties
var view: StudioViewport
var scripts: StudioScriptEditor
var gui_layer: GuiEditLayer
var assets: StudioAssets
var animator: StudioAnimator
var strings_ed: StudioStrings
var settings: StudioSettings
var places: StudioPlacesPanel
var _game := {}  # this place's game: { id, name, places } (sub-places)
var _back_main: Button
var output: RichTextLabel

var _title: Label
var _status: Label
var _selection_status: Label
var _camera_hint: Label
var _wordmark: Label
var _local_mode: Label
var _left_dock: VSplitContainer
var _splitters: Array[SplitContainer] = []
var _props_dock: PanelContainer
var _output_dock: Control
var _output_empty: Label
var _undo_button: Button
var _redo_button: Button
var _primary_actions: Array = []
var _quick_insert: ConfirmationDialog
var _insert_filter: LineEdit
var _insert_results: ItemList
var _insert_empty: Label
var _insert_destination: Label
var _insert_parent := ""
var _docks := {"explorer": true, "properties": true, "output": true}
var _compact := false
var _compact_dock := ""
var _compact_output := false
var _tool_buttons := {}
var _ui_button: Button
var _center_tabs: TabBar
var _view_holder: Control
var _modal_layer: Control
var _checker: RefCounted
var _autosave := AUTOSAVE_SEC
var _saving := false
var _closing := false
var _owns_quit := false
var _auto_accept_quit := true
## The place version this editor started from. Community places are edited by
## several people: saving over a newer save by someone else asks first.
var _version := -1
var _conflict := false
var _menus := {}


func _ready() -> void:
	UI.apply_ui_scale()
	get_tree().root.content_scale_factor *= MOBILE_DENSITY if OS.has_feature("mobile") else DESKTOP_DENSITY
	theme = Style.make()
	var bg := ColorRect.new()
	bg.color = Style.BACKDROP
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := UI.vbox(0)
	root.name = "StudioShell"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	root.add_child(_build_menu_bar())
	root.add_child(_build_action_bar())
	root.add_child(_build_workspace())
	root.add_child(_build_status_bar())
	_build_dialogs()

	doc.dirty_changed.connect(func(_d): _update_title())
	doc.selection_changed.connect(_on_selection)
	doc.history_changed.connect(_refresh_history)
	if ClassDB.class_exists("LuauVM"):
		_checker = ClassDB.instantiate("LuauVM")
		_checker.open(16)
		_checker.run("=runtime", FileAccess.get_file_as_string(PlaceHost.RUNTIME_PATH))
	_set_tool("move")
	_refresh_history()
	_update_title()
	resized.connect(_refresh_layout)
	get_window().size_changed.connect(_refresh_layout)
	_refresh_layout()
	if StudioLocal.active():
		_owns_quit = true
		_auto_accept_quit = get_tree().auto_accept_quit
		get_tree().auto_accept_quit = false
		get_tree().root.close_requested.connect(_close)
	_open_place()
	if OS.has_feature("mobile"):
		await get_tree().process_frame
		await UI.confirm(self, L.t("st_mobile_title"), L.t("st_mobile_text"), L.t("st_continue"))


func _exit_tree() -> void:
	if _owns_quit:
		get_tree().auto_accept_quit = _auto_accept_quit
		get_tree().root.close_requested.disconnect(_close)
	UI.apply_ui_scale()


func _build_workspace() -> Control:
	var split := HSplitContainer.new()
	split.name = "Workspace"
	split.dragger_visibility = SplitContainer.DRAGGER_HIDDEN
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL

	explorer = StudioExplorer.new()
	explorer.name = "Explorer"
	explorer.theme = theme
	explorer.setup(doc)
	explorer.open_script.connect(open_script)
	explorer.context_insert_requested.connect(_open_context_insert)
	_left_dock = VSplitContainer.new()
	_left_dock.name = "LeftDock"
	_left_dock.dragger_visibility = SplitContainer.DRAGGER_HIDDEN
	_left_dock.custom_minimum_size.x = 233
	var explorer_dock := Style.panel(Style.DOCK)
	explorer_dock.size_flags_vertical = Control.SIZE_EXPAND_FILL
	explorer_dock.add_child(explorer)
	_left_dock.add_child(explorer_dock)

	places = StudioPlacesPanel.new()
	places.name = "Places"
	places.custom_minimum_size.y = 125
	places.open_requested.connect(open_game_place)
	places.changed.connect(func():
		_game = places.game
		Session.set_meta("studio_game", _game)
		_update_title())
	var places_dock := Style.panel(Style.DOCK, 9, 4)
	places_dock.name = "PlacesDock"
	places_dock.add_child(places)
	places_dock.visible = not StudioLocal.active()
	_left_dock.add_child(places_dock)
	split.add_child(_left_dock)

	var right_split := HSplitContainer.new()
	right_split.dragger_visibility = SplitContainer.DRAGGER_HIDDEN
	right_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right_split)

	var center := VSplitContainer.new()
	center.name = "Editor"
	center.dragger_visibility = SplitContainer.DRAGGER_HIDDEN
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_split.add_child(center)
	var center_top := UI.vbox(0)
	center_top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(center_top)
	var tab_strip := Style.panel(Style.TITLE, 0, 0, true)
	_center_tabs = TabBar.new()
	_center_tabs.name = "WorkspaceTabs"
	_center_tabs.custom_minimum_size.y = 31
	_center_tabs.add_tab(L.t("st_place_tab"), Style.icon("world", Style.MUTED))
	_center_tabs.tab_changed.connect(_on_center_tab)
	_center_tabs.tab_button_pressed.connect(func(i):
		var sid: Variant = _center_tabs.get_tab_metadata(i)
		if sid is String and sid != "":
			scripts.close_script(sid))
	_center_tabs.tab_close_pressed.connect(func(i):
		var sid: Variant = _center_tabs.get_tab_metadata(i)
		if sid is String and sid != "":
			scripts.close_script(sid))
	tab_strip.add_child(_center_tabs)
	center_top.add_child(tab_strip)
	_view_holder = Control.new()
	_view_holder.name = "ViewHolder"
	_view_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view_holder.custom_minimum_size.y = 125
	_view_holder.clip_contents = true
	center_top.add_child(_view_holder)
	view = StudioViewport.new()
	view.name = "StudioViewport"
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.setup(doc)
	view.status.connect(func(t): _status.text = t)
	_view_holder.add_child(view)
	gui_layer = GuiEditLayer.new()
	gui_layer.setup(doc)
	gui_layer.visible = false
	_view_holder.add_child(gui_layer)
	scripts = StudioScriptEditor.new()
	scripts.set_anchors_preset(Control.PRESET_FULL_RECT)
	scripts.setup(doc)
	scripts.visible = false
	scripts.closed.connect(_on_script_closed)
	_view_holder.add_child(scripts)

	_output_dock = _build_output()
	center.add_child(_output_dock)

	props = StudioProperties.new()
	props.name = "Properties"
	props.theme = theme
	props.setup(doc)
	props.open_script.connect(open_script)
	props.pick_asset.connect(func(done): _open_assets(done))
	props.pick_sound.connect(func(done): _open_assets(done, "sound"))
	props.open_animator.connect(_open_animator)
	_props_dock = Style.panel(Style.DOCK)
	_props_dock.name = "PropertiesDock"
	_props_dock.custom_minimum_size.x = 307
	_props_dock.add_child(props)
	right_split.add_child(_props_dock)
	_splitters.assign([split, right_split, _left_dock, center])
	return split


func _build_output() -> Control:
	var p := Style.panel(Style.BACKDROP)
	p.name = "OutputDock"
	p.custom_minimum_size.y = 112
	var out_box := UI.vbox(0)
	p.add_child(out_box)
	var head := Style.panel(Style.HEADER, 9, 0, true)
	out_box.add_child(head)
	var row := Style.dock_header(L.t("st_output"), "console")
	head.add_child(row)
	var clear := Style.button(L.t("st_clear"), "", L.t("st_clear"))
	clear.custom_minimum_size.y = 25
	clear.pressed.connect(_clear_output)
	row.add_child(clear)
	var close := Style.button("", "close", L.t("st_hide_output"))
	close.custom_minimum_size = Vector2(26, 25)
	close.pressed.connect(func(): _toggle_dock("output"))
	row.add_child(close)

	var body := Style.panel(Style.BACKDROP, 9, 5)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	out_box.add_child(body)
	output = RichTextLabel.new()
	output.bbcode_enabled = true
	output.scroll_following = true
	output.selection_enabled = true
	output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	output.add_theme_font_size_override("normal_font_size", 15)
	body.add_child(output)
	_output_empty = UI.label(L.t("st_output_empty"), 14, Style.DIM)
	_output_empty.clip_text = true
	_output_empty.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_output_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_output_empty)
	return p


func _clear_output() -> void:
	output.clear()
	_output_empty.visible = true


func _build_status_bar() -> Control:
	var p := Style.panel(Style.TITLE, 9, 0)
	p.name = "StatusStrip"
	var row := UI.hbox(10)
	row.custom_minimum_size.y = 25
	p.add_child(row)
	_selection_status = UI.label("", 14, Style.MUTED)
	_selection_status.clip_text = true
	_selection_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_selection_status)
	_status = UI.label("", 14, Style.ACCENT)
	_status.clip_text = true
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_status)
	_camera_hint = UI.label(L.t("st_hint_camera"), 13, Style.DIM)
	row.add_child(_camera_hint)
	_refresh_selection_status()
	return p


func _build_dialogs() -> void:
	_modal_layer = CenterContainer.new()
	_modal_layer.theme = UI.theme
	_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_modal_layer)
	assets = StudioAssets.new()
	assets.visible = false
	_modal_layer.add_child(assets)
	strings_ed = StudioStrings.new()
	strings_ed.setup(doc)
	strings_ed.visible = false
	_modal_layer.add_child(strings_ed)
	settings = StudioSettings.new()
	settings.setup(doc)
	settings.visible = false
	settings.capture = func(): return view.vp.get_texture().get_image()
	settings.save_requested.connect(func():
		if await save():
			settings.visible = false)
	_modal_layer.add_child(settings)


func _build_menu_bar() -> Control:
	var bar := Style.panel(Style.TITLE, 9, 2, true)
	bar.name = "MenuStrip"
	var row := UI.hbox(3)
	row.custom_minimum_size.y = 30
	bar.add_child(row)
	var mark := TextureRect.new()
	mark.texture = load("res://assets/logo_mark.png")
	mark.custom_minimum_size = Vector2(22, 22)
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(mark)
	_wordmark = UI.label("Meltiew Studio", 15, Style.TEXT, "bold")
	row.add_child(_wordmark)
	row.add_child(VSeparator.new())
	var local := StudioLocal.active()
	row.add_child(_menu("file", L.t("st_file"), [
		[L.t("st_save") + "   Ctrl+S", func(): save()],
		[L.t("st_export"), _export],
		[L.t("st_export_obj"), _export_obj],
		[L.t("st_import"), _import, local],
		[],
		[L.t("st_close"), _close],
	]))
	row.add_child(_build_edit_menu())
	row.add_child(_insert_menu())
	row.add_child(_menu("place", L.t("st_place"), [
		[L.t("st_images"), func(): _open_assets(), local],
		[L.t("an_title"), _open_animator, local],
		[L.t("st_strings"), func(): strings_ed.open()],
		[L.t("st_settings"), _open_settings, local],
	]))
	row.add_child(_build_view_menu())
	row.add_child(VSeparator.new())
	_title = UI.label("", 15, Style.TEXT, "bold")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_title)
	_local_mode = UI.label(L.t("st_local_preview"), 14, Style.MUTED, "bold")
	_local_mode.tooltip_text = L.t("st_local_only")
	_local_mode.mouse_filter = Control.MOUSE_FILTER_PASS
	_local_mode.visible = local
	row.add_child(_local_mode)
	_back_main = Style.button(L.t("st_places_back"), "back", L.t("st_places_back_tip"))
	_back_main.visible = false
	_back_main.pressed.connect(func(): open_game_place(str(_game.get("id", ""))))
	row.add_child(_back_main)
	return bar


func _build_action_bar() -> Control:
	var p := Style.panel(Style.TOOLBAR, 8, 4, true)
	p.name = "ActionStrip"
	var row := UI.hbox(5)
	p.add_child(row)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	row.add_child(scroll)
	var actions := UI.hbox(3)
	scroll.add_child(actions)
	_undo_button = _tool_button("", "undo", L.t("st_undo") + " (Ctrl+Z)", doc.undo)
	actions.add_child(_undo_button)
	_redo_button = _tool_button("", "redo", L.t("st_redo") + " (Ctrl+Y)", doc.redo)
	actions.add_child(_redo_button)
	actions.add_child(VSeparator.new())
	var part := _tool_button(L.t("st_quick_part"), "cube", L.t("st_quick_part_tip"), func(): insert("Part"))
	actions.add_child(part)
	actions.add_child(_tool_button("", "plus", L.t("st_quick_insert") + " (Ctrl+K)", _open_quick_insert))
	actions.add_child(VSeparator.new())
	for t in [["select", "1"], ["move", "2"], ["scale", "3"], ["rotate", "4"]]:
		var key: String = t[0]
		var label := L.t("st_tool_" + key)
		var b := _tool_button(label, key, label + " (" + t[1] + ")", func(): _set_tool(key))
		b.toggle_mode = true
		actions.add_child(b)
		_tool_buttons[key] = b
	actions.add_child(VSeparator.new())
	var snap := OptionButton.new()
	snap.custom_minimum_size.y = _tool_height()
	snap.tooltip_text = L.t("st_snap_tip")
	snap.accessibility_name = snap.tooltip_text
	for i in SNAPS.size():
		snap.add_item(L.t("st_snap_off") if SNAPS[i] == 0.0 else L.t("st_snap", [SNAPS[i]]), i)
	snap.select(2)
	snap.item_selected.connect(func(i):
		view.snap = SNAPS[i] > 0.0
		view.move_snap = SNAPS[i])
	actions.add_child(snap)
	_ui_button = _tool_button(L.t("st_ui_mode"), "frame", L.t("st_gui_edit_tip"), Callable())
	_ui_button.toggle_mode = true
	_ui_button.toggled.connect(func(on):
		if on:
			_center_tabs.current_tab = 0
		_update_gui_visibility())
	actions.add_child(_ui_button)
	actions.add_child(_tool_button("", "frame_selection", L.t("st_frame_selection") + " (F)", _frame_selection))

	row.add_child(VSeparator.new())
	var test := _tool_button(L.t("st_test"), "play", L.t("st_test") + " (F5)", play_test, "StudioRunButton")
	row.add_child(test)
	var save_button := _tool_button(L.t("st_save"), "save", L.t("st_save") + " (Ctrl+S)", func(): save())
	row.add_child(save_button)
	var publish := _tool_button(L.t("st_publish"), "publish", L.t("st_publish"), _open_settings, "StudioPublishButton")
	if StudioLocal.active():
		publish.disabled = true
		publish.tooltip_text = L.t("st_local_only")
	row.add_child(publish)
	_primary_actions = [[test, L.t("st_test")], [save_button, L.t("st_save")], [publish, L.t("st_publish")]]
	return p


func _tool_height() -> int:
	return 40 if OS.has_feature("mobile") else 33


func _tool_button(text: String, glyph: String, tip: String, action: Callable, variant := "StudioToolButton") -> Button:
	var b := Style.button(text, glyph, tip, variant)
	b.custom_minimum_size.y = _tool_height()
	if action.is_valid():
		b.pressed.connect(action)
	return b


func _new_menu(title: String) -> MenuButton:
	var mb := MenuButton.new()
	mb.text = title
	mb.switch_on_hover = true
	mb.custom_minimum_size.y = 29
	var pm := mb.get_popup()
	pm.theme = theme
	return mb


func _menu(key: String, title: String, items: Array) -> MenuButton:
	var mb := _new_menu(title)
	var pm := mb.get_popup()
	var actions: Array = []
	for it in items:
		if it.is_empty():
			pm.add_separator()
			continue
		pm.add_item(it[0], actions.size())
		if it.size() > 2 and bool(it[2]):
			pm.set_item_disabled(pm.item_count - 1, true)
			pm.set_item_tooltip(pm.item_count - 1, L.t("st_local_only"))
		actions.append(it[1])
	pm.id_pressed.connect(func(i):
		if i >= 0 and i < actions.size():
			actions[i].call())
	_menus[key] = mb
	return mb


func _build_edit_menu() -> MenuButton:
	var edit := _menu("edit", L.t("st_edit"), [
		[L.t("st_undo") + "   Ctrl+Z", doc.undo],
		[L.t("st_redo") + "   Ctrl+Y", doc.redo],
		[],
		[L.t("st_duplicate") + "   Ctrl+D", doc.duplicate_selection],
		[L.t("st_copy") + "   Ctrl+C", doc.copy_selection],
		[L.t("st_paste") + "   Ctrl+V", func(): doc.paste(_paste_target())],
		[L.t("st_delete") + "   Del", doc.delete_selection],
		[],
		[L.t("st_group") + "   Ctrl+G", doc.group_selection],
		[L.t("st_ungroup"), func(): doc.ungroup(doc.primary())],
	])
	var menu := edit.get_popup()
	menu.about_to_popup.connect(func():
		menu.set_item_disabled(0, not doc.can_undo())
		menu.set_item_disabled(1, not doc.can_redo()))
	var arrange := PopupMenu.new()
	arrange.theme = theme
	menu.add_child(arrange)
	menu.add_submenu_node_item(L.t("st_arrange"), arrange, 50)
	arrange.add_item(L.t("st_frame_selection") + "   F", 0)
	arrange.add_separator()
	for axis in 3:
		arrange.add_item(L.t("st_align_axis", ["XYZ"[axis]]), axis + 1)
	arrange.add_separator()
	for axis in 3:
		arrange.add_item(L.t("st_distribute_axis", ["XYZ"[axis]]), axis + 4)
	arrange.add_separator()
	arrange.add_item(L.t("st_connect_beam"), 7)
	arrange.about_to_popup.connect(func():
		var count := doc.selection_position_groups().size()
		arrange.set_item_disabled(0, not _can_frame_selection())
		arrange.set_item_disabled(arrange.get_item_index(7), not BeamTool.can_connect(doc))
		for axis in 3:
			arrange.set_item_disabled(arrange.get_item_index(axis + 1), count < 2)
			arrange.set_item_disabled(arrange.get_item_index(axis + 4), count < 3))
	arrange.id_pressed.connect(func(i):
		if i == 0:
			_frame_selection()
		elif i == 7:
			BeamTool.connect_selection(doc)
			explorer.reveal_selection(false)
		elif i <= 3:
			doc.align_selection(i - 1)
		else:
			doc.distribute_selection(i - 4))
	return edit


func _insert_menu() -> MenuButton:
	var mb := _new_menu(L.t("st_insert"))
	var pm := mb.get_popup()
	pm.add_icon_item(Style.icon("plus"), L.t("st_quick_insert") + "   Ctrl+K", 1000)
	pm.add_item(L.t("st_context_insert") + "   Ctrl+I", 1001)
	var cats := StudioExplorer.insert_categories()
	var names: Array = []
	for cat in ["3D", "GUI", "Script", "Logic"]:
		if not cats.has(cat):
			continue
		pm.add_separator(cat)
		for c in cats[cat]:
			pm.add_icon_item(StudioExplorer.icon_for(c), c, names.size())
			names.append(c)
	pm.id_pressed.connect(func(i):
		if i == 1000:
			_open_quick_insert()
		elif i == 1001:
			_open_context_insert(doc.primary())
		elif i >= 0 and i < names.size():
			insert(names[i]))
	_menus["insert"] = mb
	return mb


func _open_context_insert(parent: String) -> void:
	var target := parent if parent != "" else doc.tree.service("Workspace")
	if not doc.tree.has(target):
		UI.toast(L.t("st_insert_no_target"), "error")
		return
	_open_quick_insert(target)


func _open_quick_insert(parent := "") -> void:
	_insert_parent = parent
	if _quick_insert == null:
		_quick_insert = ConfirmationDialog.new()
		_quick_insert.name = "QuickInsert"
		_quick_insert.theme = theme
		_quick_insert.title = L.t("st_quick_insert")
		_quick_insert.ok_button_text = L.t("st_insert")
		_quick_insert.cancel_button_text = L.t("cancel")
		_quick_insert.dialog_hide_on_ok = false
		var content := UI.vbox(7)
		_quick_insert.add_child(content)
		_insert_destination = UI.label("", 14, Style.MUTED)
		_insert_destination.clip_text = true
		_insert_destination.mouse_filter = Control.MOUSE_FILTER_PASS
		content.add_child(_insert_destination)
		_insert_filter = UI.input(L.t("st_quick_insert_search"))
		_insert_filter.accessibility_name = L.t("st_quick_insert_search")
		_insert_filter.custom_minimum_size.y = 31
		_insert_filter.text_changed.connect(func(_text): _fill_quick_insert())
		_insert_filter.text_submitted.connect(func(_text): _confirm_quick_insert())
		_insert_filter.gui_input.connect(_quick_insert_key)
		content.add_child(_insert_filter)
		_insert_results = ItemList.new()
		_insert_results.accessibility_name = L.t("st_quick_insert_results")
		_insert_results.custom_minimum_size.y = 214
		_insert_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_insert_results.item_activated.connect(_insert_quick_row)
		content.add_child(_insert_results)
		_insert_empty = UI.label(L.t("st_quick_insert_empty"), 14, Style.MUTED)
		content.add_child(_insert_empty)
		_quick_insert.confirmed.connect(_confirm_quick_insert)
		add_child(_quick_insert)
	_quick_insert.title = L.t("st_quick_insert" if parent == "" else "st_context_insert")
	_insert_destination.text = L.t("st_insert_auto_destination") if parent == "" else L.t("st_insert_destination", [StudioExplorer.object_path(doc.tree, parent)])
	_insert_destination.tooltip_text = _insert_destination.text
	_insert_filter.clear()
	_fill_quick_insert()
	_quick_insert.popup_centered_clamped(Vector2i(460, 360))
	_insert_filter.grab_focus.call_deferred()


func _fill_quick_insert() -> void:
	_insert_results.clear()
	var terms := _insert_filter.text.to_lower().split(" ", false)
	var classes := StudioExplorer.insert_categories()
	for cat in ["3D", "GUI", "Script", "Logic"]:
		var title := L.t({"3D": "st_insert_category_3d", "GUI": "st_insert_category_gui", "Script": "st_insert_category_script", "Logic": "st_insert_category_logic"}[cat])
		for c in classes.get(cat, []):
			if _insert_parent != "" and Placement.issue(doc.tree, c, _insert_parent) != "":
				continue
			var source := (str(c) + " " + str(cat) + " " + title).to_lower()
			var matches := true
			for term in terms:
				if not source.contains(term):
					matches = false
					break
			if matches:
				var row := _insert_results.add_item(c + "   ·   " + title, StudioExplorer.icon_for(c))
				_insert_results.set_item_metadata(row, c)
				_insert_results.set_item_tooltip(row, str(StudioSchema.raw(c).get("doc", c)))
	_insert_empty.text = L.t("st_quick_insert_empty" if _insert_parent == "" else "st_context_insert_empty")
	var any := _insert_results.item_count > 0
	_insert_empty.visible = not any
	_quick_insert.get_ok_button().disabled = not any
	if any:
		_insert_results.select(0)


func _quick_insert_key(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and event.keycode in [KEY_UP, KEY_DOWN]) or _insert_results.item_count == 0:
		return
	var current := _insert_results.get_selected_items()
	var i := current[0] if not current.is_empty() else 0
	var step := 1 if event.keycode == KEY_DOWN else -1
	_insert_results.select(clampi(i + step, 0, _insert_results.item_count - 1))
	_insert_results.ensure_current_is_visible()
	_insert_filter.accept_event()


func _confirm_quick_insert() -> void:
	var selected := _insert_results.get_selected_items()
	if not selected.is_empty():
		_insert_quick_row(selected[0])


func _insert_quick_row(row: int) -> void:
	_quick_insert.hide()
	insert(str(_insert_results.get_item_metadata(row)), _insert_parent)


func _build_view_menu() -> MenuButton:
	var mb := _new_menu(L.t("st_view"))
	var menu := mb.get_popup()
	menu.add_check_item(L.t("st_explorer"), 0)
	menu.add_check_item(L.t("st_properties"), 1)
	menu.add_check_item(L.t("st_output"), 2)
	menu.add_separator()
	menu.add_item(L.t("st_reset_layout"), 3)
	menu.add_item(L.t("st_reveal_selection") + "   Ctrl+Shift+E", 4)
	menu.about_to_popup.connect(func():
		menu.set_item_checked(0, _left_dock.visible)
		menu.set_item_checked(1, _props_dock.visible)
		menu.set_item_checked(2, _output_dock.visible)
		menu.set_item_disabled(menu.get_item_index(4), doc.primary() == ""))
	menu.id_pressed.connect(func(i):
		if i == 4:
			_reveal_selection()
		elif i == 3:
			_docks = {"explorer": true, "properties": true, "output": true}
			_compact_dock = ""
			_compact_output = false
			for split in _splitters:
				split.split_offset = 0
			_refresh_layout()
		else:
			_toggle_dock(["explorer", "properties", "output"][i]))
	_menus["view"] = mb
	return mb


func _reveal_selection() -> void:
	if doc.primary() == "":
		return
	if _compact:
		_compact_dock = "explorer"
	else:
		_docks.explorer = true
	_refresh_layout()
	explorer.reveal_selection()


func _toggle_dock(which: String) -> void:
	if _compact:
		if which == "output":
			_compact_output = not _compact_output
		else:
			_compact_dock = "" if _compact_dock == which else which
	else:
		_docks[which] = not _docks[which]
	_refresh_layout()


func _layout_width() -> float:
	if DisplayServer.get_name() == "headless":
		return size.x
	var window_width := get_window().size.x
	return minf(size.x, float(window_width)) if window_width > 0 else size.x


func _refresh_layout() -> void:
	var width := _layout_width()
	_compact = width < 900.0 or size.x < 980.0 or OS.has_feature("mobile")
	_left_dock.visible = _compact_dock == "explorer" if _compact else _docks.explorer
	_props_dock.visible = _compact_dock == "properties" if _compact else _docks.properties
	_output_dock.visible = _compact_output if _compact else _docks.output
	_wordmark.visible = width >= 665.0
	_back_main.text = L.t("st_places_back") if width >= 800.0 else ""
	for entry in _primary_actions:
		entry[0].text = entry[1] if width >= 660.0 else ""
	_refresh_camera_hint()


func _refresh_camera_hint() -> void:
	_camera_hint.visible = _layout_width() >= 865.0 and _center_tabs.current_tab == 0


func _refresh_history() -> void:
	_undo_button.disabled = not doc.can_undo()
	_redo_button.disabled = not doc.can_redo()


func _refresh_selection_status() -> void:
	var id := doc.primary()
	if id == "":
		_selection_status.text = L.t("st_selection_empty")
	elif doc.selection.size() > 1:
		_selection_status.text = L.t("st_selection_count", [doc.selection.size()])
	else:
		_selection_status.text = StudioExplorer.object_path(doc.tree, id)
	_selection_status.tooltip_text = _selection_status.text


func _can_frame_selection() -> bool:
	if not doc.selection_position_groups().is_empty():
		return true
	return doc.selection.any(func(id):
		return doc.tree.cls(id) == "Attachment" and Placement.in_workspace(doc.tree, id) and doc.tree.is_a(doc.tree.parent_of(id), "BasePart"))


func _frame_selection() -> void:
	if _can_frame_selection():
		_center_tabs.current_tab = 0
		view.focus_selection()


func _update_gui_visibility() -> void:
	gui_layer.visible = _center_tabs.current_tab == 0 and _ui_button.button_pressed


func _update_title() -> void:
	var name := str(doc.meta.get("name", ""))
	var main := str(_game.get("id", place_id))
	# A sub-place: "Game › Place".
	if main != place_id and _game.has("name"):
		name = "%s › %s" % [_game.name, name]
	_title.text = name + (" •" if doc.dirty else "")
	_title.tooltip_text = name
	if _back_main:
		_back_main.visible = not StudioLocal.active() and main != place_id and main != ""


## The game's places panel and title, from the server's place view (or the last one).
func _show_game(g: Dictionary) -> void:
	_game = g
	Session.set_meta("studio_game", g)
	Session.set_meta("studio_game_id", str(g.get("id", place_id)))
	places.set_game(g, place_id)
	_update_title()


## Opens another place of this game for editing (what's open now is saved first).
func open_game_place(id: String) -> void:
	if StudioLocal.active() or id == "" or id == place_id:
		return
	scripts._commit()
	var name := id
	for p: Dictionary in _game.get("places", []):
		if str(p.id) == id:
			name = str(p.name)
	_status.text = L.t("st_places_switching", [name])
	if doc.dirty and not await save():
		return
	Session.studio_place_id = id
	Session.studio_melt = {}
	UI.goto("res://scenes/studio.tscn")


func _set_tool(t: String) -> void:
	view.tool = t
	for k in _tool_buttons:
		_tool_buttons[k].set_pressed_no_signal(k == t)


# --- opening and saving ------------------------------------------------------------

func _open_place() -> void:
	place_id = Session.studio_place_id
	settings.place_id = place_id
	# Back from a play test: continue with the unsaved state.
	if not Session.studio_melt.is_empty():
		_load(Session.studio_melt)
		_version = int(Session.get_meta("studio_version", -1))
		doc._set_dirty(Session.get_meta("studio_dirty", false))
		Session.studio_melt = {}
		for line in Session.get_meta("test_output", []):
			log_line(line)
		Session.set_meta("test_output", [])
		_show_game(Session.get_meta("studio_game", {}))
		return
	_status.text = L.t("loading")
	var r := await Api.request("GET", "/api/studio/places/" + place_id)
	if not r.ok:
		log_line({"level": "error", "msg": r.message})
		return
	_load(r.data.melt if r.data.melt is Dictionary else {})
	_set_version(int(r.data.get("place", {}).get("version", -1)))
	_show_game(r.data.get("place", {}).get("game", {}))
	_status.text = ""


func _load(melt: Dictionary) -> void:
	doc.load_melt(melt)
	explorer.rebind()
	props.rebind()
	view.rebind()
	gui_layer.rebind()
	scripts.rebind()
	doc.tree.changed.connect(_on_tree_changed)
	_refresh_history()
	_refresh_selection_status()
	_update_title()
	var ws := doc.tree.service("Workspace")
	if ws != "":
		explorer._collapsed[ws] = false


func save() -> bool:
	if _saving or (place_id == "" and not StudioLocal.active()):
		return false
	scripts._commit()
	var revision := doc.revision
	var snapshot := doc.to_melt().duplicate(true)
	if StudioLocal.active():
		var err := StudioLocal.save_document(snapshot)
		if err != OK:
			var reason := L.t("st_local_save_conflict") if err == ERR_BUSY else L.t("st_local_save_failed", [error_string(err)])
			log_line({"level": "error", "msg": reason})
			_status.text = L.t("st_save_failed")
			UI.toast(reason, "error")
			return false
		doc.mark_saved()
		_status.text = L.t("st_saved_at", [Time.get_time_string_from_system().substr(0, 5)])
		return true

	_saving = true
	_status.text = L.t("saving")
	var body := {"melt": snapshot}
	if _version >= 0:
		body.base_version = _version
	var r := await Api.request("PUT", "/api/studio/places/" + place_id, body)
	if r.status == 409:
		_status.text = L.t("st_conflict_status")
		if await UI.confirm(self, r.message, L.t("st_conflict_text"), L.t("st_save_over"), true):
			body.force = true
			r = await Api.request("PUT", "/api/studio/places/" + place_id, body)
		else:
			_saving = false
			_conflict = true
			return false
	_saving = false
	_autosave = AUTOSAVE_SEC
	if r.ok:
		_conflict = false
		_set_version(int(r.data.get("place", {}).get("version", -1)))
		scripts._commit()
		if doc.revision != revision:
			_status.text = L.t("st_save_pending_edits")
			return false
		doc.mark_saved()
		_status.text = L.t("st_saved_at", [Time.get_time_string_from_system().substr(0, 5)])
		return true
	log_line({"level": "error", "msg": r.message})
	_status.text = L.t("st_save_failed")
	return false


func _set_version(v: int) -> void:
	_version = v
	Session.set_meta("studio_version", v)


func _process(delta: float) -> void:
	# After "don't save over theirs", only a manual save tries again.
	if not StudioLocal.active() and doc.dirty and not _saving and not _conflict:
		_autosave -= delta
		if _autosave <= 0.0:
			save()


func _close() -> void:
	if _closing:
		return
	_closing = true
	scripts._commit()
	if doc.dirty:
		var action := await _close_choice()
		if action == "" or (action == "save" and not await save()):
			_closing = false
			return
	if StudioLocal.active():
		get_tree().quit()
		return
	Session.studio_place_id = ""
	_closing = false
	UI.goto("res://scenes/main_menu.tscn")


func _close_choice() -> String:
	var dialog := ConfirmationDialog.new()
	dialog.theme = theme
	dialog.title = L.t("st_unsaved_q")
	dialog.dialog_text = L.t("st_unsaved_text")
	dialog.ok_button_text = L.t("st_save")
	dialog.cancel_button_text = L.t("cancel")
	dialog.add_button(L.t("st_discard_changes"), true, "discard")
	var result := [""]
	dialog.confirmed.connect(func(): result[0] = "save")
	dialog.custom_action.connect(func(action):
		result[0] = action
		dialog.hide())
	add_child(dialog)
	dialog.popup_centered()
	while dialog.visible:
		await get_tree().process_frame
	dialog.queue_free()
	return result[0]


func _export() -> void:
	scripts._commit()
	var data := JSON.stringify(doc.to_melt(), "\t").to_utf8_buffer()
	var name := str(doc.meta.get("name", "place")).validate_filename() + ".melt"
	StudioFiles.save_file(name, ["*.melt ; Meltiew place"], data, func(path): log_line({"level": "info", "msg": L.t("st_exported", [path])}))


## What's selected (the whole place when nothing is) as an .obj with its .mtl and
## textures in a zip, for Blender and the like: rigs in the pose they're in.
func _export_obj() -> void:
	var ids: Array = doc.selection.duplicate()
	var whole := ids.is_empty()
	if whole:
		ids = [doc.tree.service("Workspace")]
	var name := (str(doc.meta.get("name", "place")) if whole or ids.size() > 1 else doc.tree.name_of(ids[0])).validate_filename()
	var data: PackedByteArray = await ObjExport.selection(view.scene, ids, name)
	if data.is_empty():
		log_line({"level": "warn", "msg": L.t("st_export_obj_empty")})
		return
	StudioFiles.save_file(name + ".zip", ["*.zip ; OBJ + MTL + PNG"], data, func(path): log_line({"level": "info", "msg": L.t("st_exported", [path])}))


## Imports a .melt file as a new place in your list and opens it.
func _import() -> void:
	if StudioLocal.active():
		UI.toast(L.t("st_local_only"))
		return
	StudioFiles.open_file(["*.melt ; Meltiew place", "*.marp ; Meltiew place (old)"], func(path: String, bytes: PackedByteArray):
		var melt: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if not (melt is Dictionary and melt.get("format") in ["melt", "marp"]):
			UI.toast(L.t("st_bad_file"), "error")
			return
		var r := await Api.request("POST", "/api/studio/places", {"name": str(melt.get("meta", {}).get("name", path.get_file().get_basename())), "melt": melt})
		if not r.ok:
			UI.toast(r.message, "error")
			return
		Session.studio_place_id = str(r.data.place.id)
		UI.goto("res://scenes/studio.tscn"))


func _open_assets(done := Callable(), kind := "image") -> void:
	if StudioLocal.active():
		UI.toast(L.t("st_local_only"))
		return
	assets.open(done, kind)


## The Animator covers the whole Studio while it's open.
func _open_animator() -> void:
	if StudioLocal.active():
		UI.toast(L.t("st_local_only"))
		return
	if animator == null:
		var layer := CanvasLayer.new()
		layer.layer = 40
		add_child(layer)
		animator = StudioAnimator.new()
		animator.theme = UI.theme
		layer.add_child(animator)
	animator.open()


func _open_settings() -> void:
	if StudioLocal.active():
		UI.toast(L.t("st_local_only"))
		return
	scripts._commit()
	var pick: Dictionary = await PublishTarget.choose(self, place_id)
	match str(pick.get("kind", "")):
		"current":
			if await save():
				settings.open()
		"new":
			var r := await Api.request("POST", "/api/studio/places", {"name": str(doc.meta.get("name", "")), "melt": doc.to_melt()})
			if not r.ok:
				UI.toast(r.message, "error")
				return
			_switch_place(str(r.data.place.id), {})
			settings.open()
		"place":
			if not await UI.confirm(self, L.t("st_pub_replace_q", [pick.name]), L.t("st_pub_replace_text"), L.t("st_pub_replace")):
				return
			var r := await Api.request("PUT", "/api/studio/places/" + str(pick.id), {"melt": doc.to_melt(), "keep_meta": true})
			if not r.ok:
				UI.toast(r.message, "error")
				return
			_switch_place(str(pick.id), r.data.get("meta", {}))
			settings.open()


## From now on this editor works on another place (just published into).
func _switch_place(id: String, meta: Dictionary) -> void:
	place_id = id
	settings.place_id = id
	Session.studio_place_id = id
	_set_version(-1)
	if not meta.is_empty():
		doc.meta = meta
	doc.mark_saved()
	_update_title()


## Runs the place right here: server scripts in a local VM, you as the only player.
func play_test() -> void:
	scripts._commit()
	var melt := doc.to_melt()
	Session.studio_melt = melt
	Session.set_meta("studio_dirty", doc.dirty)
	Session.test_melt = melt
	# A fresh test: starts in this place, with no saved data and nothing from a teleport.
	for k in ["test_place", "tp_join", "test_ds"]:
		Session.remove_meta(k)
	Session.pending_game = "test"
	Session.pending_server = "auto"
	UI.goto("res://scenes/game.tscn")


# --- inserting -----------------------------------------------------------------------

func _paste_target() -> String:
	var sel := doc.primary()
	return doc.tree.parent_of(sel) if sel != "" else doc.tree.service("Workspace")


func _selected_of(check: Callable) -> String:
	var sel := doc.primary()
	while sel != "" and sel != PlaceTree.ROOT:
		if check.call(sel):
			return sel
		sel = doc.tree.parent_of(sel)
	return ""


func insert(c: String, parent := "") -> void:
	var t := doc.tree
	var ws := t.service("Workspace")
	var p := {}
	var definition := StudioSchema.raw(c)
	var cat := str(definition.get("category", ""))
	if not bool(definition.get("creatable", false)):
		return
	if cat == "UI":
		cat = "GUI"
	var needs_screen := false
	if parent == "":
		var required := ""
		if c in Placement.PART_CHILDREN:
			parent = _selected_of(func(i): return t.is_a(i, "BasePart"))
			required = "st_need_part"
		elif c in Placement.LIGHTS:
			parent = _selected_of(func(i): return Placement.light_parent(t, i))
			required = "st_insert_need_light_host"
		elif c in Placement.EFFECTS:
			parent = _selected_of(func(i): return Placement.effect_parent(t, i))
			required = "st_insert_need_effect_host"
		elif c in PlaceGui.DECOR:
			parent = _selected_of(func(i): return t.is_a(i, "GuiObject"))
			required = "st_need_gui"
		elif c == "BillboardGui":
			parent = _selected_of(func(i): return Placement.billboard_parent(t, i))
			required = "st_insert_need_model_or_part"
		else:
			var gui_host := _selected_of(func(i): return Placement.gui_parent(t, i))
			match c:
				"ScreenGui":
					parent = t.service("StarterGui")
				"Sky":
					parent = t.service("Lighting")
				"Team":
					parent = t.service("Teams")
				"Beam":
					parent = _selected_of(func(i): return Placement.in_workspace(t, i))
					if parent == "":
						parent = ws
				"Script":
					parent = doc.primary() if doc.primary() != "" and not t.is_a(doc.primary(), "LuaSourceContainer") else t.service("ServerScriptService")
				"LocalScript":
					parent = gui_host if gui_host != "" else t.child_of_class(t.service("StarterPlayer"), "StarterPlayerScripts")
				"ModuleScript", "RemoteEvent", "RemoteFunction", "BindableEvent":
					parent = t.service("ReplicatedStorage")
				_:
					if c != "ScreenGui" and StudioSchema.is_a(c, "GuiObject"):
						parent = gui_host
						if parent == "":
							parent = t.child_of_class(t.service("StarterGui"), "ScreenGui")
							needs_screen = parent == "" and t.has(t.service("StarterGui"))
					else:
						parent = _selected_of(func(i): return t.cls(i) in ["Model", "Folder"] and t.is_descendant(i, ws))
						if parent == "":
							parent = ws
		if parent == "" and not needs_screen and required != "":
			UI.toast(L.t(required), "error")
			return
	var issue := "" if needs_screen else Placement.issue(t, c, parent)
	if issue != "":
		UI.toast(L.t(issue), "error")
		return
	if c == "Sky":
		var old := t.child_of_class(parent, "Sky")
		if old != "":
			doc.select([old])
			explorer.reveal_selection(false)
			return
	if needs_screen:
		doc.begin_batch()
		parent = doc.insert("ScreenGui", t.service("StarterGui"))
	if cat == "GUI" and c not in ["ScreenGui", "BillboardGui"]:
		_center_tabs.current_tab = 0
		_ui_button.set_pressed_no_signal(true)
		_update_gui_visibility()
	if c != "Attachment" and StudioSchema.prop_type(c, "Position") == "Vector3":
		var at := view.insert_point()
		var size: Variant = StudioSchema.default_of(c, "Size")
		var h: float = size.y / 2.0 if size is Vector3 else 1.0
		p["Position"] = Vector3(snappedf(at.x, 0.5), snappedf(at.y + h, 0.25), snappedf(at.z, 0.5))
	var id := doc.insert(c, parent, p)
	if needs_screen:
		doc.end_batch("Insert " + c)
	explorer.reveal_selection(false)
	if StudioSchema.is_a(c, "LuaSourceContainer"):
		open_script(id)


# --- scripts & output -----------------------------------------------------------------

func open_script(id: String) -> void:
	if not doc.tree.is_a(id, "LuaSourceContainer"):
		return
	scripts.open_script(id)
	var name := doc.tree.name_of(id)
	var idx := -1
	for i in _center_tabs.tab_count:
		if _center_tabs.get_tab_metadata(i) == id:
			idx = i
	if idx < 0:
		_center_tabs.add_tab(name, Style.icon("script", Style.MUTED))
		idx = _center_tabs.tab_count - 1
		_center_tabs.set_tab_metadata(idx, id)
		_center_tabs.set_tab_button_icon(idx, _center_tabs.get_theme_icon("close", "TabBar"))
	_center_tabs.current_tab = idx
	_on_center_tab(idx)


func _on_center_tab(i: int) -> void:
	var id: Variant = _center_tabs.get_tab_metadata(i)
	var on_script: bool = id is String and id != ""
	scripts.visible = on_script
	view.visible = not on_script
	_update_gui_visibility()
	_refresh_camera_hint()
	if on_script:
		scripts.open_script(id)


func _on_script_closed(id: String) -> void:
	for i in _center_tabs.tab_count:
		if _center_tabs.get_tab_metadata(i) == id:
			_center_tabs.remove_tab(i)
			break
	_center_tabs.current_tab = 0
	_on_center_tab(0)


func _on_tree_changed(id: String, key: String) -> void:
	if key == "Source" and _checker:
		var err: String = _checker.call_function("__check", str(doc.tree.prop(id, "Source")), 1.0)
		if err != "":
			log_line({"level": "error", "msg": err.replace("script:", doc.tree.full_name(id) + ":"), "src": ""})
	if key == "Name":
		for i in _center_tabs.tab_count:
			if _center_tabs.get_tab_metadata(i) == id:
				_center_tabs.set_tab_title(i, doc.tree.name_of(id))
	if key == "Name" or key == "" or id == doc.tree.service("Workspace"):
		_update_title()
		_refresh_selection_status()


func _on_selection() -> void:
	_refresh_selection_status()
	var id := doc.primary()
	if id != "" and (StudioSchema.is_a(doc.tree.cls(id), "GuiObject") or doc.tree.cls(id) == "ScreenGui"):
		_ui_button.set_pressed_no_signal(true)
		_update_gui_visibility()


func log_line(line: Dictionary) -> void:
	_output_empty.visible = false
	var color: Color = {"error": Style.ERROR, "warn": Style.WARN}.get(str(line.get("level", "")), Style.TEXT)
	var src := str(line.get("src", ""))
	var t := Time.get_time_string_from_system().substr(0, 8)
	output.push_mono()
	output.push_color(Style.DIM)
	output.add_text(t + "  ")
	output.pop()
	if src != "":
		output.push_color(Style.MUTED)
		output.add_text(src + "  ")
		output.pop()
	output.push_color(color)
	output.add_text(str(line.get("msg", "")))
	output.pop()
	output.pop()
	output.newline()


# --- keyboard ------------------------------------------------------------------------

func _shortcut_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	var typing := get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is TextEdit
	var k: int = e.keycode
	if e.ctrl_pressed or e.meta_pressed:
		match k:
			KEY_S:
				save()
			KEY_K:
				_open_quick_insert()
			KEY_I:
				_open_context_insert(doc.primary())
			KEY_E:
				if not e.shift_pressed:
					return
				_reveal_selection()
			KEY_Z:
				if not typing:
					doc.undo()
				else:
					return
			KEY_Y:
				if not typing:
					doc.redo()
				else:
					return
			KEY_D:
				doc.duplicate_selection()
			KEY_C:
				if typing:
					return
				doc.copy_selection()
			KEY_V:
				if typing:
					return
				doc.paste(_paste_target())
			KEY_G:
				doc.group_selection()
			_:
				return
		get_viewport().set_input_as_handled()
		return
	if typing:
		return
	match k:
		KEY_DELETE, KEY_BACKSPACE:
			doc.delete_selection()
		KEY_1:
			_set_tool("select")
		KEY_2:
			_set_tool("move")
		KEY_3:
			_set_tool("scale")
		KEY_4:
			_set_tool("rotate")
		KEY_F:
			_frame_selection()
		KEY_F5:
			play_test()
		_:
			return
	get_viewport().set_input_as_handled()
