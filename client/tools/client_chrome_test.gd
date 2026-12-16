extends Node

const MENU := preload("res://scenes/main_menu.tscn")
const CHROME := preload("res://scripts/ui/client_chrome.gd")

var _menu: Control
var _screen: SubViewport
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if "--isolated-client-chrome" not in OS.get_cmdline_user_args() or not Api.BASE_URL.begins_with("http://127.0.0.1:") or OS.get_environment("XDG_DATA_HOME").is_empty():
		printerr("Use the disposable menu fixture, loopback and an isolated XDG profile.")
		get_tree().quit(2)
		return
	var before := await Api.request("GET", "/api/me")
	if not before.ok or before.data.user.get("username") != "preview_melly":
		printerr("The expected synthetic preview account is missing.")
		get_tree().quit(2)
		return
	L.set_lang("ru")
	Session.set_user(before.data.user)
	_screen = SubViewport.new()
	_screen.size = Vector2i(1024, 910)
	add_child(_screen)
	_menu = MENU.instantiate()
	_screen.add_child(_menu)
	await _frames(3)

	_expect(_menu.theme == CHROME.theme() and UI.theme != CHROME.theme(), "the native menu theme is scoped")
	await _communities()
	await _friends_and_messages()
	await _keep_pending_launch()
	_expect(await _wait(func(): return Api.get_child_count() == 0), "loopback requests drain before shutdown")
	_screen.remove_child(_menu)
	_menu.queue_free()
	await _frames(8)
	print("Native r3 client chrome: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _communities() -> void:
	await _nav("communities")
	var page := _menu._page as CommunitiesPage
	_expect(page != null, "focus and Enter open Communities")
	if page == null:
		return
	var field := page.find_child("CommunitySearch", true, false) as LineEdit
	var create := page.find_child("CreateCommunity", true, false) as Button
	_expect(field != null and create != null and field.size.x > 260.0 and create.size.y <= 42.0, "search and creation fit the square viewport")
	if not field or not create:
		return
	field.grab_focus()
	for q in ["missing", "Court", "Signal"]:
		field.text = q
		field.text_changed.emit(q)
		await _key(KEY_ENTER)
	_expect(await _wait(func(): return _has_focusable_caption(page._list, "Signal Forge")), "latest search returns the real seeded community")
	_expect(field.has_focus() and not _has_focusable_caption(page._list, "Courtyard Builders"), "the previous query cannot replace the current results")
	var balances := await Api.request("GET", "/api/me")
	create.grab_focus()
	await _key(KEY_ENTER)
	var name_field := _accessible(page, L.t("cm_name")) as LineEdit
	var purchase := _button(page, L.t("eco_orbs") + " · 100")
	_expect(name_field != null and purchase != null and purchase.disabled, "create dialog shows an explicit cost and no empty submission")
	if name_field and purchase:
		name_field.text = "Switchback Guild"
		name_field.text_changed.emit(name_field.text)
		purchase.grab_focus()
		await _key(KEY_ENTER)
		_expect(await _wait(func(): return str(page._c.get("name", "")) == "Switchback Guild"), "actual native creation opens the new community")
		var after := await Api.request("GET", "/api/me")
		_expect(int(balances.data.user.wallet.orbs) - int(after.data.user.wallet.orbs) == 100, "only the synthetic wallet was debited once")


func _friends_and_messages() -> void:
	await _nav("friends")
	var friends := _menu._page as FriendsPage
	_expect(friends != null, "Friends opens from the native rail")
	if friends == null:
		return
	_expect(await _wait(func(): return _has_focusable_caption(friends, "Signal Forge")), "real synthetic friend is listed")
	var friend := _accessible(friends, "Signal Forge") as Control
	if friend:
		friend.grab_focus()
		await _key(KEY_ENTER)
		var profile := _find_profile()
		_expect(profile != null, "profile sheet opens on a keyboard action")
		if profile:
			_expect(await _wait(func(): return profile._caption.text == "Signal Forge"), "keyboard opens the actual profile")
			_screen.size = Vector2i(620, 550)
			await _frames(5)
			_expect(Rect2(Vector2.ZERO, Vector2(_screen.size)).encloses(profile._card.get_global_rect()), "profile remains inside a small viewport")
			await _key(KEY_ESCAPE)
			_expect(_find_profile() == null, "Escape closes the profile")
			_screen.size = Vector2i(1920, 1080)
	var roster := await Api.request("GET", "/api/friends")
	if roster.ok and not roster.data.friends.is_empty():
		var fixture: Dictionary = roster.data.friends[0]
		_menu.open_messages(fixture)
		var inbox := _menu._page as MessagesPage
		if inbox:
			_expect(await _wait(func(): return is_instance_valid(inbox._input)), "existing friend opens the real message composer")
			if is_instance_valid(inbox._input):
				inbox._input.text = "Local client smoke check"
				inbox._input.grab_focus()
				await _key(KEY_ENTER)
				_expect(await _wait(func(): return _has_label(inbox, "Local client smoke check")), "native send appears in the conversation")
				var persisted := await Api.request("GET", "/api/dm/%d" % int(fixture.id))
				_expect(persisted.ok and persisted.data.messages.any(func(m): return m.body == "Local client smoke check"), "synthetic message is persisted by the local server")


func _keep_pending_launch() -> void:
	await _nav("avatar")
	var avatar := _menu._page as AvatarPage
	if not avatar:
		_expect(false, "Avatar opens through the menu")
		return
	avatar._saving = true
	await _nav("shop")
	_expect(_menu._page == avatar, "navigation can't free an Avatar while Save is in flight")
	_menu._stage_launch({"server": "auto", "game": "playground"})
	await _frames(2)
	_expect(_menu._pending_launch.get("game") == "playground", "consume-on-read launch remains pending through a Save")
	_menu._launch_retry.stop()
	_menu._pending_launch.clear()
	avatar._saving = false
	await _nav("shop")
	_expect(_menu._page is ShopPage, "the native rail works once saving is finished")


func _nav(id: String) -> void:
	var nav: Button = _menu.find_child("Nav_" + id, true, false)
	if not nav:
		_expect(false, "native control " + id + " is present")
		return
	nav.grab_focus()
	await _key(KEY_ENTER)
	await _frames(3)


func _find_profile() -> ProfilePopup:
	for ch in _menu.get_children():
		if ch is ProfilePopup and not ch.is_queued_for_deletion():
			return ch
	return null


func _accessible(root: Node, caption: String) -> Control:
	for node in root.find_children("*", "Control", true, false):
		if (node as Control).accessibility_name == caption and (node as Control).is_visible_in_tree():
			return node
	return null


func _has_focusable_caption(root: Node, caption: String) -> bool:
	var control := _accessible(root, caption)
	return control != null and control.focus_mode == Control.FOCUS_ALL


func _has_label(root: Node, message: String) -> bool:
	for label in root.find_children("*", "Label", true, false):
		if label.text == message:
			return true
	return false


func _button(root: Node, message: String) -> Button:
	for button in root.find_children("*", "Button", true, false):
		if button.text == message and button.is_visible_in_tree():
			return button
	return null


func _wait(condition: Callable) -> bool:
	for i in 120:
		if condition.call():
			return true
		await get_tree().create_timer(0.025).timeout
	return false


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		_screen.push_input(event, true)
		await get_tree().process_frame
	await _frames(2)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _expect(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAILED: ", label)
