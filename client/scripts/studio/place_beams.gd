extends Node3D

const MATERIAL := preload("res://assets/shaders/place_beam.gdshader")

var _tree: PlaceTree
var _resolve: Callable
var _beams := {}


func setup(tree: PlaceTree, resolve_anchor: Callable) -> void:
	_tree = tree
	_resolve = resolve_anchor
	set_process(false)


func mesh_of(id: String) -> MeshInstance3D:
	return _beams.get(id, {}).get("mesh")


func add(id: String) -> void:
	if _beams.has(id):
		return
	var mi := MeshInstance3D.new()
	mi.top_level = true
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = MATERIAL
	mi.material_override = mat
	add_child(mi)
	_beams[id] = {"mesh": mi, "material": mat, "from": Transform3D.IDENTITY, "to": Transform3D.IDENTITY,
		"dirty": true, "ref": "", "phase": 0.0, "speed": 0.0}
	set_process(true)
	restyle(id)


func remove(id: String) -> void:
	if _beams.has(id):
		_beams[id].mesh.queue_free()
		_beams.erase(id)
		set_process(not _beams.is_empty())


func has(id: String) -> bool:
	return _beams.has(id)


func restyle(id: String) -> void:
	var e: Dictionary = _beams[id]
	var mi: MeshInstance3D = e.mesh
	var mat: ShaderMaterial = e.material
	mat.set_shader_parameter("face_camera", _tree.prop(id, "FaceCamera") == true)
	e.speed = clampf(_number(id, "TextureSpeed"), -20.0, 20.0)
	e.dirty = true
	var ref := str(_tree.prop(id, "Texture"))
	if ref != e.ref:
		e.ref = ref
		e.phase = 0.0
		mat.set_shader_parameter("texture_phase", 0.0)
		mat.set_shader_parameter("beam_texture", null)
		if ref != "":
			AssetCache.fetch(ref, func(tex: Texture2D):
				if is_instance_valid(mi) and mesh_of(id) == mi and e.ref == ref:
					mat.set_shader_parameter("beam_texture", tex))
	_refresh(id, e, 0.0)


func _process(delta: float) -> void:
	for id: String in _beams:
		_refresh(id, _beams[id], delta)


func _refresh(id: String, e: Dictionary, delta: float) -> void:
	var mi: MeshInstance3D = e.mesh
	if _tree.prop(id, "Enabled") != true:
		mi.visible = false
		return
	var first := _tree.reference_target(id, "Attachment0")
	var last := _tree.reference_target(id, "Attachment1")
	if first == "" or last == "" or first == last:
		mi.visible = false
		return
	var a: Node3D = _resolve.call(first)
	var b: Node3D = _resolve.call(last)
	if a == null or b == null:
		mi.visible = false
		return
	var af := a.global_transform
	var bf := b.global_transform
	if not af.is_finite() or not bf.is_finite():
		mi.visible = false
		return
	if e.dirty or not af.is_equal_approx(e.from) or not bf.is_equal_approx(e.to):
		e.from = af
		e.to = bf
		e.dirty = false
		mi.global_position = af.origin
		mi.mesh = _ribbon(id, af, bf)
	mi.visible = mi.mesh != null
	if mi.visible and e.ref != "" and not is_zero_approx(e.speed) and delta > 0.0:
		e.phase = fposmod(e.phase - delta * e.speed, 1.0)
		(e.material as ShaderMaterial).set_shader_parameter("texture_phase", e.phase)


func _ribbon(id: String, a: Transform3D, b: Transform3D) -> ArrayMesh:
	var width0 := clampf(_number(id, "Width0"), 0.0, 64.0)
	var width1 := clampf(_number(id, "Width1"), 0.0, 64.0)
	if maxf(width0, width1) < 0.0001:
		return null
	var end := b.origin - a.origin
	var ctrl0 := a.basis.x.normalized() * clampf(_number(id, "CurveSize0"), -1024.0, 1024.0)
	var ctrl1 := end - b.basis.x.normalized() * clampf(_number(id, "CurveSize1"), -1024.0, 1024.0)
	var count := roundi(clampf(_number(id, "Segments"), 1.0, 64.0))
	var length_per_tile := clampf(_number(id, "TextureLength"), 0.05, 4096.0)
	var color0 := _color(id, "Color")
	var color1 := _color(id, "ColorEnd")
	color0.a = 1.0 - clampf(_number(id, "Transparency"), 0.0, 1.0)
	color1.a = 1.0 - clampf(_number(id, "TransparencyEnd"), 0.0, 1.0)
	var points := PackedVector3Array()
	for i in count + 1:
		points.append(Vector3.ZERO.bezier_interpolate(ctrl0, ctrl1, end, float(i) / count))

	var verts := PackedVector3Array()
	var alongs := PackedVector3Array()
	var sides := PackedFloat32Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var offsets := PackedVector2Array()
	var triangles := PackedInt32Array()
	var arc := 0.0
	for i in count + 1:
		var t := float(i) / count
		var point := points[i]
		var before := points[maxi(i - 1, 0)]
		var after := points[mini(i + 1, count)]
		if i > 0:
			arc += point.distance_to(before)
		var along := (after - before).normalized()
		if along.is_zero_approx():
			along = end.normalized() if not end.is_zero_approx() else Vector3.RIGHT
		var up := a.basis.y.lerp(b.basis.y, t)
		var side := up - along * along.dot(up)
		if side.length_squared() < 0.00001:
			side = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT)
		side = side.normalized()
		for j in 2:
			verts.append(point)
			alongs.append(along)
			sides.append_array(PackedFloat32Array([side.x, side.y, side.z, 1.0]))
			colors.append(color0.lerp(color1, t))
			uvs.append(Vector2(minf(arc / length_per_tile, 65536.0), float(j)))
			offsets.append(Vector2(lerpf(width0, width1, t) * (float(j) - 0.5), 0.0))
		if i < count:
			var k := i * 2
			triangles.append_array(PackedInt32Array([k, k + 1, k + 2, k + 1, k + 3, k + 2]))
	if arc < 0.0001 or not is_finite(arc):
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = alongs
	arrays[Mesh.ARRAY_TANGENT] = sides
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = offsets
	arrays[Mesh.ARRAY_INDEX] = triangles
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = mesh.get_aabb().grow(maxf(width0, width1) * 0.5)
	return mesh


func _number(id: String, key: String) -> float:
	var value: Variant = _tree.prop(id, key)
	if (value is int or value is float) and is_finite(float(value)):
		return float(value)
	return float(StudioSchema.default_of("Beam", key))


func _color(id: String, key: String) -> Color:
	var value: Variant = _tree.prop(id, key)
	return value if value is Color else StudioSchema.default_of("Beam", key)
