class_name Picker
extends Button

signal picked(id: Variant)

const Chrome := preload("res://scripts/ui/client_chrome.gd")

var title := ""
var placeholder := ""
var columns := 1
var _items: Array = []
var _selected: Variant = null
var _layer: CanvasLayer
var _list: ScrollContainer
var _grid: GridContainer
var _card: PanelContainer
var _close_button: Button
var _choices: Array[Button] = []
var _held := false
var _origin := Vector2.ZERO
var _offset := 0
var _first_choice := -1
var _dragged := false


func _init(p_title := "", p_placeholder := "") -> void:
	title = p_title
	placeholder = p_placeholder if not p_placeholder.is_empty() else p_title
	text = placeholder
	accessibility_name = p_title
	focus_mode = Control.FOCUS_ALL
	clip_text = true
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	custom_minimum_size.y = _row_height()
	add_theme_font_size_override("font_size", 15)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var color := Chrome.RAIL if state == "disabled" else (Chrome.INK if state == "normal" else Chrome.RAISED)
		var style := Chrome.box(color, 6, 9, 4)
		style.content_margin_right = 27
		add_theme_stylebox_override(state, style)
	add_theme_stylebox_override("focus", Chrome.focus())
	add_theme_color_override("font_hover_color", Chrome.TEXT)
	add_theme_color_override("font_pressed_color", Chrome.TEXT)
	add_theme_color_override("font_focus_color", Chrome.TEXT)
	add_theme_color_override("font_disabled_color", Chrome.MUTED)
	var arrow := Icon.make("down", 14, Chrome.MUTED)
	arrow.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	arrow.position = Vector2(-21, -7)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(arrow)
	pressed.connect(_open)
	set_process_input(false)


func _ready() -> void:
	theme = Chrome.theme()
	_refresh()
	set_process_input(false)


func _row_height() -> int:
	return 40 if OS.has_feature("mobile") else 36


func add_item(label: String, id: Variant) -> void:
	_items.append([id, label])
	if _selected == id:
		_refresh()


func clear_items() -> void:
	_items.clear()
	_refresh()


func select_id(id: Variant) -> void:
	_selected = id
	_refresh()


func get_selected_id() -> Variant:
	return _selected


func _label_of(id: Variant) -> String:
	for item in _items:
		if item[0] == id:
			return item[1]
	return ""


func _refresh() -> void:
	var label := _label_of(_selected) if _selected != null else ""
	text = label if not label.is_empty() else placeholder
	tooltip_text = text
	accessibility_description = label
	add_theme_color_override("font_color", Chrome.TEXT if not label.is_empty() else Chrome.MUTED)


func _open() -> void:
	if _items.is_empty() or is_instance_valid(_layer):
		return
	Sfx.click()
	get_viewport().gui_release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()

	_layer = CanvasLayer.new()
	_layer.name = "PickerSheet"
	_layer.layer = 82
	add_child(_layer)
	var dim := ColorRect.new()
	dim.theme = Chrome.theme()
	dim.color = Color(0, 0, 0, 0.58)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	_card = Chrome.card(11, Chrome.PANEL, 8)
	center.add_child(_card)
	UI.close_outside(dim, _card, _close)

	var body := UI.vbox(7)
	_card.add_child(body)
	var heading := UI.hbox(7)
	body.add_child(heading)
	var label := Chrome.prose(title if not title.is_empty() else placeholder, 16, Chrome.TEXT, "bold")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.add_child(label)
	_close_button = Chrome.button(L.t("cancel"), "flat", _row_height())
	_close_button.pressed.connect(_close)
	heading.add_child(_close_button)

	_list = ScrollContainer.new()
	_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.follow_focus = true
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_list)
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 3)
	_grid.add_theme_constant_override("v_separation", 2)
	_list.add_child(_grid)
	var current := -1
	for i in _items.size():
		var entry: Array = _items[i]
		var selected: bool = entry[0] == _selected
		var b := Chrome.button(str(entry[1]), "flat", _row_height())
		b.name = "Choice%d" % i
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER if columns > 1 else HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.accessibility_name = str(entry[1])
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		b.toggle_mode = true
		b.set_pressed_no_signal(selected)
		var normal := Chrome.box(Chrome.SELECTED if selected else Chrome.PANEL, 5, 8, 3, Chrome.ACCENT if selected else Color.TRANSPARENT)
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("pressed", normal)
		b.add_theme_stylebox_override("hover_pressed", normal)
		b.pressed.connect(_pick.bind(i))
		_grid.add_child(b)
		_choices.append(b)
		if selected:
			current = i
	Controls.screen_opened(dim)
	get_viewport().size_changed.connect(_fit)
	_fit()
	set_process_input(true)
	_focus_choice.call_deferred(current if current >= 0 else 0)


