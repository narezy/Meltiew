class_name StudioProperties
extends VBoxContainer
## Properties of the selected object with an editor for each type. Edits apply to
## every selected object that has the property, as one undo step.

signal open_script(id: String)
signal pick_asset(done: Callable)
## Like pick_asset, for the uploaded sounds.
signal pick_sound(done: Callable)
## The animation picker's "make one" button.
signal open_animator

const Style = preload("res://scripts/studio/editor/studio_style.gd")
const ReferencePicker = preload("res://scripts/studio/editor/studio_reference_picker.gd")
const GROUPS := ["st_prop_identity", "st_prop_references", "st_prop_transform", "st_prop_appearance", "st_prop_physics", "st_prop_other"]

var doc: EditDoc
var _box: VBoxContainer
var _summary: PanelContainer
var _object_icon: TextureRect
var _object_name: Label
var _object_class: Label
var _filter := ""
var _reference_picker: ReferencePicker
var _reference_action := Callable()
var _reference_fields := {}
var _reference_dirty := false
var _folded := {}
var _updaters := {}  # prop -> Callable(value)
var _shown := ""
var _dirty := true


func setup(d: EditDoc) -> void:
	doc = d
	add_theme_constant_override("separation", 0)
	var header := Style.panel(Style.HEADER, 9, 0, true)
	header.add_child(Style.dock_header(L.t("st_properties"), "inspector"))
	add_child(header)

	_summary = Style.panel(Style.DOCK, 10, 7, true)
	_summary.mouse_filter = Control.MOUSE_FILTER_PASS
	_summary.visible = false
	var summary_row := UI.hbox(8)
	summary_row.mouse_filter = Control.MOUSE_FILTER_PASS
	_summary.add_child(summary_row)
	_object_icon = TextureRect.new()
	_object_icon.custom_minimum_size = Vector2(18, 18)
	_object_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_object_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	summary_row.add_child(_object_icon)
	var info := UI.vbox(0)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_row.add_child(info)
	_object_name = UI.label("", 16, Style.TEXT, "bold")
	_object_name.clip_text = true
	info.add_child(_object_name)
	_object_class = UI.label("", 13, Style.MUTED)
	_object_class.clip_text = true
	info.add_child(_object_class)
	add_child(_summary)

	var search_row := Style.panel(Style.DOCK, 8, 6)
	var search := UI.input(L.t("st_property_search"))
	search.custom_minimum_size.y = 29
	search.accessibility_name = L.t("st_property_search")
	search.text_changed.connect(func(t):
		_filter = t.strip_edges().to_lower()
		_dirty = true)
	search_row.add_child(search)
	add_child(search_row)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	add_child(sc)
	var body := Style.panel(Style.DOCK, 8, 2)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box = UI.vbox(7)
	body.add_child(_box)
	sc.add_child(body)
	doc.selection_changed.connect(func(): _dirty = true)
	rebind()


func rebind() -> void:
	if not doc.tree.changed.is_connected(_on_changed):
		doc.tree.changed.connect(_on_changed)
		doc.tree.added.connect(func(_id): _reference_dirty = true)
		doc.tree.removed.connect(func(_id, _parent): _reference_dirty = true)
		doc.tree.reparented.connect(func(_id, _old): _reference_dirty = true)
	_dirty = true


func _on_changed(id: String, key: String) -> void:
	if key == "Name" or _reference_fields.has(key):
		_reference_dirty = true
	if id != _shown:
		return
	if key == "Name":
		_object_name.text = doc.tree.name_of(id)
	if _updaters.has(key):
		_updaters[key].call(doc.tree.prop(id, key) if key != "Name" else doc.tree.name_of(id))
	elif key == "":
		_dirty = true


func _process(_d: float) -> void:
	if _dirty:
		_dirty = false
		_rebuild()
	if _reference_dirty:
		_reference_dirty = false
		_refresh_reference_fields()


