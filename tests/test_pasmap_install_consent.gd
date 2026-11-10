extends SceneTree

const Prompt = preload("res://addons/pas_map_runtime/map_install_prompt.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var source_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://maps/packages/demo_map.pasmap"))
	var map_id := "consent_test_%d" % Time.get_ticks_usec()
	source_data.map_id = map_id
	var source_path := "user://%s.pasmap" % map_id
	var source := FileAccess.open(source_path, FileAccess.WRITE)
	source.store_string(JSON.stringify(source_data))
	source.close()
	var expected := FileAccess.get_sha256(source_path)
	var installed_path := Catalog.CONFIRMED_DIR.path_join("%s_%s.pasmap" % [map_id, expected])
	var prompt: ConfirmationDialog = Prompt.new()
	root.add_child(prompt)
	if prompt.prepare(source_path, "incorrect").get("ok", false):
		push_error("Consent accepted the wrong announced hash")
		failures += 1
	var preview: Dictionary = prompt.prepare(source_path, expected, "测试房主")
	if not preview.get("ok", false) or FileAccess.file_exists(installed_path):
		push_error("Preparing consent installed the map early")
		failures += 1
	prompt.canceled.emit()
	if FileAccess.file_exists(installed_path):
		push_error("Canceling consent installed the map")
		failures += 1
	prompt.prepare(source_path, expected, "测试房主")
	prompt.confirmed.emit()
	if not prompt.get_last_result().get("ok", false) or not FileAccess.file_exists(installed_path):
		push_error("Confirming consent did not install the map")
		failures += 1
	elif FileAccess.get_sha256(installed_path) != expected:
		push_error("Installed map hash changed")
		failures += 1
	var accepted: Array[Dictionary] = []
	prompt.download_accepted.connect(func(offer: Dictionary) -> void: accepted.append(offer))
	var offer := {"map_id": map_id, "version": 1,
		"bytes": FileAccess.get_file_as_bytes(source_path).size(),
		"sha256": expected, "script_files": 0}
	if not prompt.prepare_offer(offer).get("ok", false):
		push_error("Valid pre-download offer was rejected")
		failures += 1
	prompt.canceled.emit()
	if not accepted.is_empty():
		push_error("Canceling download offer accepted it")
		failures += 1
	prompt.prepare_offer(offer)
	prompt.confirmed.emit()
	if accepted.size() != 1 or String(accepted[0].get("sha256", "")) != expected:
		push_error("Download offer was not accepted only after confirmation")
		failures += 1
	offer.script_files = 1
	if not prompt.prepare_offer(offer).get("ok", false) \
			or not prompt.dialog_text.contains("脚本文件：1") \
			or not prompt.dialog_text.contains("单独开启"):
		push_error("Script-bearing map offer did not show separate execution consent")
		failures += 1
	prompt.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(source_path))
	if FileAccess.file_exists(installed_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(installed_path))
	print("PASMAP_CONSENT_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
