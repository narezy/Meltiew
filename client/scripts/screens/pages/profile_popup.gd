class_name ProfilePopup
extends CanvasLayer
## Modal card with another player's profile, live avatar and friend actions.

const Chrome := preload("res://scripts/ui/client_chrome.gd")

signal changed

var username := ""
var menu: Node
var _box: VBoxContainer
var _stage: AvatarStage
var _card: Control
var _caption: Label
var _caption_line: HBoxContainer
var _plus_mark: Label
var _close_button: Button
var _previous_focus: WeakRef
var _load_revision := 0


func _ready() -> void:
	layer = 58
	var focused := get_viewport().gui_get_focus_owner()
	if is_instance_valid(focused):
		_previous_focus = weakref(focused)
	var dim := ColorRect.new()
	dim.theme = Chrome.theme()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	_card = Chrome.card(14)
	center.add_child(_card)
	UI.close_outside(dim, _card, _close)
	var outer := UI.vbox(9)
	_card.add_child(outer)
	var header := UI.hbox(8)
	_caption_line = UI.hbox(7)
	_caption_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_caption_line)
	_caption = Chrome.prose(L.t("profile"), 23, Chrome.TEXT, "black")
	_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_caption_line.add_child(_caption)
	_close_button = Chrome.icon_button("close", L.t("close"), "flat", 34)
	Chrome.escape(_close_button)
	_close_button.pressed.connect(_close)
	header.add_child(_close_button)
	outer.add_child(header)
	outer.add_child(HSeparator.new())

	var row := BoxContainer.new()
	row.add_theme_constant_override("separation", 13)
	outer.add_child(row)
	var stage_bg := Chrome.card(0, Chrome.INK)
	row.add_child(stage_bg)
	_stage = AvatarStage.new()
	stage_bg.add_child(_stage)
	_stage.clicked.connect(func(): _stage.avatar.play("wave"))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(scroll)
	_box = UI.vbox(10)
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_box)
	var fit := func():
		var vp := get_viewport().get_visible_rect().size
		var compact := vp.x < 760.0
		var fit_height := clampf(vp.y - 113.0, 150.0, 514.0)
		row.vertical = compact
		stage_bg.custom_minimum_size = Vector2(0, minf(136.0, fit_height * 0.38)) if compact else Vector2(234, fit_height)
		scroll.custom_minimum_size.y = fit_height - stage_bg.custom_minimum_size.y - 13.0 if compact else fit_height
		_card.custom_minimum_size.x = minf(830.0, maxf(0.0, vp.x - 26.0))
	get_viewport().size_changed.connect(fit)
	fit.call()
	_close_button.grab_focus.call_deferred()
	_load()


func _close() -> void:
	queue_free()
	if _previous_focus != null:
		var old := _previous_focus.get_ref() as Control
		if is_instance_valid(old) and old.is_inside_tree() and old.is_visible_in_tree() and old.focus_mode != Control.FOCUS_NONE:
			old.grab_focus.call_deferred()


func _load() -> void:
	_caption.text = L.t("profile")
	_set_title_plus({})
	_load_revision += 1
	var revision := _load_revision
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_box.add_child(Loading.block(L.t("loading_profile"), 28))
	var r := await Api.request("GET", "/api/users/" + username.uri_encode())
	if not is_inside_tree() or revision != _load_revision:
		return
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	if not r.ok:
		_box.add_child(Chrome.prose(r.message))
		var retry := Chrome.button(L.t("retry"))
		retry.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		retry.pressed.connect(_load)
		_box.add_child(retry)
		return
	_render(r.data.user)


func _set_title_plus(user: Dictionary) -> void:
	if is_instance_valid(_plus_mark):
		_caption_line.remove_child(_plus_mark)
		_plus_mark.queue_free()
	_plus_mark = UI.plus_badge(user, 12)
	if _plus_mark:
		_caption_line.add_child(_plus_mark)
		_caption_line.move_child(_plus_mark, 0)