func _rebuild() -> void:
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_updaters.clear()
	_reference_fields.clear()
	var id := doc.primary()
	_shown = id
	_summary.visible = id != "" and doc.tree.has(id)
	if not _summary.visible:
		_empty(L.t("st_nothing_selected"))
		return
	var c := doc.tree.cls(id)
	_object_icon.texture = StudioExplorer.icon_for(c)
	_object_name.text = doc.tree.name_of(id)
	_object_class.text = c + ("  ·  " + L.t("st_selection_count", [doc.selection.size()]) if doc.selection.size() > 1 else "")
	_summary.tooltip_text = str(StudioSchema.raw(c).get("doc", ""))
	var groups := {}
	var fields: Dictionary = StudioSchema.info(c).props
	fields = fields.duplicate()
	fields["Name"] = {"type": "string"}
	for k in fields:
		var p: Dictionary = fields[k]
		if p.get("readonly", false) and c != "Players":
			continue
		if _filter != "" and not str(k).to_lower().contains(_filter):
			continue
		var group := "st_prop_references" if p.has("ref_class") else _property_group(k, str(p.type))
		if not groups.has(group):
			groups[group] = []
		groups[group].append(k)
	if groups.is_empty():
		_empty(L.t("st_properties_no_matches"))
		return
	for group in GROUPS:
		if not groups.has(group):
			continue
		var section := UI.vbox(3)
		var rows := UI.vbox(3)
		var collapsed: bool = _folded.get(group, false) and _filter == ""
		var title := L.t(group)
		var head := Style.button(title, "right" if collapsed else "down", title, "StudioGroupButton")
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.custom_minimum_size.y = 25
		head.pressed.connect(func():
			rows.visible = not rows.visible
			head.icon = Style.icon("down" if rows.visible else "right")
			if _filter == "":
				_folded[group] = not rows.visible)
		section.add_child(head)
		section.add_child(rows)
		rows.visible = not collapsed
		for k in groups[group]:
			var p: Dictionary = fields[k]
			var value: Variant = doc.tree.name_of(id) if k == "Name" else doc.tree.prop(id, k)
			_row(rows, k, str(p.type), p, value)
		_box.add_child(section)


func _empty(message: String) -> void:
	var l := UI.label(message, 15, Style.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(l)


func _property_group(key: String, type: String) -> String:
	if key == "Name":
		return "st_prop_identity"
	if key in ["Position", "Rotation", "Size", "AnchorPoint", "Pivot", "PrimaryPart", "LayoutOrder", "ZIndex", "CanvasSize", "CanvasPosition", "CellSize", "CellPadding", "AspectRatio"]:
		return "st_prop_transform"
	if key in ["Anchored", "CanCollide", "CanTouch", "Climbable", "Density", "Mass", "Friction", "Elasticity", "CollisionGroup", "TouchDistance"]:
		return "st_prop_physics"
	if type == "Color3" or type == "asset" or key in ["Material", "Shape", "Face", "Text", "Font", "TextSize", "TextScaled", "TextWrapped", "Visible", "CastShadow", "TextureScale"] or key.ends_with("Transparency"):
		return "st_prop_appearance"
	return "st_prop_other"


func _property_targets(key: String, type: String, ref_class := "") -> Array:
	if key == "Name":
		return doc.selection.duplicate()
	return doc.selection.filter(func(id):
		var property: Dictionary = StudioSchema.info(doc.tree.cls(id)).props.get(key, {})
		return str(property.get("type", "")) == type and not bool(property.get("readonly", false)) and str(property.get("ref_class", "")) == ref_class)


func _apply(key: String, value: Variant) -> void:
	var type := StudioSchema.prop_type(doc.tree.cls(doc.primary()), key)
	_apply_to(_property_targets(key, type), key, value)


func _apply_to(ids: Array, key: String, value: Variant) -> void:
	if ids.is_empty():
		return
	if ids.size() == 1:
		doc.set_prop(ids[0], key, value)
		return
	doc.begin_batch()
	for i in ids:
		doc.set_prop(i, key, value)
	doc.end_batch("Change " + key)


func _row(parent: VBoxContainer, key: String, type: String, p: Dictionary, value: Variant) -> void:
	var row := UI.hbox(6)
	row.custom_minimum_size.y = 28
	var name := UI.label(key, 14, Style.TEXT)
	name.custom_minimum_size.x = 101
	name.clip_text = true
	name.mouse_filter = Control.MOUSE_FILTER_PASS
	var help := str(p.get("doc", ""))
	name.tooltip_text = key if help == "" else key + "\n" + help
	row.add_child(name)
	var ed := _editor(key, type, p, value)
	ed.accessibility_name = key
	ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ed)
	parent.add_child(row)


