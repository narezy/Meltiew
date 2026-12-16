class_name AvatarPage
extends VBoxContainer

const Chrome = preload("res://scripts/ui/client_chrome.gd")
const Draft = preload("res://scripts/screens/pages/avatar_draft.gd")
const RoundPaint = preload("res://scripts/ui/round_button_paint.gd")
const TABS := [["body", "av_body"], ["wardrobe", "av_wardrobe"], ["profile", "profile"]]
const FIT_PRESETS := [
	["idle", "av_motion_stand"], ["walk", "av_motion_walk"], ["run", "av_motion_run"], ["sit", "av_motion_sit"],
]
const FIT_GESTURES := [
	["wave", "emote_wave"], ["dance", "emote_dance"], ["cheer", "emote_cheer"],
	["hug", "emote_hug"], ["laugh", "emote_laugh"],
]

var request_override := Callable()
var _draft := Draft.new()
var _stage: AvatarStage
var _split: BoxContainer
var _preview_card: PanelContainer
var _preview_status: Label
var _compare: Button
var _scroll: ScrollContainer
var _view: VBoxContainer
var _secondary: HFlowContainer
var _tabs := {}
var _active := "colors"
var _body_tab := "colors"
var _wardrobe_tab := "clothes"
var _scroll_at := {}
var _render_version := 0
var _target := "torso"
var _selected_parts: Array = ["torso"]
var _part_buttons := {}
var _swatches: Array[Button] = []
var _color_status: Label
var _hex: LineEdit
var _picker: ColorPickerButton
var _save: Button
var _discard: Button
var _status: Label
var _conflict_panel: PanelContainer
var _conflict_title: Label
var _action_state := ""
var _saving := false
var _save_serial := 0
var _writing_session := false
var _show_saved := false
var _edit_controls: Array[Control] = []
var _wardrobe_state := ""
var _cloth_items := {}
var _animations_state := ""
var _animations: Array = []
var _motion_toggle: Button
var _motion_drawer: VBoxContainer
var _motion_buttons := {}
var _motion_stop: Button
var _motion_more: MenuButton
var _motion_library: Button
var _motion_feedback: Label
var _animation_layer: CanvasLayer
var _animation_scroll: ScrollContainer
var _animation_list: VBoxContainer
var _animation_target := ""
var _move_id := "idle"
var _move_name := ""
var _move_status := ""
var _move_attempt := 0
var _item_widget := {}
var _hand_off_item := ""
var _handoff_focused := ""
var _name_edit: LineEdit
var _bio_edit: TextEdit
var _owned_snapshot := ""


func _ready() -> void:
	name = "AvatarWorkspace"
	theme = Chrome.theme()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 13)
	var retained: Variant = Session.get_meta(Draft.CACHE_KEY, {})
	_draft.open(Session.user, retained if retained is Dictionary else {})
	_owned_snapshot = _inventory_signature()
	add_child(_header())
	add_child(_navigation())
	add_child(_build_conflicts())
	_split = BoxContainer.new()
	_split.name = "AvatarWorkbench"
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_theme_constant_override("separation", 12)
	add_child(_split)
	_split.add_child(_build_preview())
	_split.add_child(_build_editor())
	add_child(_build_footer())
	resized.connect(_fit)
	_stage.resized.connect(_fit_preview)
	if _stage.avatar.anim_player:
		_stage.avatar.anim_player.animation_finished.connect(_motion_finished)
	Session.user_changed.connect(_session_changed)
	_fit.call_deferred()
	var section := str(Session.get_meta("avatar_section", "colors"))
	var item := str(Session.get_meta("avatar_item", ""))
	Session.remove_meta("avatar_section")
	Session.remove_meta("avatar_item")
	show_section(section, item)
	_apply_preview()
	_update_footer()
	_remember()


func _exit_tree() -> void:
	_remember()


func before_leave(notify := true) -> bool:
	_remember()
	if _saving:
		if notify:
			UI.toast(L.t("av_save_in_flight"))
		return false
	return true


func refresh() -> void:
	_session_changed()
	if _active == "clothes":
		_load_clothes(true)
	if is_instance_valid(_animation_layer):
		_load_animations()


func _header() -> Control:
	var column := UI.vbox(2)
	column.add_child(Chrome.label(L.t("nav_avatar"), 31, Chrome.TEXT, "black"))
	column.add_child(Chrome.prose(L.t("av_intro"), 15))
	return column


func _navigation() -> Control:
	var shell := Chrome.card(4, Chrome.RAIL, 6)
	var bar := HFlowContainer.new()
	bar.name = "AvatarSections"
	bar.add_theme_constant_override("h_separation", 4)
	bar.add_theme_constant_override("v_separation", 3)
	shell.add_child(bar)
	for row in TABS:
		var id: String = row[0]
		var b := Chrome.button(L.t(row[1]), "tab", 35)
		b.name = "Section" + id.capitalize()
		b.toggle_mode = true
		b.custom_minimum_size.x = 94
		b.pressed.connect(func():
			show_section(_body_tab if id == "body" else (_wardrobe_tab if id == "wardrobe" else id)))
		bar.add_child(b)
		_tabs[id] = b
	return shell


func _build_conflicts() -> Control:
	_conflict_panel = Chrome.card(10, Chrome.RAIL, 6)
	_conflict_panel.name = "AvatarConflict"
	_conflict_panel.visible = false
	var body := UI.vbox(6)
	_conflict_panel.add_child(body)
	_conflict_title = Chrome.prose("", 15, Chrome.TEXT)
	body.add_child(_conflict_title)
	var row := UI.hbox(6)
	body.add_child(row)
	var saved := _edit_button(L.t("av_use_saved"), "surface", 33)
	saved.name = "ResolveUseSaved"
	saved.pressed.connect(func(): _resolve_conflicts(false))
	row.add_child(saved)
	var keep := _edit_button(L.t("av_keep_edits"), "surface", 33)
	keep.name = "ResolveKeepEdits"
	keep.pressed.connect(func(): _resolve_conflicts(true))
	row.add_child(keep)
	return _conflict_panel


