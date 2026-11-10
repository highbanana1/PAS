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
- `map_session_network.gd`：导入地图开局时由房主随机门路线，权威拾星成功后更新事件结构并广播修订快照；客户端只应用新快照。门请求先用房主的玩家身份、存活状态、当前房间和实际位置校验，再由房主移动角色；角色位置仍由原有运动快照同步。

导入器把地图星星实例化为本体 `winning_point.gd`，撤离点实例化为 `wtable.tscn`。测试证明现有 `MatchNetworkBridge.bind_world(map, 0)` 能发现示例地图的四颗星星和一个撤离点。

## 当前未接线的部分

PvP 大厅右侧已有地图选择与准备面板：房主建房前可选已导入地图；原始地图仍是默认项。房主公告地图 ID 和 SHA-256，客户端若缺图会看到下载前确认框；地图挂载并报告当前修订号后，房主才可给该客户端发送 baseline。选用导入地图时，全部在线玩家准备后房主才能开始。主场景的本机双进程测试已覆盖示例地图挂载、两名角色、baseline 与开始比赛。

已通过本机双进程测试：房主权威拾星触发的桥结构变化传到客户端，双方地图事件修订号一致；客户端从 `room_01` 请求门，房主按当前角色位置验收后传送到 `room_02`，两端收到相同目标房间。尚未完成：建房后更换地图、16 人实际地图对局与人工走查、陷阱与移动平台的完整联机裁决。自定义脚本的下载与执行仍需单独设计和授权，不能绕过现有预检。

编辑器项目和本体各有一份格式代码；改动 schema 时必须同步，并用双项目测试验证示例包。示例文件在 `res://maps/packages/demo_map.pasmap`。
