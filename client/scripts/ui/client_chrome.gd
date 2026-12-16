extends RefCounted

const INK := Color("#151517")
const RAIL := Color("#1a1a1d")
const PANEL := Color("#202024")
const RAISED := Color("#29292e")
const LINE := Color("#38383d")
const TEXT := Color("#eeedf0")
const MUTED := Color("#aba9b1")
const ACCENT := Color("#b49bd1")
const SELECTED := Color("#302c35")
const DANGER := Color("#e0a1a7")
const PRIMARY := Color("#35303c")
const LIGHT_LINE := Color("#595360")
const QUIET := Color("#8c8992")

static var _theme: Theme


static func box(color: Color, radius := 6, pad_x := 0, pad_y := 0, border := LINE) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.corner_detail = 10
	style.anti_aliasing = true
	style.anti_aliasing_size = 1.0
	style.set_border_width_all(0 if border.a <= 0.0 else 1)
	style.border_color = border
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	return style


static func focus(radius := 6) -> StyleBoxFlat:
	var style := box(Color.TRANSPARENT, radius, 0, 0, ACCENT)
	style.draw_center = false
	style.set_border_width_all(2)
	style.set_expand_margin_all(1)
	return style


static func card(pad := 14, color := PANEL, radius := 7) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_theme_stylebox_override("panel", box(color, radius, pad, pad))
	return panel


static func label(text: String, size := 15, color := TEXT, weight := "regular") -> Label:
	return UI.label(text, size, color, weight)


static func prose(text: String, size := 15, color := MUTED, weight := "regular") -> Label:
	var item := label(text, size, color, weight)
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return item


static func button(text: String, kind := "surface", height := 36) -> Button:
	var b := UI.button(text, "ghost", height)
	b.theme = theme()
	b.theme_type_variation = str({"primary": "Button", "flat": "FlatButton", "tab": "TabButton", "danger": "DangerButton"}.get(kind, "GhostButton"))
	b.remove_meta("pad_focus")
	b.focus_mode = Control.FOCUS_ALL
	return b


static func icon_button(glyph: String, description: String, kind := "surface", side := 36, px := 18) -> Button:
	var b := button("", kind, side)
	b.custom_minimum_size.x = side
	b.tooltip_text = description
	b.accessibility_name = description
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(Icon.make(glyph, px, TEXT))
	b.add_child(center)
	return b


static func field(placeholder: String, secret := false) -> LineEdit:
	var field_ := UI.input(placeholder, secret)
	field_.theme = theme()
	field_.custom_minimum_size.y = 36
	field_.accessibility_name = placeholder
	return field_


static func tap(control: Control, action: Callable, caption: String) -> void:
	UI.on_tap(control, action)
	var ring := control.get_child(-1, true) as Panel
	if ring:
		ring.add_theme_stylebox_override("panel", focus())
	control.remove_meta("pad_focus")
	control.focus_mode = Control.FOCUS_ALL
	control.accessibility_name = caption


static func in_client(node: Node) -> bool:
	while is_instance_valid(node):
		if node.has_meta("client_chrome"):
			return true
		node = node.get_parent()
	return false


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := UI.theme.duplicate() as Theme
	t.default_font_size = 15
	t.set_color("font_color", "Label", TEXT)
	_button_styles(t, "Button", "primary")
	_button_styles(t, "GhostButton", "surface")
	_button_styles(t, "DangerButton", "danger")
	_button_styles(t, "MintButton", "primary")
	_button_styles(t, "FlatButton", "flat")
	_button_styles(t, "TabButton", "tab")
	_button_styles(t, "ChipButton", "tab")
	_button_styles(t, "OptionButton", "surface")
	_button_styles(t, "MenuButton", "flat")
	_button_styles(t, "CheckBox", "flat")
	for state in ["unchecked", "checked", "unchecked_disabled", "checked_disabled"]:
		t.set_icon(state, "CheckBox", _check_mark(state.begins_with("checked"), state.ends_with("_disabled")))

	var input_box := box(INK, 6, 10, 7)
	var input_focus := focus()
	for item in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", item, input_box)
		t.set_stylebox("focus", item, input_focus)
		t.set_stylebox("read_only", item, box(RAIL, 6, 10, 7))
		t.set_color("font_color", item, TEXT)
		t.set_color("font_placeholder_color", item, MUTED)
		t.set_color("caret_color", item, ACCENT)
		t.set_color("selection_color", item, LIGHT_LINE)
		t.set_font_size("font_size", item, 15)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 7, 12, 12))
	t.set_stylebox("panel", "Panel", box(PANEL, 7, 0, 0))
	t.set_stylebox("panel", "PopupMenu", box(PANEL, 7, 7, 5))
	t.set_stylebox("hover", "PopupMenu", box(RAISED, 4, 8, 3, Color.TRANSPARENT))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT)
	t.set_color("font_disabled_color", "PopupMenu", QUIET)
	t.set_font_size("font_size", "PopupMenu", 15)
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_stylebox("panel", "TooltipPanel", box(RAISED, 5, 8, 5))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 14)
	var line := box(LINE, 0, 0, 0, Color.TRANSPARENT)
	line.set_content_margin(SIDE_TOP, 1)
	t.set_stylebox("separator", "HSeparator", line)
	for bar in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar, box(Color.TRANSPARENT, 3, 3, 3, Color.TRANSPARENT))
		t.set_stylebox("grabber", bar, box(LINE, 3, 0, 0, Color.TRANSPARENT))
		t.set_stylebox("grabber_highlight", bar, box(LIGHT_LINE, 3, 0, 0, Color.TRANSPARENT))
		t.set_stylebox("grabber_pressed", bar, box(LIGHT_LINE, 3, 0, 0, Color.TRANSPARENT))
	_theme = t
	return t