func _build_preview() -> Control:
	_preview_card = Chrome.card(11, Chrome.RAIL, 7)
	_preview_card.name = "AvatarPreview"
	_preview_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_card.size_flags_stretch_ratio = 0.72
	var box := UI.vbox(8)
	_preview_card.add_child(box)
	var header := UI.hbox(7)
	box.add_child(header)
	header.add_child(Chrome.label(L.t("av_preview"), 16, Chrome.TEXT, "bold"))
	_preview_status = Chrome.label("", 13, Chrome.MUTED)
	_preview_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_preview_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_preview_status)
	var frame := Chrome.card(0, Chrome.INK, 5)
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.clip_contents = true
	box.add_child(frame)
	_stage = AvatarStage.new()
	_stage.name = "MellyPreview"
	_stage.auto_spin = 0.0
	_stage.zoom = 1.0
	frame.add_child(_stage)
	var footer := HFlowContainer.new()
	footer.add_theme_constant_override("h_separation", 5)
	footer.add_theme_constant_override("v_separation", 4)
	box.add_child(footer)
	var hint := Chrome.label(L.t("av_drag"), 13)
	hint.add_theme_color_override("font_color", Chrome.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)
	_compare = Chrome.button(L.t("av_compare_saved"), "flat", 29)
	_compare.name = "CompareSaved"
	_compare.toggle_mode = true
	_compare.pressed.connect(func():
		_show_saved = not _show_saved and _draft.dirty()
		_apply_preview())
	footer.add_child(_compare)
	_build_motion_tools(box)
	return _preview_card


func _build_editor() -> Control:
	var panel := Chrome.card(12, Chrome.PANEL, 7)
	panel.name = "AvatarEditor"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.18
	var box := UI.vbox(9)
	panel.add_child(box)
	_secondary = HFlowContainer.new()
	_secondary.name = "AvatarSubsections"
	_secondary.add_theme_constant_override("h_separation", 5)
	_secondary.add_theme_constant_override("v_separation", 4)
	box.add_child(_secondary)
	_scroll = ScrollContainer.new()
	_scroll.name = "AvatarEditorScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_view = UI.vbox(12)
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_view)
	return panel


func _build_footer() -> Control:
	var surface := Chrome.card(7, Chrome.RAIL, 6)
	surface.name = "AvatarSaveBar"
	var row := UI.hbox(7)
	surface.add_child(row)
	_status = Chrome.label("", 14, Chrome.MUTED, "bold")
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(_status)
	_discard = Chrome.button(L.t("av_discard"), "flat", 35)
	_discard.name = "AvatarDiscard"
	_discard.pressed.connect(_discard_changes)
	row.add_child(_discard)
	_save = Chrome.button(L.t("save"), "primary", 35)
	_save.name = "AvatarSave"
	_save.custom_minimum_size.x = 106
	_save.pressed.connect(_on_save)
	row.add_child(_save)
	return surface


func _fit() -> void:
	if not is_instance_valid(_split):
		return
	var tight := size.x < 715.0 and size.y > 580.0
	_split.vertical = tight
	_preview_card.custom_minimum_size = Vector2(0, 205) if tight else Vector2(240, 178)
	_preview_card.size_flags_vertical = Control.SIZE_FILL if tight else Control.SIZE_EXPAND_FILL
	_fit_preview()


func _fit_preview() -> void:
	if not is_instance_valid(_stage) or _stage.size.y <= 1:
		return
	var ratio := _stage.size.x / _stage.size.y
	_stage.zoom = clampf(ratio / 0.59, 0.76, 1.12)


func show_section(id: String, item_id := "") -> void:
	if id in ["moves", "animations", "my_animations"]:
		if _view.get_child_count() == 0:
			_render_section()
		_set_motion_open(true)
		if id != "moves" or item_id.begins_with("anim://"):
			_open_animation_library.call_deferred(item_id)
		elif _motion_buttons.has(item_id):
			_motion_buttons[item_id].grab_focus.call_deferred()
		else:
			_motion_toggle.grab_focus.call_deferred()
		return
	if id == "body":
		id = _body_tab
	elif id == "wardrobe":
		id = _wardrobe_tab
	if id not in ["colors", "faces", "clothes", "hats", "profile"]:
		id = "colors"
	if _scroll:
		_scroll_at[_active] = _scroll.scroll_vertical
	if id in ["colors", "faces"]:
		_body_tab = id
	elif id in ["clothes", "hats"]:
		_wardrobe_tab = id
	_active = id
	if item_id != "":
		_hand_off_item = item_id
		_handoff_focused = ""
	elif id not in ["faces", "clothes", "hats"]:
		_hand_off_item = ""
	_render_section()
	if id == "clothes":
		_load_clothes()


func _group() -> String:
	if _active in ["colors", "faces"]:
		return "body"
	if _active in ["clothes", "hats"]:
		return "wardrobe"
	return _active


func _render_section(keep_scroll := false) -> void:
	if _view == null:
		return
	var scroll := _scroll.scroll_vertical if keep_scroll else int(_scroll_at.get(_active, 0))
	_render_version += 1
	var version := _render_version
	var focused: Control = get_viewport().gui_get_focus_owner()
	var focus_name := str(focused.name) if focused and _view.is_ancestor_of(focused) and not str(focused.name).begins_with("@") else ""
	_clear(_view)
	_clear(_secondary)
	_item_widget.clear()
	_part_buttons.clear()
	_swatches.clear()
	_color_status = null
	_hex = null
	_picker = null
	_name_edit = null
	_bio_edit = null
	_edit_controls.assign(_edit_controls.filter(func(button): return is_instance_valid(button) and button.is_inside_tree()))
	var group := _group()
	for k in _tabs:
		_tabs[k].set_pressed_no_signal(k == group)
	_secondary.visible = group in ["body", "wardrobe"]
	var sub := [["colors", "colors"], ["faces", "faces"]] if group == "body" else [["clothes", "clothing"], ["hats", "accessories"]]
	if _secondary.visible:
		for row in sub:
			var id: String = row[0]
			var b := Chrome.button(L.t(row[1]), "tab", 32)
			b.toggle_mode = true
			b.set_pressed_no_signal(_active == id)
			b.pressed.connect(func(): show_section(id))
			_secondary.add_child(b)
	match _active:
		"colors":
			_build_colors()
		"faces":
			_build_faces()
		"clothes":
			_build_clothes()
		"hats":
			_build_accessories()
		"profile":
			_build_profile()
	_restore_scroll.call_deferred(version, scroll, focus_name)


func _restore_scroll(version: int, scroll: int, focus_name: String) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if version != _render_version or not is_inside_tree():
		return
	_scroll.scroll_vertical = scroll
	var item: Control = _item_widget.get(_hand_off_item)
	if item and _hand_off_item != "" and _handoff_focused != _hand_off_item:
		_scroll.ensure_control_visible(item)
		if item.focus_mode == Control.FOCUS_ALL:
			item.grab_focus()
		_handoff_focused = _hand_off_item
	elif focus_name != "":
		var next := _view.find_child(focus_name, true, false) as Control
		if next and next.focus_mode == Control.FOCUS_ALL and (not next is BaseButton or not (next as BaseButton).disabled):
			next.grab_focus()


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _title(text: String) -> void:
	_view.add_child(Chrome.label(text, 19, Chrome.TEXT, "bold"))


