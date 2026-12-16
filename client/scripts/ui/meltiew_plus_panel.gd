extends VBoxContainer

const Chrome = preload("res://scripts/ui/client_chrome.gd")
const Plus = preload("res://scripts/ui/meltiew_plus.gd")

var open_checkout_override := Callable()
var _owner := 0
var _data := {}
var _loading := false
var _busy := false
var _error := ""
var _notice := ""
var _known := ""
var _elapsed := 0.0


func _ready() -> void:
	name = "MeltiewPlusPanel"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 9)
	_owner = Plus.account()
	_load()


func _process(delta: float) -> void:
	if _loading or _busy or _owner != Plus.account():
		return
	_elapsed += delta
	if _elapsed < 0.5:
		return
	_elapsed = 0.0
	if _known != _fingerprint():
		if Plus.pending().is_empty():
			_notice = ""
		if not Plus.current_status().is_empty():
			_data = Plus.current_status()
		_rebuild()


func _fingerprint() -> String:
	return JSON.stringify([Plus.current_status(), Plus.pending()])


func _load() -> void:
	if _loading:
		return
	_loading = true
	_error = ""
	_rebuild()
	var result := await Plus.refresh()
	if not is_inside_tree() or Plus.account() != _owner:
		return
	_loading = false
	if result.ok:
		_data = result.data
	else:
		_error = str(result.get("message", L.t("plus_status_unavailable")))
	_rebuild()


func _rebuild() -> void:
	_known = _fingerprint()
	for node in get_children():
		remove_child(node)
		node.queue_free()
	add_child(Chrome.prose(L.t("plus_earn_rules"), 15, Chrome.TEXT))
	if _loading:
		var wait := Loading.block(L.t("loading"), 24)
		add_child(wait)
	if _error != "":
		add_child(Chrome.prose(_error, 14, Chrome.DANGER))
		var retry := Chrome.button(L.t("retry"), "surface", 34)
		retry.name = "PlusRetry"
		retry.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		retry.pressed.connect(_load)
		add_child(retry)
	if not _data.is_empty():
		_draw_account()
	_draw_pending()
	if not _data.is_empty():
		_draw_plans()


func _draw_account() -> void:
	var panel := Chrome.card(10, Chrome.RAIL)
	add_child(panel)
	var column := UI.vbox(5)
	panel.add_child(column)
	var wallet: Dictionary = _data.get("wallet", {})
	var balance := "∞" if bool(wallet.get("infinite", false)) else str(int(wallet.get("pieces", 0)))
	var amount := Chrome.label(L.t("plus_balance", [balance]), 16, Chrome.TEXT, "bold")
	amount.name = "PlusBalance"
	column.add_child(amount)
	var active := bool(_data.get("active", false))
	var expiry := Plus.epoch_label(_data.get("expires_at"))
	var status := Chrome.prose(L.t("plus_active_until", [expiry]) if active and expiry != "" else L.t("plus_active" if active else "plus_inactive"), 15, Chrome.ACCENT if active else Chrome.MUTED)
	status.name = "PlusExpiry"
	column.add_child(status)
	var daily: Dictionary = _data.get("daily", {})
	var quota := Chrome.prose(L.t("plus_daily_quota", [int(daily.get("granted", 0)), int(daily.get("limit", 0))]), 15, Chrome.TEXT)
	quota.name = "PlusQuota"
	column.add_child(quota)
	var next := Plus.epoch_label(daily.get("next_at"))
	if next != "":
		column.add_child(Chrome.prose(L.t("plus_next_day", [next]), 14))


func _draw_pending() -> void:
	var pending := Plus.pending()
	if not pending.is_empty():
		var wrap := Chrome.card(9, Chrome.RAIL)
		wrap.name = "PlusPending"
		add_child(wrap)
		var col := UI.vbox(6)
		wrap.add_child(col)
		col.add_child(Chrome.prose(L.t("plus_pending"), 15, Chrome.TEXT, "bold"))
		col.add_child(Chrome.prose(L.t("plus_pending_info"), 14))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 6)
		row.add_theme_constant_override("v_separation", 4)
		col.add_child(row)
		var check := Chrome.button(L.t("plus_check_payment"), "surface", 33)
		check.name = "PlusCheckPayment"
		check.disabled = _busy
		check.pressed.connect(_check_payment)
		row.add_child(check)
		if bool(_data.get("checkout_enabled", false)) and _error == "" and Plus.safe_checkout(str(pending.get("url", ""))):
			var open := Chrome.button(L.t("plus_open_again"), "flat", 33)
			open.name = "PlusOpenAgain"
			open.disabled = _busy
			open.pressed.connect(func(): _open_browser(str(Plus.pending().get("url", ""))))
			row.add_child(open)
	if _notice != "":
		var note := Chrome.prose(_notice, 14)
		note.name = "PlusNotice"
		add_child(note)


