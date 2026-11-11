## 中途加入测试专用控制通道：可靠地报告客户端进度；游戏状态仍走正式网络桥接层。
extends Node

## Fixture-only reliable control plane for the Ticket 02B2A two-process test.
## The late-joining client reports that it has applied the baseline and observed
## a strictly higher snapshot; that report tells the host when it is safe to
## close. Authoritative state never travels on this node.

signal join_progress_received(progress: Dictionary)

const SERVER_PEER_ID: int = 1

var log_path := ""

## 客户端发出可靠 RPC，告知房主已到达哪个验收阶段。
func report_join_progress(progress: Dictionary) -> Error:
	_log("sending reliable post-baseline progress to peer %d" % SERVER_PEER_ID)
	return rpc_id(SERVER_PEER_ID, "_rpc_join_progress", progress)

@rpc("any_peer", "call_remote", "reliable")
## 房主接收进度并发出本地信号，协调跨进程时序。
func _rpc_join_progress(progress: Dictionary) -> void:
	var sender := int(multiplayer.get_remote_sender_id())
	_log("received post-baseline progress from peer %d" % sender)
	if not multiplayer.is_server() or sender <= SERVER_PEER_ID:
		return
	join_progress_received.emit(progress.duplicate(true))

## 向进程日志写入诊断消息，帮助定位异步失败步骤。
func _log(message: String) -> void:
	var line := "[%d] CONTROL %s (path=%s)" % [Time.get_ticks_msec(), message, String(get_path())]
	print(line)
	if log_path.is_empty():
		return
	var file: FileAccess = null
	if FileAccess.file_exists(log_path):
		file = FileAccess.open(log_path, FileAccess.READ_WRITE)
		if file != null:
			file.seek_end()
	else:
		file = FileAccess.open(log_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_line(line)
	file.close()