func _field(text: String, commit: Callable) -> LineEdit:
	var le := LineEdit.new()
	le.text = text
	le.custom_minimum_size.y = 28
	le.add_theme_font_size_override("font_size", 14)
	le.select_all_on_focus = true
	var targets := doc.selection.duplicate()
	le.text_submitted.connect(func(t):
		if doc.selection == targets:
			commit.call(t)
		le.release_focus())
	le.focus_exited.connect(func():
		if doc.selection == targets:
			commit.call(le.text))
	return le


func _num(v: Variant) -> String:
	return SValue.describe(float(v))


func _editor(key: String, type: String, p: Dictionary, value: Variant) -> Control:
	match type:
		"bool":
			var cb := CheckBox.new()
			cb.button_pressed = bool(value)
			cb.toggled.connect(func(on): _apply(key, on))
			_updaters[key] = func(v): cb.set_pressed_no_signal(bool(v))
			return cb
		"number":
			var le := _field(_num(value), func(t):
				if t.is_valid_float():
					var n := float(t)
					if p.has("min"):
						n = maxf(n, float(p.min))
					if p.has("max"):
						n = minf(n, float(p.max))
					_apply(key, n))
			_updaters[key] = func(v):
				if not le.has_focus():
					le.text = _num(v)
			return le
		"Vector3", "Vector2", "UDim2":
			return _multi(key, type, value)
		"Color3":
			var h := UI.hbox(6)
			var picker := ColorPickerButton.new()
			picker.color = value
			picker.edit_alpha = false
			picker.custom_minimum_size = Vector2(36, 28)
			picker.popup_closed.connect(func(): _apply(key, picker.color))
			h.add_child(picker)
			var hex := _field("#" + (value as Color).to_html(false), func(t):
				if Color.html_is_valid(t):
					_apply(key, Color(t)))
			hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(hex)
			_updaters[key] = func(v):
				picker.color = v
				if not hex.has_focus():
					hex.text = "#" + (v as Color).to_html(false)
			return h
		"source":
			var b := UI.button(L.t("st_edit_script"), "ghost", 28)
			b.add_theme_font_size_override("font_size", 14)
			b.pressed.connect(func(): open_script.emit(doc.primary()))
			return b
		"asset":
			var h := UI.hbox(6)
			var le := _field(str(value), func(t): _apply(key, t.strip_edges()))
			le.placeholder_text = "asset://..."
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(le)
			var b := UI.button("…", "ghost", 28)
			b.disabled = StudioLocal.active()
			b.custom_minimum_size.x = 30
			b.tooltip_text = L.t("st_local_only") if b.disabled else L.t("st_images")
			b.pressed.connect(func(): pick_asset.emit(func(ref: String): _apply(key, ref)))
			h.add_child(b)
			_updaters[key] = func(v):
				if not le.has_focus():
					le.text = str(v)
			return h
		"sound":
			# A built-in sound from the list, or one of yours (asset://...) from the "…" picker.
			var h := UI.hbox(6)
			var ob := OptionButton.new()
			ob.add_theme_font_size_override("font_size", 14)
			ob.fit_to_longest_item = false
			ob.clip_text = true
			ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var builtins := StudioSchema.enum_values("BuiltinSound")
			var fill := func(v: String):
				ob.clear()
				for i in builtins.size():
					ob.add_item(str(builtins[i]), i)
				if v.begins_with("asset://"):
					ob.add_item(L.t("st_my_sound"), builtins.size())
					ob.select(builtins.size())
				else:
					ob.select(maxi(builtins.find(v), 0))
			fill.call(str(value))
			ob.item_selected.connect(func(i):
				if i < builtins.size():
					_apply(key, str(builtins[i])))
			h.add_child(ob)
			var b := UI.button("…", "ghost", 28)
			b.disabled = StudioLocal.active()
			b.custom_minimum_size.x = 30
			b.tooltip_text = L.t("st_local_only") if b.disabled else L.t("st_sounds")
			b.pressed.connect(func(): pick_sound.emit(func(ref: String): _apply(key, ref)))
			h.add_child(b)
			_updaters[key] = func(v): fill.call(str(v))
			return h
		"accessories":
			# A Rig's accessories: how many, and a sheet with all of them to tap on and off.
			var list := func(v) -> Array:
				var out: Array = []
				for a in str(v).split(",", false):
					out.append(a.strip_edges())
				return out
			var b := UI.button("", "ghost", 28)
			b.add_theme_font_size_override("font_size", 14)
			var show := func(v): b.text = L.t("st_acc_count", [list.call(v).size()])
			show.call(value)
			b.pressed.connect(func():
				StudioPickers.accessories(self, list.call(doc.tree.prop(doc.primary(), key)), func(worn: Array):
					_apply(key, ",".join(worn))))
			_updaters[key] = show
			return b
		"animation":
			var b := UI.button("", "ghost", 28)
			b.add_theme_font_size_override("font_size", 14)
			b.clip_text = true
			var show := func(v):
				var ref := str(v)
				b.text = "—" if ref == "" else (ref if ref.begins_with("anim://") else L.t("anim_" + ref))
			show.call(value)
			var allow_none: bool = StudioSchema.default_of(doc.tree.cls(doc.primary()), key) == ""
			b.pressed.connect(func():
				StudioPickers.animation(self, allow_none, func(ref: String): _apply(key, ref), func(): open_animator.emit()))
			_updaters[key] = show
			return b
		"Instance":
			if p.has("ref_class") and not bool(p.get("readonly", false)):
				return _reference_editor(key, str(p.ref_class))
			var shown := "—"
			if value is Dictionary and value.has("$i"):
				shown = doc.tree.name_of(str(value["$i"]))
			return UI.label(shown, 14, UI.MUTED)
	if type.begins_with("enum:"):
		var ob := OptionButton.new()
		ob.add_theme_font_size_override("font_size", 14)
		ob.fit_to_longest_item = false
		ob.clip_text = true
		var values := StudioSchema.enum_values(type.substr(5))
		for i in values.size():
			ob.add_item(str(values[i]), i)
			if str(values[i]) == str(value):
				ob.select(i)
		ob.item_selected.connect(func(i): _apply(key, str(values[i])))
		_updaters[key] = func(v): ob.select(values.find(str(v)))
		return ob
	var le := _field(str(value), func(t): _apply(key, t))
	_updaters[key] = func(v):
		if not le.has_focus():
			le.text = str(v)
	return le