func _draw_plans() -> void:
	var fresh := bool(_data.get("checkout_enabled", false)) and _error == "" and not _loading
	var pending := not Plus.pending().is_empty()
	add_child(Chrome.label(L.t("plus_plans_title"), 16, Chrome.TEXT, "bold"))
	add_child(Chrome.prose(L.t("plus_manual"), 14))
	if not fresh:
		var off := Chrome.prose(L.t("plus_checkout_unavailable"), 14)
		off.name = "PlusCheckoutUnavailable"
		add_child(off)
	var plans: Variant = _data.get("plans", [])
	if not plans is Array:
		return
	for wanted in ["month", "year"]:
		for plan in plans:
			if not plan is Dictionary or str(plan.get("id", "")) != wanted:
				continue
			var box := Chrome.card(7)
			add_child(box)
			var row := UI.hbox(7)
			box.add_child(row)
			var title := Chrome.prose("%s · %s" % [L.t("plus_plan_" + wanted), Plus.price_label(plan)], 15, Chrome.TEXT, "bold")
			title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(title)
			var buy := Chrome.button(L.t("plus_continue"), "surface", 33)
			buy.name = "PlusMonth" if wanted == "month" else "PlusYear"
			buy.tooltip_text = title.text
			buy.accessibility_name = L.t("plus_choose_plan", [title.text])
			buy.disabled = not fresh or pending or _busy or not Plus.is_priced_plan(plan)
			buy.pressed.connect(func(): _begin_plan(plan))
			row.add_child(buy)
			break
	if fresh:
		var footer := HFlowContainer.new()
		footer.add_theme_constant_override("h_separation", 6)
		for pair in [["eco_terms", "/terms"], ["eco_privacy", "/privacy"], ["eco_support", "/support"]]:
			var link := Chrome.button(L.t(pair[0]), "flat", 29)
			var path := str(pair[1])
			link.pressed.connect(func(): OS.shell_open(Api.BASE_URL + path))
			footer.add_child(link)
		add_child(footer)


func _begin_plan(plan: Dictionary) -> void:
	if _busy or _loading or _error != "" or not bool(_data.get("checkout_enabled", false)) or not Plus.pending().is_empty() or not Plus.is_priced_plan(plan):
		return
	_busy = true
	var term := L.t("plus_plan_" + str(plan.id))
	var accepted := await Chrome.confirm(self, L.t("plus_checkout_title"), L.t("plus_checkout_confirm", [term, Plus.price_label(plan)]), L.t("plus_continue"))
	if not is_inside_tree() or Plus.account() != _owner:
		return
	if not accepted:
		_busy = false
		return
	_notice = L.t("plus_creating")
	_rebuild()
	var result := await Plus.start(plan)
	if not is_inside_tree() or Plus.account() != _owner:
		return
	_busy = false
	if result.ok:
		_open_browser(str(result.data.get("pay_url", "")))
	else:
		_notice = str(result.get("message", L.t("plus_checkout_unavailable")))
		_rebuild()


func _open_browser(url: String) -> void:
	if Plus.account() != _owner or not bool(_data.get("checkout_enabled", false)) or not Plus.safe_checkout(url):
		_notice = L.t("plus_browser_unavailable")
	else:
		var err: int = int(open_checkout_override.call(url)) if open_checkout_override.is_valid() else OS.shell_open(url)
		_notice = L.t("plus_browser_opened" if err == OK else "plus_browser_unavailable")
	_rebuild()


func _check_payment() -> void:
	if _busy or Plus.pending().is_empty():
		return
	_busy = true
	_notice = L.t("plus_checking")
	_rebuild()
	var result := await Plus.check_pending(1, false)
	if not is_inside_tree() or Plus.account() != _owner:
		return
	_busy = false
	var state := str(result.get("status", ""))
	if not result.ok:
		_notice = str(result.get("message", L.t("plus_status_unavailable")))
	elif state == "paid":
		_notice = L.t("plus_activated" if bool(Plus.current_status().get("active", false)) else "plus_payment_received")
	elif state in Plus.END_STATES:
		_notice = L.t("plus_payment_closed")
	else:
		_notice = L.t("plus_pending")
	if not Plus.current_status().is_empty():
		_data = Plus.current_status()
	_rebuild()
