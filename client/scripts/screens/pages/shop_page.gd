class_name ShopPage
extends VBoxContainer

const Chrome := preload("res://scripts/ui/client_chrome.gd")
const Catalog := preload("res://scripts/screens/pages/shop_catalog.gd")

var _category := "all"
var _status := "any"
var _price := "any"
var _sort := "featured"
var _query := ""
var _selected := ""
var _inspect_open := false
var _initial_selection := true
var _compact := false
var _writing := false
var _notice := ""
var _notice_error := false
var _wallet_rev := 0
var _shown_wallet := {}

var _store := {"accessory": [], "face": []}
var _base_clothes := {}
var _remote_clothes := {}
var _owned_clothes := {}
var _rows := {}
var _visible_rows: Array[Dictionary] = []
var _store_generation := 0
var _store_loading := false
var _store_error := ""
var _inventory_error := ""
var _cloth_generation := 0
var _cloth_page := -1
var _cloth_more := false
var _cloth_loading := false
var _cloth_error := ""

var _look_acc: Array = []
var _look_face := ":D"
var _look_clothes: Array = []

var _filters: VBoxContainer
var _search: LineEdit
var _status_filter: OptionButton
var _price_filter: OptionButton
var _sort_filter: OptionButton
var _query_wait: Timer
var _tabs := {}

var _catalog: PanelContainer
var _catalog_scroll: ScrollContainer
var _grid: GridContainer
var _cards := {}
var _art_queue := {}
var _results: Label
var _catalog_message: Label
var _retry: Button
var _reset: Button
var _more: Button
var _pieces: Button
var _orbs: Button

var _detail: PanelContainer
var _back: Button
var _summary: VBoxContainer
var _preview_box: VBoxContainer
var _stage: AvatarStage
var _reset_look: Button
var _wear_look: Button


func _ready() -> void:
	name = "ShopPage"
	theme = Chrome.theme()
	set_meta("client_chrome", true)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	var initial := str(Session.get_meta("shop_category", "all"))
	Session.remove_meta("shop_category")
	if initial in ["accessory", "face", "clothing"]:
		_category = initial

	_build_header()
	_build_filters()
	var body := UI.hbox(10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	_build_catalog(body)
	_build_details(body)
	_query_wait = Timer.new()
	_query_wait.one_shot = true
	_query_wait.wait_time = 0.26
	_query_wait.timeout.connect(_load_clothing_page)
	add_child(_query_wait)

	resized.connect(_layout)
	Session.user_changed.connect(_refresh_balance)
	_reset_preview()
	_refresh_balance()
	_update_tabs()
	_layout()
	_load()


func before_leave(notify := true) -> bool:
	if not _writing:
		return true
	if notify:
		UI.toast(Catalog.text("finish_write"))
	return false


func refresh() -> void:
	if not _writing:
		_load()


func _build_header() -> void:
	var head := UI.hbox(8)
	add_child(head)
	var title := Chrome.label(L.t("nav_shop"), 28, Chrome.TEXT, "black")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_pieces = _button("", "surface", "ShopPieces")
	_pieces.pressed.connect(func(): Economy.open_plus(self))
	_pieces.name = "ShopPieces"
	_pieces.tooltip_text = L.t("plus_title")
	_pieces.accessibility_name = L.t("plus_title")
	head.add_child(_pieces)
	_orbs = _button("", "surface", "ShopOrbs")
	_orbs.pressed.connect(func(): Economy.open_quests(self))
	_orbs.tooltip_text = L.t("eco_orbs")
	head.add_child(_orbs)


func _build_filters() -> void:
	_filters = UI.vbox(7)
	add_child(_filters)
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 5)
	tabs.add_theme_constant_override("v_separation", 4)
	_filters.add_child(tabs)
	for pair in [["all", Catalog.text("all_items")], ["accessory", L.t("accessories")],
		["face", L.t("faces")], ["clothing", L.t("clothing")]]:
		var category: String = pair[0]
		var b := _button(pair[1], "tab", "ShopCategory_" + category)
		b.toggle_mode = true
		b.pressed.connect(func(): _choose_category(category))
		tabs.add_child(b)
		_tabs[category] = b

	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 7)
	tools.add_theme_constant_override("v_separation", 6)
	_filters.add_child(tools)
	_search = Chrome.field(Catalog.text("search"))
	_search.name = "ShopSearch"
	_search.clear_button_enabled = true
	_search.max_length = 100
	_search.custom_minimum_size.x = 195
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(_query_changed)
	_search.text_submitted.connect(func(_value):
		if not _query_wait.is_stopped():
			_query_wait.stop()
			_load_clothing_page())
	tools.add_child(_search)
	_status_filter = _option("ShopStatus", "ownership", 126, [
		["any", Catalog.text("any_ownership")], ["owned", Catalog.text("owned")], ["unowned", Catalog.text("not_owned")]])
	_status_filter.item_selected.connect(func(index: int):
		_status = _status_filter.get_item_metadata(index)
		_filters_changed())
	tools.add_child(_status_filter)
	_price_filter = _option("ShopPrice", "price", 115, [
		["any", Catalog.text("any_price")], ["free", Catalog.text("free")], ["pieces", L.t("eco_pieces")],
		["orbs", L.t("eco_orbs")], ["affordable", Catalog.text("affordable")]])
	_price_filter.item_selected.connect(func(index: int):
		_price = _price_filter.get_item_metadata(index)
		_filters_changed())
	tools.add_child(_price_filter)
	_sort_filter = _option("ShopSort", "sort", 145, [
		["featured", Catalog.text("featured")], ["name", Catalog.text("name")],
		["pieces", Catalog.text("low_pieces")], ["orbs", Catalog.text("low_orbs")]])
	_sort_filter.item_selected.connect(func(index: int):
		_sort = _sort_filter.get_item_metadata(index)
		_filters_changed(false))
	tools.add_child(_sort_filter)