func _fit() -> void:
	if not is_instance_valid(_layer):
		return
	var vp := get_viewport().get_visible_rect().size
	var w := maxf(120.0, minf(370.0, vp.x - 26.0))
	_card.custom_minimum_size.x = w
	_grid.columns = mini(maxi(1, columns), maxi(1, floori((w - 31.0) / float(_row_height() + 2))))
	var rows := ceili(float(_items.size()) / _grid.columns)
	var limit := maxf(float(_row_height()), minf(260.0, vp.y - 100.0))
	_list.custom_minimum_size.y = minf(float(rows * (_row_height() + 2) - 2), limit)


func _focus_choice(index: int) -> void:
	if not is_instance_valid(_layer):
		return
	if index < 0 or index >= _choices.size():
		_close_button.grab_focus()
	else:
		var option := _choices[index]
		option.grab_focus()
		_list.ensure_control_visible(option)


func _pick(index: int) -> void:
	if index < 0 or index >= _items.size() or not is_instance_valid(_layer):
		return
	var id: Variant = _items[index][0]
	_close()
	if id != _selected:
		select_id(id)
		picked.emit(id)


func _close() -> void:
	if not is_instance_valid(_layer):
		return
	if get_viewport().size_changed.is_connected(_fit):
		get_viewport().size_changed.disconnect(_fit)
	_layer.hide()
	_layer.queue_free()
	_layer = null
	_choices.clear()
	_held = false
	set_process_input(false)
	_restore_focus.call_deferred()


func _restore_focus() -> void:
	if is_visible_in_tree() and not disabled:
		grab_focus()


func _choice_at(point: Vector2) -> int:
	for i in _choices.size():
		if _choices[i].get_global_rect().has_point(point):
			return i
	return -1


func _input(event: InputEvent) -> void:
	if not is_instance_valid(_layer):
		return
	var vp := get_viewport()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var in_list := _list.get_global_rect().has_point(event.position)
		var bar := _list.get_v_scroll_bar()
		if event.pressed and in_list and not (bar.is_visible_in_tree() and bar.get_global_rect().has_point(event.position)):
			_held = true
			_dragged = false
			_origin = event.position
			_offset = _list.scroll_vertical
			_first_choice = _choice_at(event.position)
			vp.set_input_as_handled()
		elif not event.pressed and _held:
			_held = false
			vp.set_input_as_handled()
			var chosen := _choice_at(event.position)
			if not _dragged and in_list and chosen >= 0 and chosen == _first_choice:
				Sfx.click()
				_pick(chosen)
		return
	if event is InputEventMouseMotion and _held:
		_dragged = _dragged or event.position.distance_to(_origin) > 8.0
		if _dragged:
			_list.scroll_vertical = _offset + roundi(_origin.y - event.position.y)
		vp.set_input_as_handled()
		return
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion) or not event.is_pressed():
		return
	var idx := _choices.find(vp.gui_get_focus_owner())
	var next := idx
	if event.is_action_pressed("ui_cancel"):
		_close()
	elif event.is_action_pressed("ui_focus_next"):
		next = idx + 1
	elif event.is_action_pressed("ui_focus_prev"):
		next = idx - 1 if idx >= 0 else _choices.size() - 1
	elif event.is_action_pressed("ui_down", true):
		next = mini(_choices.size() - 1, (idx + _grid.columns) if idx >= 0 else 0)
	elif event.is_action_pressed("ui_up", true):
		next = idx - _grid.columns if idx >= 0 else _choices.size() - 1
	elif event.is_action_pressed("ui_right", true):
		next = mini(_choices.size() - 1, idx + 1)
	elif event.is_action_pressed("ui_left", true):
		next = maxi(0, idx - 1)
	elif event is InputEventKey and event.keycode == KEY_HOME:
		next = 0
	elif event is InputEventKey and event.keycode == KEY_END:
		next = _choices.size() - 1
	elif event is InputEventKey and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		var chunk := maxi(1, floori(_list.size.y / float(_row_height() + 2))) * _grid.columns
		next = clampi(maxi(0, idx) + (chunk if event.keycode == KEY_PAGEDOWN else -chunk), 0, _choices.size() - 1)
	else:
		return
	if is_instance_valid(_layer):
		_focus_choice(next)
	vp.set_input_as_handled()