func _section_title(parent: Container, title: String, count := -1) -> void:
	var row := UI.hbox(8)
	row.add_child(Chrome.label(title, 15, Chrome.TEXT, "bold"))
	row.add_child(UI.spacer())
	if count >= 0:
		row.add_child(Chrome.label(str(count), 14, Chrome.MUTED))
	parent.add_child(row)


func _line() -> void:
	_view.add_child(HSeparator.new())


func _edit_button(text: String, kind := "surface", height := 35, blocked := false) -> Button:
	var b := Chrome.button(text, kind, height)
	_track_edit(b, blocked)
	return b


func _track_edit(control: Control, blocked := false) -> void:
	control.set_meta("avatar_blocked", blocked)
	_edit_controls.append(control)
	_lock_control(control)


func _lock_control(control: Control) -> void:
	if control is BaseButton:
		control.disabled = _saving or bool(control.get_meta("avatar_blocked", false))
	elif control is LineEdit or control is TextEdit:
		control.editable = not _saving


func _lock_edits() -> void:
	_edit_controls.assign(_edit_controls.filter(func(c): return is_instance_valid(c) and c.is_inside_tree()))
	for control in _edit_controls:
		_lock_control(control)


func _build_colors() -> void:
	_title(L.t("what_to_paint"))
	var parts := HFlowContainer.new()
	parts.add_theme_constant_override("h_separation", 5)
	parts.add_theme_constant_override("v_separation", 5)
	var choices: Array = [
		["_all", L.t("whole_body"), Session.BODY_PARTS],
		["_arms", L.t("both_arms"), ["arm_l", "arm_r"]],
		["_legs", L.t("both_legs"), ["leg_l", "leg_r"]],
	]
	for part in Session.BODY_PARTS:
		choices.append([part, L.t("part_" + part), [part]])
	for p in choices:
		var b := Chrome.button(p[1], "tab", 33)
		b.name = "BodyTarget" + str(p[0]).validate_node_name()
		b.toggle_mode = true
		b.set_pressed_no_signal(p[0] == _target)
		b.pressed.connect(func(): _select_parts(p[0], p[2]))
		parts.add_child(b)
		_part_buttons[p[0]] = b
	_view.add_child(parts)
	_line()
	var section := UI.hbox(8)
	var left := Chrome.label(L.t("av_palette"), 16, Chrome.TEXT, "bold")
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(left)
	_color_status = Chrome.label("", 14, Chrome.MUTED)
	_color_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	section.add_child(_color_status)
	_view.add_child(section)
	var palette := HFlowContainer.new()
	palette.name = "BodyPalette"
	palette.add_theme_constant_override("h_separation", 7)
	palette.add_theme_constant_override("v_separation", 6)
	for hex in UI.SWATCHES:
		var swatch := Button.new()
		swatch.name = "Swatch" + hex.trim_prefix("#")
		swatch.custom_minimum_size = Vector2(36, 36)
		swatch.focus_mode = Control.FOCUS_ALL
		swatch.tooltip_text = hex
		swatch.accessibility_name = L.t("av_swatch", [hex])
		swatch.set_meta("hex", hex)
		_track_edit(swatch)
		swatch.pressed.connect(func():
			Sfx.click()
			_paint(hex))
		_swatches.append(swatch)
		palette.add_child(swatch)
	_view.add_child(palette)
	var custom := HFlowContainer.new()
	custom.add_theme_constant_override("h_separation", 6)
	custom.add_theme_constant_override("v_separation", 4)
	_view.add_child(custom)
	custom.add_child(Chrome.label(L.t("custom_color"), 15, Chrome.TEXT, "bold"))
	_picker = ColorPickerButton.new()
	_picker.name = "CustomColor"
	_picker.theme = Chrome.theme()
	_picker.edit_alpha = false
	_picker.custom_minimum_size = Vector2(62, 33)
	_picker.tooltip_text = L.t("custom_color")
	_picker.accessibility_name = _picker.tooltip_text
	for mode in ["normal", "hover", "pressed"]:
		_picker.add_theme_stylebox_override(mode, Chrome.box(Chrome.RAIL, 5, 6, 4))
	_picker.add_theme_stylebox_override("focus", Chrome.focus(5))
	_picker.color_changed.connect(func(c): _paint("#" + c.to_html(false)))
	_track_edit(_picker)
	custom.add_child(_picker)
	_hex = Chrome.field("#RRGGBB")
	_hex.name = "BodyHexColor"
	_hex.max_length = 7
	_hex.custom_minimum_size = Vector2(101, 34)
	_hex.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_hex.accessibility_name = L.t("av_hex")
	_hex.text_submitted.connect(_hex_submitted)
	custom.add_child(_hex)
	_track_edit(_hex)
	_line()
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 5)
	actions.add_theme_constant_override("v_separation", 5)
	var random := _edit_button(L.t("av_random_colors"), "flat", 33)
	random.pressed.connect(func(): _paint(str(UI.SWATCHES.pick_random())))
	actions.add_child(random)
	var reset := _edit_button(L.t("av_default_colors"), "flat", 33)
	reset.pressed.connect(func():
		for part in _selected_parts:
			_draft.update("colors." + part, Session.DEFAULT_COLORS[part])
		_draft_changed())
	actions.add_child(reset)
	_view.add_child(actions)
	_refresh_palette()


func _select_parts(id: String, parts: Array) -> void:
	_target = id
	_selected_parts = parts.duplicate()
	for k in _part_buttons:
		_part_buttons[k].set_pressed_no_signal(k == id)
	_refresh_palette()


func _refresh_palette() -> void:
	if not is_instance_valid(_color_status):
		return
	var color := str(_draft.look.colors[_selected_parts[0]])
	var mixed := _selected_parts.any(func(part): return _draft.look.colors[part] != color)
	var part_name := L.t({"_all": "whole_body", "_arms": "both_arms", "_legs": "both_legs"}.get(_target, "part_" + _target))
	_color_status.text = L.t("av_paint_target", [part_name, L.t("av_mixed_colors") if mixed else color.to_upper()])
	_color_status.tooltip_text = _color_status.text
	for sw in _swatches:
		var hex := str(sw.get_meta("hex"))
		var selected := not mixed and color == hex
		RoundPaint.apply(sw, Color(hex), Chrome.TEXT if selected else Chrome.LIGHT_LINE, 3.0 if selected else 1.5)
	if _picker:
		_picker.color = Color(color)
	if _hex:
		_hex.text = "" if mixed else color.to_upper()


