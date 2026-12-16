class_name EmoteWheel
extends Control
## Radial emote picker: wave, hearts, dance, cheer, sit, hug, laugh.

signal picked(emote: String)

const ITEMS := [
	["wave", "hand"], ["heart", "heart"], ["dance", "music"], ["cheer", "star"],
	["sit", "chair"], ["hug", "users"], ["laugh", "smile"],
]
const RADIUS := 150.0
const BTN := 92.0
const RoundPaint := preload("res://scripts/ui/round_button_paint.gd")
const BUTTON_FILL := Color(0.125, 0.125, 0.141, 0.96)
const BUTTON_HOVER := Color("#2a292e")
const BUTTON_PRESSED := Color("#333139")
const BUTTON_BORDER := Color(0.392, 0.380, 0.427, 0.72)
const BUTTON_FOCUS := Color("#b49bd1")

var _items: Array[Control] = []
var _animations: Array[Tween] = []
var _labels := {}  # emote -> Label
## A place's EmoteOverrides: emote -> [title, animation].
var overrides := {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	for i in ITEMS.size():
		var it: Array = ITEMS[i]
		var b := Button.new()
		# A gamepad walks the wheel with the stick; the one it's on lights up.
		b.set_meta("pad_focus", true)
		b.focus_mode = Controls.focus_mode()
		b.custom_minimum_size = Vector2(BTN, BTN)
		b.size = Vector2(BTN, BTN)
		RoundPaint.apply(b, BUTTON_FILL, BUTTON_BORDER, 1.5, BUTTON_HOVER, BUTTON_PRESSED, BUTTON_FOCUS)
		var ic := Icon.make(it[1], 34)
		ic.position = Vector2((BTN - 34) / 2.0, 16)
		b.add_child(ic)
		var l := UI.label(L.t("emote_" + it[0]), 14, UI.TEXT, "bold")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.size = Vector2(BTN, 20)
		l.position = Vector2(0, 56)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
		var emote: String = it[0]
		_labels[emote] = l
		b.pressed.connect(func():
			Sfx.click()
			close()
			var o: Array = overrides.get(emote, [])
			picked.emit(str(o[1]) if o.size() > 1 and str(o[1]) != "" else emote))
		add_child(b)
		_items.append(b)
	var center := Button.new()
	center.focus_mode = Control.FOCUS_NONE
	center.custom_minimum_size = Vector2(70, 70)
	center.size = Vector2(70, 70)
	RoundPaint.apply(center, BUTTON_HOVER, BUTTON_BORDER, 1.5, BUTTON_PRESSED, BUTTON_FILL, BUTTON_FOCUS)
	var x := Icon.make("close", 24)
	x.position = Vector2(23, 23)
	center.add_child(x)
	center.pressed.connect(close)
	add_child(center)
	_items.append(center)
	resized.connect(_layout)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		close()


## Swaps some moves for a place's own animations (EmoteOverride in StarterPlayer).
func set_overrides(o: Dictionary) -> void:
	overrides = o
	for e in _labels:
		var ov: Array = o.get(e, [])
		_labels[e].text = str(ov[0]) if ov.size() > 0 and str(ov[0]) != "" else L.t("emote_" + e)


func open() -> void:
	_stop_animations()
	visible = true
	_layout()
	set_meta("on_back", close)
	Controls.screen_opened(self)
	for i in _items.size():
		var c := _items[i]
		c.scale = Vector2(0.4, 0.4)
		c.pivot_offset = c.size / 2.0
		c.modulate.a = 0.0
		var t := c.create_tween().set_parallel()
		_animations.append(t)
		t.tween_property(c, "scale", Vector2.ONE, 0.22).set_delay(i * 0.02).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		t.tween_property(c, "modulate:a", 1.0, 0.12).set_delay(i * 0.02)


func close() -> void:
	_stop_animations()
	if visible and is_inside_tree():
		get_viewport().gui_release_focus()
	visible = false


func _stop_animations() -> void:
	for animation in _animations:
		if animation.is_valid():
			animation.kill()
	_animations.clear()


func _layout() -> void:
	var c := get_viewport_rect().size / 2.0
	for i in ITEMS.size():
		var a := -PI / 2.0 + TAU * i / ITEMS.size()
		_items[i].position = c + Vector2(cos(a), sin(a)) * RADIUS - Vector2(BTN, BTN) / 2.0
	_items[-1].position = c - Vector2(35, 35)
