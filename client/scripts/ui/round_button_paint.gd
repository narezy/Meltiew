extends RefCounted

const SURFACE_NAME := "_MeltiewRoundPaint"
const STATES := ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]
const PAD := 6.0

static var _empty := StyleBoxEmpty.new()


class Surface extends ColorRect:
	const SHADER := preload("res://assets/shaders/ui_round_button.gdshader")

	var fill: Color
	var hover: Color
	var pressed: Color
	var focus: Color
	var _paint := ShaderMaterial.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		show_behind_parent = true
		_paint.shader = SHADER
		material = _paint
		resized.connect(_sync_size)

	func _sync_size() -> void:
		if size.x > 0.0 and size.y > 0.0:
			_paint.set_shader_parameter("rect_size", size)

	func update_draw(button: Button) -> void:
		var tint := fill
		match button.get_draw_mode():
			BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED:
				tint = pressed
			BaseButton.DRAW_HOVER:
				tint = hover
			BaseButton.DRAW_DISABLED:
				tint = fill.darkened(0.4)
		_paint.set_shader_parameter("fill", tint)
		_paint.set_shader_parameter("focus_color", focus if button.has_focus() else Color.TRANSPARENT)


static func apply(button: Button, fill: Color, outline: Color, width := 2.0, hover := Color.TRANSPARENT,
		pressed := Color.TRANSPARENT, focus := Color.WHITE) -> void:
	var surface := button.get_node_or_null(SURFACE_NAME) as Surface
	if surface == null:
		surface = Surface.new()
		surface.name = SURFACE_NAME
		button.add_child(surface, false, Node.INTERNAL_MODE_FRONT)
		surface.set_anchors_preset(Control.PRESET_FULL_RECT)
		surface.offset_left = -PAD
		surface.offset_top = -PAD
		surface.offset_right = PAD
		surface.offset_bottom = PAD
		surface._paint.set_shader_parameter("padding", PAD)
		for state in STATES:
			button.add_theme_stylebox_override(state, _empty)
		button.draw.connect(surface.update_draw.bind(button))
	surface.fill = fill
	surface.hover = fill if hover.a == 0.0 else hover
	surface.pressed = surface.hover if pressed.a == 0.0 else pressed
	surface.focus = focus
	surface._paint.set_shader_parameter("outline", outline)
	surface._paint.set_shader_parameter("outline_width", width)
	surface._sync_size()
	surface.update_draw(button)