func _hex_submitted(text: String) -> void:
	var value := text.strip_edges()
	if not value.begins_with("#"):
		value = "#" + value
	if value.length() != 7 or not Color.html_is_valid(value):
		UI.toast(L.t("av_hex_error"), "error")
		return
	_paint(value)
	if _hex:
		_hex.release_focus()


func _paint(hex: String) -> void:
	if _saving or not Color.html_is_valid(hex):
		return
	for part in _selected_parts:
		_draft.update("colors." + part, "#" + Color(hex).to_html(false))
	_draft_changed()


func _build_faces() -> void:
	_title(L.t("faces"))
	var current := str(_draft.look.face)
	_view.add_child(Chrome.prose(L.t("av_current_face", [current])))
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_view.add_child(grid)
	var owned := Economy.owned("face")
	for f in Faces.LIST:
		var id: String = f[0]
		if not owned.has(id) and id != current:
			continue
		var b := _edit_button("", "surface", 64)
		b.name = "Face" + Faces.slug(id).capitalize()
		b.custom_minimum_size.x = 70
		b.toggle_mode = true
		b.set_pressed_no_signal(id == current)
		b.accessibility_name = L.t("av_face_state", [id, L.t("av_equipped") if id == current else L.t("av_owned")])
		b.tooltip_text = b.accessibility_name
		var tile := ColorRect.new()
		tile.color = Color(str(_draft.look.colors.head))
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.set_anchors_preset(Control.PRESET_CENTER)
		tile.offset_left = -18
		tile.offset_right = 18
		tile.offset_top = -23
		tile.offset_bottom = 13
		var picture := TextureRect.new()
		picture.texture = Faces.texture(id)
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.set_anchors_preset(Control.PRESET_FULL_RECT)
		tile.add_child(picture)
		b.add_child(tile)
		var caption := Chrome.label(id, 12, Chrome.ACCENT if id == current else Chrome.MUTED, "bold")
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		caption.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		caption.offset_top = -20
		caption.offset_bottom = -2
		b.add_child(caption)
		b.pressed.connect(func():
			_draft.update("face", id)
			_draft_changed(true))
		grid.add_child(b)
		_item_widget[id] = b
	_add_shop("face")


func _build_clothes() -> void:
	_title(L.t("clothing"))
	_view.add_child(Chrome.prose(L.t("cloth_hint"), 14))
	var worn: Array = _draft.look.clothes
	_section_title(_view, L.t("av_wearing"), worn.size())
	if worn.is_empty():
		_view.add_child(Chrome.prose(L.t("av_nothing_worn"), 14))
	for i in range(worn.size() - 1, -1, -1):
		var id := int(worn[i])
		var it: Dictionary = _cloth_items.get(id, {})
		var row := _item_row(str(id), _cloth_name(id), L.t("av_top_layer") if i == worn.size() - 1 else "", _cloth_thumb(it), true)
		_cloth_move_button(row, id, 1)
		_cloth_move_button(row, id, -1)
		var remove := _edit_button(L.t("av_take_off"), "flat", 32)
		remove.name = "RemoveClothing%d" % id
		remove.pressed.connect(func(): _set_clothes(id, false))
		row.add_child(remove)
	_line()
	_section_title(_view, L.t("av_owned"), _cloth_items.size() if _wardrobe_state == "ok" else -1)
	if _wardrobe_state in ["", "loading"]:
		_view.add_child(Chrome.prose(L.t("av_loading_clothes"), 14))
	elif _wardrobe_state == "error":
		_load_error(L.t("av_clothes_unavailable"), func(): _load_clothes(true))
	else:
		var rest := _cloth_items.keys().filter(func(id): return not id in worn)
		rest.sort_custom(func(a, b): return _cloth_name(a).naturalnocasecmp_to(_cloth_name(b)) < 0)
		if rest.is_empty():
			_view.add_child(Chrome.prose(L.t("cloth_none" if _cloth_items.is_empty() else "av_all_clothes_worn"), 14))
		for id in rest:
			var row := _item_row(str(id), _cloth_name(id), "", _cloth_thumb(_cloth_items[id]), false)
			var b := _edit_button(L.t("shop_wear"), "surface", 32, worn.size() >= 5)
			b.name = "WearClothing%d" % int(id)
			if worn.size() >= 5:
				b.tooltip_text = L.t("cloth_max")
			b.pressed.connect(func(): _set_clothes(id, true))
			row.add_child(b)
	_add_shop("clothing")


func _cloth_name(id: int) -> String:
	var name_ := str(_cloth_items.get(id, {}).get("name", ""))
	return name_ if name_ != "" else L.t("av_clothing_item", [id])


func _cloth_thumb(item: Dictionary) -> Control:
	var tile := PanelContainer.new()
	tile.clip_contents = true
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.custom_minimum_size = Vector2(37, 38)
	tile.add_theme_stylebox_override("panel", Chrome.box(Color(str(_draft.look.colors.torso)), 4, 0, 0, Chrome.LINE))
	var image := _texture_picture(null, Vector2(31, 32))
	tile.add_child(image)
	var ref := str(item.get("image", ""))
	if ref != "":
		var picture: WeakRef = weakref(image)
		var front := ClothingLayout.torso_front()
		AssetCache.fetch(ref, func(texture: Texture2D):
			var pic: TextureRect = picture.get_ref()
			if pic and texture:
				var atlas := AtlasTexture.new()
				atlas.atlas = texture
				atlas.region = front
				pic.texture = atlas)
	return tile


func _cloth_move_button(row: HBoxContainer, id: int, direction: int) -> void:
	var worn: Array = _draft.look.clothes
	var to := worn.find(id) + direction
	var tag := "Up" if direction > 0 else "Down"
	var b := _edit_button("↑" if direction > 0 else "↓", "flat", 32, to < 0 or to >= worn.size())
	b.name = "Layer%s%d" % [tag, id]
	b.custom_minimum_size.x = 29
	b.tooltip_text = L.t("av_layer_up" if direction > 0 else "av_layer_down")
	b.accessibility_name = b.tooltip_text
	b.pressed.connect(func(): _move_layer(id, direction))
	row.add_child(b)


