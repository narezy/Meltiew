class_name SettingsPage
extends ScrollContainer

const Chrome := preload("res://scripts/ui/client_chrome.gd")
const GAP := 14

var _old_pw: LineEdit
var _new_pw: LineEdit
var _password_button: Button
var _server_status: Label
var _blocked_box: VBoxContainer
var _columns: BoxContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _fit_pending := false
var _blocked_request := 0


func _ready() -> void:
	theme = Chrome.theme()
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	follow_focus = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var root := UI.vbox(12)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(root)
	root.add_child(Chrome.label(L.t("nav_settings"), 27, Chrome.TEXT, "bold"))

	_columns = BoxContainer.new()
	_columns.name = "SettingsColumns"
	_columns.vertical = true
	_columns.add_theme_constant_override("separation", GAP)
	root.add_child(_columns)
	_left = UI.vbox(11)
	_left.name = "GameAndInterface"
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_child(_left)
	_right = UI.vbox(11)
	_right.name = "AccountAndPrivacy"
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_child(_right)

	var game := _section(_left, L.t("game"))
	SettingsWidgets.game_block(game)
	_make_interface(_section(_left, L.t("interface")))
	_make_language(_section(_right, L.t("language")))
	_make_privacy(_section(_right, L.t("privacy")))
	_make_account(_section(_right, L.t("account")))
	_make_blocked(_section(_right, L.t("blocked_players")))
	_make_about(_section(_left, L.t("about")))

	resized.connect(_queue_fit)
	_left.minimum_size_changed.connect(_queue_fit)
	_right.minimum_size_changed.connect(_queue_fit)
	_queue_fit()


func _queue_fit() -> void:
	if _fit_pending:
		return
	_fit_pending = true
	_fit_columns.call_deferred()


func _fit_columns() -> void:
	_fit_pending = false
	var panel := get_theme_stylebox("panel")
	var available := size.x - get_v_scroll_bar().get_combined_minimum_size().x - panel.get_minimum_size().x
	var left_min := maxf(298.0, _left.get_combined_minimum_size().x)
	var right_min := maxf(282.0, _right.get_combined_minimum_size().x)
	_left.size_flags_stretch_ratio = left_min
	_right.size_flags_stretch_ratio = right_min
	_columns.vertical = available < left_min + GAP + right_min


func _section(parent: Control, title: String) -> VBoxContainer:
	var card := Chrome.card(12)
	parent.add_child(card)
	var v := UI.vbox(7)
	card.add_child(v)
	v.add_child(Chrome.prose(title, 18, Chrome.TEXT, "bold"))
	return v


func _make_interface(v: VBoxContainer) -> void:
	var cur := float(Session.settings.get("ui_scale", 0.0))
	var slider := SettingsWidgets.range_control(v, L.t("ui_size"), cur if cur > 0 else UI.default_ui_scale(), 0.8, 1.7, 0.05, true)
	slider.name = "ui_scale"
	SettingsWidgets.bind_range_commit(slider, func(value: float):
		Session.settings.ui_scale = value
		Session.save_settings())
	var auto := Chrome.button(L.t("ui_size_auto"), "surface", SettingsWidgets.control_height())
	auto.pressed.connect(func():
		SettingsWidgets.set_range_value(slider, UI.default_ui_scale())
		Session.settings.ui_scale = 0.0
		Session.save_settings())
	v.add_child(auto)


func _make_language(v: VBoxContainer) -> void:
	var picker := Picker.new(L.t("language"))
	picker.name = "language"
	for item in Languages.LIST:
		picker.add_item(item[1], item[0])
	picker.select_id(L.lang)
	picker.picked.connect(func(code: Variant): L.set_lang(str(code)))
	v.add_child(picker)
	if L.lang != "en" and L.lang != "ru":
		v.add_child(Chrome.prose(L.t("lang_fallback_note"), 14))


func _make_privacy(v: VBoxContainer) -> void:
	var hide := SettingsWidgets.checkbox(L.t("hide_friends"), bool(Session.user.get("hide_friends", false)))
	hide.name = "hide_friends"
	hide.toggled.connect(func(on: bool):
		var previous := bool(Session.user.get("hide_friends", false))
		hide.disabled = true
		var r := await Api.request("PATCH", "/api/me", {"hide_friends": on})
		if not is_inside_tree():
			return
		hide.disabled = false
		if r.ok:
			Session.set_user(r.data.user)
			hide.set_pressed_no_signal(bool(Session.user.get("hide_friends", on)))
		else:
			hide.set_pressed_no_signal(previous)
			UI.toast(r.message, "error"))
	v.add_child(hide)
	var bd := str(Session.user.get("birthdate", ""))
	if bd != "":
		v.add_child(Chrome.prose(L.t("bd_is", [bd]), 14))
		var bd_change: Dictionary = Session.user.get("birthdate_change", {})
		if bd_change.get("can", false):
			var change := Chrome.button(L.t("bd_change_free" if bd_change.get("free", false) else "bd_change"), "surface", SettingsWidgets.control_height())
			change.name = "ChangeBirthday"
			change.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			change.pressed.connect(func(): _ask_birthday(true))
			v.add_child(change)
		elif float(bd_change.get("next_at", 0)) > 0:
			var when := Time.get_date_string_from_unix_time(int(float(bd_change.next_at) / 1000.0))
			v.add_child(Chrome.prose(L.t("bd_next_change", [when]), 14))
	else:
		var set_bd := Chrome.button(L.t("bd_title"), "surface", SettingsWidgets.control_height())
		set_bd.name = "ChangeBirthday"
		set_bd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		set_bd.pressed.connect(func(): _ask_birthday(false))
		v.add_child(set_bd)
	var rules: Dictionary = Session.user.get("rules", {})
	if rules.get("age") != null:
		var note := Chrome.prose(L.t("rules_" + _rules_key(rules)), 14)
		note.name = "ChatPrivacyNote"
		v.add_child(note)


