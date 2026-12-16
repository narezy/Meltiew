class_name StudioPage
extends ScrollContainer
## Studio home: your places with their status and numbers. Create a new one,
## import a .melt file, open, play, see stats or delete.

const Chrome := preload("res://scripts/ui/client_chrome.gd")
const VisitRewards := preload("res://scripts/ui/studio_visit_rewards.gd")

var _list: VBoxContainer
var _places_box: VBoxContainer
var _clothing: StudioClothing
## Communities where you may build: new places can be theirs, and yours can be handed over.
var _communities: Array = []


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var root := UI.vbox(16)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(root)
	var head := UI.hbox(12)
	var titles := UI.vbox(2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UI.label(L.t("nav_studio"), 34, Chrome.TEXT, "black"))
	var sub := UI.label(L.t("studio_sub"), 17, Chrome.MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	titles.add_child(sub)
	head.add_child(titles)
	var imp := Chrome.button(L.t("st_import"), "ghost", 36)
	imp.pressed.connect(_import)
	head.add_child(imp)
	var create := Chrome.button("+ " + L.t("st_new_place"), "primary", 36)
	create.pressed.connect(_create)
	head.add_child(create)
	root.add_child(head)
	# Places, and accessories (shirts for now).
	var tabs := UI.hbox(8)
	var tab_places := Chrome.button(L.t("st_tab_places"), "flat", 36)
	var tab_acc := Chrome.button(L.t("st_tab_accessories"), "flat", 36)
	for b in [tab_places, tab_acc]:
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		tabs.add_child(b)
	tab_places.button_pressed = true
	root.add_child(tabs)
	_places_box = UI.vbox(16)
	root.add_child(_places_box)
	var show := func(acc: bool):
		tab_places.button_pressed = not acc
		tab_acc.button_pressed = acc
		_places_box.visible = not acc
		imp.visible = not acc
		create.visible = not acc
		if acc and _clothing == null:
			_clothing = StudioClothing.new()
			_clothing.communities = _communities
			root.add_child(_clothing)
		if _clothing:
			_clothing.visible = acc
	tab_places.pressed.connect(func(): show.call(false))
	tab_acc.pressed.connect(func(): show.call(true))
	root = _places_box
	if OS.has_feature("mobile"):
		var warn := Chrome.card(14, Color(Chrome.SELECTED, 0.8))
		var wl := UI.label(L.t("st_mobile_text"), 15, Chrome.MUTED)
		wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.add_child(wl)
		root.add_child(warn)
	_list = UI.vbox(12)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_list)
	refresh()


func _menu() -> Node:
	return get_meta("menu")


func refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	for i in 2:
		_list.add_child(Loading.row_skeleton(90))
	var r := await Api.request("GET", "/api/studio/places")
	if not is_inside_tree():
		return
	for c in _list.get_children():
		c.queue_free()
	if not r.ok:
		_list.add_child(Loading.error_block(r.message, refresh))
		return
	_communities = r.data.get("communities", [])
	if r.data.places.is_empty():
		var empty := Chrome.card(12, Chrome.RAIL)
		var l := UI.label(L.t("st_no_places"), 18, Chrome.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_child(l)
		_list.add_child(empty)
	for p in r.data.places:
		_list.add_child(_row(p))


func _row(p: Dictionary) -> Control:
	var c := Chrome.card(9)
	var h := UI.hbox(10)
	c.add_child(h)
	var cover := RoundedImage.new(null, 14)
	cover.custom_minimum_size = Vector2(124, 70)
	h.add_child(cover)
	var image_ref: WeakRef = weakref(cover)
	AssetCache.fetch(str(p.get("cover", "")), func(t):
		var target: RoundedImage = image_ref.get_ref()
		if target:
			target.texture = t)
	var info := UI.vbox(4)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_row := UI.hbox(8)
	var name_label := Chrome.label(L.field(p, "name"), 18, Chrome.TEXT, "black")
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_row.add_child(name_label)
	var vis := str(p.get("visibility", "private"))
	var badge := UI.label(L.t("st_vis_" + vis), 12, Chrome.MUTED, "bold")
	var sb := Chrome.box(Chrome.RAISED, 5, 6, 1)
	badge.add_theme_stylebox_override("normal", sb)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(badge)
	info.add_child(name_row)
	info.add_child(Chrome.prose(L.t("st_place_line", [int(p.visits), int(p.playing), UI.relative_time(float(p.get("updated_at", 0)))]), 13))
	if p.get("community") is Dictionary:
		var who := L.t("st_of_community", [str(p.community.name)])
		if str(p.get("edited_by", "")) != "":
			who += " · " + L.t("st_saved_by", [str(p.edited_by)])
		info.add_child(UI.label(who, 14, Chrome.ACCENT, "bold"))
	if VisitRewards.eligible_root(p):
		info.add_child(VisitRewards.entry(self, p))
	h.add_child(info)
	var edit := Chrome.button(L.t("st_open"), "primary", 36)
	edit.pressed.connect(func():
		Session.studio_place_id = str(p.id)
		Session.studio_melt = {}
		UI.goto("res://scenes/studio.tscn"))
	edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(edit)
	var play := Chrome.button(L.t("play"), "primary", 36)
	play.pressed.connect(func(): _menu().play("auto", str(p.id)))
	play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(play)
	var more := MenuButton.new()
	more.text = "•••"
	more.flat = true
	more.custom_minimum_size = Vector2(38, 36)
	more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	more.add_theme_font_size_override("font_size", 16)
	more.add_theme_color_override("font_color", Chrome.TEXT)
	more.add_theme_color_override("font_hover_color", Chrome.ACCENT)
	var pm := more.get_popup()
	pm.add_theme_font_size_override("font_size", 16)
	pm.add_item(L.t("st_stats"), 0)
	pm.add_item(L.t("st_delete"), 1)
	# Your own place can go to a community you build for.
	if p.has("edit") and not (p.get("community") is Dictionary) and not _communities.is_empty():
		pm.add_item(L.t("st_give_community"), 2)
	pm.id_pressed.connect(func(i):
		if i == 0:
			_stats(p)
		elif i == 1:
			_delete(p)
		else:
			_give(p))
	h.add_child(more)
	return c


func _give(p: Dictionary) -> void:
	var picker := Picker.new(L.t("st_give_community"))
	for c in _communities:
		picker.add_item(str(c.name), int(c.id))
	add_child(picker)
	picker.visible = false
	picker.picked.connect(func(cid):
		picker.queue_free()
		var name := ""
		for c in _communities:
			if int(c.id) == int(cid):
				name = str(c.name)
		if not await Chrome.confirm(self, L.t("st_give_q", [L.field(p, "name"), name]), L.t("st_give_text"), L.t("st_give")):
			return
		var r := await Api.request("PATCH", "/api/studio/places/" + str(p.id), {"community_id": int(cid)})
		if r.ok:
			refresh()
		else:
			UI.toast(r.message, "error"))
	picker._open()


func _create() -> void:
	var ask := await _ask_name()
	var name := str(ask.get("name", ""))
	if name == "":
		return
	var body := {"name": name}
	if int(ask.get("community", 0)) > 0:
		body.community_id = int(ask.community)
	var r := await Api.request("POST", "/api/studio/places", body)
	if not r.ok:
		UI.toast(r.message, "error")
		return
	Session.studio_place_id = str(r.data.place.id)
	Session.studio_melt = {}
	UI.goto("res://scenes/studio.tscn")


## Name for a new place, and whose it is (you or one of your communities).
func _ask_name() -> Dictionary:
	var sheet := Chrome.dialog(self, 460.0)
	var layer: CanvasLayer = sheet[0]
	var dim: Control = sheet[1]
	var card: Control = sheet[2]
	var v := UI.vbox(12)
	card.add_child(v)
	v.add_child(UI.label(L.t("st_new_place"), 24, Chrome.TEXT, "black"))
	var input := Chrome.field(L.t("st_place_name"))
	input.max_length = 60
	v.add_child(input)
	var owner := Picker.new(L.t("st_owner"))
	owner.add_item(L.t("st_owner_me"), 0)
	for c in _communities:
		owner.add_item(L.t("st_of_community", [str(c.name)]), int(c.id))
	owner.select_id(0)
	owner.visible = not _communities.is_empty()
	v.add_child(owner)
	var row := UI.hbox(10)
	var cancel := Chrome.button(L.t("cancel"), "ghost", 36)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ok := Chrome.button(L.t("st_create"), "primary", 36)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cancel)
	row.add_child(ok)
	v.add_child(row)
	input.grab_focus()
	var result := [null]
	Chrome.escape(cancel)
	UI.close_outside(dim, card, func(): result[0] = "")
	cancel.pressed.connect(func(): result[0] = "")
	ok.pressed.connect(func(): result[0] = input.text.strip_edges())
	input.text_submitted.connect(func(t): result[0] = t.strip_edges())
	var tree := get_tree()
	while result[0] == null and is_instance_valid(layer) and not layer.is_queued_for_deletion():
		await tree.process_frame
	if not is_instance_valid(layer) or not is_instance_valid(owner):
		return {}
	var owner_id := int(owner.get_selected_id())
	layer.queue_free()
	return {"name": result[0], "community": owner_id}


func _import() -> void:
	StudioFiles.open_file(["*.melt ; Meltiew place", "*.marp ; Meltiew place (old)"], func(path: String, bytes: PackedByteArray):
		var melt: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if not (melt is Dictionary and melt.get("format") in ["melt", "marp"]):
			UI.toast(L.t("st_bad_file"), "error")
			return
		var r := await Api.request("POST", "/api/studio/places", {"name": str(melt.get("meta", {}).get("name", path.get_file().get_basename())), "melt": melt})
		if r.ok:
			refresh()
		else:
			UI.toast(r.message, "error"))


func _stats(p: Dictionary) -> void:
	var r := await Api.request("GET", "/api/studio/places/%s/stats" % p.id)
	if not r.ok:
		UI.toast(r.message, "error")
		return
	if not is_inside_tree():
		return
	var sheet := Chrome.dialog(self, 620.0)
	var layer: CanvasLayer = sheet[0]
	var dim: Control = sheet[1]
	var card: Control = sheet[2]
	UI.close_outside(dim, card, layer.queue_free)
	var v := UI.vbox(12)
	card.add_child(v)
	v.add_child(UI.label(L.field(p, "name"), 24, Chrome.TEXT, "black"))
	v.add_child(StudioSettings.stats_view(r.data.stats))
	var close := Chrome.button(L.t("close"))
	Chrome.escape(close)
	close.pressed.connect(layer.queue_free)
	v.add_child(close)


func _delete(p: Dictionary) -> void:
	if not await Chrome.confirm(self, L.t("st_delete_place_q"), L.field(p, "name"), L.t("st_delete"), true):
		return
	var r := await Api.request("DELETE", "/api/studio/places/" + str(p.id))
	if r.ok:
		refresh()
	else:
		UI.toast(r.message, "error")
