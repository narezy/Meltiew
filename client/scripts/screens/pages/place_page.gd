class_name PlacePage
extends ScrollContainer
## A place's page: cover, author, rating (likes/dislikes), stats, Play, and servers at the bottom.

const Style := preload("res://scripts/ui/world_library_style.gd")

const LOCAL_COVERS := {"playground": "res://assets/playground_cover.png"}
const LOCAL_SQUARES := {"playground": "res://assets/playground_square.png"}

static var _cover_cache := {}

var place_id := "playground"
var _place: Dictionary = {}
var _root: VBoxContainer
var _vote_box: HFlowContainer
var _servers_box: VBoxContainer
var _comments_box: VBoxContainer
var _comments: Array = []
var _comments_more := false
var _stats_box: HFlowContainer
var _cover: RoundedImage
var _artwork: PanelContainer
var _timer: Timer
var _hero: BoxContainer
var _save_button: Button
var _detail_loading := false
var _save_busy := false
var _vote_busy := false
var _save_epoch := 0
var _vote_epoch := 0


static func cover_for(p: Dictionary) -> Texture2D:
	var id := str(p.get("id", ""))
	if LOCAL_COVERS.has(id):
		return load(LOCAL_COVERS[id])
	return _cover_cache.get(id)


static func rating_text(p: Dictionary) -> String:
	var likes := int(p.get("likes", 0))
	var total := likes + int(p.get("dislikes", 0))
	if total == 0:
		return "—"
	return "%d%%" % roundi(100.0 * likes / total)


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root = UI.vbox(20)
	_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_root)
	_root.add_child(Loading.block(L.t("loading")))
	_timer = Timer.new()
	_timer.wait_time = 8.0
	_timer.autostart = true
	_timer.timeout.connect(_load)
	add_child(_timer)
	resized.connect(_fit_hero)
	get_v_scroll_bar().visibility_changed.connect(_fit_hero)
	_load()


func _menu() -> Node:
	return get_meta("menu")


func refresh() -> void:
	_load()


func _load() -> void:
	if _detail_loading:
		return
	_detail_loading = true
	var save_epoch := _save_epoch
	var vote_epoch := _vote_epoch
	var r := await Api.request("GET", "/api/places/" + place_id.uri_encode())
	_detail_loading = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if not r.ok:
		if _place.is_empty():
			Style.clear(_root)
			_root.add_child(Loading.error_block(r.message, func():
				Style.clear(_root)
				_root.add_child(Loading.block(L.t("loading")))
				_load()))
		return
	var first := _place.is_empty()
	var incoming: Dictionary = r.data.place
	if not first and (save_epoch != _save_epoch or _save_busy):
		incoming["saved"] = bool(_place.get("saved", false))
	if not first and (vote_epoch != _vote_epoch or _vote_busy):
		for key in ["likes", "dislikes", "my_vote"]:
			incoming[key] = _place.get(key, 0)
	var stats_changed := first or ["playing", "visits", "likes", "dislikes"].any(func(key): return _place.get(key) != incoming.get(key))
	var votes_changed := first or ["likes", "dislikes", "my_vote"].any(func(key): return _place.get(key) != incoming.get(key))
	_place = incoming
	if first:
		_build()
	_sync_save()
	if stats_changed:
		_render_stats()
	if votes_changed:
		_render_votes()
	_render_servers(r.data.get("servers", []))