func _move_layer(id: int, direction: int) -> void:
	if _saving:
		return
	var layers: Array = _draft.look.clothes.duplicate()
	var from := layers.find(id)
	var to := from + direction
	if from < 0 or to < 0 or to >= layers.size():
		return
	layers[from] = layers[to]
	layers[to] = id
	_draft.update("clothes", layers)
	_draft_changed(true)


func _set_clothes(id: int, wearing: bool) -> void:
	if _saving:
		return
	var layers: Array = _draft.look.clothes.duplicate()
	if not wearing:
		layers.erase(id)
	elif _cloth_items.has(id) and id not in layers and layers.size() < 5:
		layers.append(id)
	else:
		return
	_draft.update("clothes", layers)
	_draft_changed(true)


func _build_accessories() -> void:
	_title(L.t("accessories"))
	_view.add_child(Chrome.prose(L.t("acc_hint", [Accessories.max_worn]), 14))
	var worn: Array = _draft.look.accessories
	_section_title(_view, L.t("av_wearing"), worn.size())
	if worn.is_empty():
		_view.add_child(Chrome.prose(L.t("av_nothing_worn"), 14))
	for value in worn:
		var id := str(value)
		var row := _item_row(id, Accessories.name_of(id), L.t("av_equipped"), _accessory_thumb(id), true)
		var off := _edit_button(L.t("av_take_off"), "flat", 32)
		off.name = "RemoveAccessory" + id.validate_node_name()
		off.pressed.connect(func(): _set_accessory(id, false))
		row.add_child(off)
	if not worn.is_empty():
		var all := _edit_button(L.t("acc_take_off"), "flat", 32)
		all.pressed.connect(func():
			_draft.update("accessories", [])
			_draft_changed(true))
		_view.add_child(all)
	_line()
	var owned := Economy.owned("accessory")
	_section_title(_view, L.t("av_owned"), owned.size())
	var listed := false
	for it in Accessories.items():
		var id := str(it.id)
		if not owned.has(id) or worn.has(id):
			continue
		listed = true
		var replaced := _accessory_replaced(id)
		var row := _item_row(id, Accessories.name_of(id), L.t("av_replaces", [Accessories.name_of(replaced)]) if replaced != "" else "", _accessory_thumb(id), false)
		var b := _edit_button(L.t("av_replace") if replaced != "" else L.t("shop_wear"), "surface", 32, replaced == "" and worn.size() >= Accessories.max_worn)
		b.name = "WearAccessory" + id.validate_node_name()
		b.tooltip_text = L.t("av_replaces", [Accessories.name_of(replaced)]) if replaced != "" else (L.t("av_accessory_limit") if b.disabled else L.t("shop_wear"))
		b.pressed.connect(func(): _set_accessory(id, true))
		row.add_child(b)
	if not listed:
		_view.add_child(Chrome.prose(L.t("av_no_accessories"), 14))
	_add_shop("accessory")


func _accessory_replaced(id: String) -> String:
	var slot := Accessories.slot_of(id)
	if slot == "":
		return ""
	for old in _draft.look.accessories:
		if Accessories.slot_of(str(old)) == slot:
			return str(old)
	return ""


func _set_accessory(id: String, wearing: bool) -> void:
	if _saving:
		return
	var worn: Array = _draft.look.accessories.duplicate()
	if not wearing:
		worn.erase(id)
	elif Accessories.has(id) and Economy.owned("accessory").has(id):
		var old := _accessory_replaced(id)
		if old == "" and worn.size() >= Accessories.max_worn:
			return
		worn = Accessories.wear(worn, id)
	else:
		return
	_draft.update("accessories", worn)
	_draft_changed(true)


func _accessory_thumb(id: String) -> TextureRect:
	var image := _texture_picture(null, Vector2(39, 39))
	if Accessories.has(id):
		var wr: WeakRef = weakref(image)
		AccessoryThumbs.fetch(id, func(texture: Texture2D):
			var pic: TextureRect = wr.get_ref()
			if pic:
				pic.texture = texture)
	return image


func _texture_picture(tex: Texture2D, extent: Vector2) -> TextureRect:
	var pic := TextureRect.new()
	pic.texture = tex
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pic.custom_minimum_size = extent
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pic