func _build_catalog(body: HBoxContainer) -> void:
	_catalog = Chrome.card(10)
	_catalog.name = "ShopCatalog"
	_catalog.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_catalog)
	var v := UI.vbox(7)
	_catalog.add_child(v)
	var caption := UI.hbox(6)
	_results = Chrome.label("", 14, Chrome.MUTED, "bold")
	_results.name = "ShopResults"
	_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.add_child(_results)
	_reset = _button(Catalog.text("reset_filters"), "flat", "ShopResetFilters")
	_reset.pressed.connect(_reset_filters)
	caption.add_child(_reset)
	v.add_child(caption)
	_catalog_message = Chrome.prose("", 14)
	_catalog_message.name = "ShopCatalogMessage"
	v.add_child(_catalog_message)
	_retry = _button(L.t("retry"), "surface", "ShopRetry")
	_retry.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_retry.pressed.connect(_load)
	v.add_child(_retry)
	_catalog_scroll = ScrollContainer.new()
	_catalog_scroll.name = "ShopCatalogScroll"
	_catalog_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_catalog_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_catalog_scroll.resized.connect(_resize_grid)
	_catalog_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float): _load_visible_art.call_deferred())
	v.add_child(_catalog_scroll)
	var list := UI.vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catalog_scroll.add_child(list)
	_grid = GridContainer.new()
	_grid.name = "ShopItems"
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	list.add_child(_grid)
	_more = _button(Catalog.text("more_clothes"), "surface", "ShopMoreClothing")
	_more.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_more.pressed.connect(_load_clothing_page)
	list.add_child(_more)


