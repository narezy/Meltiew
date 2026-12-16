class_name PlaceScene
extends Node3D
## Draws a place's 3D world from a PlaceTree: parts, spawn pads, 3D text, lights,
## lighting and sky. Used by the game (fed by the client VM) and by Studio.

## Parts that don't block players still get hit by clicks and Studio selection.
const LAYER_WORLD := 1
const LAYER_GHOST := 1 << 7
const BeamRenderer := preload("res://scripts/studio/place_beams.gd")
const SKY_SHADER := preload("res://assets/shaders/place_sky.gdshader")
const SKY_PRESETS := {
	"Day": {"top": "#6fa8ef", "horizon": "#d9ecff", "bottom": "#9fb0bf", "sun": "#fff4d6", "stars": 0.0, "clouds": 0.55, "ambient": "#b9c4e6"},
	"Sunset": {"top": "#3b3f7a", "horizon": "#ff9e6b", "bottom": "#4a3d5c", "sun": "#ffb36b", "stars": 0.2, "clouds": 0.4, "ambient": "#c99a8f"},
	"Night": {"top": "#070b24", "horizon": "#27305a", "bottom": "#0d1026", "sun": "#b8c8ff", "stars": 1.0, "clouds": 0.1, "ambient": "#3a4270"},
	"Space": {"top": "#000000", "horizon": "#0a0a18", "bottom": "#000000", "sun": "#ffffff", "stars": 1.3, "clouds": 0.0, "ambient": "#4a4a66"},
	"Overcast": {"top": "#9aa3ad", "horizon": "#cfd5da", "bottom": "#8a9199", "sun": "#ffffff", "stars": 0.0, "clouds": 1.0, "ambient": "#a8adb3"},
	"Candy": {"top": "#b89cff", "horizon": "#ffc6e0", "bottom": "#ffe8f2", "sun": "#fff0f6", "stars": 0.0, "clouds": 0.7, "ambient": "#e6c9f0"},
}

signal clicked(id: String)


## Physics parts (unanchored): whose app simulates each one (user id). Parts
## simulated elsewhere are frozen here and follow that app's reports; the rest
## this app simulates and reports (see `phys_report`).
signal phys_report(entries: Array)
signal phys_claim(part_id: String)
var my_user := 0
var phys_owner := {}
var _phys_targets := {}  # part id -> Transform3D reported by its owner
var _phys_sent := {}  # part id -> Transform3D this app last reported
var _lighting_dirty := false
var _lighting_wait := 0.0
var _lighting_ids := {}  # Sky and other instances whose removal changes the lighting
var _rigid := {}  # part id -> RigidBody3D: the unanchored parts (checked 12 times a second)
var _phys_clock := 0.0

var _sounds := {}  # Sound id -> the player node while it plays
var _rigs := {}  # Rig id -> {body, avatar, tag}
var tree: PlaceTree
## Studio: everything is still (no physics), transforms apply instantly.
var editing := false
var strings := {}
var lang := "en"

var _parts := {}  # id -> {body, mesh, shape}
var _texts := {}  # id -> Label3D
var _worn_texts := {}  # Text3D id -> the character Model or Rig whose head it sits on
var _lights := {}  # id -> OmniLight3D
var _targets := {}  # id -> Transform3D (smoothed replicated movement)
var _rig_targets := {}  # Rig id -> Transform3D (the same for Rigs)
var _held := {}  # part id -> tool id, for parts of a Tool someone is holding
## Still parts are drawn merged (see PartBatcher); the game only, not Studio.
var _batcher: PartBatcher
var _moves := {}  # part id -> [count, since] (parts that keep moving stay separate)
var _pmeshes := {}  # ProceduralMesh id -> {body, mi, shape}
var _pmesh_data := {}  # ProceduralMesh id -> {v, c, t} (flat arrays from the runtime)
var _pmesh_dirty := {}  # ids to rebuild this frame
var _dynamic := {}  # part id -> true
var _holding: Array = []  # avatars that held something last frame
## Game: the avatar drawn for a character Model id (null if none), so held tools
## can follow its hand.
var avatar_of: Callable
var _clothing := {}  # Clothing id -> the rig or character it dresses
var _decals := {}  # Decal id -> MeshInstance3D on its part
var _undressed := {}  # rigs / characters whose clothing waits for their Melly to exist
var _dress_retry := 0.0
var _sun: DirectionalLight3D
var _env: Environment
var _sky_mat: ShaderMaterial
var _quality := "high"
var _no_sun_shadow := false  # dropped while the phone's GPU couldn't keep up
var _noise := {}
var highlights := PlaceHighlights.new(self)
var effects: PlaceEffects
var beams: BeamRenderer
var _attachments := {}
var _attachment_axes: Mesh


func _ready() -> void:
	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 80.0
	add_child(_sun)
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	if Session.phone:
		# The sky's reflections: small and updated over a few frames on phones.
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_apply_lighting()


func bind(t: PlaceTree) -> void:
	tree = t
	effects = PlaceEffects.new()
	add_child(effects)
	effects.setup(self)
	beams = BeamRenderer.new()
	add_child(beams)
	beams.setup(tree, attachment_node)
	tree.added.connect(_on_added)
	tree.removed.connect(_on_removed)
	tree.changed.connect(_on_changed)
	tree.reparented.connect(_on_reparented)
	var ws := tree.service("Workspace")
	if ws != "":
		for id in tree.descendants(ws):
			_build(id)
	var lid := tree.service("Lighting")
	if lid != "":
		for id in tree.descendants(lid):
			if _is_lighting(id):
				_lighting_ids[id] = true
	_apply_lighting()


func apply_quality(q: String) -> void:
	_quality = q
	_no_sun_shadow = false
	_apply_lighting()
	for id in _lights:
		if is_instance_valid(_lights[id]):
			_style_light(id)
	for id in _parts:
		_style_shadow(id)


func in_world(id: String) -> bool:
	var ws := tree.service("Workspace")
	return ws != "" and tree.is_descendant(id, ws)


func body_of(id: String) -> CollisionObject3D:
	return _parts.get(id, {}).get("body")


func mesh_of(id: String) -> MeshInstance3D:
	return _parts.get(id, {}).get("mesh")


func attachment_node(id: String) -> Node3D:
	return _attachments.get(id)


func attachment_transform(id: String) -> Transform3D:
	var anchor := attachment_node(id)
	return anchor.global_transform if anchor else Transform3D.IDENTITY


## A Rig's or Humanoid's *Angle properties as { bone: Vector3 degrees } for its Melly.
func joint_angles_of(id: String) -> Dictionary:
	var out := {}
	for prop in MellyAvatar.JOINT_PROPS:
		var v: Variant = tree.prop(id, prop)
		if v is Vector3:
			out[MellyAvatar.JOINT_PROPS[prop]] = v
	return out


## A Rig's or Humanoid's body shape (*Scale, *Offset, *Visible) as { bone: {scale, offset,
## visible} } for its Melly: only the parts scripts changed.
func part_shapes_of(id: String) -> Dictionary:
	var out := {}
	for part in PART_BONES:
		var sc: Variant = tree.prop(id, part + "Scale")
		var off: Variant = tree.prop(id, part + "Offset")
		var vis: Variant = tree.prop(id, part + "Visible")
		var sh := {}
		if sc is Vector3 and sc != Vector3.ONE:
			sh.scale = sc
		if off is Vector3 and off != Vector3.ZERO:
			sh.offset = off
		if vis == false:
			sh.visible = false
		if not sh.is_empty():
			out[PART_BONES[part]] = sh
	return out


const PART_BONES := {"Head": "Head", "Torso": "Torso", "LeftArm": "ArmL", "RightArm": "ArmR", "LeftLeg": "LegL", "RightLeg": "LegR"}


## A Melly's body parts swapped for the place's own objects (Humanoid / Rig *Part), rebuilt
## only when what's swapped (or what it keeps) changes.
func dress_parts(av: MellyAvatar, hum: String) -> void:
	var sig := ""
	var reps := {}
	for part in PART_BONES:
		var ref: Variant = tree.prop(hum, part + "Part")
		var obj := str(ref["$i"]) if ref is Dictionary and ref.has("$i") else ""
		if obj == "" or not tree.has(obj):
			continue
		var keeps := [tree.prop(hum, "HeadPartKeepsFace") == true, tree.prop(hum, "HeadPartKeepsAccessories") == true] if part == "Head" \
			else [tree.prop(hum, part + "PartKeepsClothing") == true]
		sig += "%s=%s%s;" % [part, obj, str(keeps)]
		reps[PART_BONES[part]] = {"id": obj, "face": part == "Head" and keeps[0], "accessories": part == "Head" and keeps[1],
			"clothing": part != "Head" and keeps[0]}
	if sig == str(av.get_meta("parts_sig", "")):
		return
	av.set_meta("parts_sig", sig)
	for bone in reps:
		reps[bone].node = visual_copy(reps[bone].id)
	av.set_part_replacements(reps)