func _item_row(id: String, title: String, description: String, picture: Control, equipped: bool) -> HBoxContainer:
	var panel := Chrome.card(6, Chrome.RAIL if equipped else Chrome.PANEL, 5)
	if id == _hand_off_item:
		panel.add_theme_stylebox_override("panel", Chrome.box(Chrome.SELECTED, 5, 6, 6, Chrome.ACCENT))
	_item_widget[id] = panel
	var row := UI.hbox(7)
	row.add_child(picture)
	var words := UI.vbox(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_ := Chrome.label(title, 15, Chrome.TEXT, "bold")
	name_.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_.tooltip_text = title
	name_.mouse_filter = Control.MOUSE_FILTER_PASS
	words.add_child(name_)
	if description != "":
		var detail := Chrome.label(description, 13, Chrome.MUTED)
		detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		detail.tooltip_text = description
		words.add_child(detail)
	row.add_child(words)
	panel.add_child(row)
	_view.add_child(panel)
	return row


func _add_shop(kind: String) -> void:
	if not is_instance_valid(get_meta("menu", null)):
		return
	var row := UI.hbox(6)
	var b := Chrome.button(L.t("shop_more"), "flat", 34)
	b.pressed.connect(func():
		if not before_leave():
			return
		var menu: Variant = get_meta("menu", null)
		if is_instance_valid(menu):
			Session.set_meta("shop_category", kind)
			menu.open_page("shop"))
	row.add_child(Icon.make("shop", 17, Chrome.MUTED))
	row.add_child(b)
	_view.add_child(row)


func _load_error(message: String, retry: Callable) -> void:
	_view.add_child(Chrome.prose(message, 14, Chrome.DANGER))
	var button := Chrome.button(L.t("av_retry"), "surface", 33)
	button.pressed.connect(retry)
	_view.add_child(button)


func _build_motion_tools(parent: VBoxContainer) -> void:
	_motion_toggle = Chrome.button(L.t("av_motion_try") + " ▾", "surface", 33)
	_motion_toggle.name = "AnimationTryOn"
	_motion_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_motion_toggle.toggle_mode = true
	_motion_toggle.accessibility_name = L.t("av_motion_try")
	_motion_toggle.tooltip_text = L.t("av_moves_info")
	_motion_toggle.pressed.connect(func(): _set_motion_open(_motion_toggle.button_pressed))
	parent.add_child(_motion_toggle)

	_motion_drawer = UI.vbox(6)
	_motion_drawer.name = "AnimationTryOnDrawer"
	_motion_drawer.visible = false
	parent.add_child(_motion_drawer)
	_motion_drawer.add_child(Chrome.prose(L.t("av_moves_info"), 14))
	var presets := HFlowContainer.new()
	presets.add_theme_constant_override("h_separation", 5)
	presets.add_theme_constant_override("v_separation", 4)
	_motion_drawer.add_child(presets)
	for preset in FIT_PRESETS:
		var id: String = preset[0]
		var label := L.t(preset[1])
		var b := Chrome.button(label, "tab", 31)
		b.name = "Preview" + id
		b.toggle_mode = true
		b.accessibility_name = L.t("av_preview_move", [label])
		b.pressed.connect(func(): _preview_move(id, label))
		_motion_buttons[id] = b
		presets.add_child(b)

	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 5)
	actions.add_theme_constant_override("v_separation", 4)
	_motion_drawer.add_child(actions)
	_motion_more = MenuButton.new()
	_motion_more.name = "MoreAnimations"
	_motion_more.theme = Chrome.theme()
	_motion_more.text = L.t("av_more_motions") + " ▾"
	_motion_more.accessibility_name = L.t("av_more_motions")
	_motion_more.focus_mode = Control.FOCUS_ALL
	_motion_more.custom_minimum_size.y = 31
	var choices := _motion_more.get_popup()
	choices.theme = Chrome.theme()
	for i in FIT_GESTURES.size():
		choices.add_check_item(L.t(FIT_GESTURES[i][1]), i)
	choices.about_to_popup.connect(func():
		for i in FIT_GESTURES.size():
			choices.set_item_checked(i, _move_id == FIT_GESTURES[i][0]))
	choices.id_pressed.connect(func(i):
		if i >= 0 and i < FIT_GESTURES.size():
			_preview_move(FIT_GESTURES[i][0], L.t(FIT_GESTURES[i][1])))
	actions.add_child(_motion_more)

	_motion_library = Chrome.button(L.t("av_my_animations"), "surface", 31)
	_motion_library.name = "MyAnimations"
	_motion_library.pressed.connect(func(): _open_animation_library())
	actions.add_child(_motion_library)
	_motion_stop = Chrome.button(L.t("av_stop_move"), "surface", 31)
	_motion_stop.name = "StopAnimationPreview"
	_motion_stop.pressed.connect(_stop_move)
	actions.add_child(_motion_stop)

	_motion_feedback = Chrome.prose("", 14)
	_motion_feedback.visible = false
	_motion_drawer.add_child(_motion_feedback)
	_refresh_motion_tools()


func _set_motion_open(open: bool) -> void:
	_motion_drawer.visible = open
	_motion_toggle.set_pressed_no_signal(open)
	_motion_toggle.text = L.t("av_motion_try") + (" ▴" if open else " ▾")
	if not open:
		_close_animation_library(false)
		_stop_move()
		_motion_toggle.grab_focus.call_deferred()
	_refresh_motion_tools()


func _refresh_motion_tools() -> void:
	for id in _motion_buttons:
		_motion_buttons[id].set_pressed_no_signal(id == _move_id)
	_motion_stop.disabled = _move_id == "idle"
	_motion_feedback.text = _move_status
	_motion_feedback.visible = _move_status != ""


func _open_animation_library(target := "") -> void:
	if not is_inside_tree() or not _motion_drawer.visible:
		return
	if is_instance_valid(_animation_layer):
		return
	_animation_target = target
	var sheet := Chrome.dialog(self, 445.0, 76)
	_animation_layer = sheet[0]
	_animation_layer.name = "AvatarAnimationLibrary"
	var dim: Control = sheet[1]
	var surface: PanelContainer = sheet[2]
	var body := UI.vbox(9)
	surface.add_child(body)
	var head := UI.hbox(7)
	body.add_child(head)
	var title := Chrome.label(L.t("av_my_animations"), 19, Chrome.TEXT, "bold")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Chrome.button(L.t("close"), "flat", 31)
	close.name = "CloseAnimationLibrary"
	Chrome.escape(close)
	close.pressed.connect(func(): _close_animation_library())
	dim.set_meta("on_back", func(): _close_animation_library())
	UI.close_outside(dim, surface, func(): _close_animation_library())
	head.add_child(close)
	body.add_child(Chrome.prose(L.t("av_motion_library_info"), 14))
	_animation_scroll = ScrollContainer.new()
	_animation_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_animation_scroll.follow_focus = true
	body.add_child(_animation_scroll)
	_animation_list = UI.vbox(5)
	_animation_list.name = "OwnedAnimationList"
	_animation_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_animation_scroll.add_child(_animation_list)
	close.grab_focus.call_deferred()
	if _animations_state in ["loading", "ok"]:
		_render_animation_library()
	else:
		_load_animations()


func _close_animation_library(restore_focus := true) -> void:
	if is_instance_valid(_animation_layer):
		_animation_layer.queue_free()
	_animation_layer = null
	_animation_list = null
	_animation_scroll = null
	_animation_target = ""
	if restore_focus and is_instance_valid(_motion_library) and _motion_library.is_visible_in_tree():
		_motion_library.grab_focus.call_deferred()


func _render_animation_library() -> void:
	if not is_instance_valid(_animation_list):
		return
	_clear(_animation_list)
	_animation_scroll.custom_minimum_size.y = 48
	if _animations_state in ["", "loading"]:
		_animation_list.add_child(Chrome.prose(L.t("av_loading_animations"), 14))
		return
	if _animations_state == "error":
		_animation_scroll.custom_minimum_size.y = 65
		_animation_list.add_child(Chrome.prose(L.t("av_animations_unavailable"), 14, Chrome.DANGER))
		var retry := Chrome.button(L.t("av_retry"), "surface", 32)
		retry.pressed.connect(func(): _load_animations(true))
		_animation_list.add_child(retry)
		return
	var count := 0
	for animation in _animations:
		var ref := str(animation.get("ref", ""))
		if CustomAnims.id_of(ref) <= 0:
			continue
		var label := str(animation.get("name", ref))
		var row := UI.hbox(7)
		var b := Chrome.button(label, "tab", 34)
		b.name = "Preview" + ref.validate_node_name()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.toggle_mode = true
		b.set_pressed_no_signal(ref == _move_id)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.accessibility_name = L.t("av_preview_move", [label])
		b.pressed.connect(func():
			_close_animation_library()
			_preview_move(ref, label))
		row.add_child(b)
		var duration := "%.1f" % float(animation.get("length", 0.0))
		if L.lang == "ru":
			duration = duration.replace(".", ",")
		row.add_child(Chrome.label(L.t("av_motion_duration", [duration]), 13, Chrome.MUTED))
		_animation_list.add_child(row)
		if _animation_target == ref or _animation_target == str(CustomAnims.id_of(ref)):
			b.grab_focus.call_deferred()
			_animation_target = ""
		count += 1
	if count == 0:
		_animation_list.add_child(Chrome.prose(L.t("av_motion_library_empty"), 14))
		_animation_scroll.custom_minimum_size.y = 61
	else:
		var available := maxf(76.0, get_viewport_rect().size.y - 235.0)
		_animation_scroll.custom_minimum_size.y = minf(minf(205.0, available), 39.0 * count)