func _reference_id(value: Variant) -> String:
	return str(value.get("$i", "")) if value is Dictionary else ""


func _refresh_reference_fields() -> void:
	for refresh in _reference_fields.values():
		refresh.call()


func _reference_editor(key: String, allowed_class: String) -> Control:
	var row := UI.hbox(4)
	var choose := Style.button("", "pin", L.t("st_choose_reference_type", [allowed_class]), "GhostButton")
	choose.name = "Pick" + key
	choose.custom_minimum_size.y = 28
	choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choose.alignment = HORIZONTAL_ALIGNMENT_LEFT
	choose.clip_text = true
	row.add_child(choose)
	var clear := Style.button("", "close", L.t("st_clear_reference"))
	clear.name = "Clear" + key
	clear.custom_minimum_size = Vector2(26, 28)
	row.add_child(clear)
	var refresh := func():
		var id := _reference_id(doc.tree.prop(doc.primary(), key))
		var path := StudioExplorer.object_path(doc.tree, id)
		choose.text = path if path != "" else L.t("st_reference_choose" if id == "" else "st_reference_missing")
		choose.tooltip_text = path if path != "" else L.t("st_choose_reference_type", [allowed_class])
		choose.accessibility_name = L.t("st_reference_pick_field", [key, choose.text])
		clear.disabled = not _property_targets(key, "Instance", allowed_class).any(func(owner):
			return _reference_id(doc.tree.prop(owner, key)) != "")
	_reference_fields[key] = refresh
	choose.pressed.connect(func(): _choose_reference(key, allowed_class))
	clear.pressed.connect(func(): _apply_to(_property_targets(key, "Instance", allowed_class), key, null))
	refresh.call()
	return row