func _ask_birthday(changing: bool) -> void:
	var saved := await BirthdayInput.ask(self, changing)
	if not saved or not is_inside_tree():
		return
	UI.toast(L.t("saved"), "ok")
	var menu: Node = get_meta("menu", null)
	if is_instance_valid(menu) and menu.has_method("reload_page"):
		menu.reload_page()


func _rules_key(rules: Dictionary) -> String:
	if not rules.get("chat", false):
		return "kid"
	if rules.get("filter_dm", true):
		return "teen"
	if rules.get("filter_chat", true):
		return "older_teen"
	return "adult"


func _make_account(v: VBoxContainer) -> void:
	v.add_child(Chrome.prose(L.t("signed_in_as", [Session.user.get("username", "")]), 15, Chrome.TEXT, "bold"))
	v.add_child(Chrome.prose(L.t("change_password"), 14))
	_old_pw = Chrome.field(L.t("current_password"), true)
	_old_pw.custom_minimum_size.y = SettingsWidgets.control_height()
	v.add_child(_old_pw)
	_new_pw = Chrome.field(L.t("new_password"), true)
	_new_pw.custom_minimum_size.y = SettingsWidgets.control_height()
	v.add_child(_new_pw)
	_password_button = Chrome.button(L.t("change_password"), "surface", SettingsWidgets.control_height())
	_password_button.pressed.connect(_change_password)
	v.add_child(_password_button)
	v.add_child(HSeparator.new())
	var logout := Chrome.button(L.t("log_out"), "danger", SettingsWidgets.control_height())
	logout.pressed.connect(_logout)
	v.add_child(logout)


func _make_about(v: VBoxContainer) -> void:
	v.add_child(Chrome.prose("Meltiew %s" % ProjectSettings.get_setting("application/config/version", "1.0.0"), 15, Chrome.TEXT, "bold"))
	v.add_child(Chrome.prose(L.t("server_is", [Api.BASE_URL.replace("https://", "")]), 14))
	_server_status = Chrome.prose(L.t("checking_server"), 14)
	v.add_child(_server_status)
	var tg := Chrome.button(L.t("telegram"), "flat", SettingsWidgets.control_height())
	tg.alignment = HORIZONTAL_ALIGNMENT_LEFT
	tg.pressed.connect(func(): OS.shell_open(UI.TELEGRAM))
	v.add_child(tg)
	_check_server()


func _make_blocked(v: VBoxContainer) -> void:
	_blocked_box = UI.vbox(6)
	v.add_child(_blocked_box)
	_load_blocked()


func _load_blocked() -> void:
	_blocked_request += 1
	var request_id := _blocked_request
	_clear_blocked()
	_blocked_box.add_child(Loading.spinner(24))
	var r := await Api.request("GET", "/api/blocks")
	if not is_inside_tree() or request_id != _blocked_request:
		return
	_clear_blocked()
	if not r.ok:
		_blocked_box.add_child(Chrome.prose(r.message, 14, Chrome.DANGER))
		var retry := Chrome.button(L.t("retry"), "surface", SettingsWidgets.control_height())
		retry.pressed.connect(_load_blocked)
		_blocked_box.add_child(retry)
		return
	var list: Array = r.data.get("users", [])
	if list.is_empty():
		_blocked_box.add_child(Chrome.prose(L.t("nobody_blocked"), 14))
		return
	for u in list:
		var row := UI.hbox(7)
		row.add_child(UI.avatar_badge(u, 30))
		var n := Chrome.prose(str(u.display_name), 15, Chrome.TEXT, "bold")
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(n)
		var b := Chrome.button(L.t("unblock"), "surface", SettingsWidgets.control_height())
		b.pressed.connect(func(): _unblock(b, int(u.id)))
		row.add_child(b)
		_blocked_box.add_child(row)


func _clear_blocked() -> void:
	for child in _blocked_box.get_children():
		_blocked_box.remove_child(child)
		child.queue_free()


func _unblock(button: Button, user_id: int) -> void:
	button.disabled = true
	var r := await Api.request("POST", "/api/blocks/remove", {"user_id": user_id})
	if not is_inside_tree():
		return
	if r.ok:
		UI.toast(L.t("unblocked"), "ok")
		_load_blocked()
	elif is_instance_valid(button):
		button.disabled = false
		UI.toast(r.message, "error")


func _check_server() -> void:
	var t0 := Time.get_ticks_msec()
	var r := await Api.request("GET", "/api/health")
	if not is_inside_tree():
		return
	if r.ok:
		_server_status.text = L.t("server_ok", [Time.get_ticks_msec() - t0, int(r.data.get("users", 0))])
	else:
		_server_status.text = L.t("server_down", [r.message])
		_server_status.add_theme_color_override("font_color", Chrome.DANGER)


func _change_password() -> void:
	if _new_pw.text.length() < 6:
		UI.toast(L.t("bad_password"), "error")
		return
	_password_button.disabled = true
	var r := await Api.request("POST", "/api/me/password", {"old_password": _old_pw.text, "new_password": _new_pw.text})
	if not is_inside_tree():
		return
	_password_button.disabled = false
	if r.ok:
		_old_pw.clear()
		_new_pw.clear()
		UI.toast(L.t("password_changed"), "ok")
	else:
		UI.toast(r.message, "error")


func _logout() -> void:
	var yes: bool = await UI.confirm(self, L.t("log_out_q"), L.t("log_out_body"), L.t("log_out"), true)
	if not yes:
		return
	await Api.request("POST", "/api/logout")
	Session.clear()
	UI.goto("res://scenes/auth.tscn")
