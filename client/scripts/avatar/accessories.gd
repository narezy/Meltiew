class_name Accessories
extends RefCounted
## Accessories come from the server's catalog (GET /api/accessories): each one is a
## list of primitives placed on a bone. New ones show up without an app update.
## A copy ships with the app and the last catalog seen is cached for offline starts.
## Coordinates are melly.glb model units relative to the bone, +Y up, +Z front.

const BUNDLED := "res://assets/accessories.json"
const REMODELS := "res://assets/accessory_remodels.json"
const CACHE := "user://accessories.json"

static var _items: Array = []
static var _by_id := {}
static var _mats := {}
static var _meshes := {}
static var _batches := {}
static var _stock := {}
static var _remodels := {}
static var _art_ready := false
## Bumped whenever a new catalog arrives (thumbnails are cached per version).
static var version := 0
static var max_worn := 4


static func _ensure() -> void:
	if not _items.is_empty():
		return
	var text := FileAccess.get_file_as_string(CACHE) if FileAccess.file_exists(CACHE) else ""
	if not _set_catalog(JSON.parse_string(text) if text != "" else null):
		_set_catalog(JSON.parse_string(FileAccess.get_file_as_string(BUNDLED)))


static func _set_catalog(data: Variant) -> bool:
	if not (data is Dictionary and data.get("items") is Array):
		return false
	var item_list: Array = []
	var index := {}
	for it in data.items:
		if not (it is Dictionary and it.get("id") is String and it.get("parts") is Array):
			continue
		if not index.has(it.id):
			index[it.id] = it
			item_list.append(it)
	if index.is_empty():
		return false
	_items = item_list
	_by_id = index
	_meshes.clear()
	_batches.clear()
	max_worn = clampi(int(data.get("max_worn", 4)), 1, 12)
	version += 1
	return true


## Fetches the latest catalog (call at startup).
static func refresh() -> void:
	_ensure()
	var r := await Api.request("GET", "/api/accessories")
	if r.ok and _set_catalog(r.data):
		var f := FileAccess.open(CACHE, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(r.data))


static func items() -> Array:
	_ensure()
	return _items


static func has(id: String) -> bool:
	_ensure()
	return _by_id.has(id)


static func slot_of(id: String) -> String:
	_ensure()
	return str(_by_id.get(id, {}).get("slot", ""))


static func bone_of(id: String) -> String:
	_ensure()
	return str(_by_id.get(id, {}).get("bone", "Head"))


static func name_of(id: String) -> String:
	_ensure()
	var names: Dictionary = _by_id.get(id, {}).get("name", {})
	return str(names.get(L.lang, names.get("en", id)))


## Puts `id` on, taking off whatever sat in the same slot; keeps at most max_worn.
static func wear(worn: Array, id: String) -> Array:
	var slot := slot_of(id)
	var out: Array = worn.filter(func(w): return slot_of(str(w)) != slot and str(w) != id)
	out.append(id)
	while out.size() > max_worn:
		out.pop_front()
	return out


static func random_look() -> Array:
	_ensure()
	var out: Array = []
	for i in randi_range(0, 2):
		if not _items.is_empty():
			out = wear(out, str(_items.pick_random().id))
	return out


static func _load_art() -> void:
	if _art_ready:
		return
	_art_ready = true
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUNDLED))
	if catalog is Dictionary and catalog.get("items") is Array:
		for item in catalog.items:
			if item is Dictionary and item.get("id") is String:
				_stock[item.id] = item
	var art: Variant = JSON.parse_string(FileAccess.get_file_as_string(REMODELS))
	if art is Dictionary and int(art.get("revision", 0)) == 1 and art.get("models") is Dictionary:
		_remodels = art.models


static func _visual_parts(id: String, def: Dictionary) -> Array:
	_load_art()
	var stock: Dictionary = _stock.get(id, {})
	for field in ["slot", "bone", "pos", "rot", "parts"]:
		if stock.get(field) != def.get(field):
			return def.get("parts", [])
	var local: Variant = _remodels.get(id)
	if local is Array and not local.is_empty():
		return local
	return def.get("parts", [])