## The Melly drawn for a Rig or a player's character Model (null for anything else).
func avatar_for(id: String) -> Node:
	if _rigs.has(id):
		return _rigs[id].avatar
	if _is_character(id) and avatar_of.is_valid():
		return avatar_of.call(id)
	return null


## Parts under `id` are drawn merged or on their own again (a Highlight came or went).
func _rebatch_under(id: String) -> void:
	for p in [id] + Array(tree.descendants(id)):
		if _parts.has(p):
			_batch(p)


## Which instance a physics body belongs to ("" if none).
static func id_of(obj: Object) -> String:
	if obj and obj.has_meta("place_id"):
		return str(obj.get_meta("place_id"))
	return ""


func localize(text: String) -> String:
	if text.begins_with("$") and strings.has(text.substr(1)):
		var e: Dictionary = strings[text.substr(1)]
		return str(e.get(lang, e.get("en", text)))
	return text


# --- tree events -------------------------------------------------------------------

func _on_added(id: String) -> void:
	if in_world(id):
		_build(id)
	elif _is_lighting(id):
		_lighting_ids[id] = true
		_lighting_dirty = true


func _on_removed(id: String, _parent: String) -> void:
	stop_sound(id)
	# A Highlight gone: what it covered may be drawn merged again.
	if highlights.remove(id) and tree.has(_parent):
		_rebatch_under(_parent)
	_destroy(id)
	_pmesh_data.erase(id)
	# Only a Sky (or the like) going away changes the light; not every part of a map.
	if _lighting_ids.erase(id):
		_lighting_dirty = true


func _on_reparented(id: String, _old: String) -> void:
	var ids := [id] + tree.descendants(id)
	for x in ids:
		_destroy(x)
	if in_world(id):
		for x in ids:
			_build(x)
	if _is_lighting(id) or _lighting_ids.has(id):
		_lighting_ids[id] = true
		_lighting_dirty = true


func _on_changed(id: String, key: String) -> void:
	var c := tree.cls(id)
	if _parts.has(id):
		if key == "Position" or key == "Rotation":
			_move_part(id)
		elif key == "Anchored" and not editing:
			_destroy(id)
			_build(id)
		else:
			_style_part(id)
			if key == "Size" or key == "Shape":
				for kid: String in tree.kids(id):
					if _decals.has(kid):
						_style_decal(kid)
	elif _pmeshes.has(id):
		if key == "Position" or key == "Rotation":
			_pmeshes[id].body.global_transform = _transform_of(id)
		else:
			_pmesh_dirty[id] = true
	elif _texts.has(id):
		_style_text(id)
	elif _rigs.has(id):
		_style_rig(id, key)
	elif _lights.has(id):
		_style_light(id)
	elif _attachments.has(id):
		_style_attachment(id)
	elif beams and beams.has(id):
		beams.restyle(id)
	elif _decals.has(id):
		_style_decal(id)
	elif _clothing.has(id):
		_dress(_clothing[id])
	elif c == "Highlight":
		highlights.restyle(id)
	elif effects and effects.has(id):
		effects.restyle(id)
	elif _sounds.has(id):
		if key == "Volume" or key == "Pitch":
			_style_sound(id, _sounds[id])
		elif key == "Playing" and tree.prop(id, "Playing") != true:
			stop_sound(id)
	if _is_lighting(id):
		# A day-night script may change ClockTime every frame: the sky (and its
		# reflections) is redrawn ten times a second at most.
		_lighting_dirty = true


func _is_lighting(id: String) -> bool:
	var c := tree.cls(id)
	return c == "Lighting" or c == "Sky" or c == "Workspace"


# --- building ----------------------------------------------------------------------

func _build(id: String) -> void:
	var c := tree.cls(id)
	# A character's root is only a hitbox for scripts; players are drawn as Mellys.
	if not editing and c == "Part" and tree.name_of(id) == "HumanoidRootPart" and _is_character(tree.parent_of(id)):
		return
	if c == "ProceduralMesh":
		_build_pmesh(id)
	elif StudioSchema.is_a(c, "BasePart"):
		_build_part(id)
	elif c == "Text3D":
		_build_text(id)
	elif c == "Rig":
		_build_rig(id)
	elif c == "PointLight" or c == "SpotLight":
		_build_light(id)
	elif c == "Attachment":
		_build_attachment(id)
	elif c == "Beam":
		beams.add(id)
	elif tree.is_a(id, "Decal"):
		_build_decal(id)
	elif c == "Explosion":
		_explosion_fx(id)
	elif c == "Clothing":
		_clothing[id] = tree.parent_of(id)
		_dress(_clothing[id])
	elif c == "Highlight":
		highlights.add(id)
		_rebatch_under(tree.parent_of(id))
	elif c == "ParticleEmitter" or c == "Trail":
		effects.add(id)
	elif c == "ClickDetector":
		var body := body_of(tree.parent_of(id))
		if body:
			body.set_meta("clickable", true)


func _destroy(id: String) -> void:
	if _parts.has(id):
		var body: Node = _parts[id].body
		for child in body.get_children():
			var kid := id_of(child)
			if kid != "":
				_lights.erase(kid)
				_decals.erase(kid)
				if _attachments.has(kid):
					_destroy_attachment(kid)
		body.queue_free()
		_parts.erase(id)
		_rigid.erase(id)
		_targets.erase(id)
		_held.erase(id)
		if _batcher:
			_batcher.remove(id)
	if _pmeshes.has(id):
		_pmeshes[id].body.queue_free()
		_pmeshes.erase(id)
	if _texts.has(id):
		_texts[id].queue_free()
		_texts.erase(id)
		_worn_texts.erase(id)
	if _rigs.has(id):
		_rigs[id].body.queue_free()
		_rigs.erase(id)
	if _lights.has(id):
		if is_instance_valid(_lights[id]):
			_lights[id].queue_free()
		_lights.erase(id)
	if _attachments.has(id):
		_destroy_attachment(id)
	if beams:
		beams.remove(id)
	if _decals.has(id):
		if is_instance_valid(_decals[id]):
			_decals[id].queue_free()
		_decals.erase(id)
	highlights.remove(id)
	if effects:
		effects.remove(id)
	if _clothing.has(id):
		var owner_id: String = _clothing[id]
		_clothing.erase(id)
		_dress(owner_id)


func _transform_of(id: String) -> Transform3D:
	var pos: Variant = tree.prop(id, "Position")
	var rot: Variant = tree.prop(id, "Rotation")
	var p: Vector3 = pos if pos is Vector3 else Vector3.ZERO
	var r: Vector3 = rot if rot is Vector3 else Vector3.ZERO
	var b := Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z)))
	return Transform3D(b, p)


func _is_character(id: String) -> bool:
	return id != "" and tree.cls(id) == "Model" and tree.child_of_class(id, "Humanoid") != ""


## The Tool a part belongs to if that tool is in a character's hand, else "".
func _held_tool(id: String) -> String:
	var cur := tree.parent_of(id)
	while cur != "" and cur != PlaceTree.ROOT:
		if tree.cls(cur) == "Tool":
			return cur if _is_character(tree.parent_of(cur)) else ""
		cur = tree.parent_of(cur)
	return ""


func _build_part(id: String) -> void:
	var anchored: bool = tree.prop(id, "Anchored")
	var tool := "" if editing else _held_tool(id)
	var body: CollisionObject3D
	if tool != "":
		# Carried: moved with the hand every frame, touching nothing.
		var hb := AnimatableBody3D.new()
		hb.sync_to_physics = false
		body = hb
		_held[id] = tool
	elif editing or anchored or vehicle_seat_of(id) != "":
		# (A vehicle's parts move together with it, never on their own.)
		var ab := AnimatableBody3D.new()
		ab.sync_to_physics = not editing
		body = ab
	else:
		var rb := RigidBody3D.new()
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rb.continuous_cd = false
		var sz: Vector3 = tree.prop(id, "Size")
		rb.mass = clampf(sz.x * sz.y * sz.z * 0.7, 0.3, 400.0)
		body = rb
		_rigid[id] = rb
	body.set_meta("place_id", id)
	var mesh := MeshInstance3D.new()
	body.add_child(mesh)
	var shape := CollisionShape3D.new()
	body.add_child(shape)
	# Placed before it enters the world: a moving (animatable) body set afterwards would
	# sweep over from the origin, shoving every loose part on the way.
	body.transform = global_transform.affine_inverse() * _transform_of(id)
	add_child(body)
	_parts[id] = {"body": body, "mesh": mesh, "shape": shape}
	_style_part(id)
	if body is RigidBody3D:
		_apply_phys_mode(id)
	if tool != "":
		body.collision_layer = 0
		body.collision_mask = 0
	# Lights and click detectors that were already inside this part.
	for k in tree.kids(id):
		_build(k)


