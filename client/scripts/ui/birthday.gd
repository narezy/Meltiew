class_name BirthdayInput
extends HBoxContainer

const Chrome := preload("res://scripts/ui/client_chrome.gd")

var _day: Picker
var _month: Picker
var _year: Picker
var _today: Dictionary


class DateLayer extends CanvasLayer:
	var close_dialog: Callable
	var dropdowns: Array[Picker] = []

	func _input(event: InputEvent) -> void:
		if not event.is_action_pressed("ui_cancel"):
			return
		for field in dropdowns:
			if is_instance_valid(field._layer):
				return
		get_viewport().set_input_as_handled()
		if close_dialog.is_valid():
			close_dialog.call()


func _init() -> void:
	add_theme_constant_override("separation", 6)
	_today = Time.get_date_dict_from_system(true)
	_day = _picker("Day", L.t("bd_day"), 50)
	_day.columns = 7
	_month = _picker("Month", L.t("bd_month"), 86)
	_year = _picker("Year", L.t("bd_year"), 64)
	_month.size_flags_stretch_ratio = 1.65
	for field in [_day, _month, _year]:
		add_child(field)
	var now_year := int(_today.year)
	for y in range(now_year - 3, now_year - 122, -1):
		if _first_valid_day(y, 1) != 0 or _first_valid_day(y, 12) != 0:
			_year.add_item(str(y), y)
	_year.picked.connect(func(_value: Variant): _refresh_months())
	_month.picked.connect(func(_value: Variant): _refresh_days())
	_refresh_months()


func _picker(id: String, prompt: String, width: int) -> Picker:
	var field := Picker.new(prompt, prompt)
	field.name = id
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size.x = width
	return field


static func _days_in_month(month: int, year: int) -> int:
	if month == 2:
		var leap := year == 0 or (year % 4 == 0 and (year % 100 != 0 or year % 400 == 0))
		return 29 if leap else 28
	return 30 if month in [4, 6, 9, 11] else 31


func _date_allowed(year: int, month: int, day: int) -> bool:
	if year <= 0 or month < 1 or month > 12 or day < 1 or day > _days_in_month(month, year):
		return false
	var age := int(_today.year) - year
	if month > int(_today.month) or (month == int(_today.month) and day > int(_today.day)):
		age -= 1
	return age >= 3 and age <= 120


func _first_valid_day(year: int, month: int) -> int:
	for d in range(1, _days_in_month(month, year) + 1):
		if _date_allowed(year, month, d):
			return d
	return 0


func _number(field: Picker) -> int:
	var id: Variant = field.get_selected_id()
	return id if id is int else 0


func _refresh_months() -> void:
	var keep := _number(_month)
	var year := _number(_year)
	var months: PackedStringArray = L.t("bd_months").split(",")
	_month.clear_items()
	for m in range(1, 13):
		if year == 0 or _first_valid_day(year, m) > 0:
			_month.add_item(months[m - 1] if m <= months.size() else str(m), m)
	_month.select_id(keep if keep > 0 and not _month._label_of(keep).is_empty() else null)
	_refresh_days()


func _refresh_days() -> void:
	var keep := _number(_day)
	var year := _number(_year)
	var month := _number(_month)
	var maximum := _days_in_month(month, year) if month > 0 else 31
	_day.clear_items()
	for d in range(1, maximum + 1):
		if year == 0 or month == 0 or _date_allowed(year, month, d):
			_day.add_item(str(d), d)
	_day.select_id(keep if keep > 0 and not _day._label_of(keep).is_empty() else null)


func set_value(date: String) -> void:
	var parts := date.split("-")
	if parts.size() != 3 or not (parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int()):
		return
	var y := int(parts[0])
	var m := int(parts[1])
	var d := int(parts[2])
	if not _date_allowed(y, m, d):
		return
	_year.select_id(y)
	_refresh_months()
	_month.select_id(m)
	_refresh_days()
	_day.select_id(d)