static func has_remodels(worn: Array) -> bool:
	_ensure()
	for value in worn:
		var id := str(value)
		var def: Dictionary = _by_id.get(id, {})
		if not def.is_empty():
			var parts := _visual_parts(id, def)
			if _remodels.has(id) and parts == _remodels[id]:
				return true
	return false


## The 3D model of one accessory (unattached), or null for an unknown id.
static func build(id: String, animate := true) -> Node3D:
	_ensure()
	var def: Dictionary = _by_id.get(id, {})
	if def.is_empty():
		return null
	var root := Node3D.new()
	root.name = id
	_place(root, def)
	var parts := _visual_parts(id, def)
	if _remodels.has(id) and parts == _remodels[id]:
		if not _batches.has(id):
			var batch := _branch()
			_collect(parts, batch, Transform3D.IDENTITY)
			_pack(batch)
			_batches[id] = batch
		_emit_batch(root, _batches[id], animate)
	else:
		for i in parts.size():
			if parts[i] is Dictionary:
				_add_part(root, parts[i], "%s/%d" % [id, i], animate)
	return root


static func _branch(pose := Transform3D.IDENTITY, motion: Dictionary = {}) -> Dictionary:
	return {"pose": pose, "motion": motion, "children": [], "facets": {}, "surfaces": []}


static func _part_pose(p: Dictionary) -> Transform3D:
	var degrees := _v3(p.get("rot", [0, 0, 0]))
	return Transform3D(Basis.from_euler(degrees * (PI / 180.0)), _v3(p.get("pos", [0, 0, 0])))


static func _collect(parts: Array, branch: Dictionary, accumulated: Transform3D) -> void:
	for part in parts:
		if not part is Dictionary:
			continue
		var p: Dictionary = part
		var own := _part_pose(p)
		var parent := branch
		var t := accumulated * own
		if p.get("anim") is Dictionary:
			if not accumulated.is_equal_approx(Transform3D.IDENTITY):
				var holder := _branch(accumulated)
				parent.children.append(holder)
				parent = holder
			var moving := _branch(own, p.anim)
			parent.children.append(moving)
			parent = moving
			t = Transform3D.IDENTITY
		var shape := str(p.get("shape", "box"))
		if shape == "group":
			var children: Array = p.get("parts", [])
			_collect(children, parent, t)
			continue
		var geo := _mesh(shape, p)
		if geo == null:
			continue
		var color := str(p.get("color", "#ffffff"))
		var rough := float(p.get("rough", 0.7))
		var metal := float(p.get("metal", 0.0))
		var glow := float(p.get("glow", 0.0))
		var tint := Color(color).srgb_to_linear() if glow <= 0.0 else Color.WHITE
		var material := _tinted_mat(rough, metal) if glow <= 0.0 else _mat(color, rough, metal, glow)
		var shadow := bool(p.get("shadow", true))
		var key := "%d:%s" % [material.get_instance_id(), str(shadow)]
		if not parent.facets.has(key):
			parent.facets[key] = {"material": material, "shadow": shadow, "parts": []}
		parent.facets[key].parts.append([geo, t, tint])



static func _pack(branch: Dictionary) -> void:
	for piece: Dictionary in branch.facets.values():
		var geo := _join_meshes(piece.parts)
		if geo != null:
			branch.surfaces.append({"mesh": geo, "material": piece.material, "shadow": piece.shadow})
	branch.facets.clear()
	for child: Dictionary in branch.children:
		_pack(child)


static func _join_meshes(pieces: Array) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for pair: Array in pieces:
		var mesh: Mesh = pair[0]
		var t: Transform3D = pair[1]
		var color: Color = pair[2]
		for s in mesh.get_surface_count():
			var geometry := mesh.surface_get_arrays(s)
			var points: PackedVector3Array = geometry[Mesh.ARRAY_VERTEX]
			var directions: PackedVector3Array = geometry[Mesh.ARRAY_NORMAL]
			if points.is_empty() or points.size() != directions.size():
				continue
			var offset := vertices.size()
			for i in points.size():
				vertices.append(t * points[i])
				normals.append((t.basis * directions[i]).normalized())
				colors.append(color)
			var order: Variant = geometry[Mesh.ARRAY_INDEX]
			if order is PackedInt32Array and not order.is_empty():
				for index: int in order:
					indices.append(offset + index)
			else:
				for index in points.size():
					indices.append(offset + index)
	if indices.is_empty():
		return null
	var cooked := []
	cooked.resize(Mesh.ARRAY_MAX)
	cooked[Mesh.ARRAY_VERTEX] = vertices
	cooked[Mesh.ARRAY_NORMAL] = normals
	cooked[Mesh.ARRAY_COLOR] = colors
	cooked[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cooked)
	return out


