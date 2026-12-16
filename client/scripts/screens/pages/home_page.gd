class_name HomePage
extends ScrollContainer
## Home: friends who are online, and the grid of places to play.

const Style := preload("res://scripts/ui/world_library_style.gd")
const GAP := 16
const CARD_MIN := 270.0

var view_state := {}

var _places_box: GridContainer
var _place_message: VBoxContainer
var _result_title: Label
var _people_section: Control
var _people_box: HBoxContainer
var _friends_box: HBoxContainer
var _friends_section: Control
var _friends_count: Label
var _recent_section: Control
var _recent_box: HBoxContainer
var _search: LineEdit
var _search_timer: Timer
var _timer: Timer
var _search_spinner: Control
var _resume: Button
var _resume_place: Dictionary = {}
var _tabs: Dictionary = {}
var _saved_only := false
var _generation := 0
var _loading := false
var _friends_loading := false
var _recent_loading := false
var _loaded := false
var _results: Array = []
var _drawn: Array = []
var _drawn_once := false
var _friend_count := 0
var _recent_count := 0
var _people_count := 0
var _sort := 0


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_saved_only = bool(view_state.get("saved_only", false))
	_sort = int(view_state.get("sort", 0))
	var root := UI.vbox(18)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(root)
	root.add_child(_heading())
	root.add_child(_library_controls())

	_recent_section = UI.vbox(8)
	var recent_head := _flow(8)
	var recent_title := UI.label(L.t("recently_played"), 21, Style.TEXT, "black")
	recent_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	recent_head.add_child(recent_title)
	recent_head.add_child(UI.spacer())
	_resume = _resume_button()
	recent_head.add_child(_resume)
	_recent_section.add_child(recent_head)
	_recent_box = _shelf(_recent_section, 126)
	root.add_child(_recent_section)
	_friends_section = UI.vbox(8)
	var heading := _flow(8)
	heading.add_child(UI.label(L.t("nav_friends"), 21, Style.TEXT, "black"))
	_friends_count = UI.label("", 15, Style.MUTED, "bold")
	_friends_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(_friends_count)
	_friends_section.add_child(heading)
	_friends_box = _shelf(_friends_section, 120)
	root.add_child(_friends_section)
	_people_section = UI.vbox(8)
	_people_section.add_child(UI.label(L.t("players"), 21, Style.TEXT, "black"))
	_people_box = _shelf(_people_section, 120)
	root.add_child(_people_section)

	_result_title = UI.label("", 24, Style.TEXT, "black")
	root.add_child(_result_title)
	_place_message = UI.vbox(8)
	root.add_child(_place_message)
	_places_box = GridContainer.new()
	_places_box.add_theme_constant_override("h_separation", GAP)
	_places_box.add_theme_constant_override("v_separation", GAP)
	_places_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_places_box)
	resized.connect(_fit_places)
	get_v_scroll_bar().visibility_changed.connect(_fit_places)
	_sync_scope()

	_search_timer = Timer.new()
	_search_timer.one_shot = true
	_search_timer.wait_time = 0.28
	_search_timer.timeout.connect(_load_places)
	add_child(_search_timer)
	_search.text_changed.connect(_search_changed)
	_search.text_submitted.connect(func(_text: String):
		_search_timer.stop()
		_load_places())
	_timer = Timer.new()
	_timer.wait_time = 10.0
	_timer.autostart = true
	_timer.timeout.connect(refresh_data)
	add_child(_timer)
	refresh_data()


func _heading() -> Control:
	var row := UI.hbox(12)
	var headline := UI.label(L.t("hello_name", [Session.user.get("display_name", "")]), 30, Style.TEXT, "black")
	headline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	headline.clip_text = true
	headline.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(headline)
	var chips := Economy.chips(self)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chips)
	return row


func _resume_button() -> Button:
	var resume := Style.button("", "rail", 36)
	resume.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	resume.clip_text = true
	resume.custom_minimum_size.x = 212
	resume.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	resume.visible = false
	resume.pressed.connect(func():
		if not _resume_place.is_empty():
			Session.set_meta("pending_place", _resume_place)
			_menu().play("auto", str(_resume_place.get("id", "playground"))))
	return resume


