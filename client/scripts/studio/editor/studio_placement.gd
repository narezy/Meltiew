extends RefCounted

const PART_CHILDREN := ["Attachment", "Decal", "Texture", "ClickDetector", "DragDetector", "ProximityPrompt"]
const LIGHTS := ["PointLight", "SpotLight"]
const EFFECTS := ["ParticleEmitter", "Trail"]


static func in_workspace(tree: PlaceTree, id: String) -> bool:
	var workspace := tree.service("Workspace")
	return workspace != "" and (id == workspace or tree.is_descendant(id, workspace))


static func gui_parent(tree: PlaceTree, id: String) -> bool:
	return tree.cls(id) in ["ScreenGui", "BillboardGui"] or tree.is_a(id, "GuiObject")


static func light_parent(tree: PlaceTree, id: String) -> bool:
	return tree.is_a(id, "BasePart") or tree.cls(id) == "Attachment"


static func effect_parent(tree: PlaceTree, id: String) -> bool:
	return light_parent(tree, id) or tree.cls(id) in ["Model", "Rig", "Folder"]


static func billboard_parent(tree: PlaceTree, id: String) -> bool:
	return tree.is_a(id, "BasePart") or tree.cls(id) in ["Model", "Rig"]


static func issue(tree: PlaceTree, c: String, parent: String) -> String:
	if not tree.has(parent):
		return "st_insert_no_target"
	var parent_class := tree.cls(parent)
	if c in PART_CHILDREN:
		return "" if tree.is_a(parent, "BasePart") else "st_need_part"
	if c in LIGHTS:
		return "" if light_parent(tree, parent) else "st_insert_need_light_host"
	if c in EFFECTS:
		return "" if effect_parent(tree, parent) else "st_insert_need_effect_host"
	if c == "Beam":
		return "" if in_workspace(tree, parent) else "st_insert_need_workspace"
	if c in PlaceGui.DECOR:
		return "" if tree.is_a(parent, "GuiObject") else "st_need_gui"
	if c == "BillboardGui":
		return "" if billboard_parent(tree, parent) else "st_insert_need_model_or_part"
	if c == "ScreenGui":
		return "" if parent_class == "StarterGui" else "st_insert_need_starter_gui"
	if c == "Sky":
		return "" if parent_class == "Lighting" else "st_insert_need_lighting"
	if c == "Team":
		return "" if parent_class == "Teams" else "st_insert_need_teams"
	if StudioSchema.is_a(c, "GuiObject"):
		return "" if gui_parent(tree, parent) else "st_insert_need_gui_host"
	if StudioSchema.raw(c).get("category", "") == "3D" and (gui_parent(tree, parent) or parent_class == "StarterGui"):
		return "st_insert_need_world_host"
	return ""