func value() -> String:
	var d := _number(_day)
	var m := _number(_month)
	var y := _number(_year)
	if not _date_allowed(y, m, d):
		return ""
	return "%04d-%02d-%02d" % [y, m, d]


static func ask(parent: Node, changing := false) -> bool:
	var tree := parent.get_tree()
	var viewport := parent.get_viewport()
	var previous := viewport.gui_get_focus_owner()
	var layer := DateLayer.new()
	layer.name = "BirthdaySheet"
	layer.layer = 70
	parent.add_child(layer)
	var dim := ColorRect.new()
	dim.theme = Chrome.theme()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	var card := Chrome.card(13, Chrome.PANEL, 8)
	center.add_child(card)
	var layout := UI.vbox(9)
	card.add_child(layout)
	layout.add_child(Chrome.prose(L.t("bd_title"), 20, Chrome.TEXT, "bold"))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	layout.add_child(scroll)
	var fields := UI.vbox(8)
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(fields)
	fields.add_child(Chrome.prose(L.t("bd_change_why" if changing else "bd_why"), 14, Chrome.MUTED))
	var picker := BirthdayInput.new()
	picker.name = "DateFields"
	if changing:
		picker.set_value(str(Session.user.get("birthdate", "")))
	fields.add_child(picker)
	layer.dropdowns = [picker._day, picker._month, picker._year]
	var err := Chrome.prose("", 14, Chrome.DANGER)
	err.hide()
	fields.add_child(err)
	var row := UI.hbox(7)
	layout.add_child(row)
	var later := Chrome.button(L.t("cancel" if changing else "bd_later"), "flat", 40)
	var save := Chrome.button(L.t("save"), "primary", 40)
	for button in [later, save]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)

	var cycle: Array[Control] = [picker._day, picker._month, picker._year, later, save]
	for i in cycle.size():
		var field := cycle[i]
		field.focus_next = field.get_path_to(cycle[(i + 1) % cycle.size()])
		field.focus_previous = field.get_path_to(cycle[posmod(i - 1, cycle.size())])

	var fit := func():
		if not is_instance_valid(layer):
			return
		var vp := viewport.get_visible_rect().size
		card.custom_minimum_size.x = minf(426.0, vp.x - 24.0)
		scroll.custom_minimum_size.y = clampf(fields.get_combined_minimum_size().y, 42.0, maxf(42.0, vp.y - 122.0))
	viewport.size_changed.connect(fit, CONNECT_DEFERRED)
	fields.minimum_size_changed.connect(fit, CONNECT_DEFERRED)
	layer.tree_exiting.connect(func():
		if is_instance_valid(viewport) and viewport.size_changed.is_connected(fit):
			viewport.size_changed.disconnect(fit))
	fit.call_deferred()

	var result := {"done": false, "saved": false, "busy": false}
	var cancel := func():
		if not result.busy:
			result.done = true
	layer.close_dialog = cancel
	UI.close_outside(dim, card, cancel)
	Controls.screen_opened(dim)
	picker._day.grab_focus.call_deferred()
	later.pressed.connect(cancel)
	save.pressed.connect(func():
		var val := picker.value()
		if val == "":
			err.text = L.t("bd_incomplete")
			err.show()
			return
		result.busy = true
		save.disabled = true
		later.disabled = true
		for field in layer.dropdowns:
			field.disabled = true
		var r := await Api.request("PATCH", "/api/me", {"birthdate": val})
		if not is_instance_valid(layer):
			return
		result.busy = false
		save.disabled = false
		later.disabled = false
		for field in layer.dropdowns:
			field.disabled = false
		if r.ok:
			Session.set_user(r.data.user)
			result.saved = true
			result.done = true
		else:
			err.text = r.message
			err.show()
			save.grab_focus())
	while not result.done and is_instance_valid(layer):
		await tree.process_frame
	if is_instance_valid(layer):
		layer.hide()
		layer.queue_free()
	if is_instance_valid(previous) and previous.is_visible_in_tree():
		previous.grab_focus.call_deferred()
	return result.saved