func _render(u: Dictionary) -> void:
	_stage.avatar.apply_user(u)
	_caption.text = str(u.display_name)
	_set_title_plus(u)
	var login := Chrome.label("@" + str(u.username), 14, Chrome.MUTED)
	var nametag := UI.role_badge(u)
	var names := UI.hbox(8)
	names.add_child(login)
	if nametag:
		names.add_child(nametag)
	_box.add_child(names)

	var st := FriendsPage.status_text(u)
	var srow := UI.hbox(8)
	srow.add_child(UI.dot(st[1], 10))
	srow.add_child(UI.label(st[0], 18, st[1], "bold"))
	_box.add_child(srow)

	var bio := str(u.get("bio", ""))
	var bl := Chrome.prose(bio if bio != "" else L.t("no_bio"), 15, Chrome.TEXT if bio != "" else Chrome.MUTED)
	bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(bl)

	var stats := _flow()
	stats.add_child(_stat(str(int(u.get("friends", 0))), L.plural(int(u.get("friends", 0)), "friends_word")))
	var joined := Time.get_date_dict_from_unix_time(int(float(u.get("created_at", 0)) / 1000.0))
	stats.add_child(_stat("%02d.%02d.%d" % [joined.day, joined.month, joined.year], L.t("member_since")))
	_box.add_child(stats)
	var friends_row := _flow()
	_box.add_child(friends_row)
	_load_friends(str(u.username), friends_row)
	var badges_row := _flow()
	_box.add_child(badges_row)
	_load_badges(str(u.username), badges_row)
	var comm_row := _flow()
	_box.add_child(comm_row)
	_show_communities(u.get("communities", []), comm_row)
	var places_row := UI.vbox(6)
	_box.add_child(places_row)
	_load_places(str(u.username), places_row)
	_box.add_child(UI.spacer(false))

	var actions := _flow()
	_box.add_child(actions)
	var is_me := int(u.id) == int(Session.user.get("id", -1))
	var playing: Variant = u.get("playing")
	if playing is Dictionary and not is_me:
		var join := Chrome.button(L.t("join_friend"), "primary", 36)
		join.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		join.pressed.connect(func():
			_close()
			if menu and menu.has_method("play"):
				menu.play(str(playing.server_id), str(playing.get("game", "playground"))))
		actions.add_child(join)
	if is_me:
		return
	var rel := str(u.get("relation", "none"))
	if rel != "blocked" and menu and menu.has_method("open_messages"):
		var dm := Chrome.button(L.t("message"), "surface", 36)
		dm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dm.pressed.connect(func():
			_close()
			menu.open_messages(u))
		actions.add_child(dm)
	var more := _flow()
	_box.add_child(more)
	var report := Chrome.button(L.t("report"), "flat", 40)
	report.add_theme_font_size_override("font_size", 15)
	report.pressed.connect(func(): UI.report(self, u))
	more.add_child(report)
	if rel != "blocked":
		var label: String = {"friends": L.t("remove_friend"), "outgoing": L.t("cancel_request"), "incoming": L.t("accept_request")}.get(rel, L.t("add_friend"))
		var variant: String = {"friends": "ghost", "outgoing": "ghost", "incoming": "primary"}.get(rel, "primary")
		var path: String = {"friends": "/api/friends/remove", "outgoing": "/api/friends/remove", "incoming": "/api/friends/accept"}.get(rel, "/api/friends/request")
		actions.add_child(_action_button(label, variant, path, u))
	var block_path := "/api/blocks/remove" if rel == "blocked" else "/api/blocks/add"
	var block := _action_button(L.t("unblock") if rel == "blocked" else L.t("block"), "ghost", block_path, u)
	block.size_flags_horizontal = Control.SIZE_FILL
	block.custom_minimum_size.y = 40
	block.add_theme_font_size_override("font_size", 15)
	more.add_child(block)


func _action_button(text: String, variant: String, path: String, u: Dictionary) -> Button:
	var b := Chrome.button(text, variant, 36)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func():
		if path == "/api/blocks/add":
			var sure: bool = await Chrome.confirm(self, L.t("block_q", [u.display_name]), L.t("block_body"), L.t("block"), true)
			if not sure:
				return
		b.disabled = true
		var r := await Api.request("POST", path, {"user_id": u.id})
		if not is_inside_tree():
			return
		if r.ok:
			Sfx.play("pop")
			var toast_key: String = {"friends": "now_friends", "outgoing": "request_sent", "blocked": "blocked_done"}.get(str(r.data.relation), "done")
			UI.toast(L.t(toast_key), "ok")
			changed.emit()
			for c in _box.get_children():
				c.queue_free()
			_load()
		else:
			b.disabled = false
			UI.toast(r.message, "error"))
	return b


## Friends preview: up to 7 busts, or a note when the list is hidden.
func _load_friends(username: String, row: HFlowContainer) -> void:
	var spin := Loading.spinner(26)
	row.add_child(spin)
	var r := await Api.request("GET", "/api/users/%s/friends" % username.uri_encode())
	if not is_instance_valid(row):
		return
	spin.queue_free()
	if not r.ok:
		return
	if r.data.hidden:
		row.add_child(UI.label(L.t("friends_hidden"), 15, UI.MUTED))
		return
	var list: Array = r.data.friends
	for i in mini(list.size(), 7):
		var f: Dictionary = list[i]
		var b := UI.avatar_badge(f, 40)
		b.mouse_filter = Control.MOUSE_FILTER_STOP
		b.tooltip_text = str(f.display_name)
		Chrome.tap(b, func():
			self.username = str(f.username)
			_load(), str(f.display_name))
		row.add_child(b)
	if list.size() > 7:
		row.add_child(UI.label("+%d" % (list.size() - 7), 16, UI.MUTED, "bold"))