func _build_details(body: HBoxContainer) -> void:
	_detail = Chrome.card(12)
	_detail.name = "ShopDetails"
	body.add_child(_detail)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail.add_child(sc)
	var v := UI.vbox(9)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	_back = _button(Catalog.text("back_to_shop"), "flat", "ShopBackToCatalog")
	_back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_back.pressed.connect(func():
		_inspect_open = false
		_layout())
	v.add_child(_back)
	_summary = UI.vbox(6)
	v.add_child(_summary)

	_preview_box = UI.vbox(7)
	v.add_child(_preview_box)
	var preview_head := UI.hbox(6)
	var preview_title := Chrome.label(Catalog.text("preview"), 15, Chrome.TEXT, "bold")
	preview_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_head.add_child(preview_title)
	_reset_look = _button(L.t("shop_reset_look"), "flat", "ShopResetLook")
	_reset_look.pressed.connect(_reset_preview)
	preview_head.add_child(_reset_look)
	_preview_box.add_child(HSeparator.new())
	_preview_box.add_child(preview_head)

	var stage_panel := Chrome.card(0, Chrome.INK, 6)
	stage_panel.custom_minimum_size.y = 182
	_preview_box.add_child(stage_panel)
	_stage = AvatarStage.new()
	_stage.name = "ShopAvatarPreview"
	_stage.zoom = 1.08
	_stage.auto_spin = 0.16
	stage_panel.add_child(_stage)
	_wear_look = _button(L.t("shop_wear_all"), "surface", "ShopWearLook")
	_wear_look.pressed.connect(_wear_preview)
	_preview_box.add_child(_wear_look)
	_preview_box.add_child(Chrome.prose(Catalog.text("try_only"), 13))


func _button(text: String, kind: String, node_name: String, height := 36) -> Button:
	var b := Chrome.button(text, kind, height)
	b.name = node_name
	b.accessibility_name = text
	return b


func _option(node_name: String, label: String, width: int, choices: Array) -> OptionButton:
	var control := OptionButton.new()
	control.name = node_name
	control.accessibility_name = Catalog.text(label)
	control.tooltip_text = control.accessibility_name
	control.fit_to_longest_item = false
	control.clip_text = true
	control.custom_minimum_size = Vector2(width, 36)
	control.focus_mode = Control.FOCUS_ALL
	for item in choices:
		var at := control.item_count
		control.add_item(item[1])
		control.set_item_metadata(at, item[0])
	control.select(0)
	return control


func _layout() -> void:
	if _detail == null:
		return
	_compact = size.x < 665
	var single_item := _compact and _inspect_open and _selected != ""
	_catalog.visible = not single_item
	_filters.visible = not single_item
	_detail.visible = not _compact or single_item
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact else Control.SIZE_FILL
	_detail.custom_minimum_size.x = 0 if _compact else (288 if size.x < 1050 else 319)
	_back.visible = single_item
	_resize_grid()


func _resize_grid() -> void:
	if _grid != null and _catalog_scroll != null:
		var reserve := maxf(_catalog_scroll.get_v_scroll_bar().get_combined_minimum_size().x, 7.0)
		_grid.columns = clampi(int((_catalog_scroll.size.x - reserve + 8.0) / 132.0), 1, 8)
		_load_visible_art.call_deferred()


func _load_visible_art() -> void:
	if not is_inside_tree() or not _catalog.is_visible_in_tree() or _art_queue.is_empty():
		return
	var near := _catalog_scroll.get_global_rect().grow(140.0)
	for key: String in _art_queue.keys():
		var entry: Array = _art_queue[key]
		var art: Control = entry[0]
		if is_instance_valid(art) and near.intersects(art.get_global_rect()):
			_set_art(art, entry[1])
			_art_queue.erase(key)


func _refresh_balance() -> void:
	if _pieces == null:
		return
	_pieces.text = "%s  %s" % [L.t("eco_pieces"), Economy.pieces_text()]
	_orbs.text = "%s  %d" % [L.t("eco_orbs"), int(Economy.wallet().get("orbs", 0))]
	_pieces.accessibility_name = _pieces.text
	_orbs.accessibility_name = _orbs.text
	var current := Economy.wallet()
	if current != _shown_wallet:
		_shown_wallet = current.duplicate()
		if _grid != null and not _writing:
			_draw.call_deferred()


func _choose_category(next: String) -> void:
	_category = next
	_update_tabs()
	_filters_changed()
	if _sees_clothing() and _cloth_page < 0 and not _cloth_loading:
		_query_wait.stop()
		_load_clothing_page()


func _update_tabs() -> void:
	for choice: String in _tabs:
		_tabs[choice].set_pressed_no_signal(choice == _category)


func _query_changed(value: String) -> void:
	var next := value.strip_edges()
	if next == _query:
		return
	_query = next
	_reset_clothing(true)
	_filters_changed()


func _filters_changed(clear_missing := true) -> void:
	_catalog_scroll.scroll_vertical = 0
	_draw(clear_missing)