func _move_part(id: String) -> void:
	if _held.has(id):
		return  # follows the hand
	if _batcher and _batcher.has(id):
		# A part that keeps moving (a door, a platform) stops being merged.
		var now := Time.get_ticks_msec()
		var m: Array = _moves.get(id, [0, now])
		if now - int(m[1]) > 3000:
			m = [0, now]
		m[0] += 1
		_moves[id] = m
		if int(m[0]) >= 3:
			_dynamic[id] = true
			_batcher.remove(id)
			_parts[id].mesh.visible = true
		else:
			var e: Dictionary = _parts[id]
			_teleport(e.body, _transform_of(id))
			_batcher.put(id, e.mesh.mesh, _transform_of(id), tree.prop(id, "Color"), str(tree.prop(id, "Material")), e.mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			return
	var body: Node3D = _parts[id].body
	var t := _transform_of(id)
	if editing or body is RigidBody3D or body.global_position.distance_to(t.origin) > 12.0:
		_teleport(body, t)
		_targets.erase(id)
		_phys_targets.erase(id)
	else:
		# Replicated movement arrives ~20 times a second; glide between updates.
		_targets[id] = t


# --- vehicles ----------------------------------------------------------------------

## The Model a VehicleSeat drives (its nearest one), or "" for a seat out on its own.
func vehicle_model(seat: String) -> String:
	var cur := tree.parent_of(seat)
	var ws := tree.service("Workspace")
	while cur != "" and cur != ws and cur != PlaceTree.ROOT:
		if tree.cls(cur) == "Model":
			return cur
		cur = tree.parent_of(cur)
	return ""


## The VehicleSeat that drives this part's vehicle, or "".
func vehicle_seat_of(id: String) -> String:
	if tree.cls(id) == "VehicleSeat":
		return id
	var cur := tree.parent_of(id)
	var ws := tree.service("Workspace")
	while cur != "" and cur != ws and cur != PlaceTree.ROOT:
		if tree.cls(cur) == "Model":
			for d in tree.descendants(cur):
				if tree.cls(d) == "VehicleSeat":
					return d
			return ""
		cur = tree.parent_of(cur)
	return ""


## Every part a VehicleSeat moves (the seat too).
func vehicle_parts(seat: String) -> Array[String]:
	var out: Array[String] = []
	var model := vehicle_model(seat)
	for d in ([seat] if model == "" else tree.descendants(model)):
		if tree.is_a(d, "BasePart") and _parts.has(d):
			out.append(d)
	return out


## A part's place from the tree (what scripts last set).
func part_transform(id: String) -> Transform3D:
	return _transform_of(id)


## Moves a vehicle's part (a physics step): drawn on its own from now on, carried players
## and pushed parts feel it like a moving platform.
func pose_part(id: String, t: Transform3D) -> void:
	var e: Dictionary = _parts.get(id, {})
	if e.is_empty():
		return
	if not _dynamic.has(id):
		_dynamic[id] = true
		if _batcher and _batcher.has(id):
			_batcher.remove(id)
			e.mesh.visible = float(tree.prop(id, "Transparency")) < 0.999
	_targets.erase(id)
	(e.body as Node3D).global_transform = t


## A part's drawn mesh (for wheels turning on their own inside it).
func part_mesh(id: String) -> MeshInstance3D:
	return _parts.get(id, {}).get("mesh")


## Jumps a body somewhere without it sweeping (and shoving things) on the way.
func _teleport(body: Node3D, t: Transform3D) -> void:
	var ab := body as AnimatableBody3D
	if ab and ab.sync_to_physics:
		ab.sync_to_physics = false
		ab.global_transform = t
		ab.set_deferred("sync_to_physics", true)
	else:
		body.global_transform = t


## Clothing inside a Rig or a character: its pictures on that Melly, in order (later on
## top), over whatever the player wears from the catalog.
func _dress(owner_id: String) -> void:
	var av: MellyAvatar = null
	if _rigs.has(owner_id):
		av = _rigs[owner_id].avatar
	elif avatar_of.is_valid() and tree.has(owner_id):
		av = avatar_of.call(owner_id)
	if av == null:
		if tree.has(owner_id) and tree.kids(owner_id).any(func(k): return tree.cls(k) == "Clothing"):
			_undressed[owner_id] = true
		return
	_undressed.erase(owner_id)
	var refs: Array = []
	for k in tree.kids(owner_id):
		if tree.cls(k) != "Clothing":
			continue
		var cat := int(tree.prop(k, "CatalogId"))
		var ref := ClothingLayout.image_ref(cat) if cat > 0 else str(tree.prop(k, "Texture"))
		if ref != "":
			refs.append(ref)
	var got := {}
	if refs.is_empty():
		av.set_extra_clothes([])
		return
	for ref in refs:
		AssetCache.fetch(ref, func(tex: Texture2D):
			got[ref] = tex
			if got.size() < refs.size() or not is_instance_valid(av):
				return
			av.set_extra_clothes(refs.map(func(r): return got.get(r))))


var _cloud_clock := 0.0
var _cloud_step := 0.0


func _process(_delta: float) -> void:
	# The clouds drift slowly: moving them 5 times a second looks the same, and each move
	# redraws the sky's reflection map (every frame, if the shader read the time itself).
	_cloud_clock += _delta
	_cloud_step -= _delta
	_lighting_wait -= _delta
	if _lighting_dirty and _lighting_wait <= 0.0:
		_lighting_dirty = false
		_lighting_wait = 0.1
		_apply_lighting()
	if _cloud_step <= 0.0:
		_cloud_step = 0.2
		_sky_mat.set_shader_parameter("cloud_time", _cloud_clock)
	# Characters get their Melly a moment after they appear in the tree.
	if not _undressed.is_empty():
		_dress_retry -= _delta
		if _dress_retry <= 0.0:
			_dress_retry = 0.5
			for owner_id in _undressed.keys():
				_dress(owner_id)
	if highlights.has_any():
		highlights.process(_delta)
	if not _held.is_empty() or not _holding.is_empty():
		_follow_hands()
	if not _worn_texts.is_empty():
		_follow_heads()
	if not _pmesh_dirty.is_empty():
		for id in _pmesh_dirty:
			if _pmeshes.has(id):
				_style_pmesh(id)
		_pmesh_dirty.clear()


# --- ProceduralMesh --------------------------------------------------------------

## New shape data for a ProceduralMesh (all of it, or some points).
func mesh_op(op: Dictionary) -> void:
	var id := str(op.get("id", ""))
	if str(op.get("o", "")) == "mesh":
		_pmesh_data[id] = {"v": op.get("v", []), "c": op.get("c", []), "t": op.get("t", [])}
	else:
		var d: Dictionary = _pmesh_data.get(id, {})
		if d.is_empty():
			return
		var idx: Array = op.get("i", [])
		var v: Array = op.get("v", [])
		var c: Array = op.get("c", [])
		for k in idx.size():
			var i := int(idx[k])
			for a in 3:
				d.v[i * 3 + a] = v[k * 3 + a]
				d.c[i * 3 + a] = c[k * 3 + a]
	_pmesh_dirty[id] = true


func _build_pmesh(id: String) -> void:
	var body := StaticBody3D.new()
	body.set_meta("place_id", id)
	var mi := MeshInstance3D.new()
	body.add_child(mi)
	var shape := CollisionShape3D.new()
	body.add_child(shape)
	body.transform = global_transform.affine_inverse() * _transform_of(id)
	add_child(body)
	_pmeshes[id] = {"body": body, "mi": mi, "shape": shape}
	_style_pmesh(id)


func _style_pmesh(id: String) -> void:
	var e: Dictionary = _pmeshes[id]
	var mi: MeshInstance3D = e.mi
	var body: StaticBody3D = e.body
	var d: Dictionary = _pmesh_data.get(id, {})
	var t: Array = d.get("t", [])
	var v: Array = d.get("v", [])
	var c: Array = d.get("c", [])
	var faces := PackedVector3Array()
	if t.size() < 3:
		mi.mesh = null
		e.shape.shape = null
		return
	var smooth: bool = tree.prop(id, "Smooth")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pt := func(i: int) -> Vector3: return Vector3(float(v[i * 3]), float(v[i * 3 + 1]), float(v[i * 3 + 2]))
	var col := func(i: int) -> Color: return Color(float(c[i * 3]), float(c[i * 3 + 1]), float(c[i * 3 + 2])) if i * 3 + 2 < c.size() else Color.WHITE
	faces.resize(t.size())
	if smooth:
		for i in v.size() / 3:
			st.set_color(col.call(i))
			st.add_vertex(pt.call(i))
		# Godot draws clockwise triangles as the front; scripts give them counter-clockwise.
		for k in range(0, t.size() - 2, 3):
			st.add_index(int(t[k]))
			st.add_index(int(t[k + 2]))
			st.add_index(int(t[k + 1]))
		st.generate_normals()
	for k in range(0, t.size() - 2, 3):
		var a := int(t[k])
		var b := int(t[k + 1])
		var cc := int(t[k + 2])
		var pa: Vector3 = pt.call(a)
		var pb: Vector3 = pt.call(b)
		var pc: Vector3 = pt.call(cc)
		faces[k] = pa
		faces[k + 1] = pc
		faces[k + 2] = pb
		if not smooth:
			var n := (pb - pa).cross(pc - pa).normalized()
			for q in [[pa, a], [pc, cc], [pb, b]]:
				st.set_normal(n)
				st.set_color(col.call(q[1]))
				st.add_vertex(q[0])
	mi.mesh = st.commit()
	var transparency: float = tree.prop(id, "Transparency")
	var m := _kind_material(str(tree.prop(id, "Material")))
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if transparency > 0.001:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 1.0 - transparency
	mi.material_override = m
	mi.visible = transparency < 0.999 or editing
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if tree.prop(id, "CastShadow") and transparency < 0.5 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cs := ConcavePolygonShape3D.new()
	cs.backface_collision = true
	cs.set_faces(faces)
	e.shape.shape = cs
	body.collision_layer = LAYER_WORLD if tree.prop(id, "CanCollide") else LAYER_GHOST


## Held tools: every part keeps its place relative to the Handle, and the Handle
## sits in the palm (shifted by the tool's GripOffset / GripRotation).
func _follow_hands() -> void:
	var now: Array = []
	var by_tool := {}
	for pid in _held:
		var tid: String = _held[pid]
		if not by_tool.has(tid):
			by_tool[tid] = []
		by_tool[tid].append(pid)
	for tid in by_tool:
		var avatar: MellyAvatar = avatar_of.call(tree.parent_of(tid)) if avatar_of.is_valid() else null
		var hand: Node3D = avatar.hand_r() if avatar else null
		var handle := tree.child_named(tid, "Handle")
		if handle == "" or not _parts.has(handle):
			handle = by_tool[tid][0]
		var grip_rot: Vector3 = tree.prop(tid, "GripRotation")
		var grip := Transform3D(Basis.from_euler(grip_rot * (PI / 180.0)), tree.prop(tid, "GripOffset"))
		var base := Transform3D()
		if hand:
			base = hand.global_transform.orthonormalized() * grip * _transform_of(handle).affine_inverse()
			if not now.has(avatar):
				now.append(avatar)
		for pid in by_tool[tid]:
			var body: Node3D = _parts[pid].body
			body.visible = hand != null
			if hand:
				body.global_transform = base * _transform_of(pid)
	for a in _holding:
		if is_instance_valid(a) and not now.has(a):
			a.holding = false
	for a in now:
		a.holding = true
	_holding = now


func _physics_process(delta: float) -> void:
	if not editing:
		_step_phys(delta)
	for id in _rig_targets.keys():
		var r: Dictionary = _rigs.get(id, {})
		if r.is_empty():
			_rig_targets.erase(id)
			continue
		var b: Node3D = r.body
		var want: Transform3D = _rig_targets[id]
		b.global_transform = b.global_transform.interpolate_with(want, minf(1.0, delta * 14.0))
	for id in _targets.keys():
		var entry: Dictionary = _parts.get(id, {})
		if entry.is_empty():
			_targets.erase(id)
			continue
		var body: Node3D = entry.body
		var t: Transform3D = _targets[id]
		body.global_transform = body.global_transform.interpolate_with(t, minf(1.0, delta * 18.0))
		if body.global_position.distance_to(t.origin) < 0.002:
			body.global_transform = t
			_targets.erase(id)


func _style_part(id: String) -> void:
	var entry: Dictionary = _parts[id]
	var body: CollisionObject3D = entry.body
	var mesh: MeshInstance3D = entry.mesh
	var shape: CollisionShape3D = entry.shape
	var c := tree.cls(id)
	var size: Vector3 = tree.prop(id, "Size")
	size = size.max(Vector3.ONE * 0.05)
	var kind := str(tree.prop(id, "Shape")) if c == "Part" else "Block"
	match kind:
		"Ball":
			var d := minf(size.x, minf(size.y, size.z))
			var sm := SphereMesh.new()
			sm.radius = d / 2.0
			sm.height = d
			# Small balls (beads, lamps, eyes) don't need a fine mesh: maps have hundreds.
			var seg := _round_segments(d)
			sm.radial_segments = seg
			sm.rings = seg / 2
			mesh.mesh = sm
			var ss := SphereShape3D.new()
			ss.radius = d / 2.0
			shape.shape = ss
		"Cylinder":
			var cm := CylinderMesh.new()
			cm.top_radius = minf(size.x, size.z) / 2.0
			cm.bottom_radius = cm.top_radius
			cm.height = size.y
			cm.radial_segments = _round_segments(cm.top_radius * 2.0)
			cm.rings = 0
			mesh.mesh = cm
			var cs := CylinderShape3D.new()
			cs.radius = cm.top_radius
			cs.height = size.y
			shape.shape = cs
		"Wedge":
			var pts := _wedge_points(size)
			mesh.mesh = _wedge_mesh(pts)
			var ws := ConvexPolygonShape3D.new()
			ws.points = PackedVector3Array(pts)
			shape.shape = ws
		_:
			if c == "Ladder":
				var spacing := _ladder_spacing(id)
				var frame := Vector4(size.x, size.y, size.z, spacing)
				if entry.get("ladder_frame") != frame:
					mesh.mesh = _ladder_mesh(size, spacing)
					entry["ladder_frame"] = frame
			else:
				var bm := BoxMesh.new()
				bm.size = size
				mesh.mesh = bm
			var bs := BoxShape3D.new()
			bs.size = size
			shape.shape = bs
	var collide: bool = tree.prop(id, "CanCollide")
	body.collision_layer = 0 if _held.has(id) else (LAYER_WORLD if collide else LAYER_GHOST)
	body.collision_mask = LAYER_WORLD if body is RigidBody3D else 0
	var transparency: float = tree.prop(id, "Transparency")
	# Invisible parts (like a character's root) are skipped by the renderer.
	mesh.visible = transparency < 0.999 or editing
	_style_shadow(id, false)
	mesh.material_override = _material(id, transparency)
	if c == "SpawnLocation":
		_spawn_decal(id, mesh, size)
	_batch(id)


## Merged drawing for still, solid, plain parts; everything else draws itself.
func _batch(id: String) -> void:
	if editing:
		return
	var e: Dictionary = _parts[id]
	var mesh: MeshInstance3D = e.mesh
	var kind := str(tree.prop(id, "Material"))
	var ok: bool = e.body is AnimatableBody3D and not _held.has(id) and not _dynamic.has(id) \
		and float(tree.prop(id, "Transparency")) < 0.001 and str(tree.prop(id, "Texture")) == "" \
		and PartBatcher.batchable_kind(kind) and tree.cls(id) != "SpawnLocation" and not highlights.covers_part(id)
	if not ok:
		if _batcher and _batcher.has(id):
			_batcher.remove(id)
			mesh.visible = float(tree.prop(id, "Transparency")) < 0.999
		return
	if _batcher == null:
		_batcher = PartBatcher.new()
		_batcher.material_for = _kind_material
		add_child(_batcher)
	mesh.visible = false
	_batcher.put(id, mesh.mesh, _transform_of(id), tree.prop(id, "Color"), kind, mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


## The look of a material with a white color (merged parts bring their own colors).
func _kind_material(kind: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = 0.65
	match kind:
		"SmoothPlastic":
			m.roughness = 0.3
		"Metal":
			m.metallic = 0.75
			m.roughness = 0.35
		"Wood", "Grass", "Brick", "Concrete", "Fabric", "Sand":
			m.roughness = 0.9
			m.albedo_texture = _noise_texture(kind)
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.5
	return m


func _number_prop(id: String, key: String) -> float:
	var value: Variant = tree.prop(id, key)
	if (value is int or value is float) and is_finite(float(value)):
		return float(value)
	return float(StudioSchema.default_of(tree.cls(id), key))


func _ladder_spacing(id: String) -> float:
	return clampf(_number_prop(id, "RungSpacing"), 0.2, 8.0)


func _ladder_mesh(size: Vector3, spacing: float) -> ArrayMesh:
	var count := ceili(clampf(size.y / spacing, 1.0, 64.0))
	var pitch := size.y / count
	var rail_width := minf(0.18, size.x * 0.18)
	var rung_height := minf(0.13, pitch * 0.35)
	var rail := BoxMesh.new()
	rail.size = Vector3(rail_width, size.y, size.z)
	var rung := BoxMesh.new()
	rung.size = Vector3(size.x - rail_width * 1.5, rung_height, size.z * 0.78)
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := (size.x - rail_width) * 0.5
	mesh.append_from(rail, 0, Transform3D(Basis.IDENTITY, Vector3(-x, 0, 0)))
	mesh.append_from(rail, 0, Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)))
	for i in count:
		var y := (float(i) + 0.5) * pitch - size.y * 0.5
		mesh.append_from(rung, 0, Transform3D(Basis.IDENTITY, Vector3(0, y, 0)))
	return mesh.commit()


func _wedge_points(s: Vector3) -> Array:
	var h := s / 2.0
	# A ramp: full height at the back (-Z), down to nothing at the front (+Z).
	return [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
		Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z),
	]


