extends Node

const MenuScene := preload("res://scenes/main_menu.tscn")

var _remote := {
	"id": 451,
	"username": "avatar_fixture",
	"display_name": "Мастер",
	"bio": "",
	"birthdate": "2000-04-15",
	"colors": Session.DEFAULT_COLORS.duplicate(),
	"face": ":D",
	"accessories": ["cap"],
	"clothes": [101],
	"owned": {"faces": [":D", ":)", ":3"], "accessories": ["cap", "crown", "wings"]},
	"wallet": {"pieces": 0, "orbs": 12},
}
var _calls: Array = []
var _fail_wardrobe_once := true
var _failed := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Api.BASE_URL = "http://127.0.0.1:9"
	Api.offline = true
	L.lang = "ru"
	Session.remove_meta("avatar_editor_draft")
	Session.set_user(_remote.duplicate(true))
	var menu = MenuScene.instantiate()
	add_child(menu)
	menu.open_page("avatar")
	await get_tree().process_frame
	await get_tree().process_frame
	var page: AvatarPage = menu._page
	page.request_override = _response
	_check(page._tabs.size() == 3 and page._active == "colors", "actual Avatar route opens Body without a redundant Moves tab")
	_check(page._save.is_visible_in_tree() and page._save.disabled, "sticky clean-state Save is visible")
	var target := page.find_child("BodyTargethead", true, false) as Button
	var swatch := page.find_child("Swatchff8fb1", true, false) as Button
	if not _check(target != null and swatch != null, "real target and AA swatch are present"):
		get_tree().quit(1)
		return
	target.pressed.emit()
	swatch.pressed.emit()
	_check(page._draft.look.colors.head == "#ff8fb1" and page._draft.look.colors.torso == _remote.colors.torso, "a swatch changes only the visible body target")
	_check(page._preview_status.text == "Черновик образа" and not page._save.disabled, "Russian draft state and Save become visible")

	page.show_section("hats")
	var replace := page.find_child("WearAccessorycrown", true, false) as Button
	_check(replace != null and replace.text == "Заменить", "same-slot accessory is an explicit replacement")
	if replace:
		replace.pressed.emit()
	_check(page._draft.look.accessories == ["crown"] and _remote.accessories == ["cap"], "replacement previews without writing the account")

	menu.open_page("home")
	await get_tree().process_frame
	Session.set_meta("avatar_section", "faces")
	Session.set_meta("avatar_item", ":)")
	menu.open_page("avatar")
	await get_tree().process_frame
	await get_tree().process_frame
	page = menu._page
	page.request_override = _response
	_check(page._active == "faces" and page._draft.look.colors.head == "#ff8fb1" and page._draft.look.accessories == ["crown"], "returning from another route restores the full per-account draft")
	_check(page._draft.look.face == ":D" and not Session.has_meta("avatar_section") and page._item_widget.has(":)"), "Shop handoff is one-shot and highlights without equipping")
	var face := page.find_child("FaceSmile", true, false) as Button
	if _check(face != null, "owned face has an actual button"):
		face.pressed.emit()
	_check(page._draft.look.face == ":)" and _remote.face == ":D", "face preview stays a draft")

	page.show_section("clothes")
	await get_tree().process_frame
	var wear := page.find_child("WearClothing102", true, false) as Button
	if _check(wear != null, "owned clothing is shown separately"):
		wear.pressed.emit()
	var down := page.find_child("LayerDown102", true, false) as Button
	if _check(down != null and not down.disabled, "a newly worn top layer can be lowered"):
		down.pressed.emit()
	_check(page._draft.look.clothes == [102, 101], "layer arrows change persisted bottom-to-top ordering")

	page.show_section("moves")
	var before_moves: Dictionary = page._draft.look.duplicate(true)
	var run := page.find_child("Previewrun", true, false) as Button
	if _check(run != null and run.text == "Бег", "animation try-on opens with a real labeled preset"):
		run.pressed.emit()
	_check(page._stage.avatar.current_state() == "run" and page._draft.look == before_moves, "animation try-on doesn't modify the outfit draft")
	page._motion_library.pressed.emit()
	for entry in page._animation_list.find_children("*", "Button", true, false):
		if entry.accessibility_name.contains("Испытание движения"):
			entry.pressed.emit()
			break
	_check(page._stage.avatar.current_state() == "anim://77" and page._draft.look == before_moves, "real authored animation previews without changing outfit")
	page._motion_stop.pressed.emit()
	_check(page._stage.avatar.current_state() == "idle", "explicit Stop returns to stand")

	var writes_before := _writes().size()
	await page._on_save()
	var writes := _writes()
	_check(writes.size() == writes_before + 2, "one PATCH and one PUT attempted for the mixed save")
	if writes.size() >= writes_before + 2:
		var patch: Dictionary = writes[writes_before].body
		_check(patch.get("colors", {}) == {"head": "#ff8fb1"} and not patch.has("display_name") and not patch.has("bio"), "PATCH sends only touched body parts and appearance fields")
	_check(page._draft.patch().is_empty() and page._draft.look.clothes != page._draft.saved.clothes, "failed wardrobe write retains only its unsaved changes")
	_check(_remote.colors.head == "#ff8fb1" and _remote.face == ":)" and _remote.accessories == ["crown"], "confirmed PATCH is reconciled to saved account state")
	await page._on_save()
	_check(_writes().size() == writes_before + 3 and _writes()[-1].method == "PUT" and _remote.clothes == [102, 101] and not page._draft.dirty(), "retry writes wardrobe only and clears the draft")

	page.show_section("colors")
	page._select_parts("head", ["head"])
	page._paint("#6c8cff")
	page._select_parts("arm_l", ["arm_l"])
	page._paint("#ffd166")
	_remote.colors.head = "#9d7bff"
	_remote.colors.leg_l = "#7ee0c3"
	var writes_at_conflict := _writes().size()
	await page._on_save()
	_check(_writes().size() == writes_at_conflict and page._conflict_panel.visible, "Save detects live overlapping edits before any write")
	_check(page._draft.look.colors.head == "#6c8cff" and page._draft.look.colors.leg_l == "#7ee0c3", "server refresh merges untouched parts without losing the overlapping draft")
	page._resolve_conflicts(false)
	_check(page._draft.look.colors.head == "#9d7bff" and page._draft.look.colors.arm_l == "#ffd166", "Use saved replaces only conflicted fields")
	await page._on_save()
	_check(_remote.colors.arm_l == "#ffd166" and not page._draft.dirty(), "remaining edit saves without touching the resolved conflict")

	for dimensions in [Vector2i(1024, 910), Vector2i(1920, 1080)]:
		get_window().size = dimensions
		await get_tree().process_frame
		await get_tree().process_frame
		var page_area := page.get_global_rect()
		_check(page_area.grow(1.0).encloses(page._save.get_global_rect()), "Save stays within resized Avatar workspace at " + str(dimensions))

	page._paint("#ff6b7a")
	menu.open_page("home")
	var another := _remote.duplicate(true)
	another.id = 452
	another.username = "other_fixture"
	Session.set_user(another)
	menu.open_page("avatar")
	await get_tree().process_frame
	page = menu._page
	_check(page._draft.look.colors == another.colors and not page._draft.dirty(), "a different account never inherits the session draft")
	menu.queue_free()
	await get_tree().process_frame
	if _failed == 0:
		print("Avatar workspace passed")
	get_tree().quit(1 if _failed else 0)


