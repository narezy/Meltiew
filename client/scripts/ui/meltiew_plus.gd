extends RefCounted

const PENDING_KEY := &"meltiew_plus_pending"
const STATE_KEY := &"meltiew_plus_status"
const DAILY_KEY := &"daily_pieces_notice"
const PENDING_FILE := "user://meltiew_plus_orders.cfg"
const PENDING_STATES := ["created", "processing", "pending"]
const END_STATES := ["paid", "canceled", "expired", "failed", "refunded", "chargeback"]
const PLAN_PRICES := {"month": 10000, "year": 70000}

static var _creating := false
static var _checking := false
static var _orders: ConfigFile


static func account() -> int:
	return int(Session.user.get("id", 0))


static func record_daily(info: Dictionary, announce := false) -> void:
	var value: Variant = info.get("daily_pieces")
	if value is Dictionary and int(value.get("delta", 0)) > 0 and account() > 0:
		Session.set_meta(DAILY_KEY, {"owner": account(), "delta": int(value.delta)})
	if announce:
		announce_daily()


static func announce_daily() -> void:
	var value: Variant = Session.get_meta(DAILY_KEY, {})
	Session.remove_meta(DAILY_KEY)
	if value is Dictionary and account() > 0 and int(value.get("owner", 0)) == account() and int(value.get("delta", 0)) > 0:
		UI.toast(L.t("plus_daily_notice", [int(value.delta)]), "ok")


static func epoch_label(time_ms: Variant, day_only := false) -> String:
	var stamp := int(time_ms) if time_ms is int or time_ms is float else 0
	if stamp <= 0:
		return ""
	var data := Time.get_datetime_dict_from_unix_time(int(stamp / 1000.0))
	var day := "%02d.%02d.%04d" % [data.day, data.month, data.year] if L.lang == "ru" else "%04d-%02d-%02d" % [data.year, data.month, data.day]
	if day_only:
		return day
	return "%s %02d:%02d UTC" % [day, data.hour, data.minute]


static func is_priced_plan(plan: Dictionary) -> bool:
	var id := str(plan.get("id", ""))
	return PLAN_PRICES.has(id) and int(plan.get("price_minor", -1)) == PLAN_PRICES[id] and str(plan.get("currency", "")).to_upper() == "RUB"


static func price_label(plan: Dictionary) -> String:
	var minor := int(plan.get("price_minor", 0))
	if minor < 0 or str(plan.get("currency", "")).to_upper() != "RUB":
		return ""
	var whole := int(minor / 100.0)
	var separator := "," if L.lang == "ru" else "."
	if minor % 100 == 0:
		return "%d ₽" % whole
	return "%d%s%02d ₽" % [whole, separator, minor % 100]


static func _has_wallet(value: Variant) -> bool:
	return value is Dictionary and value.has("pieces") and value.has("orbs")


static func _apply_user_fields(status: Dictionary, allow_active: bool) -> void:
	var user := Session.user.duplicate()
	var wallet: Variant = status.get("wallet")
	if _has_wallet(wallet):
		user["wallet"] = wallet
	if allow_active and status.get("active") is bool:
		user["meltiew_plus"] = status.active
	if user != Session.user:
		Session.set_user(user)


static func sync_presence(active: Variant) -> void:
	if active is bool and account() > 0 and Session.user.get("meltiew_plus", null) != active:
		var user := Session.user.duplicate()
		user["meltiew_plus"] = active
		Session.set_user(user)


static func current_status() -> Dictionary:
	var cache: Variant = Session.get_meta(STATE_KEY, {})
	if cache is Dictionary and int(cache.get("owner", 0)) == account() and account() > 0:
		return cache.get("value", {})
	return {}


static func refresh() -> Dictionary:
	var owner := account()
	if owner <= 0:
		return _failure("plus_status_unavailable")
	var result := await Api.request("GET", "/api/me/plus")
	if account() != owner:
		return _failure("plus_status_unavailable")
	if not result.ok:
		return result
	var data: Dictionary = result.data
	if not data.get("active") is bool or not data.get("daily") is Dictionary:
		return _failure("plus_status_unavailable")
	Session.set_meta(STATE_KEY, {"owner": owner, "value": data.duplicate(true)})
	_apply_user_fields(data, true)
	return result


static func _scope() -> String:
	return Api.DEFAULT_URL if Api.BASE_URL == Api.SPARE_URL else Api.BASE_URL


static func _orders_file() -> ConfigFile:
	if _orders == null:
		_orders = ConfigFile.new()
		_orders.load(PENDING_FILE)
	return _orders


static func _order_key() -> String:
	return "%s_%d" % [_scope().sha256_text(), account()]


