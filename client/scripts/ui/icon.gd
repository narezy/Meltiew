class_name Icon
extends Control
## Small vector icon set drawn with canvas primitives (no image assets).

var kind := "home":
	set(v):
		if kind != v:
			kind = v
			queue_redraw()
var color := UI.TEXT:
	set(v):
		if color != v:
			color = v
			queue_redraw()
var stroke := 2.6:
	set(v):
		if stroke != v:
			stroke = v
			queue_redraw()

var _shapes := PackedStringArray()

const RASTER_SCALE := 6.0

static var _vector_tex := {}


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


static func make(icon_kind: String, px := 26, tint := UI.TEXT) -> Icon:
	var i := Icon.new()
	i.kind = icon_kind
	i.color = tint
	i.custom_minimum_size = Vector2(px, px)
	i.mouse_filter = Control.MOUSE_FILTER_IGNORE
	i.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return i


const PIECE_SVG := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="#ffb86b" stroke="#c9772a" stroke-width="1.2" stroke-linejoin="round" d="M4 7.5h4.2c-.6-2.9 1-4.5 2.8-4.5s3.4 1.6 2.8 4.5H18v4.2c2.9-.6 4.5 1 4.5 2.8s-1.6 3.4-4.5 2.8V21H13.8c.6-2.9-1-4.5-2.8-4.5S7.6 18.1 8.2 21H4v-4.2c2.9.6 4.5-1 4.5-2.8S6.9 10.6 4 11.2z"/></svg>'
const ORB_SVG := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><defs><radialGradient id="og" cx="40%" cy="35%" r="70%"><stop offset="0" stop-color="#e6dcff"/><stop offset=".6" stop-color="#9d7bff"/><stop offset="1" stop-color="#6c4bd8"/></radialGradient></defs><circle cx="12" cy="12" r="10" fill="url(#og)"/><circle cx="12" cy="12" r="3.6" fill="#fff" fill-opacity=".9"/></svg>'
static var _currency_tex := {}


## The piece or orb picture, rendered once at a large size (mipmaps keep it smooth when small).
static func currency_texture(which: String) -> Texture2D:
	if not _currency_tex.has(which):
		var img := Image.new()
		img.load_svg_from_string(PIECE_SVG if which == "piece" else ORB_SVG, 8.0)
		img.generate_mipmaps()
		_currency_tex[which] = ImageTexture.create_from_image(img)
	return _currency_tex[which]


static func _points_string(points: Array) -> String:
	var encoded := PackedStringArray()
	for p: Vector2 in points:
		encoded.append("%.3f,%.3f" % [p.x, p.y])
	return " ".join(encoded)


func _line(points: Array, width := -1.0) -> void:
	_shapes.append('<polyline points="%s" %s/>' % [_points_string(points), _stroke_style(stroke if width < 0.0 else width)])


func _stroke_style(width: float) -> String:
	return 'fill="none" stroke="#fff" stroke-width="%.3f" stroke-linecap="round" stroke-linejoin="round"' % width


func _circle(c: Vector2, radius: float, filled := false) -> void:
	var style := 'fill="#fff"' if filled else _stroke_style(stroke)
	_shapes.append('<circle cx="%.3f" cy="%.3f" r="%.3f" %s/>' % [c.x, c.y, radius, style])


func _arc(c: Vector2, radius: float, a0: float, a1: float) -> void:
	if absf(a1 - a0) >= TAU - 0.0001:
		_circle(c, radius)
		return
	var start := c + Vector2.from_angle(a0) * radius
	var finish := c + Vector2.from_angle(a1) * radius
	var large := 1 if absf(a1 - a0) > PI else 0
	var sweep := 1 if a1 > a0 else 0
	_shapes.append('<path d="M%.3f,%.3f A%.3f,%.3f 0 %d %d %.3f,%.3f" %s/>' % [
		start.x, start.y, radius, radius, large, sweep, finish.x, finish.y, _stroke_style(stroke),
	])


func _poly(points: Array) -> void:
	_shapes.append('<polygon points="%s" fill="#fff"/>' % _points_string(points))


