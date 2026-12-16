extends RefCounted

const BACKDROP := Color("#151517")
const TITLE := Color("#1b1b1e")
const TOOLBAR := Color("#262629")
const DOCK := Color("#202023")
const HEADER := Color("#2b2b2f")
const FIELD := Color("#18181c")
const LINE := Color("#444449")
const DIVIDER := Color("#36363b")
const TEXT := Color("#f0eff3")
const MUTED := Color("#b9b7bf")
const DIM := Color("#9997a1")
const ACCENT := Color("#b89cff")
const SELECTED := Color("#3a324b")
const HOVER := Color("#35353a")
const WARN := Color("#ffcf85")
const ERROR := Color("#ff9aab")

const PATHS := {
	"select": "M5 3l14 11-7 .5-3 6Z",
	"move": "M12 2v20M2 12h20m-7-7-3-3-3 3m0 14 3 3 3-3M5 9l-3 3 3 3m14 0 3-3-3-3",
	"scale": "M4 13v7h7m9-9V4h-7M20 4l-7 7M4 20l7-7",
	"rotate": "M4 9a8 8 0 1 1 1 8m-1-8V4m0 5h5",
	"undo": "M8 5 3 10l5 5m-5-5h11a5 5 0 0 1 0 10h-3",
	"redo": "m16 5 5 5-5 5m5-5H10a5 5 0 0 0 0 10h3",
	"save": "M4 3h13l3 3v15H4Zm4 0v7h8V3M8 21v-7h8v7",
	"play": "M7 4v16l13-8Z",
	"publish": "M12 15V3m-5 5 5-5 5 5M4 14v6h16v-6",
	"plus": "M12 4v16M4 12h16",
	"close": "m6 6 12 12M18 6 6 18",
	"back": "M19 12H5m7-7-7 7 7 7",
	"left": "m15 6-6 6 6 6",
	"right": "m9 6 6 6-6 6",
	"down": "m6 9 6 6 6-6",
	"world": "M3 12a9 9 0 1 0 18 0 9 9 0 0 0-18 0m0 0h18m-9-9c-5 4-5 14 0 18 5-4 5-14 0-18",
	"cube": "m12 3 8 4.5v9L12 21l-8-4.5v-9Zm0 9 8-4.5M12 12 4 7.5m8 4.5v9",
	"folder": "M3 6h7l2 3h9v10H3Z",
	"script": "M6 3h8l4 4v14H6Zm8 0v5h4M9 12h6m-6 4h6",
	"code": "m8 6-6 6 6 6m8-12 6 6-6 6m-3-14-2 16",
	"frame": "M3 4h18v16H3Zm0 5h18",
	"image": "M3 4h18v16H3Zm0 13 5-5 4 4 4-5 5 6",
	"logic": "M12 3 4 13h7l-1 8 10-11h-8Z",
	"light": "M8 15a6 6 0 1 1 8 0l-1 3H9Zm2 6h4",
	"sound": "M9 17V5l10-2v12M9 17a3 2 0 1 1-6 0 3 2 0 1 1 6 0m10-2a3 2 0 1 1-6 0 3 2 0 1 1 6 0",
	"console": "M3 5h18v14H3Zm4 4 3 3-3 3m6 0h4",
	"explorer": "M4 4v16m0-14h7m-7 6h7m-7 6h7m3-14h6m-6 8h6m-6 6h6",
	"inspector": "M4 5h16M4 12h16M4 19h16M9 3v4m6 3v4m-5 3v4",
	"frame_selection": "M9 4H4v5m11-5h5v5M4 15v5h5m11-5v5h-5m-5-8h4m-2-2v4",
	"pin": "M12 21v-6m-5 0h10l-2-3V5l1-2H8l1 2v7Z",
	"attachment": "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm0 0v8m-4 0h8",
	"beam": "M3 9h3v6H3Zm15 0h3v6h-3ZM6 10l12 1m-12 3 12-1",
	"check": "m5 12 4 4 10-10",
}

static var _icons := {}


static func icon(key: String, tint := TEXT) -> Texture2D:
	var id := key + tint.to_html()
	if _icons.has(id):
		return _icons[id]
	var shape := str(PATHS.get(key, PATHS.logic))
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24"><path d="%s" fill="none" stroke="#%s" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>' % [shape, tint.to_html(false)]
	var img := Image.new()
	if img.load_svg_from_string(svg) != OK:
		return null
	var tex := ImageTexture.create_from_image(img)
	_icons[id] = tex
	return tex