func _build() -> void:
	Style.clear(_root)
	var back := Style.button("‹  " + L.t("back"), "rail", 40)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func(): _menu().go_back())
	_root.add_child(back)

	_hero = BoxContainer.new()
	_hero.vertical = true
	_hero.add_theme_constant_override("separation", 22)
	_root.add_child(_hero)
	_artwork = Style.artwork(10)
	_artwork.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_hero.add_child(_artwork)
	_cover = RoundedImage.new(cover_for(_place), 13)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_artwork.add_child(_cover)
	if _cover.texture == null:
		var cover_ref: WeakRef = weakref(_cover)
		var id := place_id
		AssetCache.fetch(str(_place.get("cover", "")), func(tex: Texture2D):
			var target: RoundedImage = cover_ref.get_ref()
			if tex != null and target:
				_cover_cache[id] = tex
				target.texture = tex)

	var info := UI.vbox(10)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero.add_child(info)
	var title_row := UI.hbox(10)
	var sq_path: String = LOCAL_SQUARES.get(place_id, "")
	var sq_ref := str(_place.get("cover_square", ""))
	if sq_path != "" or sq_ref != "":
		var sq := RoundedImage.new(load(sq_path) if sq_path != "" else null, 12)
		sq.custom_minimum_size = Vector2(58, 58)
		sq.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		title_row.add_child(sq)
		if sq.texture == null:
			var thumbnail: WeakRef = weakref(sq)
			AssetCache.fetch(sq_ref, func(tex: Texture2D):
				var target: RoundedImage = thumbnail.get_ref()
				if tex != null and target:
					target.texture = tex)
	var title := UI.label(L.field(_place, "name"), 31, Style.TEXT, "black")
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	info.add_child(title_row)

	var author: Dictionary = _place.get("author", {})
	var by := UI.hbox(7)
	by.add_child(UI.label(L.t("by"), 15, Style.MUTED))
	if int(author.get("id", 0)) > 0:
		by.add_child(UI.avatar_badge(author, 28))
	var author_name := UI.label(str(author.get("display_name", "")), 16, Style.TEXT, "bold")
	author_name.clip_text = true
	author_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	author_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	by.add_child(author_name)
	info.add_child(by)
	if int(author.get("id", 0)) > 0:
		Style.tap(by, func(): _menu().show_profile(str(author.get("username", ""))), author_name.text)

	_stats_box = _flow(14)
	info.add_child(_stats_box)
	var actions := _flow(9)
	var play := Style.button("▶  " + L.t("play"), "primary", 52)
	play.custom_minimum_size.x = 112
	play.add_theme_font_size_override("font_size", 19)
	play.pressed.connect(func():
		Session.set_meta("pending_place", _place)
		_menu().play("auto", place_id))
	actions.add_child(play)
	_save_button = Style.button("", "surface", 52)
	_save_button.pressed.connect(_toggle_saved)
	actions.add_child(_save_button)
	info.add_child(actions)
	var hint := UI.label(L.t("play_hint"), 14, Style.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(hint)
	_vote_box = _flow(7)
	info.add_child(_vote_box)
	if str(_place.get("kind", "")) == "studio" and int(author.get("id", 0)) != int(Session.user.get("id", -1)):
		var rep := Style.button(L.t("report_place_title"), "rail", 36)
		rep.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		rep.add_theme_color_override("font_color", Style.DANGER)
		rep.pressed.connect(func(): UI.report(self, author, {"place_id": place_id}))
		info.add_child(rep)

	var about := Style.card(16)
	var av := UI.vbox(7)
	about.add_child(av)
	av.add_child(UI.label(L.t("about_place"), 22, Style.TEXT, "black"))
	var desc := UI.label(L.field(_place, "description"), 17, Style.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	av.add_child(desc)
	var created := Time.get_date_dict_from_unix_time(int(float(_place.get("created_at", 0)) / 1000.0))
	av.add_child(UI.label(L.t("created_on", ["%02d.%02d.%d" % [created.day, created.month, created.year]]), 14, Style.MUTED))
	_root.add_child(about)

	var sh := _flow(10)
	var server_title := UI.label(L.t("servers_title"), 23, Style.TEXT, "black")
	server_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sh.add_child(server_title)
	sh.add_child(UI.spacer())
	var create := Style.button(L.t("new_server"), "surface", 42)
	create.pressed.connect(func(): _menu().play("new", place_id))
	sh.add_child(create)
	_root.add_child(sh)
	_servers_box = UI.vbox(8)
	_root.add_child(_servers_box)
	if str(_place.get("kind", "")) == "studio":
		var passes := UI.vbox(10)
		_root.add_child(passes)
		_load_passes(passes)
		var badges := UI.vbox(10)
		_root.add_child(badges)
		_load_badges(badges)
	_comments_box = UI.vbox(10)
	_root.add_child(_comments_box)
	_load_comments()
	_fit_hero.call_deferred()


static func _flow(gap: int) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", gap)
	flow.add_theme_constant_override("v_separation", gap)
	return flow


func _fit_hero() -> void:
	if not is_instance_valid(_hero):
		return
	var scrollbar := get_v_scroll_bar()
	var width := size.x - (scrollbar.size.x if scrollbar.visible else 0.0) - 2.0
	_hero.vertical = width < 720.0
	var art_width := maxf(width, 120.0) if _hero.vertical else clampf(width * 0.48, 320.0, 530.0)
	_artwork.custom_minimum_size = Vector2(0.0 if _hero.vertical else art_width, roundf(art_width * 9.0 / 16.0))


func _sync_save() -> void:
	if not is_instance_valid(_save_button):
		return
	var saved := bool(_place.get("saved", false))
	var action := L.t("place_unsave_action" if saved else "place_save_action")
	_save_button.text = L.t("saving") if _save_busy else ("✓  " if saved else "+  ") + action
	_save_button.tooltip_text = action
	_save_button.accessibility_name = action
	_save_button.disabled = _save_busy


func _toggle_saved() -> void:
	if _save_busy or _place.is_empty():
		return
	var was_saved := bool(_place.get("saved", false))
	var restore_focus := _save_button.has_focus()
	_save_busy = true
	_save_epoch += 1
	_sync_save()
	var path := "/api/places/%s/saved" % place_id.uri_encode()
	var r := await Api.request("DELETE" if was_saved else "PUT", path)
	_save_busy = false
	_save_epoch += 1
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if r.ok:
		_place["saved"] = bool(r.data.get("saved", not was_saved))
	else:
		UI.toast(r.message, "error")
	_sync_save()
	if restore_focus and get_viewport().gui_get_focus_owner() == null:
		_save_button.grab_focus()


func _chip(icon: String, text: String) -> Control:
	var detail := UI.hbox(5)
	detail.add_child(Icon.make(icon, 16, Style.MUTED))
	detail.add_child(UI.label(text, 15, Style.MUTED, "bold"))
	return detail


func _render_stats() -> void:
	Style.clear(_stats_box)
	_stats_box.add_child(_chip("users", L.t("n_playing", [int(_place.playing)])))
	_stats_box.add_child(_chip("eye", L.t("n_visits", [int(_place.visits)])))
	_stats_box.add_child(_chip("heart", L.t("rating", [rating_text(_place)])))


func _render_votes() -> void:
	Style.clear(_vote_box)
	var mine := int(_place.get("my_vote", 0))
	for spec in [[1, "like", int(_place.likes)], [-1, "dislike", int(_place.dislikes)]]:
		var on: bool = mine == spec[0]
		var b := Style.button("    " + str(spec[2]), "surface", 40)
		b.tooltip_text = L.t(spec[1])
		b.toggle_mode = true
		b.button_pressed = on
		b.custom_minimum_size.x = 72
		var ic := Icon.make(spec[1], 16, Style.ACCENT if on else Style.MUTED)
		ic.position = Vector2(11, 12)
		b.add_child(ic)
		var value: int = 0 if on else spec[0]
		b.pressed.connect(func(): _vote(value))
		_vote_box.add_child(b)
	# Like ratio bar.
	var likes := float(_place.likes)
	var total := likes + float(_place.dislikes)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = likes / total if total > 0 else 0.0
	bar.custom_minimum_size = Vector2(84, 7)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bg := StyleBoxFlat.new()
	bg.bg_color = Style.LINE
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Style.MUTED
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	_vote_box.add_child(bar)


func _vote(value: int) -> void:
	if _vote_busy:
		return
	_vote_busy = true
	_vote_epoch += 1
	var r := await Api.request("POST", "/api/places/%s/vote" % place_id.uri_encode(), {"value": value})
	_vote_busy = false
	_vote_epoch += 1
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if r.ok:
		for key in ["likes", "dislikes", "my_vote"]:
			_place[key] = r.data.place.get(key, 0)
		Sfx.play("pop")
		_render_stats()
	else:
		UI.toast(r.message, "error")
	_render_votes()


func _render_servers(servers: Array) -> void:
	if _servers_box.has_meta("servers") and _servers_box.get_meta("servers") == servers:
		return
	_servers_box.set_meta("servers", servers.duplicate(true))
	Style.clear(_servers_box)
	if servers.is_empty():
		var e := Style.card(16)
		var l := UI.label(L.t("no_servers"), 17, Style.MUTED)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		e.add_child(l)
		_servers_box.add_child(e)
		return
	for s in servers:
		_servers_box.add_child(_server_row(s))


func _server_row(s: Dictionary) -> Control:
	var c := Style.card(12)
	var row := UI.hbox(10)
	c.add_child(row)
	var col := UI.vbox(4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := UI.label(L.field(s, "name"), 18, Style.TEXT, "bold")
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(name_label)
	var friends: Array = s.get("friends", [])
	var sub := L.t("friends_here", [", ".join(friends)]) if friends.size() > 0 else L.t("server_id", [s.id])
	var sub_label := UI.label(sub, 14, Style.TEXT if friends.size() > 0 else Style.MUTED)
	sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(sub_label)
	row.add_child(col)
	var players := int(s.players)
	var max_p := int(s.max_players)
	var meter := UI.vbox(6)
	meter.custom_minimum_size.x = 64
	meter.alignment = BoxContainer.ALIGNMENT_CENTER
	var ml := UI.label("%d / %d" % [players, max_p], 17, UI.TEXT, "bold")
	ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	meter.add_child(ml)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = max_p
	bar.value = players
	bar.custom_minimum_size.y = 10
	var bg := StyleBoxFlat.new()
	bg.bg_color = Style.INK
	bg.set_corner_radius_all(5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Style.DANGER if players >= max_p else Style.MUTED
	fill.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	meter.add_child(bar)
	row.add_child(meter)
	var full := players >= max_p
	var join := Style.button(L.t("full") if full else L.t("join"), "surface" if full else "primary", 42)
	join.custom_minimum_size.x = 76
	join.disabled = full
	join.pressed.connect(func(): _menu().play(str(s.id), place_id))
	row.add_child(join)
	return c


# --- comments ------------------------------------------------------------------------

func _load_comments(more := false) -> void:
	var path := "/api/places/%s/comments" % place_id.uri_encode()
	if more and not _comments.is_empty():
		path += "?before=%d" % int(_comments[-1].id)
	var r := await Api.request("GET", path)
	if not is_inside_tree() or not r.ok:
		return
	var list: Array = r.data.comments
	_comments = _comments + list if more else list
	_comments_more = list.size() >= 30
	_render_comments(bool(r.data.enabled), bool(r.data.can_post))


func _render_comments(enabled: bool, can_post: bool) -> void:
	for c in _comments_box.get_children():
		c.queue_free()
	_comments_box.add_child(UI.label(L.t("comments"), 24, UI.TEXT, "black"))
	if not enabled:
		_comments_box.add_child(UI.label(L.t("comments_off"), 17, UI.MUTED))
		return
	if can_post:
		var row := UI.hbox(10)
		var input := UI.input(L.t("comment_placeholder"))
		input.max_length = 500
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(input)
		var send := UI.button(L.t("send"), "primary", 52)
		row.add_child(send)
		var post := func(_t = ""):
			var text := input.text.strip_edges()
			if text == "":
				return
			send.disabled = true
			var r := await Api.request("POST", "/api/places/%s/comments" % place_id.uri_encode(), {"text": text})
			send.disabled = false
			if not r.ok:
				UI.toast(r.message, "error")
				return
			_comments.push_front(r.data.comment)
			_render_comments(enabled, can_post)
		send.pressed.connect(post)
		input.text_submitted.connect(post)
		_comments_box.add_child(row)
	else:
		_comments_box.add_child(UI.label(L.t("comments_too_young"), 16, UI.MUTED))
	if _comments.is_empty():
		_comments_box.add_child(UI.label(L.t("no_comments"), 17, UI.MUTED))
	for c in _comments:
		_comments_box.add_child(_comment_row(c, enabled, can_post))
	if _comments_more:
		var more := UI.button(L.t("load_more"), "ghost", 44)
		more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		more.pressed.connect(func(): _load_comments(true))
		_comments_box.add_child(more)


func _comment_row(c: Dictionary, enabled: bool, can_post: bool) -> Control:
	var card := Style.card(16)
	var row := UI.hbox(12)
	card.add_child(row)
	var author: Dictionary = c.author
	var badge := UI.avatar_badge(author, 40)
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(badge)
	UI.on_tap(badge, func(): _menu().show_profile(str(author.username)))
	var col := UI.vbox(4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := UI.hbox(8)
	head.add_child(UI.name_row(author, 16))
	head.add_child(UI.label(UI.relative_time(float(c.created_at)), 13, UI.MUTED))
	col.add_child(head)
	var body := UI.label(str(c.body), 16, UI.TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(body)
	row.add_child(col)
	# Small actions in a row, top right, so the comment stays as tall as its text.
	var actions := UI.hbox(4)
	actions.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if c.get("can_delete", false):
		var del := UI.button(L.t("delete"), "flat", 28)
		del.add_theme_font_size_override("font_size", 13)
		del.pressed.connect(func():
			if not await UI.confirm(self, L.t("delete_comment_q"), str(c.body).left(80), L.t("delete"), true):
				return
			var r := await Api.request("DELETE", "/api/places/%s/comments/%d" % [place_id.uri_encode(), int(c.id)])
			if r.ok:
				_comments.erase(c)
				_render_comments(enabled, can_post)
			else:
				UI.toast(r.message, "error"))
		actions.add_child(del)
	if int(author.get("id", 0)) != int(Session.user.get("id", -1)):
		var rep := UI.button(L.t("report"), "flat", 28)
		rep.add_theme_font_size_override("font_size", 13)
		rep.add_theme_color_override("font_color", Style.DANGER)
		rep.pressed.connect(func(): UI.report(self, author, {"comment_id": int(c.id)}))
		actions.add_child(rep)
	row.add_child(actions)
	return card


## Badges this place gives out: the ones you have are bright, the rest dimmed.
func _load_badges(box: VBoxContainer) -> void:
	var r := await Api.request("GET", "/api/places/%s/badges" % place_id)
	if not r.ok or not is_instance_valid(box) or r.data.badges.is_empty():
		return
	box.add_child(UI.label(L.t("bg_title"), 24, UI.TEXT, "black"))
	box.add_child(BadgeGrid.make(r.data.badges, false))


## Gamepasses sold in this place: picture, name, price, buy.
func _load_passes(box: VBoxContainer) -> void:
	var r := await Api.request("GET", "/api/places/%s/passes" % place_id)
	if not r.ok or not is_instance_valid(box) or r.data.passes.is_empty():
		return
	for c in box.get_children():
		c.queue_free()
	box.add_child(UI.label(L.t("eco_passes"), 24, UI.TEXT, "black"))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 12)
	flow.add_theme_constant_override("v_separation", 12)
	box.add_child(flow)
	for p in r.data.passes:
		var card := Style.card(12)
		card.custom_minimum_size.x = 190
		var v := UI.vbox(8)
		card.add_child(v)
		var pic := TextureRect.new()
		pic.custom_minimum_size = Vector2(166, 166)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		v.add_child(pic)
		if str(p.get("image", "")) != "":
			var image_ref: WeakRef = weakref(pic)
			AssetCache.fetch(str(p.image), func(t: Texture2D):
				var target: TextureRect = image_ref.get_ref()
				if target and t:
					target.texture = t)
		var name := UI.label(str(p.name), 17, UI.TEXT, "bold")
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name.custom_minimum_size.x = 166
		v.add_child(name)
		if p.get("owned", false):
			v.add_child(UI.label(L.t("eco_owned"), 15, Style.MUTED, "bold"))
		else:
			var b := Style.button(L.t("eco_buy_pass", [int(p.price)]), "surface", 44)
			b.add_theme_font_size_override("font_size", 15)
			var pid := int(p.id)
			b.pressed.connect(func():
				if await Economy.gamepass_prompt(self, place_id, pid):
					_load_passes(box))
			v.add_child(b)
		flow.add_child(card)
