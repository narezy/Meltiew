extends Node

const MenuScene := preload("res://scenes/main_menu.tscn")

var _failed := 0
var _owned := false
var _reads := 0
var _writes := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Api.BASE_URL = "http://127.0.0.1:9"
	Api.offline = true
	L.lang = "ru"
	Session.remove_meta("avatar_editor_draft")
	Session.remove_meta("avatar_section")
	Session.set_user({
		"id": 8421, "username": "motion_fixture", "display_name": "Примерка",
		"birthdate": "2000-04-15", "colors": Session.DEFAULT_COLORS.duplicate(),
		"face": ":D", "accessories": [], "clothes": [],
	})
	var menu = MenuScene.instantiate()
	add_child(menu)
	menu.open_page("avatar")
	await get_tree().process_frame
	await get_tree().process_frame
	var page: AvatarPage = menu._page
	page.request_override = _response
	var original_view := page._view.get_child(0)
	var draft: Dictionary = page._draft.look.duplicate(true)
	_check(not page._tabs.has("moves") and page._active == "colors", "no separate Moves editor page")
	_check(page._motion_toggle.text.contains("Примерка анимаций") and not page._motion_drawer.visible, "named preview action is collapsed by default")
	_check(page._stage.avatar.current_state() == "idle" and _reads == 0, "previews start standing and load no animation list by default")

	_toggle(page._motion_toggle, true)
	_check(page._motion_drawer.visible and page._view.get_child(0) == original_view, "opening try-on doesn't rebuild the approved editor")
	var names := {"idle": "Стойка", "walk": "Ходьба", "run": "Бег", "sit": "Сидя"}
	for state in names:
		var b: Button = page._motion_buttons[state]
		_check(b.text == names[state] and b.focus_mode == Control.FOCUS_ALL, "visible, keyboard-focusable " + str(state))
	page._motion_buttons.run.pressed.emit()
	_check(page._stage.avatar.current_state() == "run" and page._motion_buttons.run.button_pressed, "run is played and visibly selected")
	_check(page._preview_status.text == "Сейчас: Бег" and not page._motion_stop.disabled, "preview identifies the running animation and enables Stop")
	page._motion_stop.pressed.emit()
	_check(page._stage.avatar.current_state() == "idle" and page._motion_buttons.idle.button_pressed and page._motion_stop.disabled, "Stop visibly restores standing")
	_check(page._draft.look == draft and page._save.disabled, "try-on never changes editable look or save state")

	page._motion_library.pressed.emit()
	await get_tree().process_frame
	_check(page._animation_layer != null and _reads == 1, "My animations loads only when requested")
	var empty := false
	for label in page._animation_list.find_children("*", "Label", true, false):
		empty = empty or str(label.text).contains("Своих анимаций пока нет")
	_check(empty and page._active == "colors", "empty library has a useful Studio explanation while preserving the editing tab")

	_owned = true
	await page._load_animations(true)
	var owned := _animation_button(page, "Проверка позы")
	if _check(owned != null and owned.text == "Проверка позы", "authored animation has its visible title"):
		owned.pressed.emit()
	await get_tree().process_frame
	_check(page._animation_layer == null and page._stage.avatar.current_state() == "anim://77", "selecting an authored clip plays it on the avatar")
	_check(page._draft.look == draft, "authored preview does not edit the draft")
	var rig: Skeleton3D = page._stage.avatar._skeleton
	var arm := rig.find_bone("ArmL")
	page._stage.avatar.anim_player.advance(0.35)
	var rest := rig.get_bone_rest(arm).origin
	_check(not rig.get_bone_pose_position(arm).is_equal_approx(rest), "authored preview applies its translated pose")
	page._motion_stop.pressed.emit()
	await get_tree().process_frame
	_check(rig.get_bone_pose_position(arm).is_equal_approx(rest), "Stop resets authored translation tracks before restoring idle")

	page._motion_library.pressed.emit()
	await get_tree().process_frame
	var slow := _animation_button(page, "Медленная загрузка")
	if _check(slow != null, "second authored clip available"):
		slow.pressed.emit()
		_toggle(page._motion_toggle, false)
		for _frame in 6:
			await get_tree().process_frame
		_check(not page._motion_drawer.visible and page._stage.avatar.current_state() == "idle", "closing try-on cancels a late animation load")
	page.show_section("profile")
	page.show_section("moves")
	_check(page._active == "profile" and page._motion_drawer.visible, "old moves deep link opens try-on without changing the Profile editor")
	_check(page._draft.look == draft and _writes == 0, "all previews and deep links are read-only")

	menu.queue_free()
	await get_tree().process_frame
	if _failed == 0:
		print("Avatar animation try-on passed")
	get_tree().quit(1 if _failed else 0)


func _toggle(button: Button, open: bool) -> void:
	button.set_pressed_no_signal(open)
	button.pressed.emit()


func _animation_button(page: AvatarPage, label: String) -> Button:
	for child in page._animation_list.find_children("*", "Button", true, false):
		if child.text == label:
			return child as Button
	return null


func _response(method: String, path: String, _body: Variant) -> Dictionary:
	if method != "GET":
		_writes += 1
		return {"ok": false, "data": {}}
	if path == "/api/animations":
		_reads += 1
		var items: Array = []
		if _owned:
			items = [
				{"ref": "anim://77", "name": "Проверка позы", "length": 1.0},
				{"ref": "anim://78", "name": "Медленная загрузка", "length": 1.0},
			]
		return {"ok": true, "data": {"animations": items}}
	if path in ["/api/animations/77", "/api/animations/78"]:
		if path.ends_with("78"):
			for _frame in 4:
				await get_tree().process_frame
		return {"ok": true, "data": {"animation": {"data": {"length": 1.0, "loop": true, "keys": {"Head": [[0.0, 0.0, 0.0, 0.0], [1.0, 0.0, 15.0, 0.0]]}, "moves": {"ArmL": [[0.0, 0.3, 0.0, 0.0], [1.0, 0.3, 0.0, 0.0]]}}}}}
	return {"ok": false, "data": {}}


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failed += 1
		push_error(message)
	return condition
