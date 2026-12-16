extends Node

const IMAGE_REF := "asset://placeable-object-fixture"

var testing_game := false
var _failures := 0


func _ready() -> void:
	if testing_game:
		_test_game.call_deferred()
	else:
		_test_editing.call_deferred()


func _check(condition: bool, label: String) -> bool:
	if not condition:
		_failures += 1
		printerr("placeable objects: ", label)
	return condition


func _finish() -> void:
	print("placeable objects: %d failures" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_editing() -> void:
	var doc := EditDoc.new()
	doc.load_melt({})
	var ws := doc.tree.service("Workspace")
	doc.insert("Part", ws, {"Size": Vector3(64, 1, 64), "Position": Vector3(0, -0.5, 0)}, "Ground")
	doc.insert("SpawnLocation", ws)
	var wall := doc.insert("Part", ws, {"Size": Vector3(8, 6, 1), "Position": Vector3(10, 3, -4)}, "Wall")
	var ladder := doc.insert("Ladder", ws, {"Position": Vector3(0, 3, -4)})
	var duplicate := doc.insert("Part", ws, {"Position": Vector3(14, 3, -4)}, "OtherWall")
	var tile := doc.insert("Texture", wall, {"Texture": IMAGE_REF, "StudsPerTileU": 2.0,
		"StudsPerTileV": 3.0, "OffsetStudsU": 0.5}, "Tile")
	var older := doc.insert("Decal", duplicate, {"Texture": IMAGE_REF}, "Legacy")
	var img := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color("#ffccaa"))
	var image := ImageTexture.create_from_image(img)
	AssetCache.put(IMAGE_REF, image)
	var scene := PlaceScene.new()
	scene.editing = true
	add_child(scene)
	scene.bind(doc.tree)
	var frame := scene.mesh_of(ladder)
	if not _check(frame != null and frame.mesh is ArrayMesh, "Ladder has a rail-and-rung mesh"):
		_finish()
		return
	var vertex_count := (frame.mesh as ArrayMesh).surface_get_array_len(0)
	var collider := scene.body_of(ladder).get_child(1) as CollisionShape3D
	_check(doc.tree.is_a(ladder, "BasePart") and doc.tree.prop(ladder, "Climbable") == true,
		"Ladder is a climbable BasePart")
	_check(collider.shape is BoxShape3D and scene.body_of(ladder).collision_layer == PlaceScene.LAYER_WORLD,
		"Ladder has a continuous world collider")
	doc.set_prop(ladder, "RungSpacing", 1.2)
	_check((frame.mesh as ArrayMesh).surface_get_array_len(0) < vertex_count, "editing RungSpacing changes the rungs")
	doc.undo()
	_check((frame.mesh as ArrayMesh).surface_get_array_len(0) == vertex_count, "undo restores the rung geometry")
	doc.redo()
	var mesh := _face(scene, wall, tile)
	if not _check(mesh != null and mesh.visible, "selected image is drawn on the part face"):
		_finish()
		return
	_check(_count_faces(scene, wall, tile) == 1, "binding does not duplicate texture overlays")
	var mat := mesh.material_override as StandardMaterial3D
	_check(mat.albedo_texture == image and mat.texture_repeat, "texture uses the selected repeatable image")
	_check(mat.uv1_scale.is_equal_approx(Vector3(4, 2, 1)) and is_equal_approx(mat.uv1_offset.x, 0.75),
		"stud scale and offset affect the texture UVs")
	doc.set_prop(wall, "Size", Vector3(12, 9, 1))
	_check(mat.uv1_scale.is_equal_approx(Vector3(6, 3, 1)), "resizing preserves size per tile")
	doc.set_prop(wall, "Shape", "Ball")
	_check(not mesh.visible, "texture hides on a part without rectangular faces")
	doc.undo()
	_check(mesh.visible, "returning to a block restores the texture")
	_check(_face(scene, duplicate, older) != null, "old decal still renders")
	doc.move(tile, duplicate)
	_check(_count_faces(scene, wall, tile) == 0 and _count_faces(scene, duplicate, tile) == 1,
		"reparenting moves the texture without leaving a stale copy")
	doc.undo()
	_check(_count_faces(scene, wall, tile) == 1, "undo restores the texture parent")
	await _check_obj_export(scene, wall, ladder)

	var reopened := EditDoc.new()
	var roundtrip: Variant = JSON.parse_string(JSON.stringify(doc.to_melt()))
	reopened.load_melt(roundtrip)
	var reopen_ws := reopened.tree.service("Workspace")
	var reopen_wall := reopened.tree.child_named(reopen_ws, "Wall")
	var reopen_tile := reopened.tree.child_named(reopen_wall, "Tile")
	var reopen_ladder := reopened.tree.child_named(reopen_ws, "Ladder")
	_check(roundtrip.version == 1 and reopened.tree.parent_of(reopen_tile) == reopen_wall,
		"version 1 save and reopen keep the texture parent")
	_check(reopened.tree.prop(reopen_tile, "OffsetStudsU") == 0.5
		and reopened.tree.prop(reopen_ladder, "RungSpacing") == 1.2, "edited properties survive save and reopen")
	var service := reopened.tree.service("ServerScriptService")
	var source := "workspace.Wall.Tile.OffsetStudsV = 1.5\nworkspace.Ladder.RungSpacing = 0.75\n"
	reopened.insert("Script", service, {"Source": source}, "LiveEdits")
	Session.user = {"id": 1, "username": "tester", "display_name": "Tester", "birthdate": "2000-01-01",
		"colors": Session.DEFAULT_COLORS, "face": ":D", "accessories": []}
	Sfx._streams.clear()
	Session.studio_place_id = ""
	Session.test_melt = reopened.to_melt()
	doc.load_melt({})
	reopened.load_melt({})
	Session.pending_game = "test"
	Session.pending_server = "auto"
	var game_test: Node = get_script().new()
	game_test.testing_game = true
	game_test._failures = _failures
	get_tree().root.add_child(game_test)
	if get_tree().change_scene_to_file("res://scenes/game.tscn") != OK:
		_check(false, "could not open Studio's Test game scene")
		_finish()