func _vector_texture() -> Texture2D:
	var key := "%s/%s" % [kind, stroke]
	if _vector_tex.has(key):
		return _vector_tex[key]
	_shapes.clear()
	_build_vector()
	if _shapes.is_empty():
		return null
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">%s</svg>' % "".join(_shapes)
	_shapes.clear()
	var img := Image.new()
	if img.load_svg_from_string(svg, RASTER_SCALE) != OK:
		return null
	img.fix_alpha_edges()
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_vector_tex[key] = tex
	return tex


func _draw() -> void:
	var side := minf(size.x, size.y)
	if side <= 0.0:
		return
	var extent := Vector2.ONE * side
	var rect := Rect2((size - extent) * 0.5, extent)
	if kind in ["piece", "orb"]:
		draw_texture_rect(currency_texture(kind), rect, false)
		return
	var tex := _vector_texture()
	if tex != null:
		draw_texture_rect(tex, rect, false, color)


func _build_vector() -> void:
	match kind:
		"home":
			_line([Vector2(3, 11), Vector2(12, 3.5), Vector2(21, 11)])
			_line([Vector2(5.5, 9.5), Vector2(5.5, 20), Vector2(18.5, 20), Vector2(18.5, 9.5)])
			_line([Vector2(10, 20), Vector2(10, 14.5), Vector2(14, 14.5), Vector2(14, 20)])
		"friends":
			_circle(Vector2(9, 8), 3.6)
			_arc(Vector2(9, 20.5), 6.5, PI, TAU)
			_circle(Vector2(17, 9), 2.8)
			_arc(Vector2(17, 19.5), 5.0, PI * 1.25, TAU)
		"avatar":
			_line([Vector2(8, 3.5), Vector2(3, 7), Vector2(5, 11), Vector2(7.5, 10), Vector2(7.5, 20.5),
				Vector2(16.5, 20.5), Vector2(16.5, 10), Vector2(19, 11), Vector2(21, 7), Vector2(16, 3.5)])
			_arc(Vector2(12, 3.5), 4.0, 0, PI)
		"settings":
			_circle(Vector2(12, 12), 3.2)
			for k in 8:
				var a := TAU * k / 8.0
				var d := Vector2(cos(a), sin(a))
				_line([Vector2(12, 12) + d * 7.0, Vector2(12, 12) + d * 9.5], 3.2)
			_circle(Vector2(12, 12), 7.0)
		"play":
			_poly([Vector2(7, 4), Vector2(20, 12), Vector2(7, 20)])
		"refresh":
			_arc(Vector2(12, 12), 7.5, -PI * 0.35, PI * 1.35)
			_poly([Vector2(17.5, 2.5), Vector2(19.5, 8.5), Vector2(13.5, 8)])
		"plus":
			_line([Vector2(12, 4.5), Vector2(12, 19.5)])
			_line([Vector2(4.5, 12), Vector2(19.5, 12)])
		"search":
			_circle(Vector2(10.5, 10.5), 6.0)
			_line([Vector2(15, 15), Vector2(20, 20)])
		"close":
			_line([Vector2(6, 6), Vector2(18, 18)])
			_line([Vector2(18, 6), Vector2(6, 18)])
		"check":
			_line([Vector2(5, 12.5), Vector2(10, 17.5), Vector2(19, 7)])
		"chat":
			_line([Vector2(4, 5), Vector2(20, 5), Vector2(20, 16), Vector2(11, 16), Vector2(6, 20), Vector2(6, 16),
				Vector2(4, 16), Vector2(4, 5)])
		"exit":
			_line([Vector2(10, 4), Vector2(4, 4), Vector2(4, 20), Vector2(10, 20)])
			_line([Vector2(9, 12), Vector2(20, 12)])
			_line([Vector2(16, 8), Vector2(20, 12), Vector2(16, 16)])
		"users":
			_circle(Vector2(12, 8), 4.0)
			_arc(Vector2(12, 21), 7.5, PI, TAU)
		"group":
			# Three heads: a community.
			_circle(Vector2(12, 7.5), 3.4)
			_arc(Vector2(12, 19), 6.2, PI, TAU)
			_circle(Vector2(5, 10), 2.6)
			_arc(Vector2(5, 20), 4.4, PI * 1.05, PI * 1.6)
			_circle(Vector2(19, 10), 2.6)
			_arc(Vector2(19, 20), 4.4, PI * 1.4, PI * 1.95)
		"user_add":
			_circle(Vector2(9, 8), 3.8)
			_arc(Vector2(9, 21), 7.0, PI, TAU)
			_line([Vector2(18.5, 6), Vector2(18.5, 13)])
			_line([Vector2(15, 9.5), Vector2(22, 9.5)])
		"hand":
			_line([Vector2(8, 13), Vector2(8, 5.5)])
			_line([Vector2(11.5, 11), Vector2(11.5, 3.5)])
			_line([Vector2(15, 11), Vector2(15, 4.5)])
			_line([Vector2(18.5, 12), Vector2(18.5, 7)])
			_line([Vector2(8, 13), Vector2(5, 10.5), Vector2(4, 13), Vector2(8.5, 19.5), Vector2(15, 21),
				Vector2(18.5, 17), Vector2(18.5, 12)])
		"heart":
			_poly([Vector2(12, 20), Vector2(4, 12), Vector2(3.5, 7.5), Vector2(6, 4.5), Vector2(9.5, 4.5),
				Vector2(12, 7.5), Vector2(14.5, 4.5), Vector2(18, 4.5), Vector2(20.5, 7.5), Vector2(20, 12)])
		"menu":
			for y in [6.5, 12.0, 17.5]:
				_line([Vector2(4.5, y), Vector2(19.5, y)])
		"code":
			_line([Vector2(8, 7), Vector2(3, 12), Vector2(8, 17)])
			_line([Vector2(16, 7), Vector2(21, 12), Vector2(16, 17)])
			_line([Vector2(13.5, 5), Vector2(10.5, 19)])
		"send":
			_poly([Vector2(3, 4), Vector2(21, 12), Vector2(3, 20), Vector2(6, 12)])
		"jump":
			_line([Vector2(12, 20), Vector2(12, 5)])
			_line([Vector2(5.5, 11), Vector2(12, 4.5), Vector2(18.5, 11)])
		"star":
			var pts := []
			for k in 10:
				var a := -PI / 2.0 + TAU * k / 10.0
				var r := 9.5 if k % 2 == 0 else 4.2
				pts.append(Vector2(12, 12.5) + Vector2(cos(a), sin(a)) * r)
			_poly(pts)
		"music":
			_line([Vector2(9, 18), Vector2(9, 5), Vector2(19, 3), Vector2(19, 16)])
			_circle(Vector2(6.5, 18), 2.8, true)
			_circle(Vector2(16.5, 16), 2.8, true)
		"chair":
			_line([Vector2(7, 3), Vector2(7, 21)])
			_line([Vector2(7, 13), Vector2(18, 13), Vector2(18, 21)])
			_line([Vector2(7, 13), Vector2(7, 13)])
		"car":
			# A little car from the side: body, cabin, two wheels.
			_line([Vector2(3, 16), Vector2(3, 12.5), Vector2(6.5, 11.5), Vector2(9, 7.5), Vector2(15.5, 7.5),
				Vector2(18, 11.5), Vector2(21, 12.5), Vector2(21, 16), Vector2(3, 16)])
			_line([Vector2(9.5, 11.5), Vector2(17.5, 11.5)])
			_circle(Vector2(7.5, 17), 2.4, true)
			_circle(Vector2(16.5, 17), 2.4, true)
		"smile":
			_circle(Vector2(12, 12), 9.0)
			_circle(Vector2(9, 10), 1.3, true)
			_circle(Vector2(15, 10), 1.3, true)
			_arc(Vector2(12, 12.5), 4.5, 0.2, PI - 0.2)
		"clap":
			_line([Vector2(6, 20), Vector2(9, 9), Vector2(12, 6)])
			_line([Vector2(18, 20), Vector2(15, 9), Vector2(12, 6)])
			_line([Vector2(4, 5), Vector2(6, 7)])
			_line([Vector2(20, 5), Vector2(18, 7)])
			_line([Vector2(12, 1.5), Vector2(12, 3)])
		"mic", "mic_off":
			_line([Vector2(9.5, 5), Vector2(9.5, 12), Vector2(10.5, 14), Vector2(13.5, 14), Vector2(14.5, 12), Vector2(14.5, 5), Vector2(13.5, 3), Vector2(10.5, 3), Vector2(9.5, 5)])
			_arc(Vector2(12, 11), 6.0, 0.0, PI)
			_line([Vector2(12, 17), Vector2(12, 21)])
			_line([Vector2(8.5, 21), Vector2(15.5, 21)])
			if kind == "mic_off":
				_line([Vector2(4, 4), Vector2(20, 20)])
		"camera":
			_line([Vector2(3, 8), Vector2(21, 8), Vector2(21, 19), Vector2(3, 19), Vector2(3, 8)])
			_line([Vector2(8, 8), Vector2(10, 5), Vector2(14, 5), Vector2(16, 8)])
			_circle(Vector2(12, 13.5), 3.2)
		"reset":
			_arc(Vector2(12, 12), 7.5, PI * 0.65, PI * 2.35)
			_poly([Vector2(3.5, 6.5), Vector2(9, 5), Vector2(5.5, 11)])
		"shield":
			_line([Vector2(12, 3), Vector2(20, 6), Vector2(19, 13), Vector2(12, 21), Vector2(5, 13), Vector2(4, 6), Vector2(12, 3)])
			_line([Vector2(7, 7), Vector2(17, 17)])
		"like":
			_line([Vector2(3, 11), Vector2(7, 11), Vector2(7, 21), Vector2(3, 21), Vector2(3, 11)])
			_line([Vector2(7, 11), Vector2(11, 3.5), Vector2(13, 4), Vector2(13.5, 9), Vector2(20, 9),
				Vector2(21, 11), Vector2(19, 20), Vector2(17.5, 21), Vector2(7, 21)])
		"dislike":
			_line([Vector2(3, 13), Vector2(7, 13), Vector2(7, 3), Vector2(3, 3), Vector2(3, 13)])
			_line([Vector2(7, 13), Vector2(11, 20.5), Vector2(13, 20), Vector2(13.5, 15), Vector2(20, 15),
				Vector2(21, 13), Vector2(19, 4), Vector2(17.5, 3), Vector2(7, 3)])
		"eye":
			_arc(Vector2(12, 19), 11.0, PI * 1.2, PI * 1.8)
			_arc(Vector2(12, 5), 11.0, PI * 0.2, PI * 0.8)
			_circle(Vector2(12, 12), 3.0, true)
		"back":
			_line([Vector2(15, 4), Vector2(7, 12), Vector2(15, 20)])
		"down":
			_line([Vector2(5, 9), Vector2(12, 16), Vector2(19, 9)])
		"lock":
			# A padlock: shift lock.
			_line([Vector2(5, 11), Vector2(19, 11), Vector2(19, 21), Vector2(5, 21), Vector2(5, 11)])
			_arc(Vector2(12, 8), 4.5, PI, TAU)
			_line([Vector2(7.5, 8), Vector2(7.5, 11)])
			_line([Vector2(16.5, 8), Vector2(16.5, 11)])
			_circle(Vector2(12, 16), 1.4, true)
		"run":
			# A lightning bolt: go fast.
			_poly([Vector2(13.5, 2.5), Vector2(5, 13.5), Vector2(11, 13.5), Vector2(9.5, 21.5), Vector2(19, 9.5), Vector2(13, 9.5)])
		"shop":
			_line([Vector2(4.5, 8), Vector2(19.5, 8), Vector2(18.5, 20.5), Vector2(5.5, 20.5), Vector2(4.5, 8)])
			_line([Vector2(8.5, 10.5), Vector2(8.5, 6.5)])
			_arc(Vector2(12, 6.5), 3.5, PI, TAU)
			_line([Vector2(15.5, 6.5), Vector2(15.5, 10.5)])
		"backpack":
			_line([Vector2(9, 6), Vector2(9, 4), Vector2(15, 4), Vector2(15, 6)])
			_line([Vector2(6, 21), Vector2(4.5, 19.5), Vector2(4.5, 9.5), Vector2(7, 6.5), Vector2(17, 6.5),
				Vector2(19.5, 9.5), Vector2(19.5, 19.5), Vector2(18, 21), Vector2(6, 21)])
			_line([Vector2(8, 13), Vector2(16, 13), Vector2(16, 17), Vector2(8, 17), Vector2(8, 13)])
