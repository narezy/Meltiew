extends Control
## Main hub: sidebar navigation + pages (home, friends, avatar, settings).

const Style := preload("res://scripts/ui/world_library_style.gd")
const Chrome := preload("res://scripts/ui/client_chrome.gd")

const PAGES := [
	{"id": "home", "title": "nav_home", "icon": "home"},
	{"id": "friends", "title": "nav_friends", "icon": "friends"},
	{"id": "communities", "title": "nav_communities", "icon": "group"},
	{"id": "avatar", "title": "nav_avatar", "icon": "avatar"},
	{"id": "shop", "title": "nav_shop", "icon": "shop"},
	{"id": "studio", "title": "nav_studio", "icon": "code"},
	{"id": "settings", "title": "nav_settings", "icon": "settings"},
]

static var last_page := "home"

static var _asked_birthday := false

var _nav_buttons := {}
var _nav_icons := {}
var _nav_rows := {}
var _home_state := {}
var _content: MarginContainer
var _pages: MarginContainer
var _banner: GiveawayBanner
var _page: Control
var _page_id := ""
var _badges := {}
var _side: PanelContainer
var _brand_label: Label
var _brand: HBoxContainer
var _nav_labels: Array[Label] = []
var _me_col: Control
var _compact := false
var _dm_user: Dictionary = {}
## Counts shown on Friends in the sidebar and on its Friends / Messages switch.
var _friend_count := 0
var _dm_count := 0
var _me_box: HBoxContainer
var _poll: Timer
var _side_box: VBoxContainer
var _side_gap: Control


func _ready() -> void:
	theme = Chrome.theme()
	set_meta("client_chrome", true)
	# A TV remote's Back walks back through the menu (see _notification), not out of the app.
	if Controls.tv:
		get_tree().quit_on_go_back = false
	add_child(Style.backdrop())
	var shell := Control.new()
	shell.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shell)
	add_child(KeyboardAvoider.new(shell))
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 0)
	shell.add_child(row)

	row.add_child(_build_sidebar())
	_content = MarginContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		_content.add_theme_constant_override("margin_" + side, 28)
	_content.add_theme_constant_override("margin_left", 32)
	row.add_child(_content)
	# The owner's giveaway (when there is one) above whichever page is open.
	var col := UI.vbox(12)
	_content.add_child(col)
	_banner = GiveawayBanner.new()
	col.add_child(_banner)
	_pages = MarginContainer.new()
	_pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_pages)

	Session.user_changed.connect(_refresh_me)
	_refresh_me()
	_apply_compact()
	get_viewport().size_changed.connect(_apply_compact)
	open_page(last_page)

	_poll = Timer.new()
	_poll.wait_time = 8.0
	_poll.autostart = true
	_poll.timeout.connect(_poll_requests)
	add_child(_poll)
	_poll_requests()
	_launch_retry = Timer.new()
	_launch_retry.one_shot = true
	_launch_retry.wait_time = 0.2
	_launch_retry.timeout.connect(_flush_launch)
	add_child(_launch_retry)
	_check_launch()
	# First visit of the day: a few orbs.
	var bonus := int(Session.get_meta("daily_bonus", 0))
	if bonus > 0:
		Session.set_meta("daily_bonus", 0)
		UI.toast(L.t("eco_daily_bonus", [bonus]), "ok")
	Economy.announce_daily_pieces()
	Economy.check_pending_payment()
	L.changed.connect(func(): get_tree().reload_current_scene())
	if str(Session.user.get("birthdate", "")) == "" and not _asked_birthday:
		_asked_birthday = true
		BirthdayInput.ask(self)


func _notification(what: int) -> void:
	# A TV remote's Back: through the sheets and pages first; on home it leaves the app.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and Controls.tv:
		var top := Controls._top_screen()
		if top and top.has_meta("on_back"):
			Controls.go_back()
		elif _page_id == "home":
			get_tree().quit()
		else:
			go_back()
		return
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		if not is_inside_tree() or not is_instance_valid(_launch_retry):
			return
		var launch := Launcher.take()
		if not launch.is_empty():
			_launch_generation += 1
			_stage_launch(launch)
			Api.request("GET", "/api/launch")
		else:
			_check_launch()
		Economy.check_pending_payment()


