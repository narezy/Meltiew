extends Node

const RoundPaint := preload("res://scripts/ui/round_button_paint.gd")
const TESTS := [1.0, 1.35]
const CIRCLES := [Vector2(48, 48), Vector2(36, 36)]
const GLYPHS := ["heart", "star", "hand", "smile", "down"]
const GLYPH_SIZES := [26, 34, 34, 34, 18]

var _failed := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Api.offline = true
	if DisplayServer.get_name() == "headless":
		_fail(false, "use a private rendered display; the dummy renderer cannot verify alpha coverage")
		get_tree().quit(1)
		return

	for factor: float in TESTS:
		await _measure(factor)
	await _wheel()
	print("UI antialiasing: %d failures" % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


func _measure(factor: float) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(420, 230)
	viewport.transparent_bg = true
	viewport.msaa_2d = Viewport.MSAA_DISABLED
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var surface := Control.new()
	surface.position = Vector2(10.375, 12.25)
	surface.scale = Vector2.ONE * factor
	viewport.add_child(surface)

	var finishes := []
	for i in CIRCLES.size():
		var extent: Vector2 = CIRCLES[i]
		var swatch := Button.new()
		swatch.size = extent
		swatch.position = Vector2(25 + i * 70, 18)
		swatch.tooltip_text = "Fixture swatch"
		swatch.focus_mode = Control.FOCUS_ALL
		surface.add_child(swatch)
		RoundPaint.apply(swatch, Color("#ba7458"), Color(1.0, 1.0, 1.0, 0.18), 2.0)
		var painter := swatch.get_node_or_null(RoundPaint.SURFACE_NAME)
		RoundPaint.apply(swatch, Color("#c68d70"), Color(1.0, 1.0, 1.0, 0.18), 2.0)
		_fail(is_instance_valid(painter) and swatch.get_node_or_null(RoundPaint.SURFACE_NAME) == painter, "repainting reuses the same surface")
		_fail(swatch.focus_mode == Control.FOCUS_ALL and swatch.tooltip_text == "Fixture swatch", "circle painter preserves native focus and tooltip")
		if painter is Control:
			_fail(painter.mouse_filter == Control.MOUSE_FILTER_IGNORE, "paint does not intercept Button clicks")
		finishes.append(swatch)

	var icons: Array[Control] = []
	for i in GLYPHS.size():
		var px: int = GLYPH_SIZES[i]
		var icon := Icon.make(GLYPHS[i], px, Color.WHITE)
		icon.position = Vector2(16 + i * 48, 86)
		icon.size = Vector2(px, px)
		surface.add_child(icon)
		icons.append(icon)

	var pixel_art := TextureRect.new()
	var source := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	for y in 2:
		source.set_pixel(0, y, Color.RED)
		source.set_pixel(1, y, Color.GREEN)
	pixel_art.texture = ImageTexture.create_from_image(source)
	pixel_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pixel_art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pixel_art.size = Vector2(28, 26)
	pixel_art.position = Vector2(245, 82)
	surface.add_child(pixel_art)

	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	_fail(image != null and not image.is_empty(), "render produces a readable transparent image")
	if image != null and not image.is_empty():
		for swatch: Button in finishes:
			var start := surface.position + swatch.position * factor
			var radius := swatch.size.x * factor * 0.5
			var center := start + Vector2.ONE * radius
			var region := Rect2(start, swatch.size * factor).grow(3.0)
			var counts := _coverage(image, region)
			_fail(counts.x >= 40 and counts.y >= 350, "circle coverage at %sx: %s" % [factor, counts])
			_fail(_circle_is_sharp(image, region, center, radius), "circle keeps an opaque interior and clears outside a two-pixel band")
			print("circle %spx at %sx: %s partial edge pixels" % [swatch.size.x, factor, counts.x])
		for icon in icons:
			var loc := surface.position + icon.position * factor
			var counts := _coverage(image, Rect2(loc, icon.size * factor))
			var solid_min := 6 if icon.kind == "down" else 12
			_fail(counts.x >= 12 and counts.y >= solid_min, "glyph %s coverage at %sx: %s" % [icon.kind, factor, counts])
			print("glyph %s at %sx: %s partial edge pixels, %s solid pixels" % [icon.kind, factor, counts.x, counts.y])
		var sample := Rect2(surface.position + pixel_art.position * factor, pixel_art.size * factor).grow(-2.0)
		_fail(_nearest_stays_sharp(image, sample), "nearest-filtered pixel art stays sharp at %sx" % factor)
	var focused: Button = finishes.back()
	focused.grab_focus()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var focus_image := viewport.get_texture().get_image()
	var center := surface.position + (focused.position + focused.size * 0.5) * factor
	var ring_pixel := Vector2i((center + Vector2.RIGHT * (focused.size.x * 0.5 + 3.5) * factor).floor())
	_fail(focused.has_focus() and focus_image != null and focus_image.get_pixelv(ring_pixel).a > 0.60, "actual focus draws an outer ring at %sx" % factor)
	viewport.queue_free()
	await get_tree().process_frame


func _coverage(image: Image, region: Rect2) -> Vector2i:
	var counts := Vector2i.ZERO
	for y in range(floori(region.position.y), ceili(region.end.y)):
		for x in range(floori(region.position.x), ceili(region.end.x)):
			var alpha := image.get_pixel(x, y).a
			if alpha > 0.05 and alpha < 0.95:
				counts.x += 1
			elif alpha >= 0.95:
				counts.y += 1
	return counts


func _circle_is_sharp(image: Image, region: Rect2, center: Vector2, radius: float) -> bool:
	for y in range(floori(region.position.y), ceili(region.end.y)):
		for x in range(floori(region.position.x), ceili(region.end.x)):
			var distance := Vector2(x + 0.5, y + 0.5).distance_to(center)
			var alpha := image.get_pixel(x, y).a
			if (distance < radius - 1.6 and alpha < 0.96) or (distance > radius + 1.6 and alpha > 0.04):
				return false
	return true


func _nearest_stays_sharp(image: Image, region: Rect2) -> bool:
	var red := false
	var green := false
	for y in range(ceili(region.position.y), floori(region.end.y)):
		for x in range(ceili(region.position.x), floori(region.end.x)):
			var c := image.get_pixel(x, y)
			if c.r > 0.95 and c.g < 0.05:
				red = true
			elif c.g > 0.95 and c.r < 0.05:
				green = true
			else:
				return false
	return red and green


func _wheel() -> void:
	var wheel := EmoteWheel.new()
	add_child(wheel)
	wheel.set_overrides({"wave": ["Fixture wave", "fixture-wave"]})
	var observed: Array[String] = []
	wheel.picked.connect(func(emote: String): observed.append(emote))
	wheel.open()
	await get_tree().create_timer(0.40).timeout
	_fail(wheel.visible and wheel._items.size() == EmoteWheel.ITEMS.size() + 1, "wheel opens with seven emotes and Close")
	for item in wheel._items:
		_fail(item.get_node_or_null(RoundPaint.SURFACE_NAME) != null, "every wheel button uses the circle painter")
	var first := wheel._items.front() as Button
	_fail(first.get_meta("pad_focus", false) and wheel._labels["wave"].text == "Fixture wave", "gamepad tag and overrides are unchanged")
	first.pressed.emit()
	_fail(observed == ["fixture-wave"] and not wheel.visible, "selecting an emote emits its override and closes the wheel")
	wheel.open()
	var close_button := wheel._items.back() as Button
	close_button.pressed.emit()
	_fail(observed.size() == 1 and not wheel.visible, "Close does not select an emote")
	wheel.queue_free()
	await get_tree().process_frame


func _fail(condition: bool, message: String) -> void:
	if not condition:
		_failed += 1
		printerr("FAIL: ", message)
