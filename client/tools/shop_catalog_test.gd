extends Node

const Catalog := preload("res://scripts/screens/pages/shop_catalog.gd")

var _errors := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, why: String) -> bool:
	if not ok:
		_errors += 1
		printerr("shop: ", why)
	return ok


func _finish() -> void:
	print("shop: %d failures" % _errors)
	get_tree().quit(0 if _errors == 0 else 1)


func _when(test: Callable, why: String) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		if test.call():
			return true
		await get_tree().process_frame
	return _check(false, why)


func _node(parent: Node, wanted: String) -> Node:
	return parent.find_child(wanted, true, false)


func _choose(control: OptionButton, value: String) -> void:
	for i in control.item_count:
		if str(control.get_item_metadata(i)) == value:
			control.select(i)
			control.item_selected.emit(i)
			return
	_check(false, "option does not expose " + value)


func _press(n: Node) -> void:
	if _check(n is Button and not n.disabled, "expected an enabled " + str(n)):
		n.pressed.emit()


func _search(shop: ShopPage, value: String) -> void:
	var field: LineEdit = _node(shop, "ShopSearch")
	field.text = value
	field.text_changed.emit(value)


func _modal_button(shop: ShopPage, label: String) -> Button:
	for child in shop.get_children():
		if child is CanvasLayer and not child.is_queued_for_deletion():
			for button: Button in child.find_children("*", "Button", true, false):
				if button.text == label:
					return button
	return null


