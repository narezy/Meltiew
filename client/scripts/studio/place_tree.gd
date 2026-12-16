class_name PlaceTree
extends RefCounted
## A mirror of a place's instance tree: id -> {id, c (class), n (name), parent, props, kids}.
## The game fills it from the client VM's operations; Studio edits it directly.
## Renderers (PlaceScene for 3D, PlaceGui for UI) listen to its signals.

signal added(id: String)
signal removed(id: String, parent: String)
signal changed(id: String, key: String)
signal reparented(id: String, old_parent: String)

const ROOT := "0"

var nodes := {}


func _init() -> void:
	nodes[ROOT] = {"id": ROOT, "c": "DataModel", "n": "Game", "parent": "", "props": {}, "kids": []}


func has(id: String) -> bool:
	return nodes.has(id)


func node(id: String) -> Dictionary:
	return nodes.get(id, {})


func cls(id: String) -> String:
	return str(nodes.get(id, {}).get("c", ""))


func name_of(id: String) -> String:
	return str(nodes.get(id, {}).get("n", ""))


func parent_of(id: String) -> String:
	return str(nodes.get(id, {}).get("parent", ""))


func kids(id: String) -> Array:
	return nodes.get(id, {}).get("kids", [])


## Property value, or the class default when it was never set.
func prop(id: String, key: String) -> Variant:
	var n: Dictionary = nodes.get(id, {})
	if n.is_empty():
		return null
	if n.props.has(key):
		var value: Variant = n.props[key]
		if value is Dictionary and value.has("$i"):
			var required := _reference_class(n.c, key)
			if required != "" and not is_a(str(value["$i"]), required):
				return null
		return value
	return StudioSchema.default_of(n.c, key)


func reference_target(id: String, key: String) -> String:
	var value: Variant = prop(id, key)
	if value is Dictionary:
		var target: Variant = value.get("$i")
		if target is String and has(target):
			return target
	return ""


func is_a(id: String, base: String) -> bool:
	return StudioSchema.is_a(cls(id), base)


func is_descendant(id: String, ancestor: String) -> bool:
	var cur := parent_of(id)
	while cur != "":
		if cur == ancestor:
			return true
		cur = parent_of(cur)
	return false


## Top-level service by class name ("Workspace", "Lighting"...), or "".
func service(class_name_: String) -> String:
	for k in kids(ROOT):
		if cls(k) == class_name_:
			return k
	return ""


func child_named(id: String, name: String) -> String:
	for k in kids(id):
		if name_of(k) == name:
			return k
	return ""


func child_of_class(id: String, c: String) -> String:
	for k in kids(id):
		if cls(k) == c:
			return k
	return ""


func descendants(id: String, out: Array = []) -> Array:
	for k in kids(id):
		out.append(k)
		descendants(k, out)
	return out


func full_name(id: String) -> String:
	var parts: Array = []
	var cur := id
	while cur != "" and cur != ROOT:
		parts.push_front(name_of(cur))
		cur = parent_of(cur)
	return ".".join(parts)


# --- changes ---------------------------------------------------------------------

## Applies one operation: new / set / del / parent (same shape as the runtime's).
func apply(op: Dictionary) -> void:
	match str(op.get("o", op.get("e", ""))):
		"new":
			create(str(op.id), str(op.c), str(op.get("n", op.c)), str(op.get("parent", "")), op.get("p", {}))
		"set":
			var key := str(op.k)
			# A property set to nil (Occupant, CameraSubject...) arrives without "v".
			if key == "Name":
				rename(str(op.id), str(op.get("v", "")))
			else:
				set_prop(str(op.id), key, SValue.decode(op.get("v")))
		"del":
			remove(str(op.id))
		"parent":
			move(str(op.id), str(op.parent))


func create(id: String, c: String, n: String, parent: String, raw_props: Dictionary = {}) -> void:
	if nodes.has(id) or not StudioSchema.has_class(c):
		return
	var props := {}
	for k in raw_props:
		props[k] = SValue.decode(raw_props[k])
	nodes[id] = {"id": id, "c": c, "n": n, "parent": "", "props": props, "kids": []}
	if parent != "" and nodes.has(parent):
		nodes[id].parent = parent
		nodes[parent].kids.append(id)
	added.emit(id)


