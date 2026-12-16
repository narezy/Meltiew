extends Node

const TEST_TEXTURE := "asset://beam-test"

var game_phase := false
var _bad := 0


func _ready() -> void:
	if game_phase:
		_test_game.call_deferred()
	else:
		_test_studio.call_deferred()


func _check(ok: bool, message: String) -> bool:
	if not ok:
		_bad += 1
		printerr("attachment beam: ", message)
	return ok


func _finish() -> void:
	print("attachment beam: %d failures" % _bad)
	get_tree().quit(0 if _bad == 0 else 1)


func _walk_frames() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _test_studio() -> void:
	var doc := EditDoc.new()
	doc.load_melt({})
	var ws := doc.tree.service("Workspace")
	var beam := doc.insert("Beam", ws, {"Width0": 0.65, "Width1": 0.4,
		"CurveSize0": 2.0, "CurveSize1": -0.5, "Color": Color("#ff36bd"), "ColorEnd": Color("#ff36bd"),
		"Texture": TEST_TEXTURE, "TextureSpeed": 1.5, "Segments": 12}, "Loom")
	var left := doc.insert("Part", ws, {"Position": Vector3(-2, 0.5, -4), "Rotation": Vector3(0, 90, 0)}, "Left")
	var a0 := doc.insert("Attachment", left, {"Position": Vector3(0.5, 2, 0), "Orientation": Vector3(0, 0, 45)}, "Socket")
	var omni := doc.insert("PointLight", a0, {"Offset": Vector3(0, 0.3, 0)})
	var spot := doc.insert("SpotLight", a0, {"Face": "Top"})
	var emitter := doc.insert("ParticleEmitter", a0, {"Shape": "Sphere", "Enabled": false})
	var trail := doc.insert("Trail", a0, {"Offset": Vector3(0, 0.5, 0)})
	var right := doc.insert("Part", ws, {"Position": Vector3(2, 0.5, -4)}, "Right")
	var a1 := doc.insert("Attachment", right, {"Position": Vector3(0, 2.3, 0)}, "Socket")
	doc.insert("Part", ws, {"Size": Vector3(64, 1, 64), "Position": Vector3(0, -0.5, 0)}, "Ground")
	doc.insert("SpawnLocation", ws)
	doc.set_prop(beam, "Attachment0", {"$i": a0})
	doc.set_prop(beam, "Attachment1", {"$i": a1})
	doc.undo()
	_check(doc.tree.reference_target(beam, "Attachment1") == "", "undo clears a new endpoint")
	doc.redo()
	_check(doc.tree.reference_target(beam, "Attachment1") == a1, "redo restores the typed endpoint")

	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var image := ImageTexture.create_from_image(img)
	AssetCache.put(TEST_TEXTURE, image)

	var world := PlaceScene.new()
	world.editing = true
	add_child(world)
	world.bind(doc.tree)
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(0, 4, 7)
	camera.look_at(Vector3(0, 2.5, -4), Vector3.UP)
	camera.make_current()
	await _walk_frames()

	var anchor := world.attachment_node(a0)
	var ribbon := world.beams.mesh_of(beam)
	if not _check(anchor != null and ribbon != null and ribbon.mesh != null and ribbon.visible,
		"a Beam before its endpoints in the tree builds after both anchors are available"):
		doc.load_melt({})
		_finish()
		return

	var expected := world.body_of(left).global_transform * Vector3(0.5, 2, 0)
	_check(anchor.global_position.is_equal_approx(expected), "parent rotation is applied to an Attachment's local position")
	_check(anchor.get_node_or_null("AttachmentAxes") != null, "Studio shows a locator for an Attachment")
	var point_light: OmniLight3D = world._lights.get(omni)
	var spot_light: SpotLight3D = world._lights.get(spot)
	_check(point_light != null and point_light.get_parent() == anchor
		and point_light.global_position.is_equal_approx(anchor.global_transform * Vector3(0, 0.3, 0)),
		"point light uses the Attachment transform and local Offset")
	_check(spot_light != null and spot_light.get_parent() == anchor
		and (-spot_light.global_basis.z).is_equal_approx(anchor.global_basis.y),
		"spot light Face uses the Attachment orientation")
	var particle: CPUParticles3D = world.effects._emitters.get(emitter)
	_check(particle != null and particle.global_transform.is_equal_approx(anchor.global_transform)
		and particle.emission_shape == CPUParticles3D.EMISSION_SHAPE_POINT, "particles originate at the Attachment, not the part volume")
	var path: Array = world.effects._trails[trail].points
	_check(path.size() == 1 and (path[0].p as Vector3).is_equal_approx(anchor.global_transform * Vector3(0, 0.5, 0)),
		"trail samples the Attachment's local offset through its parent transform")

	var mat := ribbon.material_override as ShaderMaterial
	_check(mat.get_shader_parameter("beam_texture") == image
		and float(mat.get_shader_parameter("texture_phase")) > 0.0, "beam texture loads and scrolls")
	var geometry := ribbon.mesh
	var arrays := geometry.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var widths: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	_check(verts.size() == 26 and verts[0].is_zero_approx()
		and verts[-1].is_equal_approx(world.attachment_transform(a1).origin - anchor.global_position),
		"mesh has the selected segment count and both exact endpoints")
	_check(is_equal_approx(widths[1].x - widths[0].x, 0.65)
		and is_equal_approx(widths[-1].x - widths[-2].x, 0.4), "geometry retains endpoint widths")
	_check(absf(verts[12].z - verts[-1].z * 0.5) > 0.25, "local attachment direction bends the centerline")

	await _beam_pixels(ribbon, camera, "original Beam")

	camera.position.x += 1.0
	await _walk_frames()
	_check(ribbon.mesh == geometry, "camera movement does not rebuild a face-camera Beam")
	var old_end := world.attachment_transform(a1).origin
	doc.set_prop(right, "Position", Vector3(4, 0.5, -4))
	doc.set_prop(right, "Rotation", Vector3(0, 0, 38))
	await _walk_frames()
	var moved_end := world.attachment_transform(a1).origin
	_check(ribbon.mesh != geometry and not moved_end.is_equal_approx(old_end + Vector3(2, 0, 0)),
		"moving and rotating the part carries an off-center Beam endpoint")
	await _beam_pixels(ribbon, camera, "Beam after moving and rotating the endpoint's parent")
	doc.undo()
	doc.undo()
	await _walk_frames()
	_check(ribbon.visible and world.attachment_transform(a1).origin.is_equal_approx(old_end),
		"undo restores the earlier pose without losing its Beam link")
	doc.redo()
	doc.redo()
	await _walk_frames()
	_check(ribbon.visible and world.attachment_transform(a1).origin.is_equal_approx(moved_end),
		"redo restores the edited pose without losing its Beam link")
	await _beam_pixels(ribbon, camera, "Beam after undo and redo")
	doc.set_prop(beam, "Enabled", false)
	_check(not ribbon.visible, "disabled Beam is hidden")
	doc.undo()
	_check(ribbon.visible, "enabling shows the Beam again")
	doc.move(a1, ws)
	await _walk_frames()
	_check(not ribbon.visible, "a link without an Attachment on a part is hidden")
	doc.undo()
	await _walk_frames()
	_check(ribbon.visible, "reparent undo reconnects the original anchor")
	doc.select([a1])
	doc.delete_selection()
	await _walk_frames()
	_check(not ribbon.visible and doc.tree.prop(beam, "Attachment1") == null, "deleting an endpoint hides the Beam")
	doc.undo()
	await _walk_frames()
	_check(ribbon.visible and doc.tree.reference_target(beam, "Attachment1") == a1, "undo restores the exact former endpoint")

	var saved := doc.to_melt()
	var workspace: Dictionary = saved.tree.k[0]
	var ribbon_node: Dictionary = workspace.k[0]
	_check(ribbon_node.p.Attachment0 == {"$ref": 4} and ribbon_node.p.Attachment1 == {"$ref": 10},
		"save uses depth-first indices rather than runtime ids or ambiguous names")
	var reopened := EditDoc.new()
	var text := JSON.stringify(saved)
	reopened.load_melt(JSON.parse_string(text))
	var rw := reopened.tree.service("Workspace")
	var restored := reopened.tree.child_named(rw, "Loom")
	var first := reopened.tree.child_named(reopened.tree.child_named(rw, "Left"), "Socket")
	var last := reopened.tree.child_named(reopened.tree.child_named(rw, "Right"), "Socket")
	_check(reopened.tree.reference_target(restored, "Attachment0") == first
		and reopened.tree.reference_target(restored, "Attachment1") == last, "reopen binds same-named endpoints to different parents")
	var malformed: Dictionary = JSON.parse_string(text)
	malformed.tree.k[0].k[0].p.Attachment0 = {"$ref": 3}
	malformed.tree.k[0].k[0].p.Attachment1 = {"$i": last}
	malformed.tree.k[0].k.append({"c": "Beam", "n": "Bad shape", "p": {"Attachment0": {"$ref": 4, "extra": true}}})
	var invalid := PlaceTree.new()
	invalid.load_melt_tree(malformed.tree)
	var bad_beam := invalid.child_named(invalid.service("Workspace"), "Loom")
	_check(invalid.prop(bad_beam, "Attachment0") == null and invalid.prop(bad_beam, "Attachment1") == null,
		"local load ignores wrong-class and wire-only links")
	var bad_shape := invalid.child_named(invalid.service("Workspace"), "Bad shape")
	_check(invalid.prop(bad_shape, "Attachment0") == null, "local load also rejects a ref with extra keys")

	var source := "assert(workspace.Loom.Attachment0 == workspace.Left.Socket)\nassert(workspace.Loom.Attachment1 == workspace.Right.Socket)\nworkspace.Loom.Width1 = 0.9\n"
	reopened.insert("Script", reopened.tree.service("ServerScriptService"), {"Source": source}, "LiveBeam")
	Session.test_melt = reopened.to_melt()
	Session.user = {"id": 1, "username": "tester", "display_name": "Tester", "birthdate": "2000-01-01",
		"colors": Session.DEFAULT_COLORS, "face": ":D", "accessories": []}
	Session.studio_place_id = ""
	Session.pending_game = "test"
	Session.pending_server = "auto"
	Sfx._streams.clear()
	doc.load_melt({})
	reopened.load_melt({})
	var next: Node = get_script().new()
	next.game_phase = true
	next._bad = _bad
	get_tree().root.add_child(next)
	if get_tree().change_scene_to_file("res://scenes/game.tscn") != OK:
		_check(false, "could not enter the Studio Test game scene")
		_finish()