func _wedge_mesh(p: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris := [
		[0, 2, 1], [0, 3, 2],  # bottom
		[0, 1, 5], [0, 5, 4],  # back
		[4, 5, 2], [4, 2, 3],  # slope
		[0, 4, 3], [1, 2, 5],  # sides
	]
	for t in tris:
		var a: Vector3 = p[t[0]]
		var b: Vector3 = p[t[1]]
		var c: Vector3 = p[t[2]]
		var n := (b - a).cross(c - a).normalized()
		for v in [a, c, b]:
			st.set_normal(-n)
			st.add_vertex(v)
	return st.commit()


func _spawn_decal(id: String, mesh: MeshInstance3D, size: Vector3) -> void:
	var old := mesh.get_node_or_null("Pad")
	if old:
		old.queue_free()
	var pad := MeshInstance3D.new()
	pad.name = "Pad"
	var q := QuadMesh.new()
	q.size = Vector2(minf(size.x, size.z) * 0.6, minf(size.x, size.z) * 0.6)
	pad.mesh = q
	pad.rotation_degrees.x = -90
	pad.position.y = size.y / 2.0 + 0.01
	var m := StandardMaterial3D.new()
	m.albedo_texture = _spawn_texture()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pad.material_override = m
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.add_child(pad)


static var _spawn_tex: Texture2D
static func _spawn_texture() -> Texture2D:
	if _spawn_tex:
		return _spawn_tex
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			var d := Vector2(x - n / 2.0, y - n / 2.0).length() / (n / 2.0)
			if d < 0.95 and d > 0.78:
				img.set_pixel(x, y, Color(1, 1, 1, 0.85))
			elif d < 0.45:
				img.set_pixel(x, y, Color(1, 1, 1, 0.85 * (1.0 - d / 0.45 * 0.3)))
	_spawn_tex = ImageTexture.create_from_image(img)
	return _spawn_tex


## A look-only copy of a Part or Model (the parts in it too), centered on it, in studs:
## shapes, colors, materials and textures. For body parts a script swapped for its own
## object (Humanoid.HeadPart...). Null when there's nothing to draw.
func visual_copy(id: String) -> Node3D:
	if not tree.has(id):
		return null
	var ids: Array = []
	if tree.is_a(id, "BasePart"):
		ids.append(id)
	for d in tree.descendants(id):
		if tree.is_a(d, "BasePart"):
			ids.append(d)
	if ids.is_empty():
		return null
	var center := Transform3D()
	if tree.is_a(id, "BasePart"):
		center = Transform3D(Basis(), _transform_of(id).origin)
	else:
		var box := AABB()
		for i in ids.size():
			var sz: Vector3 = tree.prop(ids[i], "Size")
			var b := AABB(_transform_of(ids[i]).origin - sz / 2.0, sz)
			box = b if i == 0 else box.merge(b)
		center = Transform3D(Basis(), box.get_center())
	var root := Node3D.new()
	for pid in ids:
		var transparency := float(tree.prop(pid, "Transparency"))
		if transparency >= 0.999:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = _shape_mesh(pid)
		mi.material_override = _material(pid, transparency, true)
		mi.transform = center.affine_inverse() * _transform_of(pid)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)
	return root


