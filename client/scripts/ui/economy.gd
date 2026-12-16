class_name Economy
extends RefCounted
## Balances, price tags, cosmetic purchases, Meltiew+, quests and gamepasses.

const Chrome := preload("res://scripts/ui/client_chrome.gd")
const PlusAccount := preload("res://scripts/ui/meltiew_plus.gd")
const PlusPanel := preload("res://scripts/ui/meltiew_plus_panel.gd")

const PIECE_COLOR := Color("#ffb86b")
const ORB_COLOR := Color("#9d7bff")


static func wallet() -> Dictionary:
	return Session.user.get("wallet", {"pieces": 0, "orbs": 0})


static func pieces_text() -> String:
	var w := wallet()
	return "∞" if w.get("infinite", false) else str(int(w.get("pieces", 0)))


static func owned(kind: String) -> Array:
	var o: Dictionary = Session.user.get("owned", {})
	if kind == "face":
		return o.get("faces", [":D", ":)"])
	return o.get("accessories", [])


static func set_wallet(w: Dictionary, owned_items: Variant = null) -> void:
	var u := Session.user.duplicate()
	u.wallet = w
	if owned_items is Dictionary:
		u.owned = owned_items
	Session.set_user(u)


## A small "icon + number" label for a price ({pieces} and/or {orbs}); `currency`
## picks one, otherwise pieces when there are any.
static func price_tag(price: Variant, size := 16, currency := "", color := UI.TEXT) -> Control:
	var row := UI.hbox(4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not (price is Dictionary) or price.is_empty():
		return row
	var cur := currency if currency != "" else ("pieces" if price.has("pieces") else "orbs")
	if not price.has(cur):
		return row
	var is_pieces := cur == "pieces"
	row.add_child(Icon.make("piece" if is_pieces else "orb", size + 2))
	row.add_child(UI.label(str(int(price[cur])), size, color, "black"))
	return row


## Balance chips open the daily Pieces and quests panels.
static func chips(parent: Node) -> HBoxContainer:
	var row := UI.hbox(7)
	var pieces := _chip("piece", PIECE_COLOR, L.t("plus_title"), func(): open_plus(parent))
	pieces.name = "PiecesBalance"
	var orbs := _chip("orb", ORB_COLOR, L.t("eco_orbs"), func(): open_quests(parent))
	row.add_child(pieces)
	row.add_child(orbs)
	var fill := func():
		for entry in [[pieces, pieces_text()], [orbs, str(int(wallet().get("orbs", 0)))]]:
			var b: Button = entry[0]
			var label_: Label = b.get_meta("balance_label")
			label_.text = entry[1]
			var requested := 39.0 + label_.get_theme_font("font").get_string_size(label_.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			b.custom_minimum_size.x = maxf(52.0, requested)
	fill.call()
	Session.user_changed.connect(fill)
	row.tree_exiting.connect(func():
		if Session.user_changed.is_connected(fill):
			Session.user_changed.disconnect(fill), CONNECT_ONE_SHOT)
	return row


static func _chip(icon: String, tint: Color, caption: String, on_press: Callable) -> Button:
	var b := Chrome.button("", "surface", 34)
	b.set_meta("pad_late", true)
	b.tooltip_text = caption
	b.accessibility_name = caption
	var row := UI.hbox(5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(Icon.make(icon, 17, tint))
	var l := Chrome.label("", 15, Chrome.TEXT, "bold")
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	b.add_child(row)
	b.set_meta("balance_label", l)
	b.pressed.connect(on_press)
	return b


## Buys one item (accessory or face) for pieces or orbs. Returns true when it's yours.
static func buy(kind: String, id: String, currency := "") -> bool:
	var body := {"kind": kind, "id": id}
	if currency != "":
		body.currency = currency
	var r := await Api.request("POST", "/api/shop/buy", body)
	if not r.ok:
		UI.toast(r.message, "error")
		return false
	set_wallet(r.data.wallet, r.data.owned)
	Sfx.play("coin")
	return true


# --- sheets --------------------------------------------------------------------------

## A centered card over a dim layer; returns [layer, content vbox].
static func _sheet(parent: Node, title: String, width := 560.0) -> Array:
	if Chrome.in_client(parent):
		return _client_sheet(parent, title, width)
	var layer := CanvasLayer.new()
	layer.layer = 70
	parent.add_child(layer)
	var dim := ColorRect.new()
	dim.theme = UI.theme
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var vp := parent.get_viewport().get_visible_rect().size
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	var card := UI.card(22, UI.CARD, 22)
	card.custom_minimum_size = Vector2(minf(width, vp.x - 32.0), 0)
	center.add_child(card)
	UI.close_outside(dim, card, layer.queue_free)
	var outer := UI.vbox(12)
	card.add_child(outer)
	var head := UI.hbox(8)
	var tl := UI.label(title, 24, UI.TEXT, "black")
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tl)
	var close := UI.button("✕", "ghost", 44)
	close.custom_minimum_size.x = 48
	close.pressed.connect(layer.queue_free)
	head.add_child(close)
	outer.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = minf(460.0, vp.y - 170.0)
	outer.add_child(scroll)
	var v := UI.vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	return [layer, v]


static func _client_sheet(parent: Node, title: String, width: float) -> Array:
	var sheet := Chrome.dialog(parent, width, 70)
	var layer: CanvasLayer = sheet[0]
	var dim: Control = sheet[1]
	var card: PanelContainer = sheet[2]
	var outer := UI.vbox(9)
	card.add_child(outer)
	var head := UI.hbox(8)
	var caption := Chrome.prose(title, 21, Chrome.TEXT, "black")
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(caption)
	var close := Chrome.icon_button("close", L.t("close"), "flat", 34)
	Chrome.escape(close)
	close.pressed.connect(layer.queue_free)
	head.add_child(close)
	outer.add_child(head)
	outer.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var v := UI.vbox(9)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	var resize := func():
		var extent := clampf(v.get_combined_minimum_size().y, 36.0, maxf(36.0, dim.size.y - 100.0))
		if not is_equal_approx(scroll.custom_minimum_size.y, extent):
			scroll.custom_minimum_size.y = extent
	v.minimum_size_changed.connect(resize)
	dim.resized.connect(resize)
	resize.call_deferred()
	UI.close_outside(dim, card, layer.queue_free)
	return [layer, v]


static func open_plus(parent: Node) -> Control:
	var existing := parent.get_node_or_null("MeltiewPlus")
	if existing != null:
		return existing.find_child("MeltiewPlusPanel", true, false) as Control
	var sheet := Chrome.dialog(parent, 546.0, 70)
	var layer: CanvasLayer = sheet[0]
	var dim: Control = sheet[1]
	var card: PanelContainer = sheet[2]
	layer.name = "MeltiewPlus"
	var previous := parent.get_viewport().gui_get_focus_owner()
	var dismiss := func():
		layer.queue_free()
		if is_instance_valid(previous):
			Chrome.restore_focus(previous)
	var outer := UI.vbox(9)
	card.add_child(outer)
	var head := UI.hbox(7)
	outer.add_child(head)
	var title := Chrome.prose(L.t("plus_title"), 21, Chrome.TEXT, "black")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Chrome.icon_button("close", L.t("close"), "flat", 34)
	close.name = "CloseMeltiewPlus"
	Chrome.escape(close)
	close.pressed.connect(dismiss)
	head.add_child(close)
	dim.set_meta("on_back", dismiss)
	UI.close_outside(dim, card, dismiss)
	outer.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var fit := func():
		scroll.custom_minimum_size.y = clampf(dim.size.y - 111.0, 60.0, 418.0)
	dim.resized.connect(fit)
	fit.call_deferred()
	var panel := PlusPanel.new()
	scroll.add_child(panel)
	close.grab_focus.call_deferred()
	return panel


static func open_buy_pieces(parent: Node) -> void:
	open_plus(parent)


static func check_pending_payment() -> void:
	await PlusAccount.check_pending(12)


static func record_daily_pieces(data: Dictionary, announce := false) -> void:
	PlusAccount.record_daily(data, announce)


static func announce_daily_pieces() -> void:
	PlusAccount.announce_daily()


static func sync_plus_presence(active: Variant) -> void:
	PlusAccount.sync_presence(active)


## Today's quests: progress, claim, and a button to go do it.
static func open_quests(parent: Node) -> void:
	var s := _sheet(parent, L.t("eco_quests"))
	var v: VBoxContainer = s[1]
	var layer: CanvasLayer = s[0]
	var draw := func(data: Dictionary, redraw: Callable) -> void:
		for c in v.get_children():
			c.queue_free()
		var note := UI.label(L.t("eco_daily_note", [int(data.get("daily_orbs", 15))]), 15, UI.MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(note)
		for q in data.get("quests", []):
			var card := UI.card(14, UI.BG_2, 18)
			var h := UI.hbox(12)
			card.add_child(h)
			h.add_child(Icon.make("orb", 30, ORB_COLOR))
			var col := UI.vbox(6)
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var title := UI.label(L.t("q_" + str(q.id)), 17, UI.TEXT, "bold")
			title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(title)
			var bar := ProgressBar.new()
			bar.show_percentage = false
			bar.custom_minimum_size.y = 10
			bar.max_value = float(q.target)
			bar.value = float(q.progress)
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color(0, 0, 0, 0.35)
			bg.set_corner_radius_all(5)
			var fg := StyleBoxFlat.new()
			fg.bg_color = ORB_COLOR
			fg.set_corner_radius_all(5)
			bar.add_theme_stylebox_override("background", bg)
			bar.add_theme_stylebox_override("fill", fg)
			col.add_child(bar)
			h.add_child(col)
			var done: bool = float(q.progress) >= float(q.target)
			if q.claimed:
				h.add_child(UI.label(L.t("eco_claimed"), 15, UI.MUTED, "bold"))
			elif done:
				var b := UI.button(L.t("eco_claim", [int(q.reward)]), "primary", 44)
				var qid := str(q.id)
				b.pressed.connect(func():
					b.disabled = true
					var r := await Api.request("POST", "/api/quests/%s/claim" % qid)
					if r.ok:
						set_wallet(r.data.wallet)
						Sfx.play("coin")
						redraw.call(r.data, redraw)
					else:
						UI.toast(r.message, "error")
						b.disabled = false)
				h.add_child(b)
			else:
				var b := UI.button(L.t("eco_go", [int(q.reward)]), "ghost", 44)
				var go: Dictionary = q.go
				b.pressed.connect(func():
					layer.queue_free()
					_go(parent, go))
				h.add_child(b)
			v.add_child(card)
	v.add_child(Loading.spinner(30))
	var r := await Api.request("GET", "/api/quests")
	if not is_instance_valid(v):
		return
	if r.ok:
		set_wallet(r.data.wallet)
		draw.call(r.data, draw)
	else:
		UI.toast(r.message, "error")


static func _go(from: Node, go: Dictionary) -> void:
	var menu := from.get_tree().current_scene
	match str(go.get("type", "")):
		"place":
			if menu.has_method("open_place"):
				menu.open_place(str(go.id))
		"friends":
			if menu.has_method("open_page"):
				menu.open_page("friends")
		_:
			if menu.has_method("open_page"):
				menu.open_page("home")


## "Buy this gamepass?" Returns true if it was bought (or already owned).
static func gamepass_prompt(parent: Node, place_id: String, pass_id: int) -> bool:
	var r := await Api.request("GET", "/api/places/%s/passes" % place_id)
	var gp: Dictionary = {}
	for p in (r.data.get("passes", []) if r.ok else []):
		if int(p.id) == pass_id:
			gp = p
	if gp.is_empty():
		return false
	if gp.get("owned", false):
		return true
	var s := _sheet(parent, str(gp.name), 440.0)
	var layer: CanvasLayer = s[0]
	var v: VBoxContainer = s[1]
	var pic := TextureRect.new()
	pic.custom_minimum_size = Vector2(180, 180)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(pic)
	if str(gp.get("image", "")) != "":
		AssetCache.fetch(str(gp.image), func(t: Texture2D):
			if is_instance_valid(pic) and t:
				pic.texture = t)
	else:
		pic.custom_minimum_size = Vector2(0, 0)
	if str(gp.get("description", "")) != "":
		var d := UI.label(str(gp.description), 16, UI.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
	var bal := UI.hbox(6)
	bal.add_child(UI.label(L.t("eco_you_have"), 15, UI.MUTED))
	bal.add_child(Icon.make("piece", 18, PIECE_COLOR))
	bal.add_child(UI.label(pieces_text(), 15, UI.TEXT, "bold"))
	v.add_child(bal)
	var buy := UI.button(L.t("eco_buy_pass", [int(gp.price)]), "primary", 56)
	v.add_child(buy)
	var result := [null]
	buy.pressed.connect(func():
		buy.disabled = true
		var br := await Api.request("POST", "/api/passes/%d/buy" % pass_id)
		if br.ok:
			set_wallet(br.data.wallet)
			Sfx.play("coin")
			result[0] = true
		else:
			UI.toast(br.message, "error")
			buy.disabled = false)
	layer.tree_exiting.connect(func():
		if result[0] == null:
			result[0] = false)
	while result[0] == null:
		await parent.get_tree().process_frame
	if is_instance_valid(layer):
		layer.queue_free()
	return result[0]
