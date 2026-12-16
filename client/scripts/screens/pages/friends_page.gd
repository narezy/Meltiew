class_name FriendsPage
extends VBoxContainer
## Friends: search players, handle requests, see who is online or playing.

const Chrome := preload("res://scripts/ui/client_chrome.gd")

var _search: LineEdit
var _list: VBoxContainer
var _search_timer: Timer
var _mode := "friends"
var _data := {"friends": [], "incoming": [], "outgoing": []}
var _tab_buttons := {}
var _search_revision := 0
var _refresh_loading := false
var _refresh_again := false


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 11)

	var head := UI.hbox(16)
	var title := UI.vbox(2)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var menu: Node = get_meta("menu") if has_meta("menu") else null
	if menu and menu.has_method("section_switch"):
		title.add_child(menu.section_switch("friends"))
	else:
		title.add_child(UI.label(L.t("nav_friends"), 34, UI.TEXT, "black"))
	title.add_child(Chrome.prose(L.t("friends_sub")))
	head.add_child(title)
	add_child(head)

	var search_row := UI.hbox(12)
	_search = Chrome.field(L.t("search_players"))
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_row.add_child(_search)
	add_child(search_row)
	_search_timer = Timer.new()
	_search_timer.one_shot = true
	_search_timer.wait_time = 0.35
	_search_timer.timeout.connect(_do_search)
	add_child(_search_timer)
	_search.text_changed.connect(func(_t):
		_search_revision += 1
		_search_timer.start())
	_search.text_submitted.connect(func(_t):
		_search_timer.stop()
		_do_search())

	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 7)
	tabs.add_theme_constant_override("v_separation", 5)
	for t in [["friends", L.t("my_friends")], ["incoming", L.t("requests")], ["outgoing", L.t("sent")]]:
		var b := Chrome.button(t[1], "tab")
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(func(): _set_mode(t[0]))
		tabs.add_child(b)
		_tab_buttons[t[0]] = b
	add_child(tabs)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = UI.vbox(10)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	add_child(scroll)

	var t := Timer.new()
	t.wait_time = 10.0
	t.autostart = true
	t.timeout.connect(func():
		if _search.text.strip_edges() == "":
			refresh(false))
	add_child(t)
	_set_mode("friends")
	refresh()


func _menu() -> Node:
	return get_meta("menu")


func _set_mode(mode: String) -> void:
	_mode = mode
	for k in _tab_buttons:
		_tab_buttons[k].button_pressed = k == mode
	if _search.text.strip_edges() != "":
		_search_revision += 1
		_search_timer.stop()
		_search.text = ""
	_render()


var _loaded := false


func refresh(schedule_if_busy := true) -> void:
	if _refresh_loading:
		_refresh_again = _refresh_again or schedule_if_busy
		return
	_refresh_loading = true
	var r := await Api.request("GET", "/api/friends")
	_refresh_loading = false
	if not is_inside_tree():
		return
	if _refresh_again:
		_refresh_again = false
		refresh.call_deferred(false)
	if not r.ok:
		if not _loaded:
			_clear()
			_list.add_child(Loading.error_block(r.message, refresh))
		else:
			UI.toast(r.message, "error")
		return
	if _loaded and _data == r.data:
		return
	_loaded = true
	_data = r.data
	var n: int = _data.incoming.size()
	_tab_buttons.incoming.text = L.t("requests") + (" (%d)" % n if n > 0 else "")
	_menu().set_request_badge(n)
	if _search.text.strip_edges() == "":
		_render()


func _clear() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()


func _empty(text: String) -> void:
	var c := Chrome.card(14, Chrome.RAIL)
	var l := Chrome.prose(text)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.add_child(l)
	_list.add_child(c)


func _render() -> void:
	_clear()
	if not _loaded:
		for i in 4:
			_list.add_child(Loading.row_skeleton())
		return
	var items: Array = _data.get(_mode, [])
	if items.is_empty():
		match _mode:
			"friends":
				_empty(L.t("no_friends"))
			"incoming":
				_empty(L.t("no_requests"))
			_:
				_empty(L.t("no_sent"))
		return
	for u in items:
		_list.add_child(_row(u, {"friends": "friends", "incoming": "incoming", "outgoing": "outgoing"}[_mode]))