func _reset_filters() -> void:
	_status = "any"
	_price = "any"
	_sort = "featured"
	_status_filter.select(0)
	_price_filter.select(0)
	_sort_filter.select(0)
	if _search.text != "":
		_search.clear()
		_query_changed("")
	else:
		_filters_changed()


func _load() -> void:
	_store_generation += 1
	_store_loading = true
	_store_error = ""
	_inventory_error = ""
	_load_store(_store_generation, _wallet_rev)
	_load_inventory(_store_generation)
	_reset_clothing(false)
	_draw()


func _load_store(generation: int, old_wallet_rev: int) -> void:
	var r := await Api.request("GET", "/api/shop")
	if not is_inside_tree() or generation != _store_generation:
		return
	_store_loading = false
	if r.ok:
		_store.accessory = r.data.get("accessories", [])
		_store.face = r.data.get("faces", [])
		if r.data.get("wallet") is Dictionary and old_wallet_rev == _wallet_rev and not _writing:
			Economy.set_wallet(r.data.wallet)
	else:
		_store_error = r.message
	_draw()


func _load_inventory(generation: int) -> void:
	var since := _wallet_rev
	var r := await Api.request("GET", "/api/me/clothing")
	if not is_inside_tree() or generation != _store_generation:
		return
	if r.ok and since == _wallet_rev:
		_owned_clothes.clear()
		for value: Dictionary in r.data.get("items", []):
			_owned_clothes[str(value.id)] = value
	elif not r.ok:
		_inventory_error = r.message
	_draw()


func _sees_clothing() -> bool:
	return _category in ["all", "clothing"]


func _reset_clothing(delay: bool) -> void:
	_query_wait.stop()
	_cloth_generation += 1
	_cloth_page = -1
	_cloth_more = false
	_cloth_loading = false
	_cloth_error = ""
	_remote_clothes.clear()
	if _sees_clothing():
		if delay:
			_query_wait.start()
		else:
			_load_clothing_page()


func _load_clothing_page() -> void:
	if _cloth_loading or _cloth_page >= 0 and not _cloth_more:
		return
	var generation := _cloth_generation
	var query := _query
	var next_page := _cloth_page + 1
	_cloth_loading = true
	_cloth_error = ""
	_update_catalog_info()
	var path := "/api/clothing?sort=popular&page=%d" % next_page
	if query != "":
		path += "&q=" + query.left(40).uri_encode()
	var r := await Api.request("GET", path)
	if not is_inside_tree() or generation != _cloth_generation:
		return
	_cloth_loading = false
	if r.ok:
		_cloth_page = next_page
		_cloth_more = bool(r.data.get("more", false)) and next_page < 200
		for value: Dictionary in r.data.get("items", []):
			var id := str(value.id)
			_remote_clothes[id] = value
			if query == "":
				_base_clothes[id] = value
	else:
		_cloth_error = r.message
	_draw()


func _rebuild_rows() -> void:
	_rows.clear()
	for kind: String in _store:
		var items: Array = _store[kind]
		for i in items.size():
			var row := Catalog.item(kind, items[i], i, Economy.owned(kind))
			_rows[row.key] = row
	var clothing := _base_clothes.duplicate()
	clothing.merge(_remote_clothes, true)
	clothing.merge(_owned_clothes, true)
	var worn := _my_clothes().map(func(id): return str(id))
	for raw: Dictionary in clothing.values():
		var row := Catalog.item("clothing", raw, 0, worn)
		_rows[row.key] = row


func _draw(clear_missing := false) -> void:
	if _grid == null:
		return
	_rebuild_rows()
	_visible_rows.clear()
	for row: Dictionary in _rows.values():
		if Catalog.matches(row, _category, _query, _status, _price, Economy.wallet()):
			_visible_rows.append(row)
	_visible_rows.sort_custom(func(a, b): return Catalog.before(a, b, _sort))
	if clear_missing and not _visible_rows.any(func(row): return row.key == _selected):
		_selected = ""
		_inspect_open = false
	if _initial_selection and not _visible_rows.is_empty() and _selected == "":
		_initial_selection = false
		_selected = _visible_rows[0].key
	var focused := get_viewport().gui_get_focus_owner()
	var focus_key := str(focused.get_meta("catalog_key", "")) if is_instance_valid(focused) else ""
	_clear_children(_grid)
	_cards.clear()
	_art_queue.clear()
	for row in _visible_rows:
		var button := _catalog_card(row)
		_grid.add_child(button)
		_cards[row.key] = button
	if focus_key != "" and _cards.has(focus_key):
		_cards[focus_key].grab_focus.call_deferred()
	_resize_grid()
	_update_catalog_info()
	_draw_details()
	_layout()


