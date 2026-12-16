extends Node

var _view: SubViewport
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if "--isolated-settings" not in OS.get_cmdline_user_args() or OS.get_environment("XDG_DATA_HOME").is_empty():
		printerr("Run headlessly with temporary XDG_DATA_HOME/XDG_CONFIG_HOME/XDG_CACHE_HOME and -- --isolated-settings")
		get_tree().quit(2)
		return
	Api.offline = true
	L.set_lang("ru")
	Session.settings.ui_scale = 0.0
	Session.set_user({
		"id": 1,
		"username": "settings_fixture",
		"display_name": "Тестовый игрок",
		"birthdate": "2000-02-29",
		"birthdate_change": {"can": true, "free": true},
		"rules": {"age": 26, "chat": true, "filter_chat": true, "filter_dm": true},
		"hide_friends": false,
		"colors": Session.DEFAULT_COLORS.duplicate(),
		"face": ":D",
	})
	_view = SubViewport.new()
	_view.size = Vector2i(1024, 910)
	add_child(_view)
	await _test_settings()
	await _test_signup()
	print("Native Settings and birthday controls: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _test_settings() -> void:
	var scene := load("res://scenes/main_menu.tscn") as PackedScene
	var menu: Node = scene.instantiate() if scene else null
	var uses_menu := menu != null and menu.has_method("open_page")
	_expect(uses_menu, "normal main menu entry is available")
	var page: SettingsPage
	if uses_menu:
		_view.add_child(menu)
		await _frames(3)
		var button: Button = menu._nav_buttons.get("settings")
		_expect(button != null, "Settings menu button exists")
		if button:
			button.grab_focus()
			await _key(KEY_ENTER)
		await _frames(3)
		page = menu._page as SettingsPage
	else:
		if menu:
			menu.free()
		page = SettingsPage.new()
		_view.add_child(page)
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		await _frames(3)
	_expect(page != null, "opens Settings through its native entry")
	if page == null:
		return

	_expect(not page._columns.vertical, "1024×910 uses two balanced Russian Settings columns")
	_check_privacy_width(page)
	var slider := page.find_child("camera_sensitivity", true, false) as HSlider
	_expect(slider != null and slider.focus_mode == Control.FOCUS_ALL, "camera slider has keyboard focus")
	if slider:
		var old := slider.value
		slider.grab_focus()
		await _key(KEY_RIGHT)
		var saved := ConfigFile.new()
		_expect(slider.value > old and saved.load(Session.SETTINGS_FILE) == OK, "keyboard slider updates its setting")
		_expect(is_equal_approx(float(saved.get_value("settings", "camera_sensitivity", 0)), slider.value), "keyboard slider persists without a drag")
	var scale := page.find_child("ui_scale", true, false) as HSlider
	if scale:
		page.ensure_control_visible(scale)
		await _frames(3)
		var r := scale.get_global_rect()
		var point := r.position + Vector2(r.size.x * 0.8, r.size.y * 0.5)
		await _pointer(point, true)
		_expect(is_zero_approx(float(Session.settings.ui_scale)), "interface slider does not rescale before release")
		await _pointer(point, false)
		_expect(is_equal_approx(float(Session.settings.ui_scale), scale.value), "pointer slider release persists interface size")
		Session.settings.ui_scale = 0.0
		Session.save_settings()
	var privacy := page.find_child("hide_friends", true, false) as CheckBox
	if privacy:
		var toggles: Array[bool] = []
		privacy.toggled.connect(func(on: bool): toggles.append(on))
		privacy.grab_focus()
		await _key(KEY_SPACE)
		_expect(toggles == [true] and not privacy.button_pressed and not privacy.disabled, "keyboard privacy write fails safely and remains usable")

	_view.size = Vector2i(620, 550)
	await _frames(5)
	_expect(page._columns.vertical, "narrow Settings reflows to one column")
	_check_privacy_width(page)
	if privacy:
		page.ensure_control_visible(privacy)
		await _frames(3)
		_expect(page.scroll_vertical > 0 and page.get_global_rect().intersects(privacy.get_global_rect()), "long Settings page scrolls to privacy")

	_view.size = Vector2i(1024, 910)
	await _frames(5)
	var change := page.find_child("ChangeBirthday", true, false) as Button
	_expect(change != null, "change-birthday action remains available")
	if change:
		page.ensure_control_visible(change)
		await _frames(2)
		change.grab_focus()
		await _key(KEY_ENTER)
		await _frames(3)
		var fields := page.find_child("DateFields", true, false) as BirthdayInput
		_expect(fields != null and fields.value() == "2000-02-29", "Settings birthday dialog preselects the recorded date")
		await _key(KEY_ESCAPE)
		await _frames(3)
		_expect(page.find_child("BirthdaySheet", true, false) == null, "Escape closes Settings birthday dialog without a write")
	if uses_menu:
		menu.queue_free()
	else:
		page.queue_free()
	await _frames(3)


func _check_privacy_width(page: SettingsPage) -> void:
	var note := page.find_child("ChatPrivacyNote", true, false) as Label
	var hide := page.find_child("hide_friends", true, false) as CheckBox
	var change := page.find_child("ChangeBirthday", true, false) as Button
	for control in [note, hide, change]:
		if control == null:
			_expect(false, "Russian privacy control is present")
			continue
		var bounds := page.get_global_rect()
		var rect: Rect2 = control.get_global_rect()
		_expect(rect.position.x >= bounds.position.x - 1.0 and rect.end.x <= bounds.end.x + 1.0,
			"Russian privacy control %s fits %.0fpx Settings width" % [control.name, bounds.size.x])
		_expect(rect.size.x + 1.0 >= control.get_combined_minimum_size().x, "privacy control meets intrinsic minimum")


func _test_signup() -> void:
	var scene := load("res://scenes/auth.tscn") as PackedScene
	var auth: Node = scene.instantiate() if scene else null
	_expect(auth != null and auth.has_method("_on_submit"), "normal authentication entry is available")
	if auth == null or not auth.has_method("_on_submit"):
		if auth:
			auth.free()
		return
	_view.add_child(auth)
	await _frames(3)
	auth._tab_register.grab_focus()
	await _key(KEY_ENTER)
	auth._username.text = "settings_fixture"
	auth._password.text = "fixture-only"
	auth._password2.text = "fixture-only"
	auth._email.text = "fixture@example.invalid"
	auth._code.text = "012345"
	auth._submit.grab_focus()
	await _key(KEY_ENTER)
	await _frames(3)
	var birthday: BirthdayInput = auth._birthday
	_expect(auth._step == 2 and birthday.is_visible_in_tree() and birthday.value() == "", "signup reaches a blank date field via the normal first step")
	birthday.set_value("2000-02-28")
	var day := birthday.find_child("Day", true, false) as Picker
	var month := birthday.find_child("Month", true, false) as Picker
	var year := birthday.find_child("Year", true, false) as Picker
	_expect(day != null and month != null and year != null, "all three date fields are present")
	if day and month and year:
		day.grab_focus()
		await _key(KEY_ENTER)
		_expect(is_instance_valid(day._layer) and day._choices.size() == 29 and day._grid.columns > 1, "leap-year day grid opens with 29 valid choices")
		await _key(KEY_RIGHT)
		await _key(KEY_ENTER)
		_expect(birthday.value() == "2000-02-29" and _view.gui_get_focus_owner() == day, "keyboard selects the actual day and returns focus")

		month.grab_focus()
		await _key(KEY_ENTER)
		await _key(KEY_DOWN)
		await _key(KEY_ESCAPE)
		_expect(birthday.value() == "2000-02-29" and _view.gui_get_focus_owner() == month, "closing a picker preserves the prior date")

		year.grab_focus()
		await _key(KEY_ENTER)
		_expect(is_instance_valid(year._list) and year._list.scroll_vertical > 0, "year list scrolls to the current selection")
		await _key(KEY_DOWN)
		await _key(KEY_ENTER)
		_expect(birthday.value() == "" and day._items.size() == 28 and day.get_selected_id() == null, "non-leap year clears the now-invalid day")
		day.grab_focus()
		await _key(KEY_ENTER)
		await _key(KEY_END)
		await _key(KEY_ENTER)
		_expect(birthday.value() == "1999-02-28", "last available non-leap day is selectable")

		_view.size = Vector2i(580, 355)
		await _frames(5)
		year.grab_focus()
		await _key(KEY_ENTER)
		if is_instance_valid(year._card):
			var p := year._card.get_global_rect()
			_expect(Rect2(Vector2.ZERO, Vector2(_view.size)).encloses(p), "year picker fits a short viewport")
			var start := year._list.get_global_rect().get_center()
			var before := year._list.scroll_vertical
			await _pointer(start, true)
			await _drag(start, start - Vector2(0, 60))
			await _pointer(start - Vector2(0, 60), false)
			_expect(is_instance_valid(year._layer) and year._list.scroll_vertical > before and birthday.value() == "1999-02-28",
				"drag scrolls the year list without accidentally changing the date")
			await _key(KEY_ESCAPE)
		else:
			_expect(false, "short viewport opens year picker")
	auth.queue_free()
	await _frames(3)


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		_view.push_input(event, true)
		await get_tree().process_frame
	await _frames(2)


func _pointer(point: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = point
	e.global_position = point
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	_view.push_input(e, true)
	await get_tree().process_frame


func _drag(old: Vector2, next: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = next
	e.global_position = next
	e.relative = next - old
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_view.push_input(e, true)
	await get_tree().process_frame


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _expect(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAILED: ", label)