func _do_search() -> void:
	_search_revision += 1
	var revision := _search_revision
	var q := _search.text.strip_edges()
	if q.length() < 2:
		_render()
		return
	_clear()
	_list.add_child(Loading.block())
	var r := await Api.request("GET", "/api/users/search?q=" + q.uri_encode())
	if not is_inside_tree() or revision != _search_revision or _search.text.strip_edges() != q:
		return
	_clear()
	if not r.ok:
		_empty(r.message)
		return
	if r.data.users.is_empty():
		_empty(L.t("nobody_found", [q]))
		return
	for u in r.data.users:
		_list.add_child(_row(u, str(u.get("relation", "none"))))


static func status_text(u: Dictionary) -> Array:
	var playing: Variant = u.get("playing")
	if playing is Dictionary:
		return [L.t("playing_on", [L.field(playing, "server_name")]), UI.MINT]
	if u.get("online", false):
		return [L.t("online"), UI.ONLINE]
	return [L.t("offline"), UI.MUTED]


func _row(u: Dictionary, relation: String) -> Control:
	var c := Chrome.card(9)
	var row := UI.hbox(11)
	c.add_child(row)
	var badge := UI.avatar_badge(u, 43)
	row.add_child(badge)
	var col := UI.vbox(2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_row := UI.name_row(u, 17, Chrome.TEXT)
	var name_label := UI.nickname_label(name_row)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	name_label.tooltip_text = name_label.text
	col.add_child(name_row)
	var st := status_text(u)
	var note := Chrome.prose("@" + str(u.username) + "  ·  " + str(st[0]), 14)
	col.add_child(note)
	row.add_child(col)
	Chrome.tap(c, func(): _menu().show_profile(str(u.username)), str(u.display_name))
	match relation:
		"friends":
			var playing: Variant = u.get("playing")
			if playing is Dictionary:
				var join := Chrome.button(L.t("join_friend"), "primary", 36)
				join.pressed.connect(func(): _menu().play(str(playing.server_id), str(playing.get("game", "playground"))))
				row.add_child(join)
			var rm := Chrome.button(L.t("remove"), "surface", 36)
			rm.pressed.connect(func(): _remove(u))
			row.add_child(rm)
		"incoming":
			var ok := Chrome.button(L.t("accept"), "primary", 36)
			ok.pressed.connect(func(): _act("/api/friends/accept", u, L.t("now_friends_with", [u.display_name])))
			row.add_child(ok)
			var no := Chrome.button(L.t("decline"), "surface", 36)
			no.pressed.connect(func(): _act("/api/friends/remove", u, ""))
			row.add_child(no)
		"blocked":
			var ub := Chrome.button(L.t("unblock"), "surface", 36)
			ub.pressed.connect(func(): _act("/api/blocks/remove", u, L.t("unblocked")))
			row.add_child(ub)
		"outgoing":
			var cancel := Chrome.button(L.t("cancel_request"), "surface", 36)
			cancel.pressed.connect(func(): _act("/api/friends/remove", u, L.t("request_cancelled")))
			row.add_child(cancel)
		_:
			var add := Chrome.button(L.t("add"), "primary", 36)
			add.pressed.connect(func(): _act("/api/friends/request", u, L.t("request_sent")))
			row.add_child(add)
	return c


func _remove(u: Dictionary) -> void:
	var yes: bool = await Chrome.confirm(self, L.t("remove_friend_q"), L.t("remove_friend_body", [u.display_name]), L.t("remove"), true)
	if yes:
		_act("/api/friends/remove", u, L.t("removed"))


func _act(path: String, u: Dictionary, ok_text: String) -> void:
	var r := await Api.request("POST", path, {"user_id": u.id})
	if not is_inside_tree():
		return
	if not r.ok:
		UI.toast(r.message, "error")
		return
	if r.data.get("relation") == "friends" and path == "/api/friends/request":
		ok_text = L.t("mutual_request")
	if ok_text != "":
		UI.toast(ok_text, "ok")
		Sfx.play("pop")
	await refresh()
	if _search.text.strip_edges() != "":
		_do_search()