func _update_catalog_info() -> void:
	if _results == null:
		return
	_results.text = Catalog.text("results", [_visible_rows.size()])
	_reset.visible = _query != "" or _status != "any" or _price != "any" or _sort != "featured"
	_more.visible = _sees_clothing() and _status != "owned" and (_cloth_more or _cloth_loading and _cloth_page >= 0)
	_more.disabled = _cloth_loading
	_more.text = L.t("loading") if _cloth_loading else Catalog.text("more_clothes")
	var warning := _store_error
	if _sees_clothing() and warning == "":
		warning = _cloth_error if _cloth_error != "" else (_inventory_error if _status == "owned" else "")
	_retry.visible = warning != ""
	var message := warning
	if message == "":
		if _visible_rows.is_empty():
			var pending := _store_loading or _sees_clothing() and (_cloth_loading or not _query_wait.is_stopped())
			message = L.t("loading") if pending else Catalog.text("empty")
		elif _sees_clothing() and _query != "" and _cloth_loading:
			message = L.t("loading")
	_catalog_message.visible = message != ""
	_catalog_message.text = message


func _catalog_card(row: Dictionary) -> Button:
	var button := _button("", "surface", "ShopItem_" + str(row.key).validate_node_name(), 126)
	button.custom_minimum_size.x = 124
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.tooltip_text = "%s · %s" % [row.name, row.type]
	button.accessibility_name = "%s, %s" % [row.name, _ownership_line(row)]
	button.set_meta("catalog_key", row.key)
	button.toggle_mode = true
	button.set_pressed_no_signal(row.key == _selected)
	button.add_theme_stylebox_override("normal", Chrome.box(Chrome.RAIL, 6, 0, 0))
	button.add_theme_stylebox_override("pressed", Chrome.box(Chrome.SELECTED, 6, 0, 0, Chrome.ACCENT))
	button.add_theme_stylebox_override("hover_pressed", Chrome.box(Chrome.SELECTED, 6, 0, 0, Chrome.ACCENT))
	button.pressed.connect(func(): _select_item(row.key))
	var col := UI.vbox(3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(col)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 7
	col.offset_top = 7
	col.offset_right = -7
	col.offset_bottom = -7
	var art := Chrome.card(0, Chrome.INK, 5)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.custom_minimum_size.y = 68
	col.add_child(art)
	_art_queue[row.key] = [art, row]
	var title := Chrome.label(row.name, 14, Chrome.TEXT, "bold")
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(title)
	var footer := UI.hbox(6)
	col.add_child(footer)
	if row.owned or row.prices.is_empty():
		footer.add_child(Chrome.label(_ownership_line(row), 12, Chrome.MUTED))
	else:
		for currency: String in ["pieces", "orbs"]:
			if row.prices.has(currency):
				footer.add_child(Economy.price_tag(row.prices, 12, currency, Chrome.MUTED))
	return button


func _set_art(parent: Control, row: Dictionary) -> void:
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center)
	var holder := PanelContainer.new()
	holder.custom_minimum_size = Vector2(63, 63) if row.kind == "accessory" else Vector2(46, 46)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(holder)
	var background := Color.TRANSPARENT
	if row.kind != "accessory":
		var part := "head" if row.kind == "face" else "torso"
		background = Color(str(Session.colors_of(Session.user).get(part, "#eee7db")))
	holder.add_theme_stylebox_override("panel", Chrome.box(background, 6, 0, 0, Color.TRANSPARENT))
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(image)
	var weak: WeakRef = weakref(image)
	match str(row.kind):
		"face":
			image.texture = Faces.texture(row.id)
		"accessory":
			if DisplayServer.get_name() != "headless":
				AccessoryThumbs.fetch(row.id, func(value: Texture2D):
					var target: TextureRect = weak.get_ref()
					if target:
						target.texture = value)
		"clothing":
			AssetCache.fetch(row.image, func(value: Texture2D):
				var target: TextureRect = weak.get_ref()
				if target and value:
					var atlas := AtlasTexture.new()
					atlas.atlas = value
					atlas.region = ClothingLayout.torso_front()
					target.texture = atlas)