func _library_controls() -> Control:
	var col := UI.vbox(7)
	var tabs := _flow(8)
	for saved in [false, true]:
		var button := Style.button(L.t("library_saved" if saved else "library_explore"), "tab", 38)
		button.toggle_mode = true
		tabs.add_child(button)
		_tabs[saved] = button
		button.pressed.connect(func(): _choose_scope(saved))
	tabs.add_child(UI.spacer())
	var sort := OptionButton.new()
	sort.add_theme_stylebox_override("normal", Style.box(Style.PANEL, 11, 9))
	sort.add_theme_stylebox_override("hover", Style.box(Style.RAISED, 11, 9))
	sort.add_theme_stylebox_override("pressed", Style.box(Style.ACTIVE, 11, 9))
	sort.add_theme_stylebox_override("focus", Style.ring())
	sort.add_theme_font_size_override("font_size", 15)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		sort.add_theme_color_override(state, Style.TEXT)
	var sort_popup := sort.get_popup()
	sort_popup.add_theme_stylebox_override("panel", Style.box(Style.PANEL, 11, 5))
	sort_popup.add_theme_stylebox_override("hover", Style.box(Style.ACTIVE, 8))
	sort_popup.add_theme_color_override("font_color", Style.TEXT)
	sort_popup.add_theme_color_override("font_hover_color", Style.ACCENT)
	for key in ["library_sort_default", "library_sort_active", "library_sort_name"]:
		sort.add_item(L.t(key))
	sort.select(_sort)
	sort.item_selected.connect(func(i: int):
		_sort = i
		view_state["sort"] = i
		if _loaded:
			_render_places())
	tabs.add_child(sort)
	col.add_child(tabs)
	var search_row := UI.hbox(10)
	_search = Style.search(L.t("search_everything"))
	_search.text = str(view_state.get("query", ""))
	search_row.add_child(_search)
	_search_spinner = Loading.spinner(22, Style.ACCENT)
	_search_spinner.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_search_spinner.visible = false
	search_row.add_child(_search_spinner)
	col.add_child(search_row)
	return col


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F and (event.ctrl_pressed or event.meta_pressed):
		_search.grab_focus()
		_search.select_all()
		get_viewport().set_input_as_handled()


static func _flow(separation: int) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", separation)
	flow.add_theme_constant_override("v_separation", separation)
	return flow


static func _shelf(section: Control, height: int) -> HBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.custom_minimum_size.y = height
	var row := UI.hbox(10)
	scroll.add_child(row)
	section.add_child(scroll)
	return row


func _menu() -> Node:
	return get_meta("menu")


func refresh() -> void:
	refresh_data()


func refresh_data() -> void:
	if _search_timer.is_stopped():
		_load_places()
	if _is_browsing():
		_load_friends()
		_load_recent()


func _is_browsing() -> bool:
	return not _saved_only and _search.text.strip_edges().is_empty()


func _sync_scope() -> void:
	_tabs[false].set_pressed_no_signal(not _saved_only)
	_tabs[true].set_pressed_no_signal(_saved_only)
	_search.placeholder_text = L.t("library_search_saved" if _saved_only else "search_everything")
	_search.accessibility_name = _search.placeholder_text
	_result_title.text = L.t("library_saved" if _saved_only else "places")
	_sync_shelves()


func _sync_shelves() -> void:
	var browsing := _is_browsing()
	_recent_section.visible = browsing and _recent_count > 0
	_friends_section.visible = browsing and _friend_count > 0
	_people_section.visible = not browsing and not _saved_only and _people_count > 0
	_resume.visible = browsing and not _resume_place.is_empty()


func _choose_scope(saved: bool) -> void:
	if saved == _saved_only:
		_sync_scope()
		return
	_saved_only = saved
	view_state["saved_only"] = saved
	_search_timer.stop()
	_invalidate()
	_sync_scope()
	refresh_data()


func _search_changed(text: String) -> void:
	view_state["query"] = text
	_invalidate()
	_sync_shelves()
	_search_timer.start()
	if _is_browsing():
		_load_friends()
		_load_recent()