static func box(color: Color, radius := 0, pad_x := 0, pad_y := 0, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = color
	b.set_corner_radius_all(radius)
	b.content_margin_left = pad_x
	b.content_margin_right = pad_x
	b.content_margin_top = pad_y
	b.content_margin_bottom = pad_y
	if border.a > 0.0:
		b.set_border_width_all(1)
		b.border_color = border
	return b


static func panel(color: Color, pad_x := 0, pad_y := 0, underline := false) -> PanelContainer:
	var p := PanelContainer.new()
	var b := box(color, 0, pad_x, pad_y)
	if underline:
		b.border_width_bottom = 1
		b.border_color = DIVIDER
	p.add_theme_stylebox_override("panel", b)
	return p


static func dock_header(title: String, glyph: String) -> HBoxContainer:
	var h := UI.hbox(7)
	h.custom_minimum_size.y = 31
	var picture := TextureRect.new()
	picture.texture = icon(glyph, MUTED)
	picture.custom_minimum_size = Vector2(18, 18)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(picture)
	var label := UI.label(title, 15, TEXT, "bold")
	label.clip_text = true
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(label)
	return h


static func button(text: String, glyph: String, tip: String, variant := "StudioToolButton") -> Button:
	var b := UI.button(text, "flat", 31)
	b.theme_type_variation = variant
	b.focus_mode = Control.FOCUS_ALL
	b.icon = icon(glyph) if glyph != "" else null
	b.tooltip_text = tip
	b.accessibility_name = text if tip == "" else tip
	if text == "":
		b.custom_minimum_size.x = 31
	return b


static func _focus() -> StyleBoxFlat:
	var b := box(Color.TRANSPARENT, 3, 0, 0, ACCENT)
	b.set_border_width_all(2)
	b.draw_center = false
	return b


static func _button_style(t: Theme, type: String, base: Color, fg := TEXT, border := Color.TRANSPARENT, pressed_fill := SELECTED, px := 8, py := 4) -> void:
	t.set_stylebox("normal", type, box(base, 3, px, py, border))
	t.set_stylebox("hover", type, box(base.lightened(0.13) if base.a > 0.0 else HOVER, 3, px, py, border))
	t.set_stylebox("pressed", type, box(pressed_fill, 3, px, py, ACCENT.darkened(0.29)))
	t.set_stylebox("hover_pressed", type, box(pressed_fill.lightened(0.1), 3, px, py, ACCENT.darkened(0.2)))
	t.set_stylebox("disabled", type, box(base.darkened(0.14), 3, px, py, border.darkened(0.2)))
	t.set_stylebox("focus", type, _focus())
	for state in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(state, type, fg)
	for state in ["font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(state, type, TEXT)
	t.set_color("font_disabled_color", type, DIM)
	t.set_color("icon_disabled_color", type, Color(1, 1, 1, 0.42))
	t.set_font_size("font_size", type, 15)
	t.set_constant("h_separation", type, 6)
	t.set_constant("icon_max_width", type, 18)


static func make() -> Theme:
	var t := UI.theme.duplicate() as Theme
	t.default_font_size = 15
	t.set_color("font_color", "Label", TEXT)
	for type in ["StudioToolButton", "StudioRunButton", "StudioPublishButton", "StudioGroupButton"]:
		t.set_type_variation(type, "Button")
	_button_style(t, "Button", HEADER, TEXT, LINE)
	_button_style(t, "GhostButton", HEADER, TEXT, LINE)
	_button_style(t, "FlatButton", Color.TRANSPARENT, MUTED)
	_button_style(t, "ChipButton", HEADER, TEXT, LINE)
	_button_style(t, "OptionButton", FIELD, TEXT, LINE)
	_button_style(t, "ColorPickerButton", FIELD, TEXT, LINE)
	_button_style(t, "MenuButton", Color.TRANSPARENT, TEXT, Color.TRANSPARENT, HOVER, 8, 3)
	_button_style(t, "StudioToolButton", Color.TRANSPARENT)
	_button_style(t, "StudioRunButton", Color("#333337"), TEXT, LINE)
	_button_style(t, "StudioPublishButton", HEADER, TEXT, LINE)
	_button_style(t, "StudioGroupButton", HEADER, TEXT, Color.TRANSPARENT, HOVER, 6, 2)
	_button_style(t, "CheckBox", Color.TRANSPARENT, TEXT, Color.TRANSPARENT, Color.TRANSPARENT, 6, 0)
	for state in ["pressed", "hover_pressed"]:
		t.set_stylebox(state, "CheckBox", box(Color.TRANSPARENT, 2, 6, 0))
	for type in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", type, box(FIELD, 3, 7, 3, LINE))
		t.set_stylebox("focus", type, _focus())
		t.set_stylebox("read_only", type, box(DOCK, 3, 7, 3, DIVIDER))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_placeholder_color", type, DIM)
		t.set_color("caret_color", type, ACCENT)
		t.set_color("selection_color", type, SELECTED)
		t.set_font_size("font_size", type, 15)
	t.set_constant("minimum_character_width", "LineEdit", 3)
	t.set_stylebox("normal", "CodeEdit", box(BACKDROP, 0, 9, 6))
	t.set_stylebox("focus", "CodeEdit", StyleBoxEmpty.new())
	t.set_stylebox("panel", "PanelContainer", box(DOCK))
	t.set_stylebox("panel", "AcceptDialog", box(HEADER, 0, 9, 7, LINE))
	t.set_stylebox("panel", "PopupMenu", box(HEADER, 3, 4, 5, LINE))
	t.set_stylebox("hover", "PopupMenu", box(HOVER, 2))
	t.set_stylebox("separator", "PopupMenu", box(DIVIDER, 0, 0, 0))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT)
	t.set_color("font_disabled_color", "PopupMenu", DIM)
	t.set_color("font_separator_color", "PopupMenu", MUTED)
	t.set_color("font_accelerator_color", "PopupMenu", MUTED)
	t.set_constant("item_start_padding", "PopupMenu", 6)
	t.set_constant("item_end_padding", "PopupMenu", 8)
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_font_size("font_size", "PopupMenu", 15)
	for type in ["Tree", "ItemList"]:
		t.set_stylebox("panel", type, box(DOCK))
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_stylebox("hovered", type, box(HOVER, 2))
		for s in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
			var row := box(SELECTED, 2)
			row.border_width_left = 2
			row.border_color = ACCENT
			t.set_stylebox(s, type, row)
		for c in ["font_color", "font_hovered_color", "font_selected_color", "font_hovered_selected_color"]:
			t.set_color(c, type, TEXT)
		t.set_constant("draw_guides", type, 0)
		t.set_constant("v_separation", type, 4)
	t.set_constant("item_margin", "Tree", 16)
	t.set_constant("icon_h_separation", "Tree", 7)
	t.set_constant("inner_item_margin_left", "Tree", 3)
	t.set_constant("inner_item_margin_right", "Tree", 3)
	t.set_stylebox("cursor", "Tree", _focus())
	t.set_stylebox("cursor_unfocused", "Tree", StyleBoxEmpty.new())
	t.set_icon("arrow", "Tree", icon("down", DIM))
	t.set_icon("arrow_collapsed", "Tree", icon("right", DIM))
	for type in ["HSplitContainer", "VSplitContainer"]:
		t.set_constant("separation", type, 6)
		t.set_constant("minimum_grab_thickness", type, 8)
		t.set_stylebox("split_bar_background", type, box(DIVIDER))
	for type in ["HSeparator", "VSeparator"]:
		t.set_stylebox("separator", type, box(DIVIDER, 0, 1, 1))
	t.set_constant("separation", "VSeparator", 8)
	t.set_stylebox("tab_unselected", "TabBar", box(TOOLBAR, 0, 10, 5, DIVIDER))
	t.set_stylebox("tab_hovered", "TabBar", box(HOVER, 0, 10, 5, DIVIDER))
	var tab := box(DOCK, 0, 10, 5, DIVIDER)
	tab.border_width_top = 2
	tab.border_color = ACCENT.darkened(0.18)
	t.set_stylebox("tab_selected", "TabBar", tab)
	t.set_stylebox("tab_focus", "TabBar", _focus())
	t.set_stylebox("button_highlight", "TabBar", box(HOVER, 2))
	t.set_stylebox("button_pressed", "TabBar", box(SELECTED, 2))
	t.set_color("font_selected_color", "TabBar", TEXT)
	t.set_color("font_unselected_color", "TabBar", MUTED)
	t.set_icon("close", "TabBar", icon("close", MUTED))
	t.set_font_size("font_size", "TabBar", 15)
	t.set_constant("icon_max_width", "TabBar", 16)
	for type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, box(Color.TRANSPARENT, 0, 4, 4))
		t.set_stylebox("grabber", type, box(LINE, 3))
		t.set_stylebox("grabber_highlight", type, box(DIM, 3))
		t.set_stylebox("grabber_pressed", type, box(ACCENT, 3))
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["JetBrains Mono", "DejaVu Sans Mono", "Consolas", "Menlo", "monospace"])
	t.set_font("mono_font", "RichTextLabel", mono)
	t.set_font_size("mono_font_size", "RichTextLabel", 14)
	t.set_color("default_color", "RichTextLabel", TEXT)
	return t
