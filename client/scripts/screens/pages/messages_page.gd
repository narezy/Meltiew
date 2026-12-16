class_name MessagesPage
extends HBoxContainer
## Direct messages outside the game: conversation list (chats / requests) and a chat pane.

const Chrome := preload("res://scripts/ui/client_chrome.gd")

## Set before adding to open a conversation with this user right away.
var open_user: Dictionary = {}

var _tab := "chats"
var _tabs := {}
var _list: VBoxContainer
var _pane: VBoxContainer
var _conversations: Array = []
var _current: Dictionary = {}
var _messages_box: VBoxContainer
var _scroll: ScrollContainer
var _last_id := 0
var _input: LineEdit
var _poll: Timer
var _thread_loading := false
var _thread_revision := 0
var _list_loading := false
var _list_needs_refresh := false
var _sending := {}


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)

	var left := UI.vbox(9)
	left.custom_minimum_size.x = 240
	add_child(left)
	var menu: Node = get_meta("menu") if has_meta("menu") else null
	if menu and menu.has_method("section_switch"):
		left.add_child(menu.section_switch("messages"))
	else:
		left.add_child(UI.label(L.t("messages"), 34, UI.TEXT, "black"))
	var tabs := UI.hbox(8)
	for t in [["chats", L.t("chats")], ["requests", L.t("dm_requests")]]:
		var b := Chrome.button(t[1], "tab")
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(func():
			_tab = t[0]
			_render_list())
		tabs.add_child(b)
		_tabs[t[0]] = b
	left.add_child(tabs)
	var ls := ScrollContainer.new()
	ls.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ls.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = UI.vbox(8)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ls.add_child(_list)
	left.add_child(ls)

	var right := Chrome.card(12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(right)
	_pane = UI.vbox(12)
	right.add_child(_pane)
	_empty_pane()
	for i in 3:
		_list.add_child(Loading.row_skeleton(46))

	_poll = Timer.new()
	_poll.wait_time = 3.0
	_poll.autostart = true
	_poll.timeout.connect(_tick)
	add_child(_poll)
	await _load_list()
	if not open_user.is_empty():
		_open(open_user)


func _menu() -> Node:
	return get_meta("menu")


func refresh() -> void:
	_load_list()


func _tick() -> void:
	_load_list(false)
	if not _current.is_empty():
		_load_messages(false)


var _list_loaded := false


func _load_list(schedule_if_busy := true) -> void:
	if _list_loading:
		_list_needs_refresh = _list_needs_refresh or schedule_if_busy
		return
	_list_loading = true
	var r := await Api.request("GET", "/api/dm")
	_list_loading = false
	if not is_inside_tree():
		return
	if _list_needs_refresh:
		_list_needs_refresh = false
		_load_list.call_deferred(false)
	if not r.ok:
		if not _list_loaded:
			for c in _list.get_children():
				c.queue_free()
			_list.add_child(Loading.error_block(r.message, _load_list))
		return
	if _list_loaded and _conversations == r.data.conversations:
		return
	_list_loaded = true
	_conversations = r.data.conversations
	var reqs := _conversations.filter(func(c): return c.state == "incoming").size()
	_tabs.requests.text = L.t("dm_requests") + (" (%d)" % reqs if reqs > 0 else "")
	_render_list()


func _render_list() -> void:
	for k in _tabs:
		_tabs[k].button_pressed = k == _tab
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var items := _conversations.filter(func(c): return (c.state == "incoming") == (_tab == "requests"))
	if items.is_empty():
		var l := UI.label(L.t("no_requests_dm") if _tab == "requests" else L.t("no_chats"), 16, UI.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(l)
		return
	for conv in items:
		var u: Dictionary = conv.user
		var on: bool = not _current.is_empty() and int(_current.get("id", -1)) == int(u.id)
		var c := Chrome.card(8, Chrome.SELECTED if on else Chrome.PANEL)
		var row := UI.hbox(7)
		c.add_child(row)
		row.add_child(UI.avatar_badge(u, 36))
		var col := UI.vbox(2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(_name(u, 16))
		var last: Dictionary = conv.last
		var prev := UI.label((L.t("you_prefix") if last.from_me else "") + str(last.body), 14, UI.MUTED)
		prev.clip_text = true
		prev.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(prev)
		row.add_child(col)
		if int(conv.unread) > 0:
			var badge := Chrome.label(str(int(conv.unread)), 13, Chrome.TEXT, "bold")
			var sb := Chrome.box(Chrome.RAISED, 5, 6, 0)
			badge.add_theme_stylebox_override("normal", sb)
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(badge)
		Chrome.tap(c, func(): _open(u), str(u.display_name))
		_list.add_child(c)


func _name(u: Dictionary, px: int) -> Control:
	var row := UI.name_row(u, px, Chrome.TEXT)
	var label_ := UI.nickname_label(row)
	label_.clip_text = true
	label_.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label_.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row


func _clear_pane() -> void:
	_input = null
	_scroll = null
	_messages_box = null
	for c in _pane.get_children():
		_pane.remove_child(c)
		c.queue_free()


func _empty_pane() -> void:
	_clear_pane()
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var v := UI.vbox(10)
	var icon := Icon.make("chat", 32, Chrome.MUTED)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(icon)
	var l := Chrome.prose(L.t("pick_chat"))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	center.add_child(v)
	_pane.add_child(center)


func _open(u: Dictionary) -> void:
	_thread_revision += 1
	_thread_loading = false
	_current = u
	_last_id = 0
	_render_list()
	_clear_pane()
	_pane.add_child(Loading.block("", 26))
	await _load_messages(true)


func _load_messages(full: bool) -> void:
	if _thread_loading or _current.is_empty() or (not full and not is_instance_valid(_messages_box)):
		return
	_thread_loading = true
	var revision := _thread_revision
	var uid := int(_current.get("id", 0))
	var r := await Api.request("GET", "/api/dm/%d?after=%d" % [uid, 0 if full else _last_id])
	if not is_inside_tree() or revision != _thread_revision or int(_current.get("id", -1)) != uid:
		return
	_thread_loading = false
	if not r.ok:
		if full:
			_clear_pane()
			_pane.add_child(_note(r.message))
			var retry := Chrome.button(L.t("retry"))
			retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			retry.pressed.connect(func(): _open(_current))
			_pane.add_child(retry)
		return
	if full:
		_build_pane(r.data)
	for m in r.data.messages:
		if int(m.id) > _last_id:
			_add_bubble(m)
			_last_id = int(m.id)
	if full or r.data.messages.size() > 0:
		await get_tree().process_frame
		if revision == _thread_revision and is_instance_valid(_scroll) and _scroll.is_inside_tree():
			_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func _build_pane(data: Dictionary) -> void:
	_clear_pane()
	var u: Dictionary = data.user
	var head := UI.hbox(12)
	head.add_child(UI.avatar_badge(u, 48))
	var col := UI.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_name(u, 18))
	var st := FriendsPage.status_text(u)
	col.add_child(UI.label(st[0], 14, st[1]))
	head.add_child(col)
	var prof := Chrome.button(L.t("profile"))
	prof.add_theme_font_size_override("font_size", 16)
	prof.pressed.connect(func(): _menu().show_profile(str(u.username)))
	head.add_child(prof)
	_pane.add_child(head)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_messages_box = UI.vbox(8)
	_messages_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_messages_box)
	_pane.add_child(_scroll)

	var state := str(data.state)
	if not data.get("can_message", true):
		_pane.add_child(_note(L.t("dm_unavailable_note")))
	elif state == "incoming":
		var box := UI.vbox(8)
		box.add_child(_note(L.t("dm_request_from", [u.display_name])))
		var row := UI.hbox(10)
		var no := Chrome.button(L.t("decline"))
		no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		no.pressed.connect(func():
			var r := await Api.request("POST", "/api/dm/%d/decline" % int(u.id))
			if not is_inside_tree():
				return
			if not r.ok:
				UI.toast(r.message, "error")
				return
			if _current.get("id") == u.id:
				_thread_revision += 1
				_thread_loading = false
				_current = {}
				_empty_pane()
			_load_list())
		var yes := Chrome.button(L.t("accept"), "primary")
		yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		yes.pressed.connect(func():
			var r := await Api.request("POST", "/api/dm/%d/accept" % int(u.id))
			if not is_inside_tree():
				return
			if not r.ok:
				UI.toast(r.message, "error")
				return
			Sfx.play("pop")
			if _current.get("id") == u.id:
				_open(u)
			_load_list())
		row.add_child(no)
		row.add_child(yes)
		box.add_child(row)
		_pane.add_child(box)
	elif state == "outgoing":
		_pane.add_child(_note(L.t("dm_waiting", [u.display_name])))
	else:
		if state == "none":
			_pane.add_child(_note(L.t("dm_first_message")))
		var row := UI.hbox(10)
		_input = Chrome.field(L.t("type_message"))
		_input.max_length = 500
		_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_input.text_submitted.connect(func(_t): _send())
		row.add_child(_input)
		var send := Chrome.icon_button("send", L.t("send"), "primary")
		send.pressed.connect(_send)
		row.add_child(send)
		_pane.add_child(row)


func _note(text: String) -> Control:
	var l := Chrome.prose(text)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _add_bubble(m: Dictionary) -> void:
	var row := UI.hbox(0)
	var bubble := PanelContainer.new()
	bubble.mouse_filter = Control.MOUSE_FILTER_PASS
	var sb := Chrome.box(Chrome.SELECTED if m.from_me else Chrome.RAIL, 6, 9, 6)
	bubble.add_theme_stylebox_override("panel", sb)
	var l := Chrome.prose(str(m.body), 15, Chrome.TEXT)
	l.custom_minimum_size.x = minf(clampf(_messages_box.size.x * 0.62, 120.0, 360.0), 24.0 + str(m.body).length() * 8.0)
	bubble.add_child(l)
	if m.from_me:
		row.add_child(UI.spacer())
	row.add_child(bubble)
	_messages_box.add_child(row)


func _send() -> void:
	if not is_instance_valid(_input):
		return
	var text := _input.text.strip_edges()
	var uid := int(_current.get("id", 0))
	if text.is_empty() or uid == 0 or _sending.has(uid):
		return
	var composer := _input
	var revision := _thread_revision
	_sending[uid] = true
	composer.clear()
	var r := await Api.request("POST", "/api/dm/%d" % uid, {"text": text})
	_sending.erase(uid)
	if not is_inside_tree():
		return
	var same_thread := revision == _thread_revision and is_instance_valid(composer) and composer == _input
	if not r.ok:
		if same_thread and composer.text.is_empty():
			composer.text = text
			composer.caret_column = text.length()
		UI.toast(r.message, "error")
		return
	if same_thread:
		Sfx.play("pop", 1.3)
		if str(r.data.state) != "open":
			_open(_current)
		else:
			_load_messages(false)
	_load_list()
