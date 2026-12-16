class_name StudioLocal
extends RefCounted

const ARG := "--studio-local="
const LIMIT_BYTES := 8 * 1024 * 1024
const PATH_KEY := &"studio_local_path"
const HASH_KEY := &"studio_local_hash"


static func requested_path() -> Variant:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(ARG):
			return arg.trim_prefix(ARG)
	return null


static func active() -> bool:
	return Session.has_meta(PATH_KEY)


static func open_document(path: String) -> Error:
	if not path.is_absolute_path() or path.contains("://") or path.get_extension().to_lower() != "melt":
		return ERR_INVALID_PARAMETER
	path = path.simplify_path()
	var dir := DirAccess.open(path.get_base_dir())
	if not dir:
		return DirAccess.get_open_error()
	if dir.is_link(path.get_file()):
		return ERR_INVALID_PARAMETER
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return FileAccess.get_open_error()
	var length := file.get_length()
	if length <= 0 or length > LIMIT_BYTES:
		return ERR_FILE_CORRUPT
	var bytes := file.get_buffer(length)
	file.close()
	if bytes.size() != length:
		return ERR_FILE_CANT_READ
	var parser := JSON.new()
	if parser.parse(bytes.get_string_from_utf8()) != OK:
		return ERR_FILE_CORRUPT
	var melt: Variant = parser.data
	if not melt is Dictionary or melt.get("format") != "melt" or melt.get("version") != 1:
		return ERR_FILE_UNRECOGNIZED
	var root: Variant = melt.get("tree")
	if not root is Dictionary or root.get("c") != "DataModel" or not _valid_tree(root, 0, [0]):
		return ERR_INVALID_DATA
	if not melt.get("meta", {}) is Dictionary or not melt.get("strings", {}) is Dictionary:
		return ERR_INVALID_DATA
	var meta: Dictionary = melt.get("meta", {})
	if not meta.get("i18n", {}) is Dictionary:
		return ERR_INVALID_DATA
	Api.offline = true
	Session.token = ""
	Session.set_user({
		"id": 1,
		"username": "local_melly",
		"display_name": "Melly",
		"role": "user",
		"colors": Session.DEFAULT_COLORS.duplicate(),
		"face": ":)",
	})
	Session.studio_place_id = ""
	Session.studio_melt = melt
	Session.set_meta("studio_dirty", false)
	Session.set_meta(PATH_KEY, path)
	Session.set_meta(HASH_KEY, _digest(bytes))
	return OK


static func save_document(melt: Dictionary) -> Error:
	if not active():
		return ERR_UNCONFIGURED
	var path: String = Session.get_meta(PATH_KEY)
	var before: String = Session.get_meta(HASH_KEY)
	var dir := DirAccess.open(path.get_base_dir())
	if not dir:
		return DirAccess.get_open_error()
	if dir.is_link(path.get_file()) or FileAccess.get_sha256(path) != before:
		return ERR_BUSY
	var bytes := (JSON.stringify(melt, "\t") + "\n").to_utf8_buffer()
	if bytes.size() > LIMIT_BYTES:
		return ERR_OUT_OF_MEMORY
	var temp := path + ".tmp-" + Crypto.new().generate_random_bytes(12).hex_encode()
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	var err := OK if file.store_buffer(bytes) else ERR_FILE_CANT_WRITE
	file.flush()
	if err == OK:
		err = file.get_error()
	file.close()
	if err == OK and (OS.get_name() == "Linux" or OS.get_name() == "macOS"):
		err = FileAccess.set_unix_permissions(temp, FileAccess.get_unix_permissions(path))
	if err == OK and (dir.is_link(path.get_file()) or FileAccess.get_sha256(path) != before):
		err = ERR_BUSY
	if err == OK:
		err = DirAccess.rename_absolute(temp, path)
	if err != OK:
		DirAccess.remove_absolute(temp)
		return err
	Session.set_meta(HASH_KEY, _digest(bytes))
	return OK


static func _digest(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


static func _valid_tree(node: Dictionary, depth: int, count: Array) -> bool:
	count[0] += 1
	var cls: Variant = node.get("c")
	if depth > 64 or count[0] > 20000 or not cls is String or not StudioSchema.has_class(cls):
		return false
	if depth > 0 and (cls == "DataModel" or StudioSchema.raw(cls).get("runtime", false)):
		return false
	var children: Variant = node.get("k", [])
	if not children is Array or not node.get("p", {}) is Dictionary:
		return false
	for child in children:
		if not child is Dictionary or not _valid_tree(child, depth + 1, count):
			return false
	return true
