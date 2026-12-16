class_name StudioVisitRewards
extends VBoxContainer

const Chrome = preload("res://scripts/ui/client_chrome.gd")
const Plus = preload("res://scripts/ui/meltiew_plus.gd")

var _place_id := ""
var _owner := 0
var _loading := false
var _claiming := false
var _status := {}
var _error := ""
var _notice := ""


static func eligible_root(place: Dictionary) -> bool:
	var id := str(place.get("id", ""))
	var parent: Variant = place.get("parent_id")
	return not Api.offline and id not in ["", "playground"] and (parent == null or str(parent) in ["", "0"])


static func entry(parent: Node, place: Dictionary) -> Button:
	var action := Chrome.button(L.t("visit_rewards"), "surface", 29)
	action.name = "PlaceVisitRewards"
	action.tooltip_text = L.t("visit_rules")
	action.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	action.pressed.connect(func(): open(parent, place))
	return action


static func open(parent: Node, place: Dictionary) -> void:
	var id := str(place.get("id", ""))
	if not eligible_root(place) or parent.get_node_or_null("StudioVisitRewards") != null:
		return
	var sheet := Chrome.dialog(parent, 520.0, 72)
	var layer: CanvasLayer = sheet[0]
	var dim: Control = sheet[1]
	var card: PanelContainer = sheet[2]
	layer.name = "StudioVisitRewards"
	var outer := UI.vbox(9)
	card.add_child(outer)
	var header := UI.hbox(7)
	outer.add_child(header)
	var caption := Chrome.prose(L.t("visit_rewards"), 21, Chrome.TEXT, "black")
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(caption)
	var close := Chrome.icon_button("close", L.t("close"), "flat", 34)
	Chrome.escape(close)
	close.pressed.connect(layer.queue_free)
	header.add_child(close)
	dim.set_meta("on_back", layer.queue_free)
	UI.close_outside(dim, card, layer.queue_free)
	outer.add_child(Chrome.prose(L.field(place, "name"), 15, Chrome.MUTED))
	outer.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var pane := StudioVisitRewards.new()
	pane._place_id = id
	pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pane)
	var fit := func():
		scroll.custom_minimum_size.y = clampf(dim.size.y - 132.0, 60.0, 325.0)
	dim.resized.connect(fit)
	fit.call_deferred()
	close.grab_focus.call_deferred()


func _ready() -> void:
	name = "VisitRewardsPanel"
	add_theme_constant_override("separation", 9)
	_owner = Plus.account()
	_load()


func _path() -> String:
	return "/api/studio/places/%s/visit-rewards" % _place_id.uri_encode()


func _load() -> void:
	if _loading or _claiming:
		return
	_loading = true
	_error = ""
	_rebuild()
	var result := await Api.request("GET", _path())
	if not is_inside_tree() or Plus.account() != _owner:
		return
	_loading = false
	if result.ok:
		_status = result.data
	else:
		_error = _message(result)
	_rebuild()


func _claim() -> void:
	if _claiming or _loading or _error != "" or int(_status.get("available_pieces", 0)) <= 0 or Plus.account() != _owner:
		return
	_claiming = true
	_error = ""
	_notice = ""
	_rebuild()
	var result := await Api.request("POST", _path() + "/claim")
	if Plus.account() != _owner:
		return
	if result.ok and str(result.data.get("destination", "")) == "wallet" and result.data.get("wallet") is Dictionary:
		Economy.set_wallet(result.data.wallet)
	if not is_inside_tree():
		return
	_claiming = false
	if not result.ok:
		_error = _message(result)
		_rebuild()
		return
	_status = result.data
	var payout := int(_status.get("payout", 0))
	if payout > 0:
		_notice = L.t("visit_paid_community" if _is_community() else "visit_paid_wallet", [payout, _pieces(payout)])
	else:
		_notice = L.t("visit_no_new_payout")
	_rebuild()


func _message(result: Dictionary) -> String:
	var error := str(result.get("error", ""))
	if error == "forbidden":
		return L.t("visit_forbidden")
	if error in ["no_place", "not_found"]:
		return L.t("visit_not_eligible")
	return str(result.get("message", L.t("visit_unavailable")))


func _is_community() -> bool:
	return str(_status.get("destination", "")) == "community_bank"


func _pieces(amount: int) -> String:
	return L.plural(amount, "visit_pieces_word")


func _rebuild() -> void:
	for node in get_children():
		remove_child(node)
		node.queue_free()
	add_child(Chrome.prose(L.t("visit_rules")))
	if _loading:
		add_child(Loading.block(L.t("loading"), 24))
	if _error != "":
		add_child(Chrome.prose(_error, 14, Chrome.DANGER))
		var retry := Chrome.button(L.t("retry"), "surface", 33)
		retry.name = "VisitRewardsRetry"
		retry.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		retry.pressed.connect(_load)
		add_child(retry)
	if _status.is_empty():
		return
	var amount := int(_status.get("available_pieces", 0))
	var destination := L.t("visit_community_bank" if _is_community() else "visit_wallet")
	var summary := Chrome.card(9, Chrome.RAIL)
	add_child(summary)
	var col := UI.vbox(5)
	summary.add_child(col)
	var available := Chrome.prose(L.t("visit_available", [amount, _pieces(amount)]), 16, Chrome.TEXT, "bold")
	available.name = "AvailableVisitPieces"
	col.add_child(available)
	var target := Chrome.prose(L.t("visit_destination", [destination]), 14)
	target.name = "VisitRewardDestination"
	col.add_child(target)
	col.add_child(Chrome.prose(L.t("visit_count", [int(_status.get("unique_visits", 0)), int(_status.get("claimed_visits", 0))]), 14))
	if int(_status.get("carry_visits", 0)) > 0:
		col.add_child(Chrome.prose(L.t("visit_carries"), 14))
	if _is_community() and _status.has("bank"):
		var balance := int(_status.bank)
		col.add_child(Chrome.prose(L.t("visit_bank_balance", [balance, _pieces(balance)]), 14))
	if _notice != "":
		var notice := Chrome.prose(_notice, 15, Chrome.TEXT)
		notice.name = "VisitClaimOutcome"
		add_child(notice)
	var claim := Chrome.button(L.t("saving") if _claiming else (L.t("visit_claim", [amount, _pieces(amount)]) if amount > 0 else L.t("visit_nothing_ready")), "primary", 35)
	claim.name = "ClaimVisitPieces"
	claim.disabled = _claiming or _loading or _error != "" or amount <= 0
	claim.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	claim.pressed.connect(_claim)
	add_child(claim)
	var history: Array = _status.get("history", [])
	add_child(HSeparator.new())
	add_child(Chrome.label(L.t("visit_history"), 16, Chrome.TEXT, "bold"))
	if history.is_empty():
		add_child(Chrome.prose(L.t("visit_history_empty"), 14))
		return
	for entry in history.slice(0, 7):
		if not entry is Dictionary:
			continue
		var paid := int(entry.get("pieces", 0))
		var when := Plus.epoch_label(entry.get("claimed_at"), true)
		add_child(Chrome.prose(L.t("visit_history_line", [when, paid, _pieces(paid), int(entry.get("visits", 0))]), 14))