static func _emit_batch(parent: Node3D, branch: Dictionary, animate: bool) -> void:
	for surface: Dictionary in branch.surfaces:
		var node := MeshInstance3D.new()
		node.mesh = surface.mesh
		node.material_override = surface.material
		if not surface.shadow:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)
	for child: Dictionary in branch.children:
		var node := Node3D.new()
		node.transform = child.pose
		parent.add_child(node)
		_emit_batch(node, child, animate)
		if animate and not child.motion.is_empty():
			_start_motion(node, child.motion)


static func _start_motion(node: Node3D, motion: Dictionary) -> void:
	var start := _animate.bind(node, motion)
	if node.is_inside_tree():
		start.call()
	else:
		node.ready.connect(start, CONNECT_ONE_SHOT)


static func _place(n: Node3D, p: Dictionary) -> void:
	var pos: Array = p.get("pos", [0, 0, 0])
	n.position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	var rot: Array = p.get("rot", [0, 0, 0])
	n.rotation_degrees = Vector3(float(rot[0]), float(rot[1]), float(rot[2]))


static func _add_part(parent: Node3D, p: Dictionary, key: String, animate: bool) -> void:
	var shape := str(p.get("shape", "box"))
	var node: Node3D
	if shape == "group":
		node = Node3D.new()
		var children: Array = p.get("parts", [])
		for i in children.size():
			if children[i] is Dictionary:
				_add_part(node, children[i], "%s/%d" % [key, i], animate)
	else:
		var mesh := _meshes.get(key) as Mesh
		if mesh == null:
			mesh = _mesh(shape, p)
			if mesh == null:
				return
			_meshes[key] = mesh
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _mat(str(p.get("color", "#ffffff")), float(p.get("rough", 0.7)), float(p.get("metal", 0.0)), float(p.get("glow", 0.0)))
		if p.get("shadow", true) == false:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node = mi
	_place(node, p)
	parent.add_child(node)
	if animate and p.get("anim") is Dictionary:
		_start_motion(node, p.anim)


static func _mesh(shape: String, p: Dictionary) -> Mesh:
	match shape:
		"box":
			var m := BoxMesh.new()
			m.size = _v3(p.get("size", [1, 1, 1]))
			return m
		"prism":
			var m := PrismMesh.new()
			m.size = _v3(p.get("size", [1, 1, 1]))
			return m
		"sphere":
			var m := SphereMesh.new()
			m.radius = float(p.get("r", 0.5))
			m.height = float(p.get("h", m.radius * 2.0))
			m.is_hemisphere = bool(p.get("half", false))
			m.radial_segments = clampi(int(p.get("segments", 24)), 8, 32)
			m.rings = clampi(int(p.get("rings", 12)), 4, 16)
			return m
		"cylinder", "cone":
			var m := CylinderMesh.new()
			m.top_radius = 0.0 if shape == "cone" else float(p.get("top", 0.5))
			m.bottom_radius = float(p.get("bottom", 0.5))
			m.height = float(p.get("h", 1.0))
			m.radial_segments = clampi(int(p.get("segments", 24)), 8, 32)
			return m
		"torus":
			var m := TorusMesh.new()
			m.inner_radius = float(p.get("inner", 0.4))
			m.outer_radius = float(p.get("outer", 0.5))
			m.rings = clampi(int(p.get("rings", 32)), 8, 48)
			if p.has("segments"):
				m.ring_segments = clampi(int(p.segments), 6, 32)
			return m
		"capsule":
			var m := CapsuleMesh.new()
			m.radius = float(p.get("r", 0.2))
			m.height = float(p.get("h", 0.8))
			return m
		"extrude":
			var outline: Array = p.get("outline", [])
			if outline.size() < 3:
				return null
			return extrude_mesh(outline.map(func(a): return Vector2(float(a[0]), float(a[1]))), float(p.get("depth", 0.1)), float(p.get("bevel", 0.0)))
		"loft":
			return loft_mesh(p)
		"tube":
			var pts: Array = p.get("points", [])
			if pts.size() < 2:
				return null
			return tube_mesh(pts.map(func(a): return _v3(a)), float(p.get("r", 0.1)), float(p.get("r_end", p.get("r", 0.1))))
	return null


