extends ConfirmationDialog
class_name PASMapInstallPrompt

## The downloaded file remains outside the confirmed map catalog until the
## player explicitly accepts this dialog. A pending prompt is never trusted as
## an installed map. The host cannot invoke confirm_install remotely.
signal installed(result: Dictionary)

const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")

var _pending_path: String = ""
var _pending_hash: String = ""
var _last_result: Dictionary = {}

func _init() -> void:
	title = "确认安装地图"
	ok_button_text = "安装地图"
	confirmed.connect(_confirm_install)
	canceled.connect(_clear_pending)

## Called only after download to a temporary file. This reads metadata without
## loading a scene or executing package-supplied code.
func prepare(source_path: String, expected_sha256: String,
		source_label: String = "房主") -> Dictionary:
	_clear_pending()
	var inspected: Dictionary = Package.inspect(source_path)
	if not inspected.get("ok", false): return inspected
	if expected_sha256.is_empty() or inspected.sha256 != expected_sha256:
		return {"ok": false, "error": "地图校验值与房主公告不一致。"}
	_pending_path = source_path
	_pending_hash = expected_sha256
	dialog_text = "来源：%s\n地图：%s · 版本 %d\n房间：%d · 大小：%d 字节\nSHA-256：%s\n脚本文件：%d\n\n确认后才会安装；取消不会安装。" % [
		source_label, inspected.map_id, inspected.version, inspected.rooms,
		inspected.bytes, inspected.sha256, inspected.script_files.size()]
	return {"ok": true, "map_id": inspected.map_id, "version": inspected.version,
		"sha256": inspected.sha256, "bytes": inspected.bytes}

func show_prepared() -> bool:
	if _pending_path.is_empty() or not is_inside_tree(): return false
	popup_centered(Vector2i(540, 280))
	return true

func get_last_result() -> Dictionary:
	return _last_result.duplicate(true)

func _confirm_install() -> void:
	if _pending_path.is_empty() or _pending_hash.is_empty(): return
	_last_result = Catalog.install_confirmed(_pending_path, _pending_hash)
	_clear_pending()
	installed.emit(_last_result.duplicate(true))

func _clear_pending() -> void:
	_pending_path = ""
	_pending_hash = ""
