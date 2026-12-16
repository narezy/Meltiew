extends Node

const CATALOG := "res://assets/accessories.json"
const ART := "res://assets/accessory_remodels.json"
const SHAPES := ["box", "prism", "sphere", "cylinder", "cone", "torus", "capsule", "extrude", "tube", "loft", "group"]

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Api.offline = true
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	var art: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ART))
	_expect(catalog.items.size() == 18 and art.models.size() == 18 and art.revision == 1, "all stock accessories are covered")
	Accessories._set_catalog(catalog)
	var total := 0
	var max_tris := 0
	var max_meshes := 0
	for stock in catalog.items:
		var id: String = stock.id
		var bones := ["Head", "Torso"]
		_expect(Accessories.has(id) and Accessories.slot_of(id) == stock.slot and Accessories.bone_of(id) == stock.bone and stock.bone in bones, id + " stays bound to its old slot and bone")
		var parts: Array = Accessories._visual_parts(id, stock)
		_expect(parts != stock.parts and parts == art.models[id], id + " uses its actual remodel")
		_expect(_validate_parts(id, parts, 0), id + " uses valid geometry and material data")
		var built := Accessories.build(id, false)
		var fresh := Accessories.build(id, false)
		if built == null or fresh == null:
			_expect(false, id + " builds twice")
			continue
		add_child(built)
		add_child(fresh)
		var meshes := built.find_children("*", "MeshInstance3D", true, false)
		var repeated := fresh.find_children("*", "MeshInstance3D", true, false)
		var visual_bounds := AABB()
		var tris := 0
		for i in meshes.size():
			var mesh: MeshInstance3D = meshes[i]
			var box := mesh.global_transform * mesh.get_aabb()
			visual_bounds = box if i == 0 else visual_bounds.merge(box)
			_expect(i < repeated.size() and (repeated[i] as MeshInstance3D).mesh == mesh.mesh, id + " reuses geometry across players")
			tris += mesh.mesh.get_faces().size() / 3
		_expect(meshes.size() > 0 and meshes.size() <= 28 and tris > 0 and tris <= 20000, id + " stays within live geometry budget")
		_expect(visual_bounds.size.length() > 0.1 and visual_bounds.size.length() < 8.5, id + " has sane bone-space bounds")
		max_tris = maxi(max_tris, tris)
		max_meshes = maxi(max_meshes, meshes.size())
		total += tris
		print("%s %d triangles %d draws range %s … %s" % [id, tris, meshes.size(), visual_bounds.position, visual_bounds.end])
		built.queue_free()
		fresh.queue_free()

	var external := catalog.duplicate(true)
	external.items.append({"id": "test-item-external", "slot": "hat", "bone": "Head", "parts": [{"shape": "box", "color": "#886b62"}]})
	external.items[0].parts = [{"shape": "sphere", "color": "#4d9955", "r": 0.45}]
	Accessories._set_catalog(external)
	_expect(Accessories._visual_parts("test-item-external", external.items.back()) == external.items.back().parts, "unknown server item keeps its model")
	_expect(Accessories._visual_parts(str(external.items[0].id), external.items[0]) == external.items[0].parts, "server replacement with a reused ID is not overwritten")
	Accessories._set_catalog(catalog)
	var unchanged := {"face": ":P", "colors": Session.DEFAULT_COLORS.duplicate()}
	var clothed := unchanged.duplicate()
	clothed.accessories = ["cap"]
	_expect(Session.look_hash(unchanged) == _baseline_hash(unchanged), "existing face-only portrait stays byte-compatible")
	_expect(Session.look_hash(clothed) != _baseline_hash(clothed), "remodeled gear invalidates only its stale portrait")

	var rig := MellyAvatar.new()
	add_child(rig)
	rig.set_accessories(["cap", "heartglasses", "scarf", "wings"])
	for item in rig.get_accessories():
		var parent := rig._torso_root if Accessories.bone_of(item) == "Torso" else rig._hat_root
		_expect(parent.has_node(item), "real Melly rig equips " + str(item))
	var wing := rig._torso_root.get_node_or_null("wings") as Node3D
	var articulation := wing.get_child(0) as Node3D if wing != null else null
	var initial := articulation.rotation_degrees if articulation != null else Vector3.ZERO
	rig.play("run")
	await get_tree().create_timer(0.35).timeout
	_expect(articulation != null and not articulation.rotation_degrees.is_equal_approx(initial), "on-rig cosmetic wing moves after entering the tree")
	rig.play("sit")
	_expect(rig.current_state() == "sit" and rig.get_accessories().size() == 4, "cosmetics remain bound across a pose transition")
	for ref in Faces.LIST:
		var image := Faces.texture(ref[0])
		_expect(image != null and image.get_size() == Vector2(256, 256), str(ref[0]) + " still resolves same face ID with the original texture")
	_expect(Faces.texture(Faces.SAD).get_size() == Vector2(256, 256), "ragdoll expression keeps the original asset")
	rig.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("Avatar Remodel: %d failures, triangles %d total, %d peak, %d peak draw nodes" % [_failures, total, max_tris, max_meshes])
	get_tree().quit(1 if _failures else 0)


func _baseline_hash(u: Dictionary) -> String:
	var colors := Session.colors_of(u)
	var parts: Array[String] = []
	for name in Session.BODY_PARTS:
		parts.append(str(colors[name]))
	var worn := Session.worn_of(u)
	worn.sort()
	parts.append("+".join(worn))
	parts.append(str(u.get("face", ":D")))
	parts.append("")
	parts.append("v5")
	return "|".join(parts).md5_text().substr(0, 16)


func _validate_parts(id: String, parts: Array, depth: int) -> bool:
	if depth > 5 or parts.is_empty():
		return false
	for p in parts:
		if not (p is Dictionary) or p.shape not in SHAPES:
			return false
		if p.shape == "group":
			if not p.get("parts") is Array or not _validate_parts(id, p.parts, depth+1):
				return false
		else:
			if p.has("color") and not Color.html_is_valid(str(p.color)):
				return false
			if p.shape == "loft" and Accessories.loft_mesh(p) == null:
				return false
	return true


func _expect(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAILED: ", label)