static func loft_mesh(p: Dictionary) -> ArrayMesh:
	var samples: Variant = p.get("rings")
	if not (samples is Array and samples.size() >= 2 and samples.size() <= 32):
		return null
	var sections: Array[Vector3] = []
	var centers: Array[Vector2] = []
	var last := -INF
	for sample in samples:
		if not (sample is Array and sample.size() >= 3 and sample.size() <= 5):
			return null
		for coord in sample:
			if not (coord is float or coord is int) or not is_finite(float(coord)) or absf(float(coord)) > 16.0:
				return null
		var y := float(sample[0])
		var rx := float(sample[1])
		var rz := float(sample[2])
		if y <= last + 0.0001 or rx <= 0.0001 or rz <= 0.0001:
			return null
		last = y
		sections.append(Vector3(rx, y, rz))
		centers.append(Vector2(float(sample[3]) if sample.size() >= 4 else 0.0, float(sample[4]) if sample.size() >= 5 else 0.0))
	var sides := clampi(int(p.get("segments", 20)), 8, 32)
	var out := PackedVector3Array()
	var normals := PackedVector3Array()
	var order := PackedInt32Array()
	for ring in sections.size():
		for side in sides:
			var angle := TAU * float(side) / sides
			var axis := Vector2(cos(angle), sin(angle))
			var here := _loft_vertex(sections[ring], centers[ring], axis)
			var before := maxi(0, ring - 1)
			var after := mini(sections.size() - 1, ring + 1)
			var up := _loft_vertex(sections[after], centers[after], axis) - _loft_vertex(sections[before], centers[before], axis)
			var tangent := Vector3(-sections[ring].x * axis.y, 0, sections[ring].z * axis.x)
			out.append(here)
			normals.append(up.cross(tangent).normalized())
	for ring in sections.size() - 1:
		for side in sides:
			var j := (side + 1) % sides
			var a := ring * sides + side
			var b := ring * sides + j
			var c := (ring + 1) * sides + j
			var d := (ring + 1) * sides + side
			order.append_array(PackedInt32Array([a, b, d, b, c, d]))
	if bool(p.get("caps", true)):
		for end in [0, sections.size() - 1]:
			var normal := Vector3.DOWN if end == 0 else Vector3.UP
			var hub := out.size()
			out.append(Vector3(centers[end].x, sections[end].y, centers[end].y))
			normals.append(normal)
			for side in sides:
				out.append(out[end * sides + side])
				normals.append(normal)
			for side in sides:
				var a := hub + 1 + side
				var b := hub + 1 + (side + 1) % sides
				order.append_array(PackedInt32Array([hub, b, a] if end == 0 else [hub, a, b]))
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = order
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _loft_vertex(section: Vector3, center: Vector2, axis: Vector2) -> Vector3:
	return Vector3(center.x + section.x * axis.x, section.y, center.y + section.z * axis.y)