func _select_item(key: String) -> void:
	if not _rows.has(key) or _writing:
		return
	_selected = key
	_inspect_open = true
	_notice = ""
	for item_key: String in _cards:
		_cards[item_key].set_pressed_no_signal(item_key == _selected)
	_draw_details()
	_layout()


func _draw_details() -> void:
	if _summary == null:
		return
	_clear_children(_summary)
	var item: Dictionary = _rows.get(_selected, {})
	_preview_box.visible = not item.is_empty()
	var title := Chrome.prose(Catalog.text("details_empty") if item.is_empty() else item.name, 22, Chrome.TEXT, "black")
	title.max_lines_visible = 2
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.tooltip_text = title.text
	_summary.add_child(title)
	if item.is_empty():
		_summary.add_child(Chrome.prose(Catalog.text("details_hint")))
		return
	var metadata := Chrome.prose("%s · %s" % [item.type, _ownership_line(item)], 14)
	_summary.add_child(metadata)
	if item.byline != "":
		_summary.add_child(Chrome.prose(item.byline, 14))
	if item.description != "":
		var description := Chrome.prose(item.description, 14)
		description.max_lines_visible = 3
		description.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		description.tooltip_text = item.description
		_summary.add_child(description)

	if _notice != "":
		var notice := Chrome.prose(_notice, 14, Chrome.DANGER if _notice_error else Chrome.ACCENT)
		notice.name = "ShopNotice"
		_summary.add_child(notice)
	elif _writing:
		_summary.add_child(Chrome.prose(L.t("loading"), 14))

	var try := _button(Catalog.text("undo_try") if _trying(item) else Catalog.text("try"), "surface", "ShopTry")
	try.disabled = _writing or item.kind == "face" and item.id == _saved_face() and _look_face == item.id
	try.pressed.connect(func(): _toggle_try(item))
	_summary.add_child(try)
	if item.owned:
		var wear := _button(L.t("shop_worn") if _worn(item) else L.t("shop_wear"), "primary", "ShopWear")
		wear.disabled = _writing or _worn(item)
		wear.pressed.connect(func(): _wear_selected(item))
		_summary.add_child(wear)
		if has_meta("menu"):
			var avatar := _button(Catalog.text("open_avatar"), "flat", "ShopAvatar")
			avatar.disabled = _writing
			avatar.pressed.connect(func(): _open_avatar(item))
			_summary.add_child(avatar)
	elif item.prices.is_empty():
		var get_item := _button(L.t("clothing_get"), "primary", "ShopGet")
		get_item.disabled = _writing
		get_item.pressed.connect(func(): _purchase(item.key, "pieces"))
		_summary.add_child(get_item)
	else:
		for currency: String in ["pieces", "orbs"]:
			if item.prices.has(currency):
				_add_buy(item, currency)
	_update_look_button()


func _add_buy(item: Dictionary, currency: String) -> void:
	var amount: int = item.prices[currency]
	var needed := amount - Catalog.balance(Economy.wallet(), currency)
	var text := Catalog.text("buy_price", [Catalog.text(currency + "_amount", [amount])])
	var button := _button(text, "primary" if currency == "pieces" else "surface", "ShopBuy_" + currency)
	button.disabled = _writing or needed > 0
	button.pressed.connect(func(): _purchase(item.key, currency))
	_summary.add_child(button)
	if needed > 0:
		_summary.add_child(Chrome.prose(Catalog.text("short_" + currency, [needed]), 13))


func _ownership_line(item: Dictionary) -> String:
	if _worn(item):
		return L.t("shop_worn")
	if item.owned:
		return Catalog.text("owned")
	if item.prices.is_empty():
		return Catalog.text("free")
	return Catalog.text("not_owned")