static func pending() -> Dictionary:
	if account() <= 0 or Api.offline:
		return {}
	var live: Variant = Session.get_meta(PENDING_KEY, {})
	if live is Dictionary and int(live.get("owner", 0)) == account() and str(live.get("scope", "")) == _scope():
		return live
	var saved: Variant = _orders_file().get_value("order", _order_key(), {})
	return saved if saved is Dictionary else {}


static func _remember(id: String, plan: String, url: String) -> void:
	var order := {"owner": account(), "scope": _scope(), "id": id, "plan": plan}
	var file := _orders_file()
	file.set_value("order", _order_key(), order.duplicate())
	file.save(PENDING_FILE)
	order["url"] = url if safe_checkout(url) else ""
	Session.set_meta(PENDING_KEY, order)


static func _forget() -> void:
	Session.remove_meta(PENDING_KEY)
	var file := _orders_file()
	if file.has_section_key("order", _order_key()):
		file.erase_section_key("order", _order_key())
		file.save(PENDING_FILE)


static func safe_checkout(url: String) -> bool:
	const FORM := "https://pay.rollypay.io/pay/"
	if not url.begins_with(FORM) or url.length() > 1024:
		return false
	var path := url.substr(FORM.length()).get_slice("?", 0).get_slice("#", 0)
	return not path.is_empty() and not url.contains("\\") and not url.contains(" ") and not url.contains("\n") and not url.contains("\r") and not url.contains("\t")


static func start(plan: Dictionary) -> Dictionary:
	var owner := account()
	var status := current_status()
	if owner <= 0 or _creating or not pending().is_empty() or not bool(status.get("checkout_enabled", false)) or not is_priced_plan(plan):
		return _failure("plus_checkout_unavailable")
	var id := str(plan.get("id"))
	_creating = true
	var result := await Api.request("POST", "/api/pay/plus", {"plan": id})
	_creating = false
	if account() != owner:
		return _failure("plus_checkout_unavailable")
	if not result.ok:
		return result
	var payment_id := str(result.data.get("id", ""))
	var url := str(result.data.get("pay_url", ""))
	if payment_id.is_empty() or payment_id.length() > 120:
		return _failure("plus_checkout_unavailable")
	_remember(payment_id, id, url)
	if not safe_checkout(url):
		return _failure("plus_browser_unavailable")
	return result


static func check_pending(attempts := 1, announce := true) -> Dictionary:
	if _checking:
		return {"ok": true, "status": "checking"}
	var order := pending()
	if order.is_empty():
		return {"ok": true, "status": ""}
	var owner := account()
	var token := Session.token
	if token.is_empty():
		return _failure("plus_status_unavailable")
	_checking = true
	var id := str(order.id)
	var response := {"ok": true, "status": "pending"}
	for i in maxi(1, attempts):
		if account() != owner or Session.token != token or str(pending().get("id", "")) != id:
			break
		var r := await Api.request("GET", "/api/pay/" + id.uri_encode())
		if account() != owner or Session.token != token:
			response = _failure("plus_status_unavailable")
			break
		if not r.ok:
			response = r
			break
		var info: Dictionary = r.data
		if str(info.get("purpose", "")) != "plus" or str(info.get("id", "")) != id:
			response = _failure("plus_status_unavailable")
			break
		var status := str(info.get("status", ""))
		response = {"ok": true, "status": status}
		if status in END_STATES:
			_forget()
			_apply_user_fields(info, false)
			if account() != owner or Session.token != token:
				response = _failure("plus_status_unavailable")
				break
			if status == "paid":
				var reentry := await Api.request("GET", "/api/me")
				if account() != owner or Session.token != token:
					response = _failure("plus_status_unavailable")
					break
				if reentry.ok:
					var profile: Variant = reentry.data.get("user")
					if profile is Dictionary and int(profile.get("id", 0)) == owner:
						_apply_user_fields({"wallet": profile.get("wallet")}, false)
			if account() != owner or Session.token != token:
				response = _failure("plus_status_unavailable")
				break
			var confirmed := await refresh()
			if account() != owner or Session.token != token:
				response = _failure("plus_status_unavailable")
			elif announce:
				if status == "paid":
					var active: bool = bool(confirmed.ok) and bool(confirmed.data.get("active", false))
					UI.toast(L.t("plus_activated" if active else "plus_payment_received"), "ok")
				else:
					UI.toast(L.t("plus_payment_closed"), "info")
			break
		if status not in PENDING_STATES:
			response = _failure("plus_status_unavailable")
			break
		if i + 1 < attempts:
			var tree := Engine.get_main_loop() as SceneTree
			await tree.create_timer(3.0).timeout
	_checking = false
	return response


static func _failure(key: String) -> Dictionary:
	return {"ok": false, "data": {}, "message": L.t(key)}