static func _check_mark(checked: bool, disabled: bool) -> DPITexture:
	var edge := "#918b98" if not disabled else "#605b66"
	var fill := "#c9c4ce" if checked and not disabled else ("#77717e" if checked else "#1b1b1e")
	var tick := '<path d="M4.6 8.1l2.2 2.2 4.7-5" fill="none" stroke="#1b1b1e" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>' if checked else ""
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16"><rect x="1.1" y="1.1" width="13.8" height="13.8" rx="3" fill="%s" stroke="%s" stroke-width="1.35"/>%s</svg>' % [fill, edge, tick]
	return DPITexture.create_from_string(svg)


static func _button_styles(t: Theme, type: String, kind: String) -> void:
	var primary := kind == "primary"
	var flat := kind == "flat" or kind == "tab"
	var danger := kind == "danger"
	var edge := LIGHT_LINE if primary else (Color("#694a50") if danger else LINE)
	if flat:
		edge = Color.TRANSPARENT
	var face := Color.TRANSPARENT if flat else (PRIMARY if primary else (Color("#2b2226") if danger else PANEL))
	var on := box(SELECTED, 5, 10, 5, Color.TRANSPARENT if flat else edge)
	if kind == "tab":
		on.border_width_bottom = 2
		on.border_color = ACCENT
	t.set_stylebox("normal", type, box(face, 5, 10, 5, edge))
	t.set_stylebox("hover", type, box(RAISED if not primary else Color("#443a4c"), 5, 10, 5, edge))
	t.set_stylebox("pressed", type, on)
	t.set_stylebox("hover_pressed", type, on)
	t.set_stylebox("disabled", type, box(Color.TRANSPARENT if flat else RAIL, 5, 10, 5, Color.TRANSPARENT if flat else LINE))
	t.set_stylebox("focus", type, focus())
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, type, DANGER if danger else TEXT)
	t.set_color("font_disabled_color", type, QUIET)
	t.set_font_size("font_size", type, 15)
	t.set_font("font", type, UI.font_bold)


static func dialog(parent: Node, width := 460.0, layer_level := 60) -> Array:
	var layer := CanvasLayer.new()
	layer.layer = layer_level
	parent.add_child(layer)
	var dim := ColorRect.new()
	dim.theme = theme()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	var surface := card(16)
	var fit := func():
		surface.custom_minimum_size.x = minf(width, maxf(0.0, dim.size.x - 24.0))
	dim.resized.connect(fit)
	fit.call()
	center.add_child(surface)
	return [layer, dim, surface]


static func escape(button_: BaseButton) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	var shortcut_ := Shortcut.new()
	shortcut_.events = [key]
	button_.shortcut = shortcut_


static func restore_focus(previous: Control) -> void:
	if not is_instance_valid(previous):
		return
	var reference: WeakRef = weakref(previous)
	var restore := func():
		var target := reference.get_ref() as Control
		if is_instance_valid(target) and target.is_inside_tree() and target.is_visible_in_tree() and target.focus_mode != Control.FOCUS_NONE:
			target.grab_focus()
	restore.call_deferred()


static func confirm(parent: Node, title: String, text: String, ok_text := "", danger := false) -> bool:
	var tree := parent.get_tree()
	if tree == null:
		return false
	var sheet := dialog(parent, 448.0, 80)
	var layer: CanvasLayer = sheet[0]
	var dim: Control = sheet[1]
	var surface: PanelContainer = sheet[2]
	var body := UI.vbox(12)
	surface.add_child(body)
	body.add_child(prose(title, 21, TEXT, "black"))
	if not text.is_empty():
		body.add_child(prose(text))
	body.add_child(HSeparator.new())
	var row := UI.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(row)
	var cancel := button(L.t("cancel"))
	var accept := button(L.t("yes") if ok_text.is_empty() else ok_text, "danger" if danger else "primary")
	row.add_child(cancel)
	row.add_child(accept)
	cancel.focus_previous = cancel.get_path_to(accept)
	accept.focus_next = accept.get_path_to(cancel)
	var result := [0]
	escape(cancel)
	UI.close_outside(dim, surface, func(): result[0] = -1)
	cancel.pressed.connect(func(): result[0] = -1)
	accept.pressed.connect(func(): result[0] = 1)
	var previous := parent.get_viewport().gui_get_focus_owner()
	cancel.grab_focus.call_deferred()
	while is_instance_valid(layer) and not layer.is_queued_for_deletion() and result[0] == 0:
		await tree.process_frame
	if is_instance_valid(layer) and not layer.is_queued_for_deletion():
		layer.queue_free()
	if is_instance_valid(previous):
		restore_focus(previous)
	return result[0] == 1