func _test_game() -> void:
	var game: Node
	var host: PlaceHost
	for i in 300:
		await get_tree().physics_frame
		game = get_tree().current_scene
		if game != null and game.scene_file_path == "res://scenes/game.tscn":
			host = game.get("place_host")
			if host != null and host.scene != null:
				break
	if not _check(host != null and host.scene != null, "Studio Test loaded the local Luau world"):
		_finish()
		return
	await _walk_frames()
	var ws := host.tree.service("Workspace")
	var beam := host.tree.child_named(ws, "Loom")
	var a0 := host.tree.child_named(host.tree.child_named(ws, "Left"), "Socket")
	var a1 := host.tree.child_named(host.tree.child_named(ws, "Right"), "Socket")
	_check(host.tree.reference_target(beam, "Attachment0") == a0
		and host.tree.reference_target(beam, "Attachment1") == a1, "local play replicates both forward links")
	_check(host.tree.prop(beam, "Width1") == 0.9, "a server Luau script resolves the endpoints and edits the Beam in Test")
	var ribbon := host.scene.beams.mesh_of(beam)
	_check(ribbon != null and ribbon.visible, "local play draws the loaded Beam")
	var expected_end := Vector3(4, 0.5, -4) + Basis(Vector3.BACK, deg_to_rad(38)) * Vector3(0, 2.3, 0)
	_check(host.scene.attachment_transform(a1).origin.is_equal_approx(expected_end),
		"save, reopen and local Test keep the moved and rotated endpoint pose")
	var anchor := host.scene.attachment_node(a0)
	_check(anchor != null and anchor.get_node_or_null("AttachmentAxes") == null, "locators default to hidden in play")
	game.queue_free()
	await _walk_frames()
	_finish()


func _beam_pixels(ribbon: MeshInstance3D, camera: Camera3D, label: String) -> void:
	if not "--beam-pixels" in OS.get_cmdline_user_args():
		return
	for i in 3:
		await RenderingServer.frame_post_draw
	var view := get_viewport().get_texture().get_image()
	var verts: PackedVector3Array = ribbon.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var mid := ribbon.to_global(verts[verts.size() / 2])
	var scale := Vector2(view.get_size()) / get_viewport().get_visible_rect().size
	var p := Vector2i(camera.unproject_position(mid) * scale)
	var colored := false
	for x in range(-5, 6):
		for y in range(-5, 6):
			var at := p + Vector2i(x, y)
			if Rect2i(Vector2i.ZERO, view.get_size()).has_point(at):
				var c := view.get_pixelv(at)
				colored = colored or (c.r > c.g + 0.22 and c.b > c.g + 0.10)
	_check(colored, "the current renderer draws the center of " + label)