func _invalidate() -> void:
	_generation += 1
	_loading = false
	_loaded = false
	_drawn_once = false
	_people_count = 0
	Style.clear(_places_box)
	Style.clear(_place_message)
	_search_spinner.visible = true


func _load_places() -> void:
	if _loading:
		return
	_loading = true
	_generation += 1
	var generation := _generation
	var query := _search.text.strip_edges()
	var saved := _saved_only
	var path := "/api/me/saved" if saved else "/api/places" + ("?q=" + query.uri_encode() if query != "" else "")
	if not _loaded and _place_message.get_child_count() == 0:
		_place_message.add_child(Loading.block(L.t("loading"), 28))
	if not saved and query.length() >= 2:
		_load_people(query, generation)
	var r := await Api.request("GET", path)
	if not is_inside_tree() or is_queued_for_deletion() or generation != _generation:
		return
	_loading = false
	_search_spinner.visible = false
	if not r.ok:
		if not _loaded:
			Style.clear(_place_message)
			_place_message.add_child(Loading.error_block(r.message, _load_places))
		return
	_loaded = true
	_results = r.data.get("places", [])
	if saved and query != "":
		var needle := query.to_lower()
		_results = _results.filter(func(p: Dictionary):
			var author: Dictionary = p.get("author", {})
			return (L.field(p, "name") + " " + str(author.get("display_name", "")) + " " + str(author.get("username", ""))).to_lower().contains(needle))
	_render_places()


func _load_people(query: String, generation: int) -> void:
	var r := await Api.request("GET", "/api/users/search?q=" + query.uri_encode())
	if is_inside_tree() and not is_queued_for_deletion() and generation == _generation:
		_render_people(r.data.get("users", []) if r.ok else [])


func _load_friends() -> void:
	if _friends_loading:
		return
	_friends_loading = true
	var r := await Api.request("GET", "/api/friends")
	_friends_loading = false
	if is_inside_tree() and not is_queued_for_deletion() and r.ok:
		_render_friends(r.data.get("friends", []))
		_menu().set_request_badge(r.data.get("incoming", []).size())


func _load_recent() -> void:
	if _recent_loading:
		return
	_recent_loading = true
	var r := await Api.request("GET", "/api/me/recent")
	_recent_loading = false
	if is_inside_tree() and not is_queued_for_deletion() and r.ok:
		_render_recent(r.data.get("places", []))