func _test_game() -> void:
	var game: Node
	var host: PlaceHost
	for i in 300:
		await get_tree().physics_frame
		game = get_tree().current_scene
		if game != null and game.scene_file_path == "res://scenes/game.tscn":
			host = game.get("place_host")
			if host != null and host.scene != null and game.get("player").is_physics_processing():
				break
	if not _check(host != null and host.scene != null, "Studio's Test loaded the local world"):
		_finish()
		return
	var ws := host.tree.service("Workspace")
	var ladder := host.tree.child_named(ws, "Ladder")
	var wall := host.tree.child_named(ws, "Wall")
	var tile := host.tree.child_named(wall, "Tile")
	var mesh := _face(host.scene, wall, tile)
	_check(mesh != null and mesh.visible, "local play draws the tiled face")
	_check(host.tree.prop(ladder, "RungSpacing") == 0.75 and host.tree.prop(tile, "OffsetStudsV") == 1.5,
		"local play applies runtime Luau property edits")
	var player: LocalPlayer = game.get("player")
	for i in 18:
		await get_tree().physics_frame
	var start_y := player.global_position.y
	var climbed := false
	Input.action_press("move_forward")
	for i in 170:
		await get_tree().physics_frame
		if player.climbing and player.global_position.y > start_y + 1.5:
			climbed = true
			break
	Input.action_release("move_forward")
	_check(climbed, "the local player can walk to the Ladder and climb it")
	game.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_finish()


func _check_obj_export(scene: PlaceScene, wall: String, ladder: String) -> void:
	var archive: PackedByteArray = await ObjExport.selection(scene, [wall, ladder], "placeables")
	var path := OS.get_cache_dir().path_join("meltiew-object-test-%d.zip" % Time.get_ticks_usec())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not _check(file != null, "OBJ test can write its temporary archive"):
		return
	file.store_buffer(archive)
	file.close()
	var zip := ZIPReader.new()
	if not _check(zip.open(path) == OK, "OBJ export generated a readable archive"):
		DirAccess.remove_absolute(path)
		return
	var objs := zip.read_file("placeables.obj").get_string_from_utf8()
	var materials := zip.read_file("placeables.mtl").get_string_from_utf8()
	_check(objs.contains("\no Ladder_") and objs.contains("\no Tile_"), "OBJ includes ladder and texture meshes")
	_check(objs.contains("vt 0.75000 1.00000") and objs.contains("vt 6.75000 -2.00000"),
		"OBJ keeps the repeat and offset UV coordinates")
	_check(zip.file_exists("tex1.png") and materials.contains("map_Kd tex1.png"), "OBJ includes the tile image")
	zip.close()
	DirAccess.remove_absolute(path)


func _face(scene: PlaceScene, parent: String, id: String) -> MeshInstance3D:
	var body := scene.body_of(parent)
	if body != null:
		for node in body.get_children():
			if PlaceScene.id_of(node) == id and not node.is_queued_for_deletion():
				return node as MeshInstance3D
	return null


func _count_faces(scene: PlaceScene, parent: String, id: String) -> int:
	var body := scene.body_of(parent)
	var count := 0
	if body != null:
		for node in body.get_children():
			if PlaceScene.id_of(node) == id and not node.is_queued_for_deletion():
				count += 1
	return count