func _my_clothes() -> Array:
	var worn: Variant = Session.user.get("clothes", [])
	return (worn as Array).map(func(id): return int(id)) if worn is Array else []


func _saved_face() -> String:
	return str(Session.user.get("face", ":D"))


func _worn(item: Dictionary) -> bool:
	match str(item.kind):
		"accessory":
			return item.id in Session.worn_of(Session.user)
		"face":
			return item.id == _saved_face()
		_:
			return int(item.id) in _my_clothes()


func _trying(item: Dictionary) -> bool:
	match str(item.kind):
		"accessory":
			return item.id in _look_acc
		"face":
			return item.id == _look_face
		_:
			return int(item.id) in _look_clothes


func _toggle_try(item: Dictionary) -> void:
	if _writing:
		return
	match str(item.kind):
		"accessory":
			if item.id in _look_acc:
				_look_acc.erase(item.id)
			else:
				_look_acc = Accessories.wear(_look_acc, item.id)
		"face":
			_look_face = _saved_face() if _look_face == item.id else item.id
		"clothing":
			var id := int(item.id)
			if id in _look_clothes:
				_look_clothes.erase(id)
			else:
				_look_clothes = _with_clothing(_look_clothes, id)
	_update_preview()
	_draw_details()


func _reset_preview() -> void:
	_look_acc = Session.worn_of(Session.user).duplicate()
	_look_face = _saved_face()
	_look_clothes = _my_clothes()
	_update_preview()
	_draw_details()


func _update_preview() -> void:
	_stage.avatar.set_colors(Session.colors_of(Session.user))
	_stage.avatar.set_accessories(_look_acc)
	_stage.avatar.set_face(_look_face)
	_stage.avatar.set_clothes(_look_clothes)
	_update_look_button()


func _all_preview_owned() -> bool:
	for id in _look_acc:
		if id not in Session.worn_of(Session.user) and not _rows.get("accessory:" + str(id), {}).get("owned", false):
			return false
	if _look_face != _saved_face() and not _rows.get("face:" + _look_face, {}).get("owned", false):
		return false
	for id in _look_clothes:
		if id not in _my_clothes() and not _rows.get("clothing:" + str(id), {}).get("owned", false):
			return false
	return true


func _preview_changed() -> bool:
	return _look_acc != Session.worn_of(Session.user) or _look_face != _saved_face() or _look_clothes != _my_clothes()


func _update_look_button() -> void:
	if _wear_look == null:
		return
	var owns := _all_preview_owned()
	_wear_look.disabled = _writing or not _preview_changed() or not owns
	_wear_look.tooltip_text = "" if owns else L.t("shop_buy_first")
	_reset_look.disabled = _writing or not _preview_changed()


func _open_avatar(item: Dictionary) -> void:
	var menu: Node = get_meta("menu", null)
	if menu == null:
		return
	Session.set_meta("avatar_section", {"accessory": "hats", "face": "faces", "clothing": "clothes"}[item.kind])
	Session.set_meta("avatar_item", str(item.id))
	menu.open_page("avatar")


func _purchase(key: String, currency: String) -> void:
	var item: Dictionary = _rows.get(key, {})
	if _writing or item.is_empty() or item.owned:
		return
	var amount := int(item.prices.get(currency, 0))
	if amount > Catalog.balance(Economy.wallet(), currency):
		return
	var account := Session.token
	_start_write()
	if item.kind == "clothing":
		var read := await _quote(item.id)
		if not _still_here(account):
			return
		if not read.ok:
			_end_write(read.message, true)
			return
		_save_clothing_row(read.data.item)
		_rebuild_rows()
		item = _rows[key]
		amount = int(item.prices.get(currency, 0))
		if item.owned:
			_end_write()
			return
		if amount > Catalog.balance(Economy.wallet(), currency):
			_end_write(Catalog.text("price_changed"), true)
			return
	if amount > 0:
		var cost := Catalog.text(currency + "_amount", [amount])
		if not await UI.confirm(self, L.t("shop_buy_q", [item.name]), L.t("shop_buy_text", [item.name, cost]), L.t("buy")):
			if _still_here(account):
				_end_write()
			return
		if not _still_here(account):
			return
		if item.kind == "clothing":
			var fresh := await _quote(item.id)
			if not _still_here(account):
				return
			if not fresh.ok:
				_end_write(fresh.message, true)
				return
			_save_clothing_row(fresh.data.item)
			if bool(fresh.data.item.get("owned", false)):
				_end_write()
				return
			if int(fresh.data.item.price) != amount:
				_end_write(Catalog.text("price_changed"), true)
				return
	_wallet_rev += 1
	var r: Dictionary
	if item.kind == "clothing":
		r = await Api.request("POST", "/api/clothing/%s/buy" % item.id)
	else:
		r = await Api.request("POST", "/api/shop/buy", {"kind": item.kind, "id": item.id, "currency": currency})
	if Session.token != account:
		return
	if r.ok and r.data.get("wallet") is Dictionary:
		Economy.set_wallet(r.data.wallet, r.data.get("owned"))
	if not is_inside_tree():
		return
	if not r.ok:
		_end_write(r.message, true)
		if int(r.get("status", 0)) == 402:
			_update_wallet()
		return
	if item.kind == "clothing" and r.data.get("item") is Dictionary:
		_save_clothing_row(r.data.item)
	Sfx.play("coin")
	_end_write(L.t("shop_bought", [item.name]))