func _preview_move(id: String, name_: String) -> void:
	if not _motion_drawer.visible:
		return
	if id == "idle":
		_stop_move()
		return
	_move_attempt += 1
	var attempt := _move_attempt
	_move_id = id
	_move_name = name_
	_move_status = ""
	if id.begins_with("anim://"):
		var key := CustomAnims.id_of(id)
		if not CustomAnims.data_of(key) is Dictionary:
			_play_stage_motion("idle")
			_move_status = L.t("av_loading_move", [name_])
			_refresh_motion_tools()
			_apply_preview()
			var r := await _request("GET", "/api/animations/%d" % key)
			if not is_inside_tree() or attempt != _move_attempt or not _motion_drawer.visible or not _same_owner():
				return
			var info: Variant = r.get("data", {}).get("animation", {})
			if not r.ok or not info is Dictionary or not info.get("data") is Dictionary:
				_stop_move()
				_move_status = L.t("av_move_unavailable")
				_refresh_motion_tools()
				return
			CustomAnims.put(key, info.data)
	_move_status = ""
	_play_stage_motion(id)
	_refresh_motion_tools()
	_apply_preview()


func _play_stage_motion(id: String) -> void:
	var avatar := _stage.avatar
	if avatar.current_state().begins_with("anim://") and avatar._skeleton:
		avatar.anim_player.stop()
		avatar._skeleton.reset_bone_poses()
	avatar.restart(id)


func _motion_finished(clip: StringName) -> void:
	if (_move_id == "wave" and clip == &"Wave") or (_move_id.begins_with("anim://") and str(clip) == "C%d" % CustomAnims.id_of(_move_id)):
		_stop_move()


func _stop_move() -> void:
	_move_attempt += 1
	_move_id = "idle"
	_move_name = ""
	_move_status = ""
	if _stage:
		_play_stage_motion("idle")
	_refresh_motion_tools()
	_apply_preview()


func _build_profile() -> void:
	_title(L.t("profile"))
	_view.add_child(Chrome.prose(L.t("login_is", [str(Session.user.get("username", ""))])))
	_view.add_child(Chrome.label(L.t("nick_label"), 15, Chrome.TEXT, "bold"))
	_name_edit = Chrome.field(L.t("nick"))
	_name_edit.name = "AvatarDisplayName"
	_name_edit.max_length = 24
	_name_edit.text = str(_draft.look.display_name)
	_name_edit.text_changed.connect(func(text):
		if not _saving:
			_draft.update("display_name", text.strip_edges())
			_draft_changed())
	_view.add_child(_name_edit)
	_track_edit(_name_edit)
	_view.add_child(Chrome.label(L.t("about_me"), 15, Chrome.TEXT, "bold"))
	_bio_edit = TextEdit.new()
	_bio_edit.name = "AvatarBio"
	_bio_edit.accessibility_name = L.t("about_me")
	_bio_edit.custom_minimum_size.y = 115
	_bio_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_bio_edit.placeholder_text = L.t("bio_hint")
	_bio_edit.text = str(_draft.look.bio)
	_bio_edit.text_changed.connect(func():
		if not _saving:
			if _bio_edit.text.length() > 160:
				_bio_edit.text = _bio_edit.text.substr(0, 160)
				_bio_edit.set_caret_column(160)
			_draft.update("bio", _bio_edit.text.strip_edges())
			_draft_changed())
	_view.add_child(_bio_edit)
	_track_edit(_bio_edit)


func _request(method: String, path: String, body: Variant = null) -> Dictionary:
	if request_override.is_valid():
		var result: Variant = await request_override.call(method, path, body)
		if result is Dictionary:
			return result
		return {"ok": false, "data": {}, "message": L.t("err_request")}
	return await Api.request(method, path, body)


func _load_clothes(force := false) -> void:
	if _wardrobe_state == "loading" or (_wardrobe_state == "ok" and not force):
		return
	_wardrobe_state = "loading"
	if _active == "clothes":
		_render_section(true)
	var serial := _save_serial
	var r := await _request("GET", "/api/me/clothing")
	if not is_inside_tree() or not _same_owner():
		return
	var data: Dictionary = r.get("data", {})
	_wardrobe_state = "ok" if r.ok else "error"
	if r.ok:
		_cloth_items.clear()
		for item in data.get("items", []):
			if item is Dictionary and int(item.get("id", 0)) > 0:
				_cloth_items[int(item.id)] = item
		if not _saving and serial == _save_serial and data.get("worn") is Array:
			var next := Session.user.duplicate(true)
			next["clothes"] = data.worn
			_accept_session(next)
	if _active == "clothes":
		_render_section(true)


func _load_animations(force := false) -> void:
	if _animations_state == "loading" or (_animations_state == "ok" and not force):
		return
	_animations_state = "loading"
	_render_animation_library()
	var r := await _request("GET", "/api/animations")
	if not is_inside_tree() or not _same_owner():
		return
	var data: Dictionary = r.get("data", {})
	var entries: Variant = data.get("animations")
	_animations_state = "ok" if r.ok and entries is Array else "error"
	_animations = (entries as Array).filter(func(entry): return entry is Dictionary) if _animations_state == "ok" else []
	_render_animation_library()


func _inventory_signature() -> String:
	return JSON.stringify([Economy.owned("face"), Economy.owned("accessory")])


func _same_owner() -> bool:
	return _draft.owner != "" and _draft.owner == Draft.account(Session.user)


func _session_changed() -> void:
	if _writing_session or not _same_owner():
		return
	var owned := _inventory_signature()
	var inventory_changed := owned != _owned_snapshot
	_owned_snapshot = owned
	var changed := _draft.rebase(Draft.snapshot(Session.user))
	if changed or inventory_changed:
		_apply_preview()
		_update_footer()
		_remember()
		_render_section(true)