func _reference_allowed(tree: PlaceTree, owners: Array, key: String, allowed_class: String, target: String) -> bool:
	var workspace := tree.service("Workspace")
	if workspace == "" or not tree.is_descendant(target, workspace) or not tree.is_a(target, allowed_class):
		return false
	if allowed_class == "Attachment" and not tree.is_a(tree.parent_of(target), "BasePart"):
		return false
	for owner in owners:
		if tree.cls(owner) == "Beam":
			var other := "Attachment1" if key == "Attachment0" else "Attachment0"
			if _reference_id(tree.prop(owner, other)) == target:
				return false
	return true


func _choose_reference(key: String, allowed_class: String) -> void:
	var tree := doc.tree
	var owners := _property_targets(key, "Instance", allowed_class)
	if owners.is_empty():
		return
	var workspace := tree.service("Workspace")
	var candidates: Array[Dictionary] = []
	var seen_paths := {}
	var glyph := StudioExplorer.icon_for(allowed_class)
	if workspace != "":
		for id in tree.descendants(workspace):
			if not _reference_allowed(tree, owners, key, allowed_class, id):
				continue
			var path := StudioExplorer.object_path(tree, id)
			var count := int(seen_paths.get(path, 0)) + 1
			seen_paths[path] = count
			var label := path if count == 1 else path + "  (#%d)" % count
			candidates.append({"id": id, "label": label, "path": label, "search": (label + " " + allowed_class).to_lower(), "icon": glyph})
	candidates.sort_custom(func(a, b): return str(a.label).naturalnocasecmp_to(str(b.label)) < 0)
	if _reference_picker == null:
		_reference_picker = ReferencePicker.new()
		_reference_picker.theme = theme
		_reference_picker.chosen.connect(func(id):
			if _reference_action.is_valid():
				_reference_action.call(id))
		_reference_picker.visibility_changed.connect(func():
			if not _reference_picker.visible:
				_reference_action = Callable())
		add_child(_reference_picker)
	_reference_action = func(id: String):
		if tree != doc.tree or not _reference_allowed(tree, owners, key, allowed_class, id):
			return
		var current := owners.filter(func(owner): return tree.has(owner))
		_apply_to(current, key, {"$i": id})
	var source := StudioExplorer.object_path(tree, doc.primary())
	var details := L.t("st_reference_destination", [source, key])
	_reference_picker.present(allowed_class, details, candidates, _reference_id(tree.prop(doc.primary(), key)))


## X/Y/Z (or scale/offset pairs for UDim2) as separate little fields.
func _multi(key: String, type: String, value: Variant) -> Control:
	var labels: Array = {"Vector3": ["X", "Y", "Z"], "Vector2": ["X", "Y"], "UDim2": ["Xs", "Xo", "Ys", "Yo"]}[type]
	var grid := GridContainer.new()
	grid.columns = 2 if type == "UDim2" else labels.size()
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	var fields: Array = []
	var read := func(v: Variant, i: int) -> float:
		if v is Vector3 or v is Vector2:
			return v[i]
		if v is PackedFloat32Array:
			return v[i]
		return 0.0
	for i in labels.size():
		var le := _field(_num(read.call(value, i)), func(t):
			if not t.is_valid_float():
				return
			var cur: Variant = doc.tree.prop(doc.primary(), key)
			var n := float(t)
			if cur is Vector3:
				cur[i] = n
			elif cur is Vector2:
				cur[i] = n
			elif cur is PackedFloat32Array:
				cur = cur.duplicate()
				cur[i] = n
			_apply(key, cur))
		le.custom_minimum_size.x = 43
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		le.tooltip_text = labels[i]
		var axis := Style.box(Style.FIELD, 2, 5, 3, Style.LINE)
		le.add_theme_stylebox_override("normal", axis)
		le.accessibility_name = key + " " + labels[i]
		le.add_theme_constant_override("minimum_character_width", 3)
		grid.add_child(le)
		fields.append(le)
	_updaters[key] = func(v):
		for i in fields.size():
			if not fields[i].has_focus():
				fields[i].text = _num(read.call(v, i))
	return grid
