extends RefCounted

const INK := Color("#151517")
const RAIL := Color("#1a1a1d")
const PANEL := Color("#202024")
const RAISED := Color("#29292e")
const LINE := Color("#38383d")
const TEXT := Color("#eeedf0")
const MUTED := Color("#aba9b1")
const ACCENT := Color("#b49bd1")
const ACTIVE := Color("#312936")
const PRIMARY := Color("#a88fc1")
const PRIMARY_HOVER := Color("#b9a2ce")
const PRIMARY_PRESSED := Color("#9b82b2")
const DANGER := Color("#c48389")


static func backdrop() -> ColorRect:
	var background := ColorRect.new()
	background.color = INK
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return background


static func box(color: Color, radius := 14, pad := 0, border := LINE) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.set_border_width_all(1)
	style.border_color = border
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, pad)
	return style


static func card(pad := 16, color := PANEL, radius := 12, border := LINE) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_theme_stylebox_override("panel", box(color, radius, pad, border))
	return panel


static func artwork(radius := 10) -> PanelContainer:
	var panel := card(0, INK, radius)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := TextureRect.new()
	mark.texture = preload("res://assets/logo_mark.png")
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.custom_minimum_size = Vector2(42, 42)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.modulate = Color(1.0, 1.0, 1.0, 0.45)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(mark)
	return panel


static func ring(radius := 12) -> StyleBoxFlat:
	var style := box(Color.TRANSPARENT, radius, 0, ACCENT)
	style.set_border_width_all(2)
	return style


static func button(text: String, kind := "surface", height := 44) -> Button:
	var b := UI.button(text, "ghost", height)
	button_style(b, kind)
	return b


static func button_style(b: Button, kind := "surface") -> void:
	var primary := kind == "primary"
	var flat := kind in ["rail", "tab"]
	var color := INK if primary else TEXT
	b.remove_meta("pad_focus")
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", box(PRIMARY if primary else (Color.TRANSPARENT if flat else PANEL), 11, 10, Color.TRANSPARENT if flat or primary else LINE))
	b.add_theme_stylebox_override("hover", box(PRIMARY_HOVER if primary else RAISED, 11, 10))
	b.add_theme_stylebox_override("pressed", box(PRIMARY_PRESSED if primary else ACTIVE, 11, 10))
	b.add_theme_stylebox_override("hover_pressed", box(PRIMARY_PRESSED if primary else ACTIVE, 11, 10))
	b.add_theme_stylebox_override("disabled", box(INK, 11, 10))
	b.add_theme_stylebox_override("focus", ring())
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, color)
	if flat:
		b.add_theme_color_override("font_pressed_color", ACCENT)
		b.add_theme_color_override("font_hover_pressed_color", ACCENT)
	b.add_theme_color_override("font_disabled_color", MUTED)
	b.add_theme_font_size_override("font_size", 16)


static func search(placeholder: String) -> LineEdit:
	var field := UI.input(placeholder)
	field.accessibility_name = placeholder
	field.add_theme_stylebox_override("normal", box(INK, 11, 10))
	field.add_theme_stylebox_override("focus", ring())
	field.add_theme_color_override("font_color", TEXT)
	field.add_theme_color_override("font_placeholder_color", MUTED)
	field.add_theme_font_size_override("font_size", 17)
	field.custom_minimum_size.y = 48
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return field


static func tap(control: Control, action: Callable, label: String) -> void:
	UI.on_tap(control, action)
	control.remove_meta("pad_focus")
	control.focus_mode = Control.FOCUS_ALL
	control.tooltip_text = label
	control.accessibility_name = label


static func clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
