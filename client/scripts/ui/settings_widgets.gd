class_name SettingsWidgets
extends RefCounted

const Chrome := preload("res://scripts/ui/client_chrome.gd")

static var _slider_knob: ImageTexture


static func control_height() -> int:
	return 40 if OS.has_feature("mobile") else 36


static func _knob() -> ImageTexture:
	if _slider_knob == null:
		var img := Image.create_empty(18, 18, false, Image.FORMAT_RGBA8)
		for y in 18:
			for x in 18:
				var distance := Vector2(x - 8.5, y - 8.5).length()
				var color := Chrome.TEXT.lerp(Chrome.ACCENT, smoothstep(5.5, 7.3, distance))
				color.a = clampf(8.5 - distance, 0.0, 1.0)
				img.set_pixel(x, y, color)
		_slider_knob = ImageTexture.create_from_image(img)
	return _slider_knob


static func range_control(parent: Control, title: String, value: float, lo: float, hi: float, step: float, percent := false) -> HSlider:
	var field := UI.vbox(2)
	parent.add_child(field)
	var row := UI.hbox(10)
	field.add_child(row)
	var name_label := Chrome.prose(title, 15, Chrome.TEXT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var readout := Chrome.label("", 14, Chrome.MUTED, "bold")
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(readout)
	var slider := HSlider.new()
	slider.theme = Chrome.theme()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	slider.custom_minimum_size.y = control_height()
	slider.focus_mode = Control.FOCUS_ALL
	slider.accessibility_name = title
	slider.add_theme_stylebox_override("focus", Chrome.focus())
	slider.add_theme_stylebox_override("slider", Chrome.box(Chrome.LIGHT_LINE, 3, 0, 2, Color.TRANSPARENT))
	var fill := Chrome.box(Chrome.ACCENT, 3, 0, 2, Color.TRANSPARENT)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	slider.add_theme_icon_override("grabber", _knob())
	slider.add_theme_icon_override("grabber_highlight", _knob())
	slider.set_meta("readout", readout)
	slider.set_meta("percent", percent)
	field.add_child(slider)
	slider.value_changed.connect(func(_value: float): _update_readout(slider))
	_update_readout(slider)
	return slider


static func _update_readout(slider: HSlider) -> void:
	var readout: Label = slider.get_meta("readout")
	readout.text = "%d%%" % roundi(slider.value * 100.0) if slider.get_meta("percent") else "%.2fx" % slider.value


static func set_range_value(slider: HSlider, value: float) -> void:
	slider.set_value_no_signal(value)
	_update_readout(slider)


static func bind_range_commit(slider: HSlider, commit: Callable, preview := Callable()) -> void:
	var drag := {"active": false, "changed": false}
	slider.drag_started.connect(func():
		drag.active = true
		drag.changed = false)
	slider.drag_ended.connect(func(changed: bool):
		drag.active = false
		if changed or drag.changed:
			commit.call(slider.value))
	slider.value_changed.connect(func(value: float):
		if drag.active:
			drag.changed = true
			if preview.is_valid():
				preview.call(value)
		else:
			commit.call(value))


static func slider(parent: Control, title: String, key: String, lo: float, hi: float, step: float, percent := false) -> HSlider:
	var control := range_control(parent, title, float(Session.settings[key]), lo, hi, step, percent)
	control.name = key
	bind_range_commit(control, func(value: float):
		Session.settings[key] = value
		Session.save_settings(), func(value: float):
		Session.settings[key] = value
		Session.apply_settings()
		Session.settings_changed.emit())
	return control


static func choice(parent: Control, title: String, key: String, options: Array, on_change := Callable()) -> Picker:
	var picker := Picker.new(title, title)
	picker.name = key
	picker.custom_minimum_size.x = 116
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.size_flags_stretch_ratio = 1.2
	for option in options:
		picker.add_item(str(option[1]), option[0])
	picker.select_id(str(Session.settings.get(key, "")))
	picker.picked.connect(func(value: Variant):
		if on_change.is_valid():
			on_change.call(value)
		else:
			Session.settings[key] = value
			Session.save_settings())
	var row := UI.hbox(9)
	var label := Chrome.prose(title, 15, Chrome.TEXT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	row.add_child(picker)
	parent.add_child(row)
	return picker


static func checkbox(title: String, checked: bool) -> CheckBox:
	var t := CheckBox.new()
	t.theme = Chrome.theme()
	t.text = title
	t.accessibility_name = title
	t.button_pressed = checked
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.custom_minimum_size.y = control_height()
	t.focus_mode = Control.FOCUS_ALL
	t.add_theme_font_size_override("font_size", 15)
	t.add_theme_constant_override("h_separation", 8)
	return t


static func toggle(parent: Control, title: String, key: String) -> CheckBox:
	var t := checkbox(title, bool(Session.settings.get(key, false)))
	t.name = key
	t.toggled.connect(func(on: bool):
		Session.settings[key] = on
		Session.save_settings())
	parent.add_child(t)
	return t


static func game_block(parent: Control) -> void:
	slider(parent, L.t("camera_sensitivity"), "camera_sensitivity", 0.3, 2.5, 0.05)
	slider(parent, L.t("volume"), "volume", 0.0, 1.0, 0.05, true)
	choice(parent, L.t("graphics"), "quality", [["low", L.t("quality_low")], ["medium", L.t("quality_medium")], ["high", L.t("quality_high")]])
	var fps_options := [["auto", L.t("fps_auto")], ["30", "30"], ["60", "60"], ["90", "90"], ["120", "120"]] if OS.has_feature("mobile") \
		else [["auto", L.t("fps_auto")], ["60", "60"], ["144", "144"], ["240", "240"], ["display", L.t("fps_display")], ["0", "∞"]]
	choice(parent, L.t("fps_limit"), "fps", fps_options)
	toggle(parent, L.t("show_fps"), "show_fps")
	if OS.has_feature("pc"):
		choice(parent, L.t("vr_mode"), "vr", [["auto", L.t("vr_auto")], ["on", L.t("vr_on")], ["off", L.t("vr_off")]])
	toggle(parent, L.t("voice_hear"), "voice_hear")

	var devices := AudioServer.get_input_device_list()
	var options: Array = []
	for device in devices:
		options.append([device, L.t("mic_default") if device == "Default" else device])
	if options.is_empty():
		options.append(["Default", L.t("mic_default")])
	var microphone := choice(parent, L.t("mic_device"), "mic_device", options, func(device: String):
		Session.settings["mic_device"] = device
		AudioServer.input_device = device
		Session.save_settings())
	if str(Session.settings.get("mic_device", "Default")) not in devices:
		microphone.select_id(options[0][0])
	if not DisplayServer.is_touchscreen_available():
		toggle(parent, L.t("shift_lock"), "shift_lock")
