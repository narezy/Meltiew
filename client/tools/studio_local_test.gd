extends Node

var _failed := 0


func _ready() -> void:
	var path := ProjectSettings.globalize_path("user://studio-local-%d.melt" % OS.get_process_id())
	var sample := {
		"format": "melt",
		"version": 1,
		"meta": {"name": "Local test"},
		"strings": {},
		"tree": {"c": "DataModel", "k": [{"c": "Workspace", "k": [{"c": "Part", "n": "Bench"}]}]},
	}
	_write(path, sample)
	_check(StudioLocal.open_document("relative.melt") == ERR_INVALID_PARAMETER, "share nothing outside the selected absolute path")
	_check(StudioLocal.open_document(path) == OK and StudioLocal.active(), "open a valid local place")
	_check(Api.offline and Session.token == "" and Session.studio_place_id == "", "no server session or place id in local mode")
	_check(Session.user.get("id", 0) > 0 and Session.user.get("username") == "local_melly", "local testing has an in-memory guest")
	var reply := await Api.request("GET", "/api/me")
	_check(not reply.ok and reply.error == "offline", "local mode blocks account requests")
	var doc := EditDoc.new()
	doc.load_melt(Session.studio_melt)
	var workspace := doc.tree.service("Workspace")
	_check(doc.tree.child_named(workspace, "Bench") != "", "legacy place loads and preserves objects")
	doc.meta.name = "Renamed"
	_check(StudioLocal.save_document(doc.to_melt()) == OK, "explicit save writes local file")
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(saved is Dictionary and saved.get("meta", {}).get("name") == "Renamed", "saved file is readable")
	_check(StudioLocal.save_document(doc.to_melt()) == OK, "second save updates the reference checksum")
	sample.meta.name = "External edit"
	_write(path, sample)
	var changed := FileAccess.get_sha256(path)
	_check(StudioLocal.save_document(doc.to_melt()) == ERR_BUSY, "external edits refuse to be overwritten")
	_check(FileAccess.get_sha256(path) == changed, "external edit is untouched")
	sample.tree.k[0].k[0].c = "UnknownClassForTest"
	_write(path, sample)
	_check(StudioLocal.open_document(path) == ERR_INVALID_DATA, "unknown objects fail closed rather than disappearing")
	DirAccess.remove_absolute(path)
	print("Studio local workflow: %d failures" % _failed)
	get_tree().quit(1 if _failed else 0)


func _write(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	_check(f != null, "test-setup writable profile")
	if f:
		f.store_string(JSON.stringify(data))
		f.close()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed += 1
		printerr("FAIL: " + message)