## A part's shape as a mesh, sized (as _style_part draws it).
func _shape_mesh(id: String) -> Mesh:
	var size: Vector3 = (tree.prop(id, "Size") as Vector3).max(Vector3.ONE * 0.05)
	var c := tree.cls(id)
	if c == "Ladder":
		return _ladder_mesh(size, _ladder_spacing(id))
	var kind := str(tree.prop(id, "Shape")) if c == "Part" else "Block"
	match kind:
		"Ball":
			var d := minf(size.x, minf(size.y, size.z))
			var sm := SphereMesh.new()
			sm.radius = d / 2.0
			sm.height = d
			sm.radial_segments = _round_segments(d)
			sm.rings = sm.radial_segments / 2
			return sm
		"Cylinder":
			var cm := CylinderMesh.new()
			cm.top_radius = minf(size.x, size.z) / 2.0
			cm.bottom_radius = cm.top_radius
			cm.height = size.y
			cm.radial_segments = _round_segments(cm.top_radius * 2.0)
			cm.rings = 0
			return cm
		"Wedge":
			return _wedge_mesh(_wedge_points(size))
	var bm := BoxMesh.new()
	bm.size = size
	return bm


func _material(id: String, transparency: float, copy := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var color: Color = tree.prop(id, "Color")
	var kind := str(tree.prop(id, "Material"))
	m.albedo_color = color
	m.roughness = 0.65
	match kind:
		"SmoothPlastic":
			m.roughness = 0.3
		"Neon":
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = 1.8
		"Metal":
			m.metallic = 0.75
			m.roughness = 0.35
		"Glass":
			transparency = maxf(transparency, 0.55)
			m.roughness = 0.05
			m.metallic = 0.2
		"Ice":
			transparency = maxf(transparency, 0.2)
			m.roughness = 0.1
		"Wood", "Grass", "Brick", "Concrete", "Fabric", "Sand":
			m.roughness = 0.9
			m.albedo_texture = _noise_texture(kind)
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.5
	if transparency > 0.001:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 1.0 - transparency
	var tex := str(tree.prop(id, "Texture"))
	if tex != "":
		var scale: float = maxf(float(tree.prop(id, "TextureScale")), 0.05)
		m.uv1_triplanar = true
		m.uv1_world_triplanar = false
		m.uv1_scale = Vector3.ONE / scale
		AssetCache.fetch(tex, func(t: Texture2D):
			if t and is_instance_valid(self) and (copy or _parts.has(id)):
				m.albedo_texture = t)
	return m


func _noise_texture(kind: String) -> Texture2D:
	if _noise.has(kind):
		return _noise[kind]
	var n := FastNoiseLite.new()
	n.seed = kind.hash()
	match kind:
		"Wood":
			n.frequency = 0.02
			n.fractal_octaves = 2
		"Brick", "Concrete":
			n.frequency = 0.08
		_:
			n.frequency = 0.05
	var img := n.get_seamless_image(128, 128)
	img.convert(Image.FORMAT_RGBA8)
	# Keep it subtle: the part's own color stays in charge.
	for y in img.get_height():
		for x in img.get_width():
			var v := img.get_pixel(x, y).r
			var l := 0.82 + v * 0.18
			if kind == "Brick" and (y % 32 < 2 or ((x + (16 if (y / 32) % 2 == 1 else 0)) % 64) < 2):
				l = 0.7
			img.set_pixel(x, y, Color(l, l, l))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_noise[kind] = tex
	return tex


## A Rig: a Melly standing in the place (painted, dressed and animated from its
## properties), with a body so players bump into it and Studio can pick it.
func _build_rig(id: String) -> void:
	var body := StaticBody3D.new()
	body.set_meta("place_id", id)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.55
	cap.height = 1.9
	shape.shape = cap
	shape.position.y = 0.95
	body.add_child(shape)
	var av := MellyAvatar.new()
	body.add_child(av)
	var tag := Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font = UI.font_black
	tag.font_size = 30
	tag.pixel_size = 0.008
	tag.outline_size = 8
	tag.position.y = 2.35
	tag.no_depth_test = false
	body.add_child(tag)
	add_child(body)
	_rigs[id] = {"body": body, "avatar": av, "tag": tag}
	_style_rig(id, "")
	_dress(id)


func _style_rig(id: String, key: String) -> void:
	var r: Dictionary = _rigs[id]
	var body: StaticBody3D = r.body
	var av: MellyAvatar = r.avatar
	var t := _transform_of(id)
	var want := Transform3D(Basis(Vector3.UP, t.basis.get_euler().y), t.origin)
	# A script walking a Rig around: it glides between the updates (a jump stays a jump).
	if (key == "Position" or key == "Rotation") and not editing and body.global_position.distance_to(want.origin) < 12.0:
		_rig_targets[id] = want
		return
	body.global_transform = want
	_rig_targets.erase(id)
	if key == "Position" or key == "Rotation":
		return
	av.set_joint_angles(joint_angles_of(id))
	av.set_part_shapes(part_shapes_of(id))
	dress_parts(av, id)
	# Scripts turn and reshape joints every frame: nothing else to redo for those.
	if key.ends_with("Angle") or key.ends_with("Scale") or key.ends_with("Offset") or key.ends_with("Visible"):
		return
	var colors := {}
	for pair in [["head", "HeadColor"], ["torso", "TorsoColor"], ["arm_l", "LeftArmColor"], ["arm_r", "RightArmColor"], ["leg_l", "LeftLegColor"], ["leg_r", "RightLegColor"]]:
		var c: Variant = tree.prop(id, pair[1])
		colors[pair[0]] = "#" + (c as Color).to_html(false) if c is Color else "#ffffff"
	av.set_colors(colors)
	av.set_face(str(tree.prop(id, "Face")))
	var acc: Array = []
	for a in str(tree.prop(id, "Accessories")).split(",", false):
		if Accessories.has(a.strip_edges()):
			acc.append(a.strip_edges())
	av.set_accessories(acc)
	var visible_now: bool = tree.prop(id, "Visible") != false
	av.visible = visible_now
	var name := str(tree.prop(id, "DisplayName"))
	r.tag.text = UI.tame(localize(name))
	r.tag.visible = visible_now and name != ""
	body.collision_layer = LAYER_WORLD if tree.prop(id, "CanCollide") != false or editing else LAYER_GHOST
	if key == "" or key == "Animation" or key == "AnimationSpeed":
		rig_play(id, str(tree.prop(id, "Animation")))


## Rig:PlayAnimation (and the Animation property): starts it from the beginning.
func rig_play(id: String, anim: String) -> void:
	if not _rigs.has(id):
		return
	var av: MellyAvatar = _rigs[id].avatar
	if not av.is_node_ready():
		await av.ready
	if av.anim_player:
		av.anim_player.speed_scale = float(tree.prop(id, "AnimationSpeed"))
	av.restart(anim if anim != "" else "idle")


func _build_text(id: String) -> void:
	var l := Label3D.new()
	l.set_meta("place_id", id)
	add_child(l)
	_texts[id] = l
	_style_text(id)


func _style_text(id: String) -> void:
	var l: Label3D = _texts[id]
	var owner_id := "" if editing else _head_owner(id)
	if owner_id != "":
		_worn_texts[id] = owner_id
	else:
		_worn_texts.erase(id)
		l.global_transform = _transform_of(id)
	l.text = UI.tame(localize(str(tree.prop(id, "Text"))))
	l.modulate = tree.prop(id, "TextColor")
	l.outline_modulate = tree.prop(id, "OutlineColor")
	l.font_size = int(tree.prop(id, "TextSize"))
	l.outline_size = maxi(4, l.font_size / 6)
	l.pixel_size = 0.01
	l.font = {"Regular": UI.font_regular, "Bold": UI.font_bold}.get(str(tree.prop(id, "Font")), UI.font_black)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED if tree.prop(id, "Billboard") else BaseMaterial3D.BILLBOARD_DISABLED
	l.visible = tree.prop(id, "Visible") and owner_id == ""
	l.double_sided = true


## A Text3D inside a character (a player's Model or a Rig) is worn on its head:
## its Position becomes an offset from the middle of the head.
func _head_owner(id: String) -> String:
	var cur := tree.parent_of(id)
	while cur != "" and cur != PlaceTree.ROOT:
		if tree.cls(cur) == "Rig" or _is_character(cur):
			return cur
		cur = tree.parent_of(cur)
	return ""


func _follow_heads() -> void:
	var cam := get_viewport().get_camera_3d()
	for id in _worn_texts:
		var l: Label3D = _texts[id]
		var owner_id: String = _worn_texts[id]
		var av: MellyAvatar = null
		if _rigs.has(owner_id):
			av = _rigs[owner_id].avatar
		elif avatar_of.is_valid():
			av = avatar_of.call(owner_id)
		if av == null or not av.is_visible_in_tree() or not tree.prop(id, "Visible"):
			l.visible = false
			continue
		var offset: Variant = tree.prop(id, "Position")
		var at: Vector3 = av.head_center() + (offset if offset is Vector3 else Vector3.ZERO)
		if cam:
			var to_cam := cam.global_position - at
			# Never in the viewer's own face (first person, or the camera right against it).
			if to_cam.length() < 1.6:
				l.visible = false
				continue
			# Facing texts sit just in front of the head, so the head doesn't poke through.
			if l.billboard != BaseMaterial3D.BILLBOARD_DISABLED:
				at += to_cam.normalized() * 0.55
		l.visible = true
		var rot: Variant = tree.prop(id, "Rotation")
		var r: Vector3 = rot if rot is Vector3 else Vector3.ZERO
		l.global_transform = Transform3D(Basis.from_euler(r * (PI / 180.0)), at)


## A face of a part, in the part's own space (Front is -Z, like everywhere here).
const FACE_NORMALS := {"Front": Vector3.FORWARD, "Back": Vector3.BACK, "Top": Vector3.UP,
	"Bottom": Vector3.DOWN, "Left": Vector3.LEFT, "Right": Vector3.RIGHT}


## A phone that can't keep up even at the lowest resolution: no sun shadow (until the
## quality is changed again).
func drop_sun_shadow() -> void:
	_no_sun_shadow = true
	_sun.shadow_enabled = false


## Whether a part casts a shadow: its CastShadow, unless see-through. Phones below "high"
## leave out the small things (the shadow pass draws every caster again).
func _style_shadow(id: String, rebatch := true) -> void:
	var e: Dictionary = _parts.get(id, {})
	if e.is_empty():
		return
	var mesh: MeshInstance3D = e.mesh
	var on: bool = tree.prop(id, "CastShadow") and float(tree.prop(id, "Transparency")) < 0.5
	if on and Session.phone and _quality != "high" and not editing:
		var size: Vector3 = tree.prop(id, "Size")
		on = maxf(size.x, maxf(size.y, size.z)) >= 1.5
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mesh.cast_shadow == mode:
		return
	mesh.cast_shadow = mode
	if rebatch:
		_batch(id)


## Segments around a ball or cylinder of this width: finer for big ones.
static func _round_segments(width: float) -> int:
	return 10 if width < 1.0 else 12 if width < 3.0 else 16 if width < 8.0 else 24


## Turned so that its -Z points along `n` (lights) — flip for things facing out (+Z).
static func _facing(n: Vector3) -> Basis:
	var up := Vector3.FORWARD if absf(n.y) > 0.9 else Vector3.UP
	return Basis.looking_at(n, up)


func _build_attachment(id: String) -> void:
	var holder := body_of(tree.parent_of(id))
	if holder == null or _attachments.has(id):
		return
	var anchor := Node3D.new()
	anchor.set_meta("place_id", id)
	holder.add_child(anchor)
	_attachments[id] = anchor
	_style_attachment(id)
	for kid in tree.kids(id):
		_build(kid)


func _style_attachment(id: String) -> void:
	var anchor := attachment_node(id)
	var raw_pos: Variant = tree.prop(id, "Position")
	var raw_orientation: Variant = tree.prop(id, "Orientation")
	var position: Vector3 = raw_pos if raw_pos is Vector3 and raw_pos.is_finite() else Vector3.ZERO
	var orientation: Vector3 = raw_orientation if raw_orientation is Vector3 and raw_orientation.is_finite() else Vector3.ZERO
	anchor.transform = Transform3D(Basis.from_euler(orientation * (PI / 180.0)), position)
	var marker := anchor.get_node_or_null("AttachmentAxes") as MeshInstance3D
	var show_axes: bool = editing or tree.prop(id, "Visible") == true
	if show_axes and marker == null:
		marker = MeshInstance3D.new()
		marker.name = "AttachmentAxes"
		marker.mesh = _axes_mesh()
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		anchor.add_child(marker)
	if marker:
		marker.visible = show_axes


func _axes_mesh() -> Mesh:
	if _attachment_axes == null:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.no_depth_test = editing
		var axes := ImmediateMesh.new()
		axes.surface_begin(Mesh.PRIMITIVE_LINES, material)
		var directions := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
		var colors := [Color("#ff7799"), Color("#7ee0c3"), Color("#74beff")]
		for i in 3:
			var direction: Vector3 = directions[i]
			axes.surface_set_color(colors[i])
			axes.surface_add_vertex(-direction * 0.11)
			axes.surface_set_color(colors[i])
			axes.surface_add_vertex(direction * 0.35)
		axes.surface_end()
		_attachment_axes = axes
	return _attachment_axes


func _destroy_attachment(id: String) -> void:
	var anchor := attachment_node(id)
	for child in anchor.get_children():
		var kid := id_of(child)
		if kid != "":
			_lights.erase(kid)
	if effects:
		for kid in tree.kids(id):
			effects.remove(kid)
	_attachments.erase(id)
	anchor.queue_free()


func _build_light(id: String) -> void:
	var parent := tree.parent_of(id)
	var holder := attachment_node(parent) if tree.cls(parent) == "Attachment" else body_of(parent)
	if holder == null or _lights.has(id):
		return
	var light: Light3D = SpotLight3D.new() if tree.cls(id) == "SpotLight" else OmniLight3D.new()
	light.set_meta("place_id", id)
	holder.add_child(light)
	_lights[id] = light
	_style_light(id)


func _style_light(id: String) -> void:
	var light: Light3D = _lights[id]
	light.light_color = tree.prop(id, "Color")
	light.light_energy = float(tree.prop(id, "Brightness"))
	light.visible = tree.prop(id, "Enabled")
	# Far lamps fade out and stop costing anything: every lamp lighting a piece of the
	# map is worked out for each of its pixels (phones feel dozens of them).
	var phone := Session.phone
	light.distance_fade_enabled = not editing
	light.distance_fade_begin = (45.0 if phone else 110.0) if _quality != "high" else (70.0 if phone else 160.0)
	light.distance_fade_length = 15.0
	light.distance_fade_shadow = light.distance_fade_begin * 0.5
	if light is SpotLight3D:
		var spot := light as SpotLight3D
		spot.spot_range = float(tree.prop(id, "Range"))
		spot.spot_angle = clampf(float(tree.prop(id, "Angle")) / 2.0, 0.5, 89.0)
		# A shadow-casting lamp draws the scene once more; phones only on "high".
		spot.shadow_enabled = tree.prop(id, "Shadows") == true and (_quality == "high" or not Session.phone)
		# From the middle of its face, shining out of it.
		var n: Vector3 = FACE_NORMALS.get(str(tree.prop(id, "Face")), Vector3.FORWARD)
		var size: Variant = tree.prop(tree.parent_of(id), "Size")
		var half: Vector3 = (size as Vector3) / 2.0 if size is Vector3 else Vector3.ZERO
		spot.transform = Transform3D(_facing(n), n * (absf(n.x) * half.x + absf(n.y) * half.y + absf(n.z) * half.z))
	else:
		(light as OmniLight3D).omni_range = float(tree.prop(id, "Range"))
		light.position = tree.prop(id, "Offset")
		light.shadow_enabled = false


## A Decal: its picture over one whole face of its part, just off the surface.
func _build_decal(id: String) -> void:
	var holder: Node3D = body_of(tree.parent_of(id))
	if holder == null or _decals.has(id):
		return
	var mi := MeshInstance3D.new()
	mi.set_meta("place_id", id)
	mi.mesh = QuadMesh.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	holder.add_child(mi)
	_decals[id] = mi
	_style_decal(id)


func _style_decal(id: String) -> void:
	var mi: MeshInstance3D = _decals[id]
	var parent := tree.parent_of(id)
	var tiled := tree.cls(id) == "Texture"
	var parent_mesh := mesh_of(parent)
	var face_mesh: BoxMesh = parent_mesh.mesh as BoxMesh if parent_mesh else null
	var size: Variant = tree.prop(parent, "Size")
	var s: Vector3 = face_mesh.size if tiled and face_mesh else (size if size is Vector3 else Vector3.ONE)
	var face := str(tree.prop(id, "Face"))
	var n: Vector3 = FACE_NORMALS.get(face, Vector3.FORWARD)
	var quad := mi.mesh as QuadMesh
	if absf(n.z) > 0.5:
		quad.size = Vector2(s.x, s.y)
	elif absf(n.x) > 0.5:
		quad.size = Vector2(s.z, s.y)
	else:
		quad.size = Vector2(s.x, s.z)
	var depth := absf(n.x) * s.x + absf(n.y) * s.y + absf(n.z) * s.z
	# A quad faces +Z: turn its -Z to point into the part.
	mi.transform = Transform3D(_facing(-n), n * (depth / 2.0 + 0.01))
	var mat := mi.material_override as StandardMaterial3D
	var col: Color = tree.prop(id, "Color3") if tree.prop(id, "Color3") is Color else Color.WHITE
	col.a = 1.0 - clampf(float(tree.prop(id, "Transparency")), 0.0, 1.0)
	mat.albedo_color = col
	if tiled:
		var u := clampf(_number_prop(id, "StudsPerTileU"), 0.05, 4096.0)
		var v := clampf(_number_prop(id, "StudsPerTileV"), 0.05, 4096.0)
		mat.texture_repeat = true
		mat.uv1_scale = Vector3(minf(quad.size.x / u, 1024.0), minf(quad.size.y / v, 1024.0), 1.0)
		mat.uv1_offset = Vector3(fposmod(-_number_prop(id, "OffsetStudsU") / u, 1.0),
			fposmod(-_number_prop(id, "OffsetStudsV") / v, 1.0), 0.0)
	var ref := str(tree.prop(id, "Texture")) if not tiled or face_mesh else ""
	if str(mi.get_meta("asset_ref", "")) == ref:
		mi.visible = not tiled or mat.albedo_texture != null
		return
	mi.set_meta("asset_ref", ref)
	mat.albedo_texture = null
	mi.visible = not tiled
	if ref != "":
		AssetCache.fetch(ref, func(tex: Texture2D):
			if is_instance_valid(mi) and _decals.get(id) == mi and mi.get_meta("asset_ref") == ref:
				mat.albedo_texture = tex
				mi.visible = not tiled or tex != null
				if tex == null:
					mi.remove_meta("asset_ref"))


## An Explosion: a flash and a burst of fire and smoke where it went off (the server
## does the damage). Gone by itself a moment later.
func _explosion_fx(id: String) -> void:
	if editing or tree.prop(id, "Visible") == false:
		return
	var at: Variant = tree.prop(id, "Position")
	var r := clampf(float(tree.prop(id, "BlastRadius")), 1.0, 40.0)
	var root := Node3D.new()
	add_child(root)
	root.global_position = at if at is Vector3 else Vector3.ZERO
	var flash := OmniLight3D.new()
	flash.light_color = Color("#ffb259")
	flash.light_energy = 6.0
	flash.omni_range = r * 3.0
	root.add_child(flash)
	var fire := CPUParticles3D.new()
	fire.one_shot = true
	fire.explosiveness = 1.0
	fire.amount = 60
	fire.lifetime = 0.9
	fire.spread = 180.0
	fire.initial_velocity_min = r * 1.5
	fire.initial_velocity_max = r * 3.0
	fire.damping_min = r * 2.0
	fire.damping_max = r * 3.0
	fire.gravity = Vector3(0, 2, 0)
	fire.scale_amount_min = r * 0.35
	fire.scale_amount_max = r * 0.7
	var grad := Gradient.new()
	grad.set_color(0, Color("#fff2b0"))
	grad.set_color(1, Color(0.25, 0.22, 0.22, 0.0))
	grad.add_point(0.25, Color("#ff7a1f"))
	fire.color_ramp = grad
	var quad := QuadMesh.new()
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.vertex_color_use_as_albedo = true
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pm.albedo_texture = PlaceEffects._soft_dot()
	quad.material = pm
	fire.mesh = quad
	root.add_child(fire)
	fire.emitting = true
	var tw := root.create_tween()
	tw.tween_property(flash, "light_energy", 0.0, 0.5)
	get_tree().create_timer(1.5).timeout.connect(root.queue_free)


# --- lighting & sky ----------------------------------------------------------------

func _apply_lighting() -> void:
	if tree == null or _env == null:
		return
	var lid := tree.service("Lighting")
	var clock := 14.0
	var brightness := 1.0
	var ambient := Color("#8d88a8")
	var fog := true
	var fog_color := Color("#d9ecff")
	var fog_end := 500.0
	var shadows := true
	if lid != "":
		clock = float(tree.prop(lid, "ClockTime"))
		brightness = float(tree.prop(lid, "Brightness"))
		ambient = tree.prop(lid, "Ambient")
		fog = tree.prop(lid, "FogEnabled")
		fog_color = tree.prop(lid, "FogColor")
		fog_end = float(tree.prop(lid, "FogEnd"))
		shadows = tree.prop(lid, "Shadows")
	# Sun path: rises at 6:00 in the east, overhead at noon, sets at 18:00.
	var day := clock >= 6.0 and clock <= 18.0
	var t := (clock - 6.0) / 12.0 if day else fposmod(clock - 18.0, 24.0) / 12.0
	var elev := sin(t * PI) * deg_to_rad(70.0) + deg_to_rad(8.0)
	_sun.rotation = Vector3(-elev, deg_to_rad(-90.0 + t * 180.0), 0)
	_sun.light_energy = brightness * (1.0 if day else 0.18)
	_sun.light_color = Color("#fff4e0") if day else Color("#aebcff")
	_sun.shadow_enabled = shadows and _quality != "low" and not _no_sun_shadow
	# Phones on "medium": one shadow cascade, not two (the scene is drawn once for shadows).
	if Session.phone and _quality == "medium":
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		_sun.directional_shadow_max_distance = 45.0
	else:
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_sun.directional_shadow_max_distance = 80.0

	var sky_id := tree.child_of_class(lid, "Sky") if lid != "" else ""
	var preset := "Day"
	if sky_id != "":
		preset = str(tree.prop(sky_id, "Preset"))
	elif not day:
		preset = "Night"
	var p: Dictionary = SKY_PRESETS.get(preset, SKY_PRESETS.Day)
	if sky_id == "" and lid != "" and day:
		p = p.duplicate()
		p.top = "#" + (tree.prop(lid, "SkyTop") as Color).to_html(false)
		p.horizon = "#" + (tree.prop(lid, "SkyHorizon") as Color).to_html(false)
	_sky_mat.set_shader_parameter("custom", preset == "Custom")
	_sky_mat.set_shader_parameter("top_color", Color(p.top))
	_sky_mat.set_shader_parameter("horizon_color", Color(p.horizon))
	_sky_mat.set_shader_parameter("bottom_color", Color(p.bottom))
	_sky_mat.set_shader_parameter("sun_color", Color(p.sun))
	var show_sun := true
	var show_clouds := true
	var show_stars := false
	if sky_id != "":
		show_sun = tree.prop(sky_id, "SunVisible")
		show_clouds = tree.prop(sky_id, "CloudsVisible")
		show_stars = tree.prop(sky_id, "StarsVisible")
	_sky_mat.set_shader_parameter("sun_visible", show_sun)
	_sky_mat.set_shader_parameter("clouds", float(p.clouds) if show_clouds and _quality != "low" else 0.0)
	_sky_mat.set_shader_parameter("stars", maxf(float(p.stars), 1.0 if show_stars else 0.0))
	if preset == "Custom" and sky_id != "":
		for face: String in ["Up", "Down", "Front", "Back", "Left", "Right"]:
			var ref := str(tree.prop(sky_id, "Skybox" + face))
			var param := "face_" + face.to_lower()
			AssetCache.fetch(ref, func(tex: Texture2D):
				if tex and is_instance_valid(self):
					_sky_mat.set_shader_parameter(param, tex))
	_env.ambient_light_color = ambient.lerp(Color(p.ambient), 0.5)
	_env.ambient_light_energy = 0.9 if day else 0.5
	_env.fog_enabled = fog and _quality != "low"
	_env.fog_light_color = fog_color
	# Linear, like FogStart/FogEnd: clear up close, fully fogged at FogEnd.
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_density = 1.0
	_env.fog_depth_begin = maxf(fog_end, 10.0) * 0.35
	_env.fog_depth_end = maxf(fog_end, 10.0)
	_env.fog_depth_curve = 1.0
	_env.fog_sky_affect = 0.0


# --- sounds ------------------------------------------------------------------------

## Sound:Play(). Built-in sounds and uploaded ones (asset://). A Sound inside a part
## is heard from that part; anywhere else it plays for the whole screen.
func play_sound(id: String) -> void:
	if not tree.has(id):
		return
	var ref := str(tree.prop(id, "SoundId"))
	if ref.begins_with("asset://"):
		AudioCache.fetch(ref, func(stream: AudioStream):
			if stream and tree.has(id) and str(tree.prop(id, "SoundId")) == ref:
				_start_sound(id, stream))
	else:
		var st := Sfx.stream(ref)
		if st:
			_start_sound(id, st)


func stop_sound(id: String) -> void:
	var p: Node = _sounds.get(id)
	_sounds.erase(id)
	if is_instance_valid(p):
		p.queue_free()


func _start_sound(id: String, stream: AudioStream) -> void:
	stop_sound(id)
	var looped: bool = tree.prop(id, "Looped") == true
	if looped:
		stream = stream.duplicate()
		if stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
			stream.set("loop", true)
		elif stream is AudioStreamWAV:
			var w := stream as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_end = int(w.get_length() * w.mix_rate)
	var parent := tree.parent_of(id)
	var holder: Node = body_of(parent) if parent != "" and tree.is_a(parent, "BasePart") else null
	var p: Node
	if holder:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 12.0
		p3.max_distance = 150.0
		holder.add_child(p3)
		p = p3
	else:
		p = AudioStreamPlayer.new()
		add_child(p)
	p.set("stream", stream)
	_style_sound(id, p)
	p.connect("finished", func():
		if _sounds.get(id) == p:
			_sounds.erase(id)
		p.queue_free())
	_sounds[id] = p
	p.call("play")


func _style_sound(id: String, p: Node) -> void:
	var vol := clampf(float(tree.prop(id, "Volume")), 0.0, 2.0)
	var db := linear_to_db(maxf(vol, 0.0001))
	if p is AudioStreamPlayer3D:
		(p as AudioStreamPlayer3D).volume_db = db
	else:
		(p as AudioStreamPlayer).volume_db = db
	p.set("pitch_scale", clampf(float(tree.prop(id, "Pitch")), 0.1, 4.0))


# --- physics parts ---------------------------------------------------------------

## Who simulates which part now (0: nobody yet).
func set_phys_owners(owners: Dictionary) -> void:
	for id in owners:
		var uid := int(owners[id])
		if uid == 0:
			phys_owner.erase(str(id))
		else:
			phys_owner[str(id)] = uid
		_apply_phys_mode(str(id))


func _apply_phys_mode(id: String) -> void:
	var e: Dictionary = _parts.get(id, {})
	if e.is_empty() or not (e.body is RigidBody3D):
		return
	var rb: RigidBody3D = e.body
	var elsewhere: bool = phys_owner.has(id) and int(phys_owner[id]) != my_user
	if rb.freeze != elsewhere:
		rb.freeze = elsewhere
		if not elsewhere:
			_phys_targets.erase(id)
			rb.sleeping = false


## Reports from the apps simulating parts: frozen copies here glide after them.
func phys_update(entries: Array) -> void:
	for u in entries:
		if not (u is Array) or u.size() < 7:
			continue
		var id := str(u[0])
		var e: Dictionary = _parts.get(id, {})
		if e.is_empty() or not (e.body is RigidBody3D) or not (e.body as RigidBody3D).freeze:
			continue
		var r := Vector3(deg_to_rad(float(u[4])), deg_to_rad(float(u[5])), deg_to_rad(float(u[6])))
		_phys_targets[id] = Transform3D(Basis.from_euler(r), Vector3(float(u[1]), float(u[2]), float(u[3])))


## Someone touched a part simulated elsewhere: ask to take it over (the pusher should own it).
func claim_part(body: Node) -> void:
	if body is RigidBody3D and (body as RigidBody3D).freeze and body.has_meta("place_id"):
		phys_claim.emit(str(body.get_meta("place_id")))


func _step_phys(delta: float) -> void:
	for id in _phys_targets.keys():
		var e: Dictionary = _parts.get(id, {})
		if e.is_empty():
			_phys_targets.erase(id)
			continue
		var body: Node3D = e.body
		var t: Transform3D = _phys_targets[id]
		body.global_transform = body.global_transform.interpolate_with(t, minf(1.0, delta * 14.0))
	_phys_clock += delta
	if _phys_clock < 1.0 / 12.0:
		return
	_phys_clock = 0.0
	var out: Array = []
	# Only the loose parts: a map of thousands of anchored blocks costs nothing here.
	for id in _rigid:
		var rb: RigidBody3D = _rigid[id]
		if not is_instance_valid(rb):
			continue
		if rb.freeze:
			continue
		var mine: bool = int(phys_owner.get(id, 0)) == my_user
		if not mine and rb.sleeping:
			continue
		var t := rb.global_transform
		var last: Variant = _phys_sent.get(id)
		if last is Transform3D and (last as Transform3D).origin.distance_to(t.origin) < 0.01 and (last as Transform3D).basis.is_equal_approx(t.basis):
			continue
		_phys_sent[id] = t
		var r := t.basis.orthonormalized().get_euler()
		var v := rb.linear_velocity
		out.append([id, snappedf(t.origin.x, 0.001), snappedf(t.origin.y, 0.001), snappedf(t.origin.z, 0.001),
			snappedf(rad_to_deg(r.x), 0.01), snappedf(rad_to_deg(r.y), 0.01), snappedf(rad_to_deg(r.z), 0.01),
			snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)])
		if out.size() >= 64:
			break
	if not out.is_empty():
		phys_report.emit(out)
