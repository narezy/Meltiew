extends RefCounted

const BACKGROUND := Color("#17161a")
const SURFACE := Color("#222126")
const FIELD := Color("#19181d")
const LINE := Color("#423e49")
const TEXT := Color("#f3eff5")
const MUTED := Color("#b5aebc")
const VIOLET := Color("#b9a5d8")
const ACTIVE := Color("#352c42")


static func backdrop() -> ColorRect:
	var rect := ColorRect.new()
	rect.color = BACKGROUND
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func mark(side: int) -> TextureRect:
	var logo := TextureRect.new()
	logo.texture = preload("res://assets/logo_mark.png")
	logo.custom_minimum_size = Vector2(side, side)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return logo


static func surface(color: Color, padding := 0, border := LINE, radius := 5) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(1 if border.a > 0 else 0)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(padding)
	return style


static func focus() -> StyleBoxFlat:
	var style := surface(Color.TRANSPARENT, 0, VIOLET)
	style.draw_center = false
	style.set_border_width_all(2)
	return style


static func style_button(button: Button, kind := "surface") -> void:
	var primary := kind == "primary"
	var tab := kind == "tab"
	var base := VIOLET if primary else Color.TRANSPARENT if tab else FIELD
	var hover := Color("#c4b2df") if primary else Color("#2b2830")
	var pressed := Color("#a994cb") if primary else ACTIVE
	var foreground := Color("#211b2a") if primary else TEXT
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_stylebox_override("normal", surface(base, 8, Color.TRANSPARENT if primary or tab else LINE))
	button.add_theme_stylebox_override("hover", surface(hover, 8, Color.TRANSPARENT))
	button.add_theme_stylebox_override("pressed", surface(pressed, 8, Color.TRANSPARENT))
	button.add_theme_stylebox_override("hover_pressed", surface(pressed, 8, Color.TRANSPARENT))
	button.add_theme_stylebox_override("disabled", surface(Color("#302c35"), 8, Color.TRANSPARENT))
	button.add_theme_stylebox_override("focus", focus())
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, foreground)
	button.add_theme_color_override("font_disabled_color", MUTED)


static func style_input(field: LineEdit) -> void:
	field.accessibility_name = field.placeholder_text
	field.add_theme_stylebox_override("normal", surface(FIELD, 10))
	field.add_theme_stylebox_override("focus", focus())
	field.add_theme_color_override("font_color", TEXT)
	field.add_theme_color_override("font_placeholder_color", MUTED)
	field.add_theme_color_override("font_selected_color", TEXT)
	field.add_theme_color_override("selection_color", Color("#594774"))