## A flat outline (x, y) pushed out `depth` along z (centered), its edge rounded
## by `bevel`: hearts, bows, wings, scarf ends. Same algorithm as the website's.
static func extrude_mesh(outline: Array, depth: float, bevel: float) -> ArrayMesh:
	var pts := PackedVector2Array()
	for p in outline:
		if pts.is_empty() or (p as Vector2).distance_to(pts[pts.size() - 1]) > 0.0005:
			pts.append(p)
	if pts.size() > 3 and pts[0].distance_to(pts[pts.size() - 1]) <= 0.0005:
		pts.remove_at(pts.size() - 1)
	# Counter-clockwise, so edge normals point out.
	var area := 0.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		area += a.x * b.y - b.x * a.y
	if area < 0.0:
		pts.reverse()
	var n := pts.size()
	var normals := PackedVector2Array()
	for i in n:
		var prev := pts[(i - 1 + n) % n]
		var cur := pts[i]
		var next := pts[(i + 1) % n]
		var e1 := (cur - prev).normalized()
		var e2 := (next - cur).normalized()
		var n1 := Vector2(e1.y, -e1.x)
		var n2 := Vector2(e2.y, -e2.x)
		var m := (n1 + n2).normalized()
		if m == Vector2.ZERO:
			m = n1
		normals.append(m / maxf(m.dot(n1), 0.5))  # miter, capped
	bevel = clampf(bevel, 0.0, depth / 2.0)
	var half := depth / 2.0 - bevel
	var steps := 3 if bevel > 0.0 else 0
	# Rings from the bottom face round the edge to the top face: [inset, z, angle].
	var rings: Array = []
	for k in range(-steps, 1):
		var a := PI / 2.0 * k / maxf(steps, 1)
		rings.append([bevel * (1.0 - cos(a)), -half + bevel * sin(a), a])
	for k in range(0, steps + 1):
		var a := PI / 2.0 * k / maxf(steps, 1)
		rings.append([bevel * (1.0 - cos(a)), half + bevel * sin(a), a])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vert := func(i: int, r: Array) -> Array:
		var p2: Vector2 = pts[i] - normals[i] * float(r[0])
		var nn: Vector2 = normals[i].normalized()
		var a: float = r[2]
		return [Vector3(p2.x, p2.y, r[1]), Vector3(nn.x * cos(a), nn.y * cos(a), sin(a)).normalized()]
	# Godot's front faces wind the other way from the website's (three.js); emit reversed.
	var tri := func(a: Array, b: Array, c: Array) -> void:
		for v in [a, c, b]:
			st.set_normal(v[1])
			st.add_vertex(v[0])
	for r in rings.size() - 1:
		for i in n:
			var j := (i + 1) % n
			var A: Array = vert.call(i, rings[r])
			var B: Array = vert.call(j, rings[r])
			var C: Array = vert.call(j, rings[r + 1])
			var D: Array = vert.call(i, rings[r + 1])
			tri.call(A, B, C)
			tri.call(A, C, D)
	# Caps from the fully inset outline.
	var cap := PackedVector2Array()
	for i in n:
		cap.append(pts[i] - normals[i] * bevel)
	var idx := Geometry2D.triangulate_polygon(cap)
	if idx.is_empty():
		# The inset outline can cross itself in tight notches; the outline itself can't.
		cap = pts
		idx = Geometry2D.triangulate_polygon(cap)
	var top_z := depth / 2.0
	for t in range(0, idx.size(), 3):
		var a2 := cap[idx[t]]
		var b2 := cap[idx[t + 1]]
		var c2 := cap[idx[t + 2]]
		if (b2 - a2).cross(c2 - a2) < 0.0:
			var tmp := b2
			b2 = c2
			c2 = tmp
		tri.call([Vector3(a2.x, a2.y, top_z), Vector3.BACK], [Vector3(b2.x, b2.y, top_z), Vector3.BACK], [Vector3(c2.x, c2.y, top_z), Vector3.BACK])
		tri.call([Vector3(a2.x, a2.y, -top_z), Vector3.FORWARD], [Vector3(c2.x, c2.y, -top_z), Vector3.FORWARD], [Vector3(b2.x, b2.y, -top_z), Vector3.FORWARD])
	return st.commit()