func _response(method: String, path: String, body: Variant) -> Dictionary:
	_calls.append({"method": method, "path": path, "body": body})
	if method == "GET" and path == "/api/me":
		var json_user := _remote.duplicate(true)
		json_user.id = float(_remote.id)
		return {"ok": true, "data": {"user": json_user}}
	if method == "GET" and path == "/api/me/clothing":
		return {"ok": true, "data": {"items": [{"id": 101, "name": "Полосатая футболка"}, {"id": 102, "name": "Длинная куртка создателя"}], "worn": _remote.clothes.duplicate()}}
	if method == "GET" and path == "/api/animations":
		return {"ok": true, "data": {"animations": [{"ref": "anim://77", "name": "Испытание движения", "length": 1.0}]}}
	if method == "GET" and path == "/api/animations/77":
		return {"ok": true, "data": {"animation": {"data": {"length": 1.0, "loop": true, "keys": {"Head": [[0.0, 0.0, 0.0, 0.0], [1.0, 0.0, 15.0, 0.0]]}}}}}
	if method == "PATCH" and path == "/api/me":
		for key in body:
			if key == "colors":
				_remote.colors.merge(body.colors, true)
			else:
				_remote[key] = body[key]
		return {"ok": true, "data": {"user": _remote.duplicate(true)}}
	if method == "PUT" and path == "/api/me/clothing":
		if _fail_wardrobe_once:
			_fail_wardrobe_once = false
			return {"ok": false, "data": {}, "message": "Synthetic wardrobe failure"}
		_remote.clothes = body.worn.duplicate()
		return {"ok": true, "data": {"worn": _remote.clothes.duplicate()}}
	_check(false, "unexpected fixture request: " + method + " " + path)
	return {"ok": false, "data": {}, "message": "Unexpected fixture request"}


func _writes() -> Array:
	return _calls.filter(func(call_): return call_.method in ["PATCH", "PUT"])


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failed += 1
		push_error(message)
	return condition
