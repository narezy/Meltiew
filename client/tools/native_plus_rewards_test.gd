extends Node

const Plus := preload("res://scripts/ui/meltiew_plus.gd")

var _server := TCPServer.new()
var _peers: Array[Dictionary] = []
var _failed := 0
var _can_checkout := false
var _payment := "created"
var _member := false
var _started := 0
var _handed_to_browser: Array[String] = []
var _credited := 2
var _wallet := 480
var _me_hits := 0
var _claims := {"mine": false, "club": false}
var _unexpected_packs := 0
var _late_seen := false
var _late_response := {}


func _ready() -> void:
	_run.call_deferred()


func _check(test: bool, why: String) -> bool:
	if not test:
		_failed += 1
		printerr("plus/rewards: " + why)
	return test


func _when(test: Callable, why: String) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if test.call():
			return true
		await get_tree().process_frame
	return _check(false, why)


func _finish() -> void:
	_server.stop()
	print("plus/rewards: %d failures" % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


func _node(root: Node, wanted: String) -> Node:
	return root.find_child(wanted, true, false) if is_instance_valid(root) else null


func _press(node: Node) -> void:
	if _check(node is BaseButton and not node.disabled, "missing or disabled control: " + str(node)):
		node.pressed.emit()


func _confirm_button(panel: Node, choice: String) -> Button:
	for layer in panel.get_children():
		if layer is CanvasLayer:
			for button: Button in layer.find_children("*", "Button", true, false):
				if button.text == L.t(choice):
					return button
	return null


func _close(layer: Node) -> void:
	if is_instance_valid(layer):
		layer.queue_free()
	await get_tree().process_frame


func _run() -> void:
	if not _check(_server.listen(0, "127.0.0.1") == OK, "requires a synthetic loopback listener"):
		_finish()
		return
	Api.BASE_URL = "http://127.0.0.1:%d" % _server.get_local_port()
	L.lang = "ru"
	Session.token = "local-plus-test"
	Sfx._streams.clear()
	var me := await Api.request("GET", "/api/me")
	if not _check(me.ok, "fixture should sign in on loopback"):
		_finish()
		return
	Session.set_user(me.data.user)
	Economy.record_daily_pieces(me.data)
	var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	_press(_node(menu, "Nav_shop"))
	_press(_node(menu, "ShopPieces"))
	if not await _when(func(): return _node(menu, "PlusQuota") != null, "Shop Pieces must load the live membership pane"):
		_finish()
		return
	_check(_node(menu, "PlusMonth").disabled and _node(menu, "PlusYear").disabled, "unconfigured checkout must not be actionable")
	_check(_node(menu, "PlusQuota").text == L.t("plus_daily_quota", [2, 2]), "free account shows 2 credited and standard quota")
	_check(_node(menu, "PlusMonth").tooltip_text.contains("100 ₽") and _node(menu, "PlusYear").tooltip_text.contains("700 ₽"),
		"both prepaid RUB prices remain visible with checkout disabled")
	_check(_node(menu, "MeltiewPlusBadge") == null, "free user's rail does not advertise an active subscription")
	await _close(_node(menu, "MeltiewPlus"))

	_can_checkout = true
	_press(_node(menu, "ShopPieces"))
	if not await _when(func(): return _node(menu, "PlusMonth") != null and not _node(menu, "PlusMonth").disabled,
		"configured checkout becomes available"):
		_finish()
		return
	var panel := _node(menu, "MeltiewPlusPanel")
	panel.open_checkout_override = func(url: String):
		_handed_to_browser.append(url)
		return OK
	var month := _node(panel, "PlusMonth") as Button
	month.grab_focus()
	_press(month)
	await _when(func(): return _confirm_button(panel, "cancel") != null, "checkout requires confirmation")
	_press(_confirm_button(panel, "cancel"))
	await _when(func(): return not panel._busy and month.has_focus(), "cancel returns keyboard focus to the selected plan")
	_check(_started == 0 and _handed_to_browser.is_empty(), "nothing is submitted or opened on cancellation")
	var year := _node(panel, "PlusYear") as Button
	year.grab_focus()
	_press(year)
	await _when(func(): return _confirm_button(panel, "plus_continue") != null, "annual checkout confirmation is available")
	_press(_confirm_button(panel, "plus_continue"))
	if not await _when(func(): return _node(panel, "PlusCheckPayment") != null and not panel._busy, "confirmed checkout is pending"):
		_finish()
		return
	_check(_started == 1 and _handed_to_browser == ["https://pay.rollypay.io/pay/qa-fixture"], "one fictional order handed only to the browser interceptor")
	_check(not Plus.safe_checkout("https://pay.rollypay.io.evil.invalid/pay/x") and not Plus.safe_checkout("https://pay.rollypay.io/pay/x "),
		"checkout cannot escape the expected HTTPS form")
	_check(_node(panel, "PlusYear").disabled and _node(panel, "PlusMonth").disabled, "pending order blocks new checkout")
	_press(_node(panel, "PlusCheckPayment"))
	await _when(func(): return not panel._busy, "pending status can be checked without reopening checkout")
	_check(_started == 1 and _me_hits == 1 and _wallet == 480 and not UI.has_plus(Session.user),
		"pending polls do not mint rewards, reenter the session, or create duplicate orders")
	var orbs := int(Economy.wallet().orbs)
	_payment = "paid"
	_member = true
	_press(_node(panel, "PlusCheckPayment"))
	await _when(func(): return UI.has_plus(Session.user) and not panel._busy, "signed-status fixture activates membership")
	_check(_me_hits == 2 and Economy.wallet().pieces == 490 and int(Economy.wallet().orbs) == orbs
		and _node(panel, "PlusBalance").text == L.t("plus_balance", ["490"]) and _node(panel, "PlusPending") == null,
		"verified payment reenters once and immediately shows 490 Pieces with no extra Orbs")
	_check(_node(panel, "PlusQuota").text == L.t("plus_daily_quota", [12, 12]) and _node(panel, "PlusExpiry").text.contains("UTC"),
		"member status shows the raised quota and exact UTC expiry")
	var mark := _node(menu, "MeltiewPlusBadge")
	_check(mark is Label and mark.get_index() == 0 and UI.nickname_label(mark.get_parent()).text == "QA Мелли", "rail mark is separate and before the unchanged nickname")
	var remote := RemotePlayer.new()
	remote.user = Session.user.duplicate()
	add_child(remote)
	_check(remote._plus_tag.visible and remote._plus_tag.offset.x < 0 and remote._name_tag.text == "QA Мелли", "in-game prefix sits before the unchanged name tag")
	remote.user["meltiew_plus"] = false
	remote.refresh_look()
	_check(not remote._plus_tag.visible and remote._name_tag.offset.x == 0, "game look update removes an expired prefix")
	remote.queue_free()
	await _close(_node(menu, "MeltiewPlus"))

	_member = false
	_press(_node(menu, "ShopPieces"))
	await _when(func(): return _node(menu, "PlusQuota") != null, "expired membership can refresh")
	_check(_node(menu, "PlusQuota").text == L.t("plus_daily_quota", [12, 2]), "same-day expiry or refund retains actual 12 granted and shows cap 2 separately")
	await _close(_node(menu, "MeltiewPlus"))
	_press(_node(menu, "Nav_studio"))
	if not await _when(func(): return _node(menu, "PlaceVisitRewards") != null, "Studio shows visit rewards on real root rows"):
		_finish()
		return
	var buttons := menu.find_children("PlaceVisitRewards", "Button", true, false)
	_check(buttons.size() == 2, "sub-place has no duplicate reward entry")
	_press(buttons[0])
	var sheet := _node(menu, "StudioVisitRewards")
	await _when(func(): return _node(sheet, "ClaimVisitPieces") != null, "visits sheet fetched personal data")
	_check(_node(sheet, "VisitRewardDestination").text == L.t("visit_destination", [L.t("visit_wallet")]), "personal payout names its wallet destination")
	_press(_node(sheet, "ClaimVisitPieces"))
	await _when(func(): return _node(sheet, "VisitClaimOutcome") != null, "personal claim completes")
	_check(_claims.mine and Economy.wallet().pieces == 492 and _node(sheet, "ClaimVisitPieces").disabled, "two earned Pieces arrived once and button is exhausted")
	await _close(sheet)
	if buttons.size() > 1:
		_press(buttons[1])
		sheet = _node(menu, "StudioVisitRewards")
		await _when(func(): return _node(sheet, "ClaimVisitPieces") != null, "bank reward sheet fetched data")
		_check(_node(sheet, "VisitRewardDestination").text == L.t("visit_destination", [L.t("visit_community_bank")]), "bank destination unambiguous")
		_press(_node(sheet, "ClaimVisitPieces"))
		await _when(func(): return _node(sheet, "VisitClaimOutcome") != null, "community claim completes")
		_check(_claims.club and Economy.wallet().pieces == 492 and _node(sheet, "ClaimVisitPieces").disabled, "community bank claim never touched personal wallet")
		await _close(sheet)
	var prompts := [0]
	var record_bad_auth := func(): prompts[0] += 1
	Api.unauthorized.connect(record_bad_auth)
	_late_request()
	await _when(func(): return _late_seen, "the old session request was sent")
	Session.token = "new-local-session"
	await _when(func(): return not _late_response.is_empty(), "the old session response returned")
	_check(_late_response.get("error") == "session_changed" and prompts[0] == 0,
		"a delayed authentication failure cannot sign out a newly authenticated session")
	Api.unauthorized.disconnect(record_bad_auth)
	_check(_unexpected_packs == 0, "native client never reads or buys legacy paid packs")
	menu.queue_free()
	await get_tree().process_frame
	_finish()


func _late_request() -> void:
	_late_response = await Api.request("GET", "/test/obsolete-session")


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
		var header: String = pending.header
		var split := header.find("\r\n\r\n")
		if split >= 0:
			var headers := header.substr(0, split)
			var body := header.substr(split + 4)
			var number := 0
			for line in headers.split("\r\n"):
				if line.to_lower().begins_with("content-length:"):
					number = int(line.get_slice(":", 1).strip_edges())
			if body.to_utf8_buffer().size() < number:
				continue
			_peers.remove_at(i)
			var first := headers.get_slice("\r\n", 0).split(" ")
			_reply(peer, first[0], first[1], body)
		elif peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_peers.remove_at(i)


func _funds() -> Dictionary:
	return {"pieces": _wallet, "orbs": 12}


func _place(id: String) -> Dictionary:
	return {"id": id, "kind": "studio", "name": id, "visits": 8, "playing": 0, "parent_id": "mine" if id == "inside" else "",
		"community": {"id": 38, "name": "QA Club"} if id == "club" else null}


func _reply(peer: StreamPeerTCP, method: String, path: String, body: String) -> void:
	var payload := {}
	var code := "200 OK"
	var profile := {"id": 178, "username": "qa_melly", "display_name": "QA Мелли", "role": "user", "birthdate": "2000-02-04",
		"wallet": _funds(), "meltiew_plus": _member}
	match path.get_slice("?", 0):
		"/test/obsolete-session":
			_late_seen = true
			await get_tree().create_timer(0.15).timeout
			code = "401 Unauthorized"
			payload = {"error": "unauthorized"}
		"/api/notifications":
			payload = {"friend_requests": 0, "dm_unread": 0, "dm_requests": 0}
		"/api/me":
			_me_hits += 1
			var limit := 12 if _member else 2
			var delta := maxi(0, limit - _credited)
			_credited += delta
			_wallet += delta
			profile.wallet = _funds()
			payload = {"user": profile, "daily_pieces": {"day": "2026-03-20", "granted": _credited, "limit": limit, "delta": delta, "next_at": 1774051200000}}
		"/api/me/plus":
			payload = {"active": _member, "expires_at": 1805587200000 if _member else null, "checkout_enabled": _can_checkout, "renewal": "manual",
				"wallet": _funds(), "daily": {"day": "2026-03-20", "granted": _credited, "limit": 12 if _member else 2, "next_at": 1774051200000},
				"plans": [{"id": "month", "price_minor": 10000, "currency": "RUB"}, {"id": "year", "price_minor": 70000, "currency": "RUB"}]}
		"/api/pay/plus":
			_started += 1
			var data: Variant = JSON.parse_string(body)
			_check(method == "POST" and _can_checkout and data is Dictionary and data.get("plan") == "year", "checkout submits only chosen plan")
			payload = {"id": "mp-test", "pay_url": "https://pay.rollypay.io/pay/qa-fixture"}
		"/api/pay/mp-test":
			payload = {"id": "mp-test", "status": _payment, "purpose": "plus", "wallet": _funds()}
		"/api/pay/packs", "/api/pay":
			_unexpected_packs += 1
		"/api/shop":
			payload = {"accessories": [], "faces": [], "wallet": _funds()}
		"/api/me/clothing", "/api/clothing":
			payload = {"items": [], "worn": [], "more": false}
		"/api/friends":
			payload = {"friends": [], "incoming": []}
		"/api/places", "/api/me/recent", "/api/me/saved":
			payload = {"places": []}
		"/api/studio/places":
			payload = {"places": [_place("mine"), _place("club"), _place("inside")], "communities": []}
		"/api/studio/places/mine/visit-rewards", "/api/studio/places/club/visit-rewards", "/api/studio/places/mine/visit-rewards/claim", "/api/studio/places/club/visit-rewards/claim":
			var id := path.get_slice("/", 4)
			var mine := id == "mine"
			var count := 2 if mine else 1
			var pay := 0
			if path.ends_with("/claim"):
				_check(method == "POST" and body == "", "claim uses the API destination and does not send an amount")
				if not _claims[id]:
					_claims[id] = true
					pay = count
					if mine:
						_wallet += pay
			payload = {"place_id": id, "unique_visits": count * 2 + 1, "claimed_visits": count * 2 if _claims[id] else 0,
				"available_pieces": 0 if _claims[id] else count, "carry_visits": 1, "payout": pay, "wallet": _funds(),
				"destination": "wallet" if mine else "community_bank", "bank": 18 + count if _claims[id] else 18,
				"history": [{"pieces": count, "visits": count * 2, "claimed_at": 1774008000000}] if _claims[id] else []}
	var bytes := JSON.stringify(payload).to_utf8_buffer()
	var response := ("HTTP/1.1 %s\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % [code, bytes.size()]).to_utf8_buffer()
	response.append_array(bytes)
	peer.put_data(response)
	peer.disconnect_from_host()
