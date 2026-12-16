extends Control
## Splash: shows the logo, restores the session and routes to auth or menu.

const Style := preload("res://scripts/screens/launch_style.gd")

var _status: Label


func _ready() -> void:
	add_child(Style.backdrop())
	var local_path: Variant = StudioLocal.requested_path()
	if local_path != null:
		var err := StudioLocal.open_document(local_path)
		if err != OK:
			push_error("Cannot open local .melt file: %s (%s)" % [local_path, error_string(err)])
			get_tree().quit(2)
			return
		UI.goto("res://scenes/studio.tscn")
		return
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := UI.vbox(10)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(v)
	var mark := Style.mark(92)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(mark)
	var title := UI.label("meltiew", 42, Style.TEXT, "black")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_status = UI.label("", 16, Style.MUTED)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_status)
	await get_tree().create_timer(0.38).timeout
	_route()


func _route() -> void:
	if Session.token == "":
		UI.goto("res://scenes/auth.tscn")
		return
	_status.text = L.t("connecting")
	var spin := Loading.spinner(24, Style.MUTED)
	spin.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_status.get_parent().add_child(spin)
	Accessories.refresh()  # newest accessory catalog, in the background
	var r := await Api.request("GET", "/api/me")
	spin.queue_free()
	if r.ok:
		Session.set_user(r.data.user)
		Session.set_meta("daily_bonus", int(r.data.get("daily_bonus", 0)))
		Economy.record_daily_pieces(r.data)
		Busts.sync_my_render()
		# Opened from "Play" on the website: straight into the game, no menu detour.
		var launch := Launcher.take()
		if not launch.is_empty() and str(Session.user.get("birthdate", "")) != "":
			Session.pending_server = launch.server
			Session.pending_game = launch.game
			Api.request("GET", "/api/launch")  # consume the website's queue entry
			UI.goto("res://scenes/game.tscn")
			return
		UI.goto("res://scenes/main_menu.tscn")
	elif r.status == 401:
		Session.clear()
		UI.goto("res://scenes/auth.tscn")
	else:
		_status.text = r.message
		var retry := UI.button(L.t("retry"), "ghost", 42)
		Style.style_button(retry)
		retry.custom_minimum_size.x = 260
		retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_status.get_parent().add_child(retry)
		retry.pressed.connect(func():
			retry.queue_free()
			_route())