func _run() -> void:
	var fixture_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shop-fixture="):
			fixture_path = arg.trim_prefix("--shop-fixture=")
	var allowed := RegEx.create_from_string("^http://127[.]0[.]0[.]1:[0-9]+$")
	var fi: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	if not _check(fi is Dictionary and allowed.search(Api.BASE_URL) != null, "requires a synthetic loopback fixture"):
		_finish()
		return
	L.lang = str(fi.get("lang", "en"))
	Session.token = str(fi.token)
	var initial := await Api.request("GET", "/api/me")
	if not _check(initial.ok, "synthetic buyer can sign in to the local API"):
		_finish()
		return
	Session.set_user(initial.data.user)
	Sfx._streams.clear()
	var original_pieces := int(Economy.wallet().pieces)
	var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	menu.open_page("shop")
	if not await _when(func(): return _node(menu, "ShopPage") != null, "actual main-menu Shop route opens"):
		_finish()
		return
	var shop: ShopPage = _node(menu, "ShopPage")
	if not await _when(func(): return shop._rows.has("accessory:cap") and shop._rows.has("clothing:" + str(fi.free_id)),
		"Shop loaded accessories and local marketplace clothing"):
		_finish()
		return
	await get_tree().process_frame
	var search: LineEdit = _node(shop, "ShopSearch")
	_check(search.clear_button_enabled and search.size.x > 150, "catalog has a visible clearable search field")
	_check(shop._catalog_scroll.get_global_rect().size.x > 320, "catalog dominates the page width")
	_check(shop._grid.columns >= 2 and shop._grid.columns <= 8, "catalog grid adapts to viewport width")
	_check(_node(shop, "ShopStatus").get_global_rect().end.x < shop.get_global_rect().end.x + 2.0,
		"filter controls fit inside the Shop page")
	if L.lang == "ru":
		_check(search.placeholder_text == "Поиск товаров" and _node(shop, "ShopPrice").text == "Любая цена",
			"search and price filter are localized in Russian")


	_search(shop, "CAP")
	if not await _when(func(): return shop._cards.has("accessory:cap"), "search finds Cap case-insensitively"):
		_finish()
		return
	_check(not shop._cards.has("accessory:crown"), "search filters unrelated items")
	_search(shop, "")
	_press(_node(shop, "ShopCategory_accessory"))
	_choose(_node(shop, "ShopPrice"), "orbs")
	_check(shop._cards.has("accessory:cap") and not shop._cards.has("accessory:crown"),
		"orb filter includes dual-price items and excludes pieces-only items")
	_choose(_node(shop, "ShopPrice"), "affordable")
	_check(shop._cards.has("accessory:cap") and not shop._cards.has("accessory:crown"), "affordable filter uses the account wallet")
	_choose(_node(shop, "ShopPrice"), "pieces")
	_choose(_node(shop, "ShopSort"), "pieces")
	var last := -1
	for item: Dictionary in shop._visible_rows:
		var price: int = item.prices.pieces
		_check(price >= last, "pieces sort is stable low to high without comparing orbs")
		last = price
	_choose(_node(shop, "ShopStatus"), "owned")
	_check(not shop._cards.has("accessory:cap"), "owned filter excludes an unpurchased item")
	_press(_node(shop, "ShopResetFilters"))
	_press(shop._cards.get("accessory:crown"))
	var expensive: Button = _node(shop, "ShopBuy_pieces")
	_check(expensive != null and expensive.disabled, "insufficient funds disable the costly action without concealing price")
	_press(shop._cards.get("accessory:cap"))
	_press(_node(shop, "ShopTry"))
	_check("cap" in shop._look_acc and "cap" not in Session.worn_of(Session.user), "Try on previews without equipping or charging")
	_press(_node(shop, "ShopBuy_pieces"))
	if not await _when(func(): return _modal_button(shop, L.t("cancel")) != null, "paid item opens a confirmation"):
		_finish()
		return
	_check(not shop.before_leave(false), "silent timer handoffs are blocked while a purchase confirmation is active")
	menu.open_page("avatar")
	_check(_node(menu, "ShopPage") == shop, "the current Shop cannot be freed while awaiting confirmation")
	_press(_modal_button(shop, L.t("cancel")))
	if not await _when(func(): return not shop._writing, "cancel restores purchase controls"):
		_finish()
		return
	_check(int(Economy.wallet().pieces) == original_pieces and "cap" not in Economy.owned("accessory"),
		"cancelling paid confirmation did not spend the synthetic wallet")
	_press(_node(shop, "ShopBuy_pieces"))
	if not await _when(func(): return _modal_button(shop, L.t("buy")) != null, "paid confirmation shows decisive button"):
		_finish()
		return
	var confirm := _modal_button(shop, L.t("buy"))
	_press(confirm)
	confirm.pressed.emit()
	if not await _when(func(): return not shop._writing and "cap" in Economy.owned("accessory"), "confirmed purchase reaches the local API"):
		printerr("shop purchase state: ", shop._notice, "; writing=", shop._writing, "; pieces=", Economy.wallet().get("pieces"))
		_finish()
		return
	_check(int(Economy.wallet().pieces) == original_pieces - 15, "Cap was charged exactly once for 15 synthetic pieces")
	_check("cap" not in Session.worn_of(Session.user), "purchase did not silently equip Cap")
	_press(_node(shop, "ShopWear"))
	await _when(func(): return "cap" in Session.worn_of(Session.user), "real worn accessory update succeeded")
	_check(_node(shop, "ShopWear").disabled, "the current item is labeled worn rather than offered again")

	var stale := Economy.wallet().duplicate()
	stale.pieces = 999
	Economy.set_wallet(stale)
	await get_tree().process_frame
	_press(shop._cards.get("accessory:crown"))
	_press(_node(shop, "ShopBuy_pieces"))
	if not await _when(func(): return _modal_button(shop, L.t("buy")) != null, "stale wallet still requires explicit confirmation"):
		_finish()
		return
	_press(_modal_button(shop, L.t("buy")))
	await _when(func(): return not shop._writing and int(Economy.wallet().pieces) == original_pieces - 15,
		"server-side insufficient funds refreshes the stale displayed wallet")
	_check("crown" not in Economy.owned("accessory") and shop._notice_error
		and _node(shop, "ShopBuy_pieces").disabled, "insufficient funds leaves the same item selected and unbought")

	_press(_node(shop, "ShopCategory_clothing"))
	_search(shop, "QA Linen Shirt")
	var shirt_key := "clothing:" + str(fi.free_id)
	if not await _when(func(): return shop._cards.has(shirt_key), "name search reaches clothing catalog"):
		_finish()
		return
	_press(shop._cards.get(shirt_key))
	_check(str(shop._rows[shirt_key].byline).contains("QA Maker"), "clothing details use the actual fixture maker")
	_press(_node(shop, "ShopGet"))
	if not await _when(func(): return not shop._writing and shop._rows.get(shirt_key, {}).get("owned", false),
		"Get claims the seller's free shirt through the catalog API"):
		_finish()
		return
	_check(int(Economy.wallet().pieces) == original_pieces - 15, "claiming a free shirt did not charge pieces")
	_press(_node(shop, "ShopWear"))
	await _when(func(): return int(fi.free_id) in shop._my_clothes(), "owned shirt equips through the real clothes endpoint")
	var wardrobe := await Api.request("GET", "/api/me/clothing")
	_check(wardrobe.ok and wardrobe.data.worn.any(func(id): return int(id) == int(fi.free_id)),
		"the local server persisted the worn shirt")

	_search(shop, "QA Distant Stitch")
	await _when(func(): return shop._cards.has("clothing:" + str(fi.late_id)), "server search finds clothing beyond the initial page")
	_check(shop._cards.has("clothing:" + str(fi.late_id)), "full catalog query is not limited to the first clothing page")
	_search(shop, "")
	_press(_node(shop, "ShopCategory_accessory"))
	_press(shop._cards.get("accessory:cap"))
	_press(_node(shop, "ShopAvatar"))
	await _when(func(): return _node(menu, "ShopPage") == null, "Open in Avatar changes the actual main-menu page")
	_check("cap" in Session.worn_of(Session.user), "Avatar handoff did not change the saved Cap")
	_check(not Session.has_meta("avatar_section") and not Session.has_meta("avatar_item"),
		"Avatar consumed the exact item and wardrobe category")
	await get_tree().create_timer(0.25).timeout
	menu.queue_free()
	await get_tree().create_timer(0.15).timeout
	_finish()
