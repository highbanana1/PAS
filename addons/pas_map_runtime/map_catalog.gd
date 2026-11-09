extends RefCounted

## The lobby uses IDs and content hashes. Never accept a peer-supplied path.
const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const BUILTIN_DIR := "res://maps/packages"
const CONFIRMED_DIR := "user://pas_maps/confirmed"

static func list_maps() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seen := {}
	for folder in [BUILTIN_DIR, CONFIRMED_DIR]:
		var directory := DirAccess.open(folder)
		if directory == null: continue
		directory.list_dir_begin()
		while true:
			var name := directory.get_next()
			if name.is_empty(): break
			if directory.current_is_dir() or name.get_extension().to_lower() != "pasmap": continue
			var path: String = String(folder).path_join(name)
			var inspected: Dictionary = Package.inspect(path)
			if not inspected.get("ok", false): continue
			var key := String(inspected.map_id) + ":" + String(inspected.sha256)
			if seen.has(key): continue
			seen[key] = true
			result.append({"map_id": inspected.map_id, "version": inspected.version,
				"sha256": inspected.sha256, "rooms": inspected.rooms,
				"bytes": inspected.bytes, "path": path})
		directory.list_dir_end()
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.map_id) + ":" + String(a.sha256) < String(b.map_id) + ":" + String(b.sha256))
	return result

static func resolve(map_id: String, sha256: String = "") -> Dictionary:
	if map_id.is_empty(): return {"ok": false, "error": "Map ID is empty."}
	var matches: Array[Dictionary] = []
	for entry in list_maps():
		if String(entry.map_id) == map_id and (sha256.is_empty() or String(entry.sha256) == sha256):
			matches.append(entry)
	if matches.is_empty(): return {"ok": false, "error": "Map is not installed."}
	if matches.size() > 1:
		return {"ok": false, "error": "Map ID has multiple versions; provide SHA-256."}
	var chosen: Dictionary = matches[0].duplicate()
	chosen["ok"] = true
	return chosen

## Caller must present Package.inspect's map ID, bytes, SHA-256 and script list
## and obtain user confirmation before calling this method for downloaded maps.
static func install_confirmed(source_path: String, expected_sha256: String) -> Dictionary:
	var inspected: Dictionary = Package.inspect(source_path)
	if not inspected.get("ok", false): return inspected
	if expected_sha256.is_empty() or inspected.sha256 != expected_sha256:
		return {"ok": false, "error": "Map content hash changed before installation."}
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CONFIRMED_DIR))
	if error != OK: return {"ok": false, "error": "Cannot create confirmed map directory."}
	var name := "%s_%s.pasmap" % [inspected.map_id, inspected.sha256]
	var target := CONFIRMED_DIR.path_join(name)
	if FileAccess.file_exists(target):
		if FileAccess.get_sha256(target) != expected_sha256:
			return {"ok": false, "error": "Existing installed map has the wrong hash."}
		return {"ok": true, "path": target, "sha256": inspected.sha256}
	var source := FileAccess.open(source_path, FileAccess.READ)
	if source == null: return {"ok": false, "error": "Map source is unavailable."}
	if source.get_length() > Package.MAX_BYTES:
		source.close()
		return {"ok": false, "error": "Map source grew beyond the package limit."}
	var bytes := source.get_buffer(source.get_length())
	source.close()
	var temporary := target + ".tmp"
	var output := FileAccess.open(temporary, FileAccess.WRITE)
	if output == null: return {"ok": false, "error": "Cannot write confirmed map."}
	output.store_buffer(bytes)
	output.close()
	if FileAccess.get_sha256(temporary) != expected_sha256:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"ok": false, "error": "Map hash changed while copying."}
	error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),
		ProjectSettings.globalize_path(target))
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"ok": false, "error": "Cannot finish confirmed map installation."}
	return {"ok": true, "path": target, "sha256": inspected.sha256}