## A value the app already shows (a vehicle it moved itself): written without telling anyone.
func set_quiet(id: String, key: String, value: Variant) -> void:
	if nodes.has(id):
		nodes[id].props[key] = value


func set_prop(id: String, key: String, value: Variant) -> void:
	if not nodes.has(id):
		return
	nodes[id].props[key] = value
	changed.emit(id, key)


func rename(id: String, n: String) -> void:
	if not nodes.has(id):
		return
	nodes[id].n = n
	changed.emit(id, "Name")


func move(id: String, parent: String, index := -1) -> void:
	if not nodes.has(id) or not nodes.has(parent) or id == parent or is_descendant(parent, id):
		return
	var old := parent_of(id)
	if old == parent:
		return
	if old != "" and nodes.has(old):
		nodes[old].kids.erase(id)
	nodes[id].parent = parent
	var siblings: Array = nodes[parent].kids
	if index >= 0 and index < siblings.size():
		siblings.insert(index, id)
	else:
		siblings.append(id)
	reparented.emit(id, old)


func remove(id: String) -> void:
	if not nodes.has(id) or id == ROOT:
		return
	var parent := parent_of(id)
	if parent != "" and nodes.has(parent):
		nodes[parent].kids.erase(id)
	_drop(id, parent)


## Forgets an instance and everything under it, children first. Each child isn't taken
## out of its parent's list one by one: the whole list goes (a map of thousands of parts
## would take seconds otherwise).
func _drop(id: String, parent: String) -> void:
	for k in kids(id):
		_drop(k, id)
	nodes.erase(id)
	removed.emit(id, parent)


# --- place files -------------------------------------------------------------------

## Loads a .melt tree ({c, n, p, k}), giving every instance a fresh id with `prefix`.
func load_melt_tree(tree: Dictionary, prefix := "e") -> void:
	var ids: Array[String] = [ROOT]
	var links: Array = []
	for ch in tree.get("k", []):
		_load_node(ch, ROOT, prefix, ids, links)
	for link in links:
		var index: Variant = link[2]
		if not (index is int or index is float) or not is_finite(float(index)):
			continue
		if index < 1 or index >= ids.size() or float(index) != floorf(float(index)):
			continue
		var target := ids[int(index)]
		if has(link[0]) and is_a(target, link[3]):
			set_prop(link[0], link[1], {"$i": target})


func _load_node(n: Dictionary, parent: String, prefix: String, ids: Array[String], links: Array) -> void:
	var id := "%s%d" % [prefix, ids.size()]
	ids.append(id)
	var c := str(n.get("c", "Folder"))
	var props := {}
	var raw: Variant = n.get("p", {})
	if raw is Dictionary:
		for key: String in raw:
			var required := _reference_class(c, key)
			if required == "":
				props[key] = raw[key]
			elif raw[key] is Dictionary and raw[key].size() == 1:
				links.append([id, key, raw[key].get("$ref"), required])
	create(id, c, str(n.get("n", c)), parent, props)
	for ch in n.get("k", []):
		_load_node(ch, id, prefix, ids, links)


static func _reference_class(c: String, key: String) -> String:
	return str(StudioSchema.info(c).props.get(key, {}).get("ref_class", ""))


func to_melt_node(id: String, ordinals := {}) -> Dictionary:
	var n: Dictionary = nodes[id]
	var out := {"c": n.c, "n": n.n}
	var props := {}
	for k: String in n.props:
		var v: Variant = n.props[k]
		if _reference_class(n.c, k) != "":
			var target := reference_target(id, k)
			if ordinals.has(target):
				props[k] = {"$ref": ordinals[target]}
		elif v != StudioSchema.default_of(n.c, k):
			props[k] = SValue.encode(v)
	if not props.is_empty():
		out["p"] = props
	var ks: Array = []
	for k in n.kids:
		ks.append(to_melt_node(k, ordinals))
	if not ks.is_empty():
		out["k"] = ks
	return out


func to_melt_tree() -> Dictionary:
	var ordinals := {}
	var ids := descendants(ROOT, [])
	for i in ids.size():
		ordinals[ids[i]] = i + 1
	var ks: Array = []
	for k in kids(ROOT):
		ks.append(to_melt_node(k, ordinals))
	return {"c": "DataModel", "k": ks}
