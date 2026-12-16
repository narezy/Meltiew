extends Control
## Sign in / sign up screen.

const Style := preload("res://scripts/screens/launch_style.gd")
const Chrome := preload("res://scripts/ui/client_chrome.gd")

var _mode := "login"
var _tab_login: Button
var _tab_register: Button
var _username: LineEdit
var _password: LineEdit
var _password2: LineEdit
var _password2_row: Control
var _birthday: BirthdayInput
var _birthday_row: Control
var _email_row: Control
var _email: LineEdit
var _code: LineEdit
var _send_code: Button
var _submit: Button
var _error: Label
var _hint: Label
var _stage: AvatarStage
var _left: Control
var _card: PanelContainer
var _pairs: Array[BoxContainer] = []
## Signing up is two steps: account and email, then the birthday.
var _step := 1
var _fields: Array[Control] = []  # what step 1 shows
var _back: Button


func _ready() -> void:
	theme = Chrome.theme()
	set_meta("client_chrome", true)
	add_child(Style.backdrop())
	var content := Control.new()
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(content)
	add_child(KeyboardAvoider.new(content))

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	content.add_child(margin)
	var row := UI.hbox(32)
	margin.add_child(row)

	# Left: brand + live Melly.
	var left := UI.vbox(10)
	_left = left
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.1
	row.add_child(left)
	var brand := UI.hbox(12)
	left.add_child(brand)
	brand.add_child(Style.mark(48))
	brand.add_child(UI.label("meltiew", 36, Style.TEXT, "black"))
	var tagline := UI.label(L.t("tagline"), 19, Style.MUTED)
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(tagline)
	_stage = AvatarStage.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.auto_spin = 0.0
	left.add_child(_stage)
	_stage.clicked.connect(func(): _stage.avatar.play("wave"))
	_stage.avatar.set_colors(Session.DEFAULT_COLORS.duplicate())

	# Right: form card.
	# Scrolls when the sign-up form is taller than the screen (short phones, keyboard up).
	var right := ScrollContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(right)
	var center := VBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", Style.surface(Style.SURFACE, 22, Style.LINE, 7))
	card.custom_minimum_size.x = 420
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_card = card
	center.add_child(card)
	var form := UI.vbox(14)
	card.add_child(form)

	var compact_brand := UI.hbox(10)
	compact_brand.add_child(Style.mark(31))
	compact_brand.add_child(UI.label("meltiew", 24, Style.TEXT, "black"))
	form.add_child(compact_brand)
	var tabs := UI.hbox(4)
	form.add_child(tabs)
	_tab_login = _make_tab(L.t("sign_in"), "login")
	_tab_register = _make_tab(L.t("sign_up"), "register")
	tabs.add_child(_tab_login)
	tabs.add_child(_tab_register)
	form.add_child(HSeparator.new())

	# Fields come in pairs: stacked normally, side by side on short (phone) screens.
	var pair1 := BoxContainer.new()
	var pair2 := BoxContainer.new()
	for pr in [pair1, pair2]:
		pr.add_theme_constant_override("separation", 14)
		form.add_child(pr)
		_pairs.append(pr)
	_username = Chrome.field(L.t("username"))
	_username.max_length = 20
	pair1.add_child(_username)
	_password = Chrome.field(L.t("password"), true)
	_password.max_length = 128
	pair2.add_child(_password)
	_password2 = Chrome.field(L.t("password_repeat"), true)
	_password2.max_length = 128
	_password2_row = _password2
	pair2.add_child(_password2)
	for e in [_username, _password, _password2]:
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Signing up: the email (Gmail, Outlook, iCloud and such) with a small "send code"
	# next to it, and the code from the email under it.
	var email_col := UI.vbox(10)
	form.add_child(email_col)
	_email_row = email_col
	var email_box := UI.hbox(8)
	email_col.add_child(email_box)
	_email = Chrome.field(L.t("email"))
	_email.max_length = 120
	_email.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	email_box.add_child(_email)
	_send_code = Chrome.button(L.t("send_code"), "surface", 36)
	_send_code.size_flags_horizontal = Control.SIZE_SHRINK_END
	_send_code.pressed.connect(_on_send_code)
	email_box.add_child(_send_code)
	_code = Chrome.field(L.t("email_code"))
	_code.max_length = 6
	email_col.add_child(_code)
	_fields = [pair1, pair2, email_col]
	# Step 2: the birthday, on its own.
	var bd := UI.vbox(6)
	bd.add_child(UI.label(L.t("bd_label"), 15, Style.MUTED, "bold"))
	_birthday = BirthdayInput.new()
	bd.add_child(_birthday)
	_birthday_row = bd
	form.add_child(bd)

	_error = UI.label("", 18, UI.DANGER)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.visible = false
	form.add_child(_error)
	_submit = Chrome.button(L.t("sign_in"), "primary", 40)
	form.add_child(_submit)
	_back = Chrome.button(L.t("back"), "flat", 34)
	_back.pressed.connect(func(): _set_step(1))
	form.add_child(_back)
	_hint = UI.label("", 15, Style.MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	form.add_child(_hint)

	var fit := func():
		# Phones in landscape are ~530 px tall at their UI size: drop Melly, put
		# fields side by side, tighten the margins.
		var vp := get_viewport_rect().size
		var short := vp.y < 620.0
		var compact := short or vp.x < 840.0 or get_window().size.x < 820
		var horizontal := 14 if compact else 36
		for side in ["left", "right"]:
			margin.add_theme_constant_override("margin_" + side, horizontal)
		for side in ["top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 12 if short else 34)
		_left.visible = not compact
		compact_brand.visible = compact and not short
		_card.custom_minimum_size.x = minf(420.0, maxf(0.0, vp.x - 2 * horizontal))
		for pr in _pairs:
			pr.vertical = not short or vp.x < 640.0
		form.add_theme_constant_override("separation", 9 if short else 14)
		_hint.visible = not short
	get_viewport().size_changed.connect(fit)
	fit.call()

	_submit.pressed.connect(_on_submit)
	for e in [_username, _password, _password2, _email, _code]:
		e.text_submitted.connect(func(_t): _next_field(e))
	_set_mode("login")
	if not DisplayServer.is_touchscreen_available():
		_username.grab_focus.call_deferred()


func _make_tab(text: String, mode: String) -> Button:
	var b := Chrome.button(text, "tab", 38)
	b.toggle_mode = true
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func(): _set_mode(mode))
	return b


func _set_mode(mode: String) -> void:
	_mode = mode
	var reg := mode == "register"
	_tab_login.button_pressed = not reg
	_tab_register.button_pressed = reg
	_password2_row.visible = reg
	_email_row.visible = reg
	_set_step(1)


func _set_step(step: int) -> void:
	_step = step
	var reg := _mode == "register"
	for f in _fields:
		f.visible = step == 1 and (reg or f != _email_row)
	_birthday_row.visible = reg and step == 2
	_back.visible = reg and step == 2
	_hint.text = L.t("bd_why") if reg and step == 2 else (L.t("register_hint") if reg else L.t("login_hint"))
	_submit.text = L.t("sign_in") if not reg else (L.t("continue") if step == 1 else L.t("create_account"))
	_error.visible = false


func _next_field(from: LineEdit) -> void:
	var order: Array = [_username, _password] if _mode == "login" else [_username, _password, _password2, _email, _code]
	var i := order.find(from)
	if i >= 0 and i < order.size() - 1:
		order[i + 1].grab_focus()
	else:
		_on_submit()


func _show_error(text: String) -> void:
	_error.text = text
	_error.visible = true
	Sfx.play("error")


func _on_submit() -> void:
	if _submit.disabled:
		return
	var username := _username.text.strip_edges()
	var password := _password.text
	var regex := RegEx.create_from_string("^[A-Za-z0-9_]{3,20}$")
	if regex.search(username) == null:
		_show_error(L.t("bad_username"))
		return
	if password.length() < 6:
		_show_error(L.t("bad_password"))
		return
	var body := {"username": username, "password": password}
	var path := "/api/login"
	if _mode == "register":
		if _password2.text != password:
			_show_error(L.t("passwords_mismatch"))
			return
		body.email = _email.text.strip_edges()
		body.code = _code.text.strip_edges()
		if not "@" in body.email:
			_show_error(L.t("bad_email"))
			return
		if body.code.length() != 6:
			_show_error(L.t("need_code"))
			return
		# Everything for the account is there: now the birthday, on its own step.
		if _step == 1:
			_set_step(2)
			return
		# The name shown to others starts as the username; it's changed in the avatar screen.
		body.display_name = username
		body.birthdate = _birthday.value()
		if body.birthdate == "":
			_show_error(L.t("bd_incomplete"))
			return
		path = "/api/register"
	_submit.disabled = true
	_submit.text = L.t("one_sec")
	_error.visible = false
	var r := await Api.request("POST", path, body)
	_submit.disabled = false
	if not r.ok:
		# Wrong code, taken name and such are on step 1; a bad birthday stays here.
		_set_step(2 if r.error == "bad_birthdate" else 1)
		_show_error(r.message)
		return
	_set_step(_step)
	Session.set_auth(r.data.token, r.data.user)
	if int(r.data.get("daily_bonus", 0)) > 0:
		Session.set_meta("daily_bonus", int(r.data.daily_bonus))
	Economy.record_daily_pieces(r.data)
	Sfx.play("join")
	UI.toast(L.t("welcome_name", [r.data.user.display_name]), "ok")
	Busts.sync_my_render()
	UI.goto("res://scenes/main_menu.tscn")


func _on_send_code() -> void:
	var email := _email.text.strip_edges()
	if not "@" in email:
		_show_error(L.t("bad_email"))
		return
	_send_code.disabled = true
	var r := await Api.request("POST", "/api/email/code", {"email": email, "purpose": "register"})
	if not r.ok:
		_send_code.disabled = false
		_show_error(r.message)
		return
	_error.visible = false
	UI.toast(L.t("code_sent"), "ok")
	_hint.text = L.t("code_sent")  # stays under the form, the toast goes away
	_code.grab_focus()
	# Another one in a minute (the server allows one a minute).
	for s in range(60, 0, -1):
		_send_code.text = str(s)
		await get_tree().create_timer(1.0).timeout
		if not is_instance_valid(_send_code):
			return
	_send_code.text = L.t("send_code")
	_send_code.disabled = false