## A smooth tube along a Catmull-Rom curve through `points`, narrowing from `r0`
## to `r1`, with a rounded tip (tails, cables, horns...).
static func tube_mesh(points: Array, r0: float, r1: float, sides := 12, per_segment := 8) -> ArrayMesh:
	# Sample the curve.
	var path: Array[Vector3] = []
	var n := points.size()
	for i in n - 1:
		var p0: Vector3 = points[maxi(i - 1, 0)]
		var p1: Vector3 = points[i]
		var p2: Vector3 = points[i + 1]
		var p3: Vector3 = points[mini(i + 2, n - 1)]
		for k in per_segment:
			var t := float(k) / per_segment
			path.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t))
	path.append(points[n - 1])
	# A rounded tip: a few more rings shrinking to a point past the end.
	var tip_dir: Vector3 = (path[-1] - path[-2]).normalized()
	var rings: Array = []  # [center, radius]
	for i in path.size():
		rings.append([path[i], lerpf(r0, r1, float(i) / (path.size() - 1))])
	for k in range(1, 5):
		var a := PI * 0.5 * k / 4.0
		rings.append([path[-1] + tip_dir * r1 * sin(a), r1 * cos(a)])
	# Frames that don't twist along the curve (parallel transport).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tangent: Vector3 = (rings[1][0] - rings[0][0]).normalized()
	var normal := tangent.cross(Vector3.RIGHT if absf(tangent.x) < 0.9 else Vector3.UP).normalized()
	var ring_verts: Array = []
	for i in rings.size():
		var c: Vector3 = rings[i][0]
		var t_new: Vector3 = ((rings[mini(i + 1, rings.size() - 1)][0] - rings[maxi(i - 1, 0)][0]) as Vector3).normalized()
		if t_new.length() > 0.0:
			var axis := tangent.cross(t_new)
			if axis.length() > 0.0001:
				normal = normal.rotated(axis.normalized(), tangent.signed_angle_to(t_new, axis.normalized()))
			tangent = t_new
		var binormal := tangent.cross(normal).normalized()
		var verts: Array = []
		for s in sides + 1:
			var ang := TAU * s / sides
			var dir := normal * cos(ang) + binormal * sin(ang)
			verts.append([c + dir * float(rings[i][1]), dir])
		ring_verts.append(verts)
	for i in ring_verts.size() - 1:
		for s in sides:
			var a: Array = ring_verts[i][s]
			var b: Array = ring_verts[i][s + 1]
			var c2: Array = ring_verts[i + 1][s]
			var d: Array = ring_verts[i + 1][s + 1]
			for v in [a, c2, b, b, c2, d]:
				st.set_normal(v[1])
				st.add_vertex(v[0])
	# Close the base (it sits against the body anyway).
	var base: Vector3 = rings[0][0]
	var back: Vector3 = -((rings[1][0] - rings[0][0]) as Vector3).normalized()
	for s in sides:
		for v in [[base, back], ring_verts[0][s + 1], ring_verts[0][s]]:
			st.set_normal(back)
			st.add_vertex(v[0])
	return st.commit()


static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _tinted_mat(rough: float, metal: float) -> StandardMaterial3D:
	var key := "tinted|%.2f|%.2f" % [rough, metal]
	if _mats.has(key):
		return _mats[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.roughness = rough
	material.metallic = metal
	_mats[key] = material
	return material


static func _mat(color: String, rough: float, metal: float, glow: float) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [color, rough, metal, glow]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color)
	m.roughness = rough
	m.metallic = metal
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = Color(color)
		m.emission_energy_multiplier = glow
	_mats[key] = m
	return m


## Simple looping motion: bob (up and down), sway (rock around an axis), spin.
static func _animate(n: Node3D, a: Dictionary) -> void:
	var period := maxf(float(a.get("period", 2.0)), 0.1)
	match str(a.get("type", "")):
		"bob":
			var y := n.position.y
			var t := n.create_tween().set_loops()
			t.tween_property(n, "position:y", y + float(a.get("amp", 0.1)), period / 2.0).set_trans(Tween.TRANS_SINE)
			t.tween_property(n, "position:y", y, period / 2.0).set_trans(Tween.TRANS_SINE)
		"sway":
			var axis := {"x": 0, "y": 1, "z": 2}.get(str(a.get("axis", "y")), 1) as int
			var base := n.rotation_degrees
			var deg := float(a.get("deg", 10.0))
			var left := base
			left[axis] += deg
			var right := base
			right[axis] -= deg
			n.rotation_degrees = right
			var t := n.create_tween().set_loops()
			t.tween_property(n, "rotation_degrees", left, period / 2.0).set_trans(Tween.TRANS_SINE)
			t.tween_property(n, "rotation_degrees", right, period / 2.0).set_trans(Tween.TRANS_SINE)
		"spin":
			var t := n.create_tween().set_loops()
			t.tween_property(n, "rotation_degrees:y", n.rotation_degrees.y + 360.0, period).from(n.rotation_degrees.y)