## Full-screen "Joining..." while the game scene loads after "Play" on the website.
func _joining_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	var dim := ColorRect.new()
	dim.theme = Chrome.theme()
	dim.color = Color(Style.INK, 0.96)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var v := UI.vbox(16)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(v)
	var spin := Loading.spinner(44)
	spin.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(spin)
	var l := UI.label(L.t("joining_from_site"), 24, UI.TEXT, "black")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)


var _checking_launch := false
var _launch_generation := 0
var _launch_retry: Timer
var _pending_launch: Dictionary = {}


func _check_launch() -> void:
	if _checking_launch or not is_inside_tree():
		return
	_checking_launch = true
	var generation := _launch_generation
	var r := await Api.request("GET", "/api/launch")
	_checking_launch = false
	if not is_inside_tree() or generation != _launch_generation:
		return
	if r.ok and r.data.get("launch") is Dictionary:
		_stage_launch(r.data.launch)


func _stage_launch(launch: Dictionary) -> void:
	_pending_launch = launch.duplicate()
	_flush_launch()


func _flush_launch() -> void:
	if _pending_launch.is_empty() or not is_inside_tree():
		return
	if not _can_leave_page(false):
		_launch_retry.start()
		return
	var launch := _pending_launch
	_pending_launch = {}
	_launch_retry.stop()
	play(str(launch.server), str(launch.get("game", "playground")), true)


