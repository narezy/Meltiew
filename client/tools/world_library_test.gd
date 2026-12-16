extends Node

const MAIN_MENU := preload("res://scenes/main_menu.tscn")

var _server := TCPServer.new()
var _peers: Array[Dictionary] = []
var _failed := false
var _saved := false
var _slow_requested := false
var _slow_sent := false
var _delay_next_detail := false
var _detail_captured := false
var _detail_sent := false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if _server.listen(0, "127.0.0.1") != OK:
		_check(false, "loopback fixture could not start")
		get_tree().quit(1)
		return
	Api.BASE_URL = "http://127.0.0.1:%d" % _server.get_local_port()
	Session.user = {"id": 20, "display_name": "Library tester", "username": "tester", "birthdate": "2000-02-02"}
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().size = Vector2i(520, 700)
	var menu := MAIN_MENU.instantiate()
	add_child(menu)
	var home: HomePage = menu._page
	await _until(func(): return _ids(home) == ["forest", "pond"])
	_check(_ids(home) == ["forest", "pond"], "Explore renders server places")
	await _until(func(): return home._resume.visible)
	_check(home._resume.visible and home._resume.text.contains("Moss Trail"), "recent place has a named replay action")
	_check(menu._compact and home._places_box.columns == 1, "narrow shell and grid adapt")
	_check(home._places_box.get_combined_minimum_size().x < home.size.x, "phone-width cards do not force horizontal overflow")

	var sort := home.find_children("*", "OptionButton", true, false).front() as OptionButton
	sort.select(2)
	sort.item_selected.emit(2)
	_check(_ids(home) == ["pond", "forest"], "name sort orders by localized labels")
	_query(home, "slow")
	await _until(func(): return _slow_requested)
	_check(_slow_requested, "old search is in flight")
	_query(home, "moss")
	await _until(func(): return _ids(home) == ["forest"])
	_check(_ids(home) == ["forest"], "new query wins while the old request is still in flight")
	await _until(func(): return _slow_sent)
	await get_tree().create_timer(0.15).timeout
	_check(_ids(home) == ["forest"] and home._people_count == 0, "late place and player results cannot overwrite current search")
	_query(home, "")

	home._tabs[true].pressed.emit()
	await _until(func(): return home._loaded)
	_check(home._saved_only and _ids(home).is_empty() and not home._recent_section.visible, "Saved is separate and shows an empty state")
	home._tabs[false].pressed.emit()
	await _until(func(): return _ids(home) == ["pond", "forest"])
	var card := home._places_box.get_child(1) as Control
	card.grab_focus()
	_check(get_viewport().gui_get_focus_owner() == card, "place card is keyboard-focusable")
	var press := InputEventKey.new()
	press.keycode = KEY_ENTER
	press.pressed = true
	card.gui_input.emit(press)
	var detail: PlacePage = menu._page
	await _until(func(): return detail._save_button != null)
	_check(detail.place_id == "forest" and detail._hero.vertical, "keyboard opens the right responsive place")
	_check(detail._save_button.text.contains(L.t("place_save_action")), "place initially offers Save")
	get_window().size = Vector2i(1400, 900)
	await _until(func(): return not detail._hero.vertical)
	_check(not detail._hero.vertical and not menu._compact, "desktop places put art beside the actions")

	_delay_next_detail = true
	detail.refresh()
	await _until(func(): return _detail_captured)
	_check(_detail_captured, "poll captured the pre-save detail")
	detail._save_button.pressed.emit()
	await _until(func(): return not detail._save_busy and bool(detail._place.get("saved", false)))
	_check(_saved and bool(detail._place.get("saved", false)), "Save confirms the server mutation")
	await _until(func(): return _detail_sent)
	await get_tree().create_timer(0.15).timeout
	_check(bool(detail._place.get("saved", false)), "older detail poll cannot undo a confirmed save")

	menu.go_back()
	home = menu._page
	home._tabs[true].pressed.emit()
	await _until(func(): return _ids(home) == ["forest"])
	_check(_ids(home) == ["forest"] and home._sort == 2, "Saved includes the place and preserves sort through navigation")
	_query(home, "not a match")
	await _until(func(): return home._loaded)
	_check(_ids(home).is_empty(), "Saved supports local text filtering")
	_query(home, "")
	await _until(func(): return _ids(home) == ["forest"])
	menu.open_place("forest")
	detail = menu._page
	await _until(func(): return detail._save_button != null)
	_check(detail._save_button.text.contains(L.t("place_unsave_action")), "saved place offers removal")
	detail._save_button.pressed.emit()
	await _until(func(): return not detail._save_busy and not bool(detail._place.get("saved", false)))
	_check(not _saved and not bool(detail._place.get("saved", false)), "Remove confirms the server mutation")
	menu.go_back()
	home = menu._page
	await _until(func(): return home._loaded)
	_check(home._saved_only and _ids(home).is_empty(), "Back restores the Saved filter without the removed place")

	menu.queue_free()
	await get_tree().create_timer(0.12).timeout
	_server.stop()
	if not _failed:
		print("World library passed")
	get_tree().quit(1 if _failed else 0)

