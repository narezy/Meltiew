extends RefCounted

const CACHE_KEY := &"avatar_editor_draft"
const FIELDS := ["colors", "accessories", "face", "clothes", "display_name", "bio"]

var owner := ""
var saved := {}
var look := {}
var conflicts := {}


static func account(user: Dictionary) -> String:
	var raw: Variant = user.get("id", "")
	var id := str(int(raw)) if raw is int or raw is float else str(raw).strip_edges()
	if raw != null and id != "" and id != "0":
		return "id:" + id
	var username := str(user.get("username", "")).strip_edges().to_lower()
	return "" if username == "" else "user:" + username


static func snapshot(user: Dictionary) -> Dictionary:
	var colors := Session.colors_of(user)
	for part in Session.BODY_PARTS:
		var color := str(colors.get(part, ""))
		colors[part] = "#" + Color(color).to_html(false) if Color.html_is_valid(color) else Session.DEFAULT_COLORS[part]
	var layers: Variant = user.get("clothes", [])
	var face := str(user.get("face", ":D"))
	return {
		"colors": colors,
		"accessories": Session.worn_of(user),
		"face": face if face != "" else ":D",
		"clothes": (layers as Array).map(func(id): return int(id)) if layers is Array else [],
		"display_name": str(user.get("display_name", "")).strip_edges(),
		"bio": str(user.get("bio", "")).strip_edges(),
	}


func open(user: Dictionary, retained: Dictionary = {}) -> void:
	owner = account(user)
	var remote := snapshot(user)
	saved = remote
	look = remote.duplicate(true)
	conflicts = {}
	if owner == "" or str(retained.get("owner", "")) != owner:
		return
	if retained.get("saved") is Dictionary and retained.get("look") is Dictionary:
		saved = snapshot(retained.saved)
		look = snapshot(retained.look)
		var markers: Variant = retained.get("conflicts", {})
		conflicts = markers.duplicate() if markers is Dictionary else {}
		rebase(remote)


func _keys() -> Array:
	var keys: Array = FIELDS.filter(func(key): return key != "colors")
	for part in Session.BODY_PARTS:
		keys.append("colors." + part)
	return keys


func _at(state: Dictionary, key: String) -> Variant:
	if key.begins_with("colors."):
		return state.colors[key.trim_prefix("colors.")]
	return state[key]


func _put(state: Dictionary, key: String, value: Variant) -> void:
	var v: Variant = value.duplicate(true) if value is Array or value is Dictionary else value
	if key.begins_with("colors."):
		state.colors[key.trim_prefix("colors.")] = v
	else:
		state[key] = v


func update(key: String, value: Variant) -> void:
	_put(look, key, value)
	if _at(look, key) == _at(saved, key):
		conflicts.erase(key)


func rebase(remote: Dictionary) -> bool:
	var changed := false
	for key in _keys():
		var before: Variant = _at(saved, key)
		var incoming: Variant = _at(remote, key)
		var proposed: Variant = _at(look, key)
		if proposed == incoming:
			conflicts.erase(key)
		elif before != incoming:
			if proposed == before:
				_put(look, key, incoming)
				conflicts.erase(key)
			else:
				conflicts[key] = true
		if before != incoming:
			_put(saved, key, incoming)
			changed = true
	return changed


func acknowledge(keys: Array, sent: Dictionary, remote: Dictionary) -> void:
	for key in keys:
		var accepted: Variant = _at(remote, key)
		if _at(look, key) == _at(sent, key):
			_put(look, key, accepted)
		_put(saved, key, accepted)
		conflicts.erase(key)
	rebase(remote)


func clear_conflicts(keep_edits: bool) -> void:
	if not keep_edits:
		for key in conflicts:
			_put(look, key, _at(saved, key))
	conflicts.clear()


func discard() -> void:
	look = saved.duplicate(true)
	conflicts.clear()


func dirty() -> bool:
	return saved != look


func patch() -> Dictionary:
	var body := {}
	var colors := {}
	for part in Session.BODY_PARTS:
		if look.colors[part] != saved.colors[part]:
			colors[part] = look.colors[part]
	if not colors.is_empty():
		body.colors = colors
	for key in ["accessories", "face", "display_name", "bio"]:
		if look[key] != saved[key]:
			body[key] = look[key].duplicate() if look[key] is Array else look[key]
	return body


func patch_keys(body: Dictionary) -> Array:
	var keys: Array = []
	for key in body:
		if key == "colors":
			for part in body.colors:
				keys.append("colors." + part)
		else:
			keys.append(key)
	return keys


func memory() -> Dictionary:
	if owner == "" or not dirty():
		return {}
	return {"owner": owner, "saved": saved.duplicate(true), "look": look.duplicate(true), "conflicts": conflicts.duplicate()}