func _build_sidebar() -> Control:
	var side := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Style.RAIL
	sb.border_width_right = 1
	sb.border_color = Style.LINE
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 24
	sb.content_margin_bottom = 20
	side.add_theme_stylebox_override("panel", sb)
	side.custom_minimum_size.x = 188
	_side = side
	# Scrolls instead of stretching the window when the screen is short (20:9 phones).
	var side_scroll := ScrollContainer.new()
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	side.add_child(side_scroll)
	var v := UI.vbox(8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_scroll.add_child(v)
	_side_box = v

	var brand := UI.hbox(10)
	_brand = brand
	var mark := TextureRect.new()
	mark.texture = load("res://assets/logo_mark.png")
	mark.custom_minimum_size = Vector2(32, 32)
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	brand.add_child(mark)
	_brand_label = UI.label("meltiew", 24, Style.TEXT, "black")
	brand.add_child(_brand_label)
	v.add_child(brand)
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	v.add_child(gap)
	_side_gap = gap

	for p in PAGES:
		var b := Chrome.button("", "flat", 40)
		b.name = "Nav_" + str(p.id)
		var selected := Chrome.box(Chrome.RAISED, 5, 0, 0, Chrome.ACCENT)
		selected.border_width_top = 0
		selected.border_width_right = 0
		selected.border_width_bottom = 0
		selected.border_width_left = 2
		b.add_theme_stylebox_override("pressed", selected)
		b.add_theme_stylebox_override("hover_pressed", selected)
		b.toggle_mode = true
		b.tooltip_text = L.t(p.title)
		b.accessibility_name = b.tooltip_text
		var inner := UI.hbox(11)
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 12
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := Icon.make(p.icon, 20, Style.MUTED)
		inner.add_child(ic)
		var l := UI.label(L.t(p.title), 16, Style.MUTED, "bold")
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_FILL
		inner.add_child(l)
		_nav_labels.append(l)
		if p.id == "friends":
			# Floats over the button so it can sit beside the label or on the icon's corner.
			var nav_badge := UI.label("", 14, Chrome.TEXT, "black")
			_badges[p.id] = nav_badge
			var badge_bg := StyleBoxFlat.new()
			badge_bg.bg_color = Chrome.SELECTED
			badge_bg.set_corner_radius_all(5)
			badge_bg.content_margin_left = 8
			badge_bg.content_margin_right = 8
			nav_badge.add_theme_stylebox_override("normal", badge_bg)
			nav_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nav_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			nav_badge.visible = false
			b.add_child(nav_badge)
		b.add_child(inner)
		b.pressed.connect(func(): open_page(p.id))
		v.add_child(b)
		_nav_buttons[p.id] = b
		_nav_icons[p.id] = [ic, l]
		_nav_rows[p.id] = inner

	# The Telegram channel lives in Settings: the sidebar has to fit small phones.
	v.add_child(UI.spacer(false))
	var me_card := Chrome.card(6, Chrome.RAIL, 6)
	_me_box = UI.hbox(12)
	me_card.add_child(_me_box)
	# Your own card opens your profile.
	me_card.tooltip_text = L.t("my_profile")
	Chrome.tap(me_card, func(): show_profile(str(Session.user.get("username", ""))), L.t("my_profile"))
	v.add_child(me_card)
	return side


func _refresh_me() -> void:
	if _me_box == null:
		return
	Style.clear(_me_box)
	var u := Session.user
	_me_box.add_child(UI.avatar_badge(u, 36))
	var col := UI.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_line := UI.name_row(u, 16, Style.TEXT, "black", false)
	name_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := UI.nickname_label(name_line)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(name_line)
	var handle := UI.label("@" + str(u.get("username", "")), 13, Style.MUTED)
	handle.clip_text = true
	col.add_child(handle)
	_me_box.add_child(col)
	_me_col = col
	_me_col.visible = not _compact


## Narrow screens (phones, big interface scale): the sidebar shrinks to icons.
func _apply_compact() -> void:
	var vp_size := get_viewport_rect().size
	var compact := vp_size.x < 1040.0 or get_window().size.x < 870
	# Short screens (wide phones in landscape) get tighter rows, whatever the width.
	var short := vp_size.y < 760.0
	# Tiny phones in landscape: smaller rows and no logo, so all of it fits without scrolling.
	var tiny := vp_size.y < 560.0
	_compact = compact
	for id in _nav_buttons:
		_nav_buttons[id].custom_minimum_size.y = 36 if tiny else (38 if short else 42)
		_nav_rows[id].alignment = BoxContainer.ALIGNMENT_CENTER if compact else BoxContainer.ALIGNMENT_BEGIN
		_nav_rows[id].offset_left = 0.0 if compact else 12.0
	_brand.visible = not tiny
	_brand.alignment = BoxContainer.ALIGNMENT_CENTER if compact else BoxContainer.ALIGNMENT_BEGIN
	_side_box.add_theme_constant_override("separation", 3 if short else 5)
	_side_gap.custom_minimum_size.y = 0 if tiny else (5 if short else 15)
	sb_top_bottom(short)
	_side.custom_minimum_size.x = 65 if compact else 188
	var sb := _side.get_theme_stylebox("panel") as StyleBoxFlat
	sb.content_margin_left = 8 if compact else 13
	sb.content_margin_right = 8 if compact else 13
	_brand_label.visible = not compact
	for l in _nav_labels:
		l.visible = not compact
	for id in _badges:
		var nb: Label = _badges[id]
		nb.add_theme_font_size_override("font_size", 12 if compact else 14)
		nb.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		if compact:
			nb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			nb.offset_right = -4
			nb.offset_top = 4
			nb.offset_bottom = 4 + nb.get_minimum_size().y
		else:
			nb.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
			nb.offset_right = -14
			nb.offset_top = -nb.get_minimum_size().y / 2.0
			nb.offset_bottom = nb.get_minimum_size().y / 2.0
		nb.offset_left = nb.offset_right - nb.get_minimum_size().x
	if _me_col:
		_me_col.visible = not compact
	var margin := 13 if compact else 24
	_content.add_theme_constant_override("margin_left", margin)
	_content.add_theme_constant_override("margin_right", margin)
	_content.add_theme_constant_override("margin_top", 12 if short else margin)
	_content.add_theme_constant_override("margin_bottom", 12 if short else margin)


func sb_top_bottom(short: bool) -> void:
	var sb := _side.get_theme_stylebox("panel") as StyleBoxFlat
	sb.content_margin_top = 14 if short else 24
	sb.content_margin_bottom = 12 if short else 20


var _open_place_id := "playground"


func open_place(id: String) -> void:
	_open_place_id = id
	open_page("place", true)


func _highlight(id: String) -> void:
	if id == "messages":
		id = "friends"
	elif id == "place":
		id = "home"
	for pid in _nav_buttons:
		var on: bool = pid == id
		_nav_buttons[pid].set_pressed_no_signal(on)
		_nav_icons[pid][0].color = Style.ACCENT if on else Style.MUTED
		_nav_icons[pid][1].add_theme_color_override("font_color", Style.TEXT if on else Style.MUTED)


## Back with a gamepad's B or a TV remote: from a place to where it was opened, from
## any other page to home.
func go_back() -> void:
	if _page_id == "place":
		open_page(last_page)
	elif _page_id != "home":
		open_page("home")


## Rebuilds the current page from scratch (after changes that alter its layout).
func reload_page() -> void:
	open_page(_page_id, true)


func _can_leave_page(notify := true) -> bool:
	return not is_instance_valid(_page) or not _page.has_method("before_leave") or _page.before_leave(notify)


func open_page(id: String, replace := false) -> void:
	if not replace and id == _page_id and _page:
		_highlight(id)
		if _page.has_method("refresh"):
			_page.refresh()
		return
	if not _can_leave_page():
		_highlight(_page_id)
		return
	_page_id = id
	if id != "place":
		last_page = id
	if _banner:
		_banner.allowed = id == "home"
	_highlight(id)
	if _page:
		_pages.remove_child(_page)
		_page.queue_free()
	match id:
		"friends":
			_page = FriendsPage.new()
		"avatar":
			_page = AvatarPage.new()
		"shop":
			_page = ShopPage.new()
		"settings":
			_page = SettingsPage.new()
		"studio":
			_page = StudioPage.new()
		"communities":
			_page = CommunitiesPage.new()
		"messages":
			_page = MessagesPage.new()
			_page.open_user = _dm_user
			_dm_user = {}
		"place":
			_page = PlacePage.new()
			_page.place_id = _open_place_id
		_:
			_page = HomePage.new()
			_page.view_state = _home_state
	_page.set_meta("menu", self)
	_pages.add_child(_page)
	Controls.screen_opened(_page)
	var page := _page
	page.modulate.a = 0.0
	await get_tree().process_frame
	if not is_instance_valid(page) or page != _page:
		return
	page.create_tween().tween_property(page, "modulate:a", 1.0, 0.18)


func set_request_badge(n: int) -> void:
	_friend_count = n
	_set_badge("friends", _friend_count + _dm_count)


## Friends and Messages share one place in the sidebar: this switch sits on top of both.
func section_switch(current: String) -> Control:
	var row := UI.hbox(8)
	for s in [["friends", L.t("nav_friends"), _friend_count], ["messages", L.t("messages"), _dm_count]]:
		var b := Chrome.button(s[1] + ("  " + str(s[2]) if s[2] > 0 else ""), "tab", 38)
		b.toggle_mode = true
		b.button_pressed = s[0] == current
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(func():
			if s[0] == current:
				b.button_pressed = true
			else:
				open_page(s[0]))
		row.add_child(b)
	return row


func _set_badge(id: String, n: int) -> void:
	if _badges.has(id):
		_badges[id].text = str(n)
		_badges[id].visible = n > 0
		_badges[id].offset_left = _badges[id].offset_right - _badges[id].get_minimum_size().x


func _poll_requests() -> void:
	var r := await Api.request("GET", "/api/notifications")
	if r.ok and is_instance_valid(self):
		_friend_count = int(r.data.friend_requests)
		_dm_count = int(r.data.dm_unread) + int(r.data.dm_requests)
		_set_badge("friends", _friend_count + _dm_count)


## Opens Messages with a conversation to this user (from a profile).
func open_messages(u: Dictionary) -> void:
	_dm_user = u
	open_page("messages", true)


## Starts the playground, optionally on a specific server ("auto", "new" or id).
func play(server := "auto", game := "playground", from_site := false) -> void:
	if not _can_leave_page():
		return
	# No game without a date of birth (it decides the chat rules).
	if str(Session.user.get("birthdate", "")) == "":
		if not await BirthdayInput.ask(self):
			UI.toast(L.t("birthdate_needed"), "error")
			return
	if from_site:
		_joining_overlay()
	Session.pending_server = server
	Session.pending_game = game
	UI.goto("res://scenes/game.tscn")


## Opens the communities page right on one community (from a profile).
func open_community(id: int) -> void:
	await open_page("communities")
	if _page is CommunitiesPage:
		_page.open_community(id)


func show_profile(username: String) -> void:
	var popup := ProfilePopup.new()
	popup.username = username
	popup.menu = self
	add_child(popup)