func _query(home: HomePage, query: String) -> void:
	home._search.text = query
	home._search.text_changed.emit(query)


func _ids(home: HomePage) -> Array:
	return home._places_box.get_children().map(func(card): return card.get_meta("place_id", ""))


func _until(test: Callable) -> void:
	var until := Time.get_ticks_msec() + 1800
	while not test.call() and Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)


func _process(_delta: float) -> void:
	if not _server.is_listening():
		return
	while _server.is_connection_available():
		_peers.append({"peer": _server.take_connection(), "header": ""})
	for i in range(_peers.size() - 1, -1, -1):
		var pending := _peers[i]
		var peer: StreamPeerTCP = pending.peer
		peer.poll()
		var available := peer.get_available_bytes()
		if available > 0:
			pending.header += peer.get_utf8_string(available)
		if "\r\n\r\n" in pending.header:
			_peers.remove_at(i)
			var line: PackedStringArray = str(pending.header).get_slice("\r\n", 0).split(" ")
			_reply(peer, line[0], line[1])
		elif peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_peers.remove_at(i)


func _place(id: String) -> Dictionary:
	return {
		"id": id, "kind": "studio", "name": "Moss Trail" if id == "forest" else "Abalone Pond",
		"description": "A test place.", "playing": 7 if id == "forest" else 1, "visits": 12,
		"likes": 9, "dislikes": 1, "my_vote": 0, "created_at": 1700000000000,
		"author": {"id": 0, "display_name": "Demo Builder", "username": "demo"},
		"saved": id == "forest" and _saved,
	}


func _reply(peer: StreamPeerTCP, method: String, path: String) -> void:
	var payload := {}
	match path:
		"/api/places":
			payload = {"places": [_place("forest"), _place("pond")]}
		"/api/places?q=slow":
			_slow_requested = true
			await get_tree().create_timer(0.85).timeout
			_slow_sent = true
			payload = {"places": [_place("pond")]}
		"/api/places?q=moss":
			payload = {"places": [_place("forest")]}
		"/api/users/search?q=slow":
			await get_tree().create_timer(0.8).timeout
			payload = {"users": [{"id": 0, "display_name": "Old result", "username": "old", "online": false}]}
		"/api/friends":
			payload = {"friends": [{"id": 0, "display_name": "Test Friend", "username": "friend", "online": true}], "incoming": []}
		"/api/me/recent":
			payload = {"places": [_place("forest")]}
		"/api/me/saved":
			payload = {"places": [_place("forest")] if _saved else []}
		"/api/notifications":
			payload = {"friend_requests": 0, "dm_unread": 0, "dm_requests": 0}
		"/api/places/forest":
			payload = {"place": _place("forest"), "servers": []}
			if _delay_next_detail:
				_delay_next_detail = false
				_detail_captured = true
				await get_tree().create_timer(0.55).timeout
				_detail_sent = true
		"/api/places/forest/saved":
			_saved = method == "PUT"
			payload = {"saved": _saved}
		"/api/places/forest/comments":
			payload = {"comments": [], "enabled": true, "can_post": true}
		"/api/places/forest/badges":
			payload = {"badges": []}
		"/api/places/forest/passes":
			payload = {"passes": []}
	var body := JSON.stringify(payload).to_utf8_buffer()
	var response := ("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % body.size()).to_utf8_buffer()
	response.append_array(body)
	peer.put_data(response)
	peer.disconnect_from_host()
