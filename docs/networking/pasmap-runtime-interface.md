# PAS 地图包导入接口

独立编辑器项目 `D:\develop\godot\pas-map-editor` 生成 schema 2 的 `.pasmap`。本体的 `addons/pas_map_runtime` 只读取这种 JSON 地图包；包内的自定义 GDScript 会被预检拒绝。请勿把下载到临时目录的文件直接加入地图目录。

## 接口

- `map_package.gd::inspect(path)`：限制 16 MiB，校验结构和 16 个席位、至少四颗候选星星与一个撤离点，返回地图 ID、版本、字节数和 SHA-256。检查时不加载场景或执行地图脚本。
- `map_install_prompt.gd::prepare(path, expected_sha256, source_label)`：只准备确认窗口；`show_prepared()` 展示来源、大小、SHA-256、脚本数量。用户点击“安装地图”后才调用安装接口，取消不安装。
- `map_install_prompt.gd::prepare_offer(offer, source_label)`：下载前展示房主公告的地图信息；用户确认后才发出 `download_accepted` 信号。脚本地图公告会被拒绝。
- `map_transfer.gd`：在 ENet 可靠通道 3 公告地图、等候客户端明确接受、按 1024 字节分块传输；客户端检查顺序、总大小、ID、版本、SHA-256 和包结构后才安装，并向房主回报就绪。最大包 16 MiB；等待下载最长 10 分钟。组件固定节点路径需在房主和客户端一致。
- `map_catalog.gd::install_confirmed(path, expected_sha256)`：再次校验原文件，复制到 `user://pas_maps/confirmed/`，写入期间及目标文件均检查 SHA-256。
- `map_catalog.gd::list_maps()` 与 `resolve(map_id, sha256)`：列出已内置／已确认的地图，并用 ID 加内容校验值定位。来自网络的路径不能传给 `resolve`。
- `map_loader.gd::load_map(map_id, sha256)`：返回脱离场景树的地图节点、版本、SHA-256 与 1–16 号出生位置；调用方负责挂载、按房间激活和绑定 `MatchNetworkBridge`。
- `scripts/map_session.gd`：房主在开局和拾星时随机门目标并更新结构，客户端只应用递增版本的地图状态；`try_enter_door` 校验玩家所在房间与门距离，返回目的房间安全点，不自行改动玩家或权威战斗状态。
- `map_room_state.gd`：房主维护地图 ID、SHA-256、地图与房间修订号、16 席加载和准备状态；换图清空旧准备，旧版本回执无效。客户端只应用递增房间快照。
- `map_room_network.gd`：通过可靠地图通道同步房间状态，收到地图后请求场景挂载，场景确认完成后才向房主报告 `loaded`。房主用此状态控制 `MatchNetworkBridge` 的 baseline 闸门；地图缺失时由客户端确认框决定是否下载。房主还需等待全部玩家准备才能开始。

导入器把地图星星实例化为本体 `winning_point.gd`，撤离点实例化为 `wtable.tscn`。测试证明现有 `MatchNetworkBridge.bind_world(map, 0)` 能发现示例地图的四颗星星和一个撤离点。

## 当前未接线的部分

房间 UI 尚未调用这些接口；地图传输及房间状态组件已通过本机双进程测试，但主场景尚未实例化它们或提供选图，地图也还未挂入实际对局场景。地图会话状态已有可复用组件，但尚未通过 ENet 广播或接入 `MatchAuthority` 的拾星事件。地图陷阱暂只在独立编辑器测试角色上有伤害处理，不能声称在 PAS 联机中已经生效。自定义脚本的下载与执行仍需单独设计和授权，不能绕过现有预检。

编辑器项目和本体各有一份格式代码；改动 schema 时必须同步，并用双项目测试验证示例包。示例文件在 `res://maps/packages/demo_map.pasmap`。