## Badges from places: a strip of the newest ones; tap for all of them.
## Their communities: little emblems; tapping one opens it.
func _show_communities(list: Array, row: HFlowContainer) -> void:
	if list.is_empty():
		return
	row.add_child(UI.label(L.t("pf_communities", [list.size()]), 15, UI.MUTED, "bold"))
	for c in list.slice(0, 6):
		var e := CommunitiesPage.emblem(c, 38)
		e.mouse_filter = Control.MOUSE_FILTER_STOP
		e.tooltip_text = "%s · %s" % [str(c.name), CommunitiesPage.role_name(c.get("role_name", ""))]
		var cid := int(c.id)
		Chrome.tap(e, func():
			_close()
			if menu and menu.has_method("open_community"):
				menu.open_community(cid), str(c.name))
		row.add_child(e)


## Their places (the ones you may see): small covers with names; tapping opens the place.
func _load_places(username: String, row: VBoxContainer) -> void:
	var r := await Api.request("GET", "/api/users/%s/places" % username.uri_encode())
	if not r.ok or not is_instance_valid(row) or r.data.places.is_empty():
		return
	var all: Array = r.data.places
	var col := UI.vbox(6)
	col.add_child(UI.label(L.t("pf_places", [all.size()]), 15, UI.MUTED, "bold"))
	var tiles := _flow()
	col.add_child(tiles)
	row.add_child(col)
	for p in all.slice(0, 4):
		var tile := UI.vbox(4)
		tile.custom_minimum_size.x = 112
		tile.mouse_filter = Control.MOUSE_FILTER_STOP
		var cover := RoundedImage.new(null, 10)
		cover.custom_minimum_size = Vector2(112, 63)
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(cover)
		var image_ref: WeakRef = weakref(cover)
		AssetCache.fetch(str(p.get("cover", "")), func(t):
			var target: RoundedImage = image_ref.get_ref()
			if target:
				target.texture = t)
		var n := UI.label(L.field(p, "name"), 14, UI.TEXT, "bold")
		n.clip_text = true
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		n.custom_minimum_size.x = 112
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(n)
		var pid := str(p.id)
		Chrome.tap(tile, func():
			_close()
			if menu and menu.has_method("open_place"):
				menu.open_place(pid), n.text)
		tiles.add_child(tile)


func _load_badges(username: String, row: HFlowContainer) -> void:
	var r := await Api.request("GET", "/api/users/%s/badges" % username.uri_encode())
	if not r.ok or not is_instance_valid(row) or r.data.badges.is_empty():
		return
	var all: Array = r.data.badges
	row.add_child(UI.label(L.t("bg_count", [all.size()]), 15, UI.MUTED, "bold"))
	for b in all.slice(0, 7):
		var pic := TextureRect.new()
		pic.custom_minimum_size = Vector2(38, 38)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.tooltip_text = str(b.name)
		row.add_child(pic)
		if str(b.get("image", "")) != "":
			var wr: WeakRef = weakref(pic)
			AssetCache.fetch(str(b.image), func(t: Texture2D):
				var p: TextureRect = wr.get_ref()
				if p and t:
					p.texture = t)
		else:
			pic.add_child(Icon.make("star", 38, UI.ACCENT))
	var more := Chrome.button(L.t("bg_all"), "ghost", 38)
	more.add_theme_font_size_override("font_size", 14)
	more.pressed.connect(func(): _all_badges(username, all))
	row.add_child(more)


func _all_badges(username: String, all: Array) -> void:
	var sheet := Chrome.dialog(self, 700.0, 72)
	var layer_ : CanvasLayer = sheet[0]
	var dim: Control = sheet[1]
	var panel: Control = sheet[2]
	var resize := func():
		panel.custom_minimum_size.y = minf(540.0, maxf(160.0, dim.size.y - 30.0))
	dim.resized.connect(resize)
	resize.call()
	UI.close_outside(dim, panel, layer_.queue_free)
	var v := UI.vbox(9)
	panel.add_child(v)
	var head := UI.hbox(8)
	var tl := Chrome.prose(L.t("bg_of", [username]), 20, Chrome.TEXT, "black")
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tl)
	var close := Chrome.icon_button("close", L.t("close"), "flat", 34)
	Chrome.escape(close)
	close.pressed.connect(layer_.queue_free)
	head.add_child(close)
	v.add_child(head)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var grid := BadgeGrid.make(all, true)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(grid)
	close.grab_focus.call_deferred()


func _stat(value: String, caption: String) -> Control:
	var c := Chrome.card(9, Chrome.RAIL)
	var v := UI.vbox(0)
	c.add_child(v)
	v.add_child(UI.label(value, 22, UI.TEXT, "black"))
	v.add_child(UI.label(caption, 15, UI.MUTED))
	return c


func _flow() -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 6)
	return flow