func _render_places() -> void:
	var places := _results.duplicate()
	if _sort == 1:
		places.sort_custom(func(a: Dictionary, b: Dictionary):
			var playing_a := int(a.get("playing", 0))
			var playing_b := int(b.get("playing", 0))
			return str(a.get("id", "")) < str(b.get("id", "")) if playing_a == playing_b else playing_a > playing_b)
	elif _sort == 2:
		places.sort_custom(func(a: Dictionary, b: Dictionary):
			var name_a := L.field(a, "name").to_lower()
			var name_b := L.field(b, "name").to_lower()
			return str(a.get("id", "")) < str(b.get("id", "")) if name_a == name_b else name_a < name_b)
	if _drawn_once and _drawn == places:
		return
	_drawn_once = true
	_drawn = places
	var focused := get_viewport().gui_get_focus_owner()
	var focus_id := str(focused.get_meta("place_id", "")) if focused != null and focused.get_parent() == _places_box else ""
	Style.clear(_place_message)
	Style.clear(_places_box)
	if places.is_empty():
		var card := Style.card(18)
		var message := L.t("library_empty_saved") if _saved_only and _search.text.strip_edges().is_empty() else L.t("no_places_found")
		var empty := UI.label(message, 17, Style.MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_child(empty)
		_place_message.add_child(card)
	for place: Dictionary in places:
		var id := str(place.get("id", ""))
		var card := place_card(place, func(): _menu().open_place(id))
		_places_box.add_child(card)
		if id == focus_id:
			card.grab_focus.call_deferred()
	_fit_places.call_deferred()


func _fit_places() -> void:
	# The scroll bar takes a strip on the right.
	var scrollbar := get_v_scroll_bar()
	fit_grid(_places_box, size.x - (scrollbar.size.x if scrollbar.visible else 0.0) - 2.0)


## Lays place cards in `grid` out in as many columns as fit in `w` pixels, each card
## as wide as its column (covers keep 16:9).
static func fit_grid(grid: GridContainer, w: float) -> void:
	if not is_instance_valid(grid) or w < 10.0:
		return
	var cols := maxi(1, int((w + GAP) / (CARD_MIN + GAP)))
	grid.columns = cols
	var card_w := floorf((w - GAP * (cols - 1)) / cols)
	for c in grid.get_children():
		if c is Control:
			resize_card(c, card_w)


## No fixed widths in the grid: a card that insists on its width makes the page as wide
## as the cards, not the other way round. The columns stretch; only the cover's height
## follows the column width.
static func resize_card(c: Control, card_w: float) -> void:
	c.custom_minimum_size.x = 0
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cover: Variant = c.get_meta("cover") if c.has_meta("cover") else null
	if cover is Control:
		cover.custom_minimum_size = Vector2(0, clampf(roundf(card_w * 9.0 / 16.0), 96.0, 264.0))
	for key in ["title", "by"]:
		if c.has_meta(key) and c.get_meta(key) is Control:
			(c.get_meta(key) as Control).custom_minimum_size.x = 0


static func place_card(p: Dictionary, on_open: Callable) -> Control:
	var c := Style.card(0, Color.TRANSPARENT, 10, Color.TRANSPARENT)
	c.custom_minimum_size.x = 280
	var id := str(p.get("id", ""))
	c.set_meta("place_id", id)
	var v := UI.vbox(9)
	c.add_child(v)
	var art := Style.artwork()
	art.custom_minimum_size = Vector2(0, 146)
	v.add_child(art)
	c.set_meta("cover", art)
	var cover := RoundedImage.new(PlacePage.cover_for(p), 12)
	if cover.texture == null:
		var cover_ref: WeakRef = weakref(cover)
		AssetCache.fetch(str(p.get("cover", "")), func(tex: Texture2D):
			var target: RoundedImage = cover_ref.get_ref()
			if tex and target:
				PlacePage._cover_cache[id] = tex
				target.texture = tex)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.add_child(cover)
	var info := UI.vbox(4)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(info)
	var title := UI.label(L.field(p, "name"), 20, Style.TEXT, "black")
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	c.set_meta("title", title)
	info.add_child(title)
	var author: Dictionary = p.get("author", {})
	var by := UI.label(str(author.get("display_name", "")), 14, Style.MUTED, "bold")
	by.clip_text = true
	by.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	c.set_meta("by", by)
	info.add_child(by)
	var stats := _flow(12)
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats.add_child(_stat_chip("users", L.t("n_playing", [int(p.get("playing", 0))]), Style.MUTED))
	stats.add_child(_stat_chip("heart", PlacePage.rating_text(p), Style.MUTED))
	if bool(p.get("saved", false)):
		stats.add_child(_stat_chip("check", L.t("saved"), Style.MUTED))
	info.add_child(stats)
	Style.tap(c, on_open, title.text)
	return c


static func _stat_chip(icon: String, text: String, color: Color) -> Control:
	var h := UI.hbox(5)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(Icon.make(icon, 14, color))
	h.add_child(UI.label(text, 13, color, "bold"))
	return h


func _render_people(users: Array) -> void:
	Style.clear(_people_box)
	_people_count = users.size()
	_sync_shelves()
	for u in users:
		# Strangers open their profile; only friends are joined with one tap.
		_people_box.add_child(_friend_chip(u, str(u.get("relation", "")) == "friends"))


## Carousel of all friends: playing first, then online, then offline.
## Tapping someone who is playing joins them; anyone else opens their profile.
func _render_friends(friends: Array) -> void:
	if friends == _friends_box.get_meta("friends", []):
		return
	_friends_box.set_meta("friends", friends.duplicate(true))
	Style.clear(_friends_box)
	_friend_count = friends.size()
	_sync_shelves()
	var online := friends.filter(func(f): return f.online).size()
	_friends_count.text = L.t("friends_online_n", [online, friends.size()])
	var ordered := friends.duplicate()
	ordered.sort_custom(func(a, b):
		var ra := 2 if a.get("playing") is Dictionary else (1 if a.online else 0)
		var rb := 2 if b.get("playing") is Dictionary else (1 if b.online else 0)
		if ra != rb:
			return ra > rb
		return str(a.display_name) < str(b.display_name))
	for f in ordered:
		_friends_box.add_child(_friend_chip(f))


func _friend_chip(f: Dictionary, can_join := true) -> Control:
	var playing: Variant = f.get("playing") if can_join else null
	var v := UI.vbox(4)
	v.custom_minimum_size.x = 92
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	var ring := PanelContainer.new()
	ring.mouse_filter = Control.MOUSE_FILTER_PASS
	ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_corner_radius_all(40)
	sb.set_border_width_all(2)
	sb.border_color = Style.ACCENT if playing is Dictionary else (Style.LINE if f.online else Color.TRANSPARENT)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	ring.add_theme_stylebox_override("panel", sb)
	var bust := UI.avatar_badge(f, 66)
	if not f.online:
		bust.modulate = Color(1, 1, 1, 0.5)
	ring.add_child(bust)
	v.add_child(ring)
	var name := UI.label(str(f.display_name), 14, UI.TEXT if f.online else UI.MUTED, "bold")
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.custom_minimum_size.x = 92
	v.add_child(name)
	if playing is Dictionary:
		var join := UI.label(L.t("join"), 13, Style.ACCENT, "black")
		join.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(join)
		Style.tap(v, func(): _menu().play(str(playing.server_id), str(playing.get("game", "playground"))), str(f.display_name))
	else:
		Style.tap(v, func(): _menu().show_profile(str(f.username)), str(f.display_name))
	return v


func _render_recent(places: Array) -> void:
	_recent_count = places.size()
	_resume_place = places.front() if not places.is_empty() else {}
	var resume_name := L.field(_resume_place, "name")
	_resume.text = "▶  " + L.t("library_resume") + " · " + resume_name
	_resume.tooltip_text = _resume.text
	_resume.accessibility_name = _resume.text
	_sync_shelves()
	var ids := places.map(func(p): return str(p.id))
	# Same list as before: keep the tiles (and their images) as they are.
	if ids == _recent_box.get_meta("ids", []):
		return
	_recent_box.set_meta("ids", ids)
	Style.clear(_recent_box)
	for p in places:
		_recent_box.add_child(_recent_tile(p))


func _recent_tile(p: Dictionary) -> Control:
	var tile := UI.vbox(6)
	tile.custom_minimum_size.x = 94
	var img := RoundedImage.new(null, 14)
	img.custom_minimum_size = Vector2(94, 94)
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(img)
	var id := str(p.id)
	var local: String = PlacePage.LOCAL_SQUARES.get(id, "")
	if local != "":
		img.texture = load(local)
	elif str(p.get("cover_square", "")) != "":
		var image_ref: WeakRef = weakref(img)
		AssetCache.fetch(str(p.cover_square), func(t):
			var target: RoundedImage = image_ref.get_ref()
			if target:
				target.texture = t)
	else:
		# No 1:1 icon: the middle of the wide cover.
		var image_ref: WeakRef = weakref(img)
		AssetCache.fetch(str(p.get("cover", "")), func(t: Texture2D):
			var target: RoundedImage = image_ref.get_ref()
			if t and target:
				target.texture = _square_crop(t))
	var name := UI.label(L.field(p, "name"), 15, UI.TEXT, "bold")
	name.custom_minimum_size.x = 94
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tile.add_child(name)
	Style.tap(tile, func(): _menu().open_place(id), name.text)
	return tile


static func _square_crop(t: Texture2D) -> Texture2D:
	var im := t.get_image()
	if im == null:
		return t
	var side := mini(im.get_width(), im.get_height())
	var rect := Rect2i((im.get_width() - side) / 2, (im.get_height() - side) / 2, side, side)
	return ImageTexture.create_from_image(im.get_region(rect))