func _quote(id: String) -> Dictionary:
	return await Api.request("GET", "/api/clothing/" + id.uri_encode())


func _save_clothing_row(raw: Dictionary) -> void:
	var id := str(raw.id)
	if bool(raw.get("owned", false)):
		_owned_clothes[id] = raw
	for cache in [_base_clothes, _remote_clothes]:
		if cache.has(id):
			cache[id] = raw


func _update_wallet() -> void:
	var account := Session.token
	var rev := _wallet_rev
	var r := await Api.request("GET", "/api/me/wallet")
	if r.ok and Session.token == account and _wallet_rev == rev and not _writing:
		Economy.set_wallet(r.data.wallet)
		if is_inside_tree():
			_draw()


func _wear_selected(item: Dictionary) -> void:
	if _writing or not item.owned or _worn(item):
		return
	var acc := Session.worn_of(Session.user)
	var clothes := _my_clothes()
	var face := _saved_face()
	match str(item.kind):
		"accessory":
			acc = Accessories.wear(acc, item.id)
		"face":
			face = item.id
		"clothing":
			clothes = _with_clothing(clothes, int(item.id))
	await _save_outfit(acc, face, clothes)


func _wear_preview() -> void:
	if not _writing and _preview_changed() and _all_preview_owned():
		await _save_outfit(_look_acc.duplicate(), _look_face, _look_clothes.duplicate())


func _with_clothing(old: Array, id: int) -> Array:
	var next := old.duplicate()
	next.erase(id)
	next.append(id)
	return next.slice(maxi(0, next.size() - 5))


func _save_outfit(acc: Array, face: String, clothes: Array) -> void:
	var account := Session.token
	var did_change := false
	_start_write()
	if clothes != _my_clothes():
		var r := await Api.request("PUT", "/api/me/clothing", {"worn": clothes})
		if not _still_here(account):
			return
		if not r.ok:
			_end_write(r.message, true)
			return
		var user := Session.user.duplicate()
		user.clothes = r.data.get("worn", clothes)
		Session.set_user(user)
		did_change = true
	if acc != Session.worn_of(Session.user) or face != _saved_face():
		var r := await Api.request("PATCH", "/api/me", {"accessories": acc, "face": face})
		if not _still_here(account):
			return
		if not r.ok:
			if did_change:
				_sync_portrait()
			_reset_preview()
			_end_write(r.message, true)
			return
		Session.set_user(r.data.user)
		did_change = true
	if did_change:
		_sync_portrait()
		_stage.avatar.play("wave")
	_reset_preview()
	_end_write(L.t("look_saved"))


func _sync_portrait() -> void:
	if DisplayServer.get_name() != "headless":
		Busts.sync_my_render()


func _start_write() -> void:
	_writing = true
	_notice = ""
	_draw_details()


func _end_write(message := "", error := false) -> void:
	_writing = false
	_notice = message
	_notice_error = error
	_draw()


func _still_here(account: String) -> bool:
	return is_inside_tree() and Session.token == account


static func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