func _accept_session(user: Dictionary) -> void:
	var changed := _draft.rebase(Draft.snapshot(user))
	_writing_session = true
	Session.set_user(user)
	_writing_session = false
	var owned := _inventory_signature()
	var inventory_changed := owned != _owned_snapshot
	_owned_snapshot = owned
	if changed or inventory_changed:
		_apply_preview()
		_update_footer()
		_remember()


func _remember() -> void:
	if not _same_owner():
		return
	var memory := _draft.memory()
	if memory.is_empty():
		Session.remove_meta(Draft.CACHE_KEY)
	else:
		Session.set_meta(Draft.CACHE_KEY, memory)


func _apply_preview() -> void:
	if not is_instance_valid(_stage):
		return
	_show_saved = _show_saved and _draft.dirty()
	var state := _draft.saved if _show_saved else _draft.look
	_stage.avatar.set_colors(state.colors)
	_stage.avatar.set_accessories(state.accessories)
	_stage.avatar.set_face(state.face)
	_stage.avatar.set_clothes(state.clothes)
	var stage_label := L.t("av_saved_look" if _show_saved or not _draft.dirty() else "av_draft_look")
	if _move_id != "idle" and _move_status == "":
		stage_label = L.t("av_motion_active", [_move_name])
	_preview_status.text = stage_label
	_preview_status.tooltip_text = stage_label
	_compare.text = L.t("av_compare_draft" if _show_saved else "av_compare_saved")
	_compare.set_pressed_no_signal(_show_saved)
	_compare.disabled = not _draft.dirty()


func _draft_changed(draw := false) -> void:
	_action_state = ""
	_show_saved = false
	_apply_preview()
	_refresh_palette()
	_update_footer()
	_remember()
	if draw:
		_render_section(true)


func _update_footer() -> void:
	if _save == null:
		return
	var dirty := _draft.dirty()
	var conflict := not _draft.conflicts.is_empty()
	_status.text = _action_state if _action_state != "" else L.t("av_status_dirty" if dirty else "av_status_clean")
	_status.tooltip_text = _status.text
	_status.add_theme_color_override("font_color", Chrome.ACCENT if dirty else Chrome.MUTED)
	_save.disabled = _saving or not dirty or conflict
	_save.text = L.t("saving" if _saving else "save")
	_discard.disabled = _saving or not dirty
	_conflict_panel.visible = conflict
	_conflict_title.text = L.t("av_conflict")
	_lock_edits()


func _resolve_conflicts(keep_edits: bool) -> void:
	if not _saving:
		_draft.clear_conflicts(keep_edits)
		_draft_changed(true)


func _discard_changes() -> void:
	if _saving or not _draft.dirty():
		return
	if await Chrome.confirm(self, L.t("av_discard_title"), L.t("av_discard_text"), L.t("av_discard"), true):
		if is_inside_tree() and not _saving:
			_draft.discard()
			_draft_changed(true)


func _finish_save(status: String, problem := "") -> void:
	_saving = false
	_action_state = status
	_apply_preview()
	_update_footer()
	_remember()
	_render_section(true)
	if problem != "":
		UI.toast(problem, "error")


func _on_save() -> void:
	if _saving or not _draft.dirty() or not _same_owner() or not _draft.conflicts.is_empty():
		return
	if _draft.patch().has("display_name") and str(_draft.look.display_name).length() < 2:
		show_section("profile")
		UI.toast(L.t("nick_short"), "error")
		return
	_saving = true
	_save_serial += 1
	_action_state = L.t("av_checking_saved")
	_update_footer()
	var latest := await _request("GET", "/api/me")
	if not is_inside_tree():
		return
	if not _same_owner():
		_finish_save(L.t("av_save_error"))
		return
	var latest_user: Variant = latest.get("data", {}).get("user")
	if not latest.ok or not latest_user is Dictionary or Draft.account(latest_user) != _draft.owner:
		_finish_save(L.t("av_save_error"), str(latest.get("message", L.t("av_save_error"))))
		return
	var combined := Session.user.duplicate(true)
	combined.merge(latest_user, true)
	_accept_session(combined)
	if not _draft.conflicts.is_empty():
		_finish_save(L.t("av_review_changes"))
		return
	var body := _draft.patch()
	var sent: Dictionary = _draft.look.duplicate(true)
	var save_clothes: bool = sent.clothes != _draft.saved.clothes
	var look_saved := false
	_action_state = L.t("saving")
	_update_footer()
	if not body.is_empty():
		var result := await _request("PATCH", "/api/me", body)
		if not is_inside_tree():
			return
		if not _same_owner():
			_finish_save(L.t("av_save_error"))
			return
		var updated: Variant = result.get("data", {}).get("user")
		if not result.ok or not updated is Dictionary or Draft.account(updated) != _draft.owner:
			_finish_save(L.t("av_save_error"), str(result.get("message", L.t("av_save_error"))))
			return
		var next := Session.user.duplicate(true)
		next.merge(updated, true)
		_draft.acknowledge(_draft.patch_keys(body), sent, Draft.snapshot(next))
		_accept_session(next)
		look_saved = true
		if not Api.offline:
			Busts.sync_my_render()
	if save_clothes:
		if sent.clothes == _draft.saved.clothes:
			save_clothes = false
		elif _draft.conflicts.has("clothes"):
			_finish_save(L.t("av_review_changes"))
			return
	if save_clothes:
		var layers := await _request("PUT", "/api/me/clothing", {"worn": sent.clothes})
		if not is_inside_tree():
			return
		if not _same_owner():
			_finish_save(L.t("av_save_error"))
			return
		var accepted: Variant = layers.get("data", {}).get("worn")
		if not layers.ok or not accepted is Array:
			_finish_save(L.t("av_partial_save" if look_saved else "av_save_error"), str(layers.get("message", L.t("av_save_error"))))
			return
		var next := Session.user.duplicate(true)
		next["clothes"] = accepted
		_draft.acknowledge(["clothes"], sent, Draft.snapshot(next))
		_accept_session(next)
		if not Api.offline:
			Busts.sync_my_render()
	_finish_save(L.t("look_saved"))


func _shortcut_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if (event.ctrl_pressed or event.meta_pressed) and event.keycode == KEY_S:
		_on_save()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE and not is_instance_valid(_animation_layer) and _motion_drawer.visible:
		var focused := get_viewport().gui_get_focus_owner()
		if is_instance_valid(focused) and (focused == _motion_toggle or _motion_drawer.is_ancestor_of(focused)):
			_set_motion_open(false)
			get_viewport().set_input_as_handled()
