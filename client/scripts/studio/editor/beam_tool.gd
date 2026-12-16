extends RefCounted


static func can_connect(doc: EditDoc) -> bool:
	if doc.selection.size() != 2 or not StudioSchema.has_class("Beam") or not StudioSchema.has_class("Attachment"):
		return false
	var world := doc.tree.service("Workspace")
	for id: String in doc.selection:
		if not doc.tree.has(id) or not doc.tree.is_descendant(id, world):
			return false
		if doc.tree.is_a(id, "BasePart"):
			continue
		if doc.tree.cls(id) != "Attachment" or not doc.tree.is_a(doc.tree.parent_of(id), "BasePart"):
			return false
	return doc.selection[0] != doc.selection[1]


static func connect_selection(doc: EditDoc) -> String:
	if not can_connect(doc):
		return ""
	var ids := doc.selection.duplicate()
	var world := doc.tree.service("Workspace")
	var sockets: Array[String] = []
	doc.begin_batch()
	for id: String in ids:
		if doc.tree.cls(id) == "Attachment":
			sockets.append(id)
		else:
			var size: Vector3 = doc.tree.prop(id, "Size")
			var position := Vector3(0, maxf(0.05, size.y) * 0.5, 0)
			sockets.append(doc.insert("Attachment", id, {"Position": position}, "Beam Attachment"))
	var beam := doc.insert("Beam", world, {
		"Attachment0": {"$i": sockets[0]},
		"Attachment1": {"$i": sockets[1]},
	})
	doc.end_batch("Connect with Beam")
	return beam
