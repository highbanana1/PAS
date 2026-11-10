extends ConfirmationDialog
class_name PASMapInstallPrompt

## The downloaded file remains outside the confirmed map catalog until the
## player explicitly accepts this dialog. A pending prompt is never trusted as
## an installed map. The host cannot invoke confirm_install remotely.
signal installed(result: Dictionary)
signal download_accepted(offer: Dictionary)

const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")

var _pending_path: String = ""
var _pending_hash: String = ""
var _pending_offer: Dictionary = {}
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
	title = "确认安装地图"
	ok_button_text = "安装地图"
	var inspected: Dictionary = Package.inspect(source_path)
	if not inspected.get("ok", false): return inspected
	if expected_sha256.is_empty() or inspected.sha256 != expected_sha256:
		return {"ok": false, "error": "地图校验值与房主公告不一致。"}
	_pending_path = source_path
	_pending_hash = expected_sha256
	dialog_text = "来源：%s\n地图：%s · 版本 %d\n房间：%d · 大小：%d 字节\nSHA-256：%s\n脚本文件：%d\n\n安装不运行脚本。若要运行，需在地图面板单独开启；脚本可访问本机文件和网络。" % [
		source_label, inspected.map_id, inspected.version, inspected.rooms,
		inspected.bytes, inspected.sha256, inspected.script_files.size()]
	return {"ok": true, "map_id": inspected.map_id, "version": inspected.version,
		"sha256": inspected.sha256, "bytes": inspected.bytes}

## Ask before transferring any bytes. The downloaded package is still checked
## against this offer by the transport and catalog before it can be installed.
func prepare_offer(offer: Dictionary, source_label: String = "房主") -> Dictionary:
	_clear_pending()
	var map_id := String(offer.get("map_id", ""))
	var sha256 := String(offer.get("sha256", ""))
	var bytes := int(offer.get("bytes", 0))
	var version := int(offer.get("version", 0))
	var script_files := int(offer.get("script_files", 0))
	if map_id.is_empty() or map_id.length() > 64 or sha256.length() != 64 \
			or not sha256.is_valid_hex_number() or bytes < 1 or bytes > Package.MAX_BYTES \
			or version < 1 or script_files < 0 or script_files > 128:
		return {"ok": false, "error": "地图公告无效。"}
	_pending_offer = {"map_id": map_id, "sha256": sha256.to_lower(),
		"bytes": bytes, "version": version}
	title = "确认下载地图"
	ok_button_text = "下载地图"
	dialog_text = "来源：%s\n地图：%s · 版本 %d\n大小：%d 字节\nSHA-256：%s\n脚本文件：%d\n\n下载不会运行脚本。运行脚本需单独开启，脚本可访问本机文件和网络。" % [
		source_label, map_id, version, bytes, sha256, script_files]
	return {"ok": true, "map_id": map_id, "sha256": sha256}

func show_prepared() -> bool:
	if (_pending_path.is_empty() and _pending_offer.is_empty()) or not is_inside_tree(): return false
	popup_centered(Vector2i(540, 280))
	return true

func get_last_result() -> Dictionary:
	return _last_result.duplicate(true)

func _confirm_install() -> void:
	if not _pending_offer.is_empty():
		var offer := _pending_offer.duplicate(true)
		_clear_pending()
		download_accepted.emit(offer)
		return
	if _pending_path.is_empty() or _pending_hash.is_empty(): return
	_last_result = Catalog.install_confirmed(_pending_path, _pending_hash)
	_clear_pending()
	installed.emit(_last_result.duplicate(true))

func _clear_pending() -> void:
	_pending_path = ""
	_pending_hash = ""
	_pending_offer.clear()
