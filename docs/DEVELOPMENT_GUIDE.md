# PAS 开发与学习指南

更新：2026-11-12。对应 `feature/map-editor-prototype`；该分支包含 Ticket 08 的既有网络基础，以及后续地图导入和独立编辑器接线。

## 1. 项目现在能做什么

PAS 是 Godot 4.7 的 2D 像素风动作游戏。默认启动 `scene/main.tscn`，这是可玩的单机场景；`scene/pvp_main.tscn` 是单独的局域网 PvP 入口，目前需要在编辑器中单独运行。默认场景由 `project.godot` 的 `run/main_scene` 决定。

| 功能 | 当前实现 | 进度与证据 |
| --- | --- | --- |
| 移动、跳跃、冲刺 | `Player` 把状态交给 `CharacterMotor`；本地输入与权威命令有明确入口 | 已实现；角色与联机移动测试通过 |
| 武器 | 1/2 或滚轮切枪/剑；霰弹枪一次 5 颗、约 15° 散射；剑分蓄势、挥砍、收剑 | 已实现；枪、剑、弹丸与联机命中测试通过 |
| 格挡 | 蓝条持续消耗、缓慢恢复；挡住一次攻击扣 20；耗尽后须回满才能再次格挡 | 已实现；独立规则资源及回归测试通过 |
| 生命与死亡 | 默认 5 格、上限 8 格；单次伤害超出当前格的部分吞掉；死亡后世界继续运行，约 5 秒复活 | 已实现；复活、受击表现及分格生命测试通过 |
| 物品 | 通用 3 槽物品栏、自动/手动拾取、回血物品和一次性额外空中跳跃物品；死亡掉落 | 已实现；物品、物理和输入测试通过 |
| 星星撤离 | 拾星、交给桌子、读秒撤离、成功观战；星星数量按开局人数约四分之一 | 权威规则和联机测试已实现；尚需完整游戏 UI 人工联调 |
| 联机 | 房主权威 ENet、最多 16 席、客户端预测与远端插值、中途加入、30 秒重连保留、快照分片 | 核心回归通过；修正测试结束时序后，16 席本机测试连续通过 4 次；尚无公网匹配、主机迁移或长时间稳定性保证 |
| 房间与地图工具 | PvP 场景可选导入地图；独立 Godot 地图编辑器保存 `.tscn` 草稿、导出 `.pasmap`，支持逐房间测试和 PAS 角色预览 | 导入确认、16 席地图校验、门路由与事件同步已有自动测试；人工界面和跨机器地图下载仍需验收 |

2026-10-29 的首次全套运行是 56/57 通过；16 席测试随后又失败一次。失败时房主与前 14 个客户端已达到最终 tick，而第 15 个客户端仍落后 132 或 213 tick。排查发现测试房主写出最终结果后立即断开，使最后一个客户端没有时间收到完整的末尾快照。修正辅助进程后，房主保留连接，客户端最多等待 4 秒追到记录的最终 tick 的 120 tick 内；连续 4 次本机 16 席 ENet 测试通过，16 个席位和角色仍保持完整，第 17 个连接被拒绝且没有身份。Godot 4.7.2 headless 编辑器解析通过。自动化通过不等于双机局域网、视觉效果或 10 分钟持续运行已经验收。旧的 `.scratch` 工单勾选状态及 `docs/gameplay-components.md` 的部分历史描述没有随每次实现同步更新；判断当前进度应同时看代码与本次测试。

2026-11-12 的当前功能分支完整回归为 PAS 81/81、独立地图编辑器 7/7。三项测试曾依赖旧的随机出生前提或本机草稿，另有移动平台测试在不同时间读取两端位置；修正测试输入与取样时序后得到一次全绿。此结果仍是本机 headless 自动测试，不涵盖实际窗口操作或异地对局。

## 2. 从编辑器哪里开始

1. 用 Godot 4.7 打开仓库根目录的 `project.godot`。运行项目会打开 `scene/main.tscn`；想检查联机原型，在编辑器中打开并运行 `scene/pvp_main.tscn`，可以双开进程分别建房和加入。
2. `scene/maincharac.tscn` 是玩家装配场景。选择根节点可调初始生命格、复活时长、接触受击无敌时间；选择 `WeaponController` 可在 Inspector 中找到 `scene/resources/default_melee_guard_rules.tres`，调整剑和格挡规则。
3. `scene/gun.tscn` 的 Gun Inspector 控制弹丸数、角度、每颗伤害、速度差与射击间隔。`scene/enemy.tscn` 的 Enemy Inspector 控制接触伤害和回血物品掉落概率。
4. `asset/pic/` 是主要像素素材，`asset/shaders/` 与 `shaders/` 保存显示用 Shader。`scene/*.tscn` 保存节点、贴图、碰撞和 Inspector 参数；脚本只实现行为。

## 3. 代码地图

```mermaid
flowchart LR
    Input[本地输入] --> Player[Player / 本地输入模块]
    Input --> Offline[OfflineAuthorityAdapter]
    Main[Main 场景] --> Offline
    Offline --> Authority[MatchAuthority]
    Offline --> Player
    Player --> Motor[CharacterMotor]
    Player --> Weapons[WeaponController / Gun / Sword]
    Player --> Inventory[Inventory / 物品数据]
    Weapons --> Receiver[CombatReceiver / Health]
    NetUI[PvPMain 简易房间入口] --> Session[NetworkSession]
    Session --> Bridge[MatchNetworkBridge]
    Bridge --> Authority
    Authority --> Rules[战斗 / 物品 / 撤离 / 比赛规则]
    Bridge --> Replica[SnapshotReplica / ClientMotionView]
    Replica --> Player
```

| 目录或文件 | 读代码时要找什么 |
| --- | --- |
| `scene/script/main.gd`、`maincharac.gd` | 单机入口、玩家组件装配、输入适配、受伤与复活的场景衔接。 |
| `scene/script/components/` | 一个角色各自持有的移动、生命、格挡、背包、携带、复活与表现状态。先看公开 `configure`、`tick`、`reset_state`。 |
| `scene/script/combat/`、`gun.gd`、`sword.gd`、`weapon_controller.gd` | 攻击数据、受击结算、武器切换、弹丸/剑的表现和命中。 |
| `scene/script/items/`、`winning_point.gd`、`wtable.gd` | 物品数据与地面拾取；星星和撤离桌子的场景适配。 |
| `scene/script/network/network_session.gd` | ENet 建房/加入、席位、稳定玩家身份、重连、RPC 收发；不决定伤害。 |
| `scene/script/network/match_network_bridge.gd` | 把有效会话命令交给权威规则，并把快照、baseline、事件送到客户端表现。 |
| `scene/script/network/match_authority.gd` | 房主固定步进的玩家规则入口；调用其他 `*_authority.gd` 处理具体领域。 |
| `scene/script/network/snapshot_replica.gd`、`client_motion_view.gd` | 客户端接收权威状态后的去重、预测纠正和远端插值。 |
| `scene/script/network/remote_sample_policy.gd` | 远端显示样本的断点判定与插值计算；传送、死亡切换、revision 回退会重新起轨迹，样本区间外保持端点。 |
| `scene/script/network/replica_life_tracker.gd` | 客户端角色副本的生命代际状态机：拒绝旧代际、识别一次死亡或复活；不执行权威伤害和掉落。 |
| `scene/script/network/inventory_replica.gd` | 把权威物品记录排序、去重并转换为本地背包数据；拾取、使用和掉落仍由各自规则决定。 |
| `scene/script/pvp_main.gd` | 当前局域网建房、加入、开始、角色生成和状态 UI 的场景编排。 |
| `scene/script/ui/pvp_lobby.gd` | 房间输入、按钮和提示的控件树；通过信号请求建房、加入、重连和开始比赛，不直接创建网络会话。 |
| `scene/script/ui/spectator_controller.gd` | 本地观战镜头：检测撤离状态、按玩家 ID 选择目标、Tab 切换及关闭房间时清理目标。它只读权威快照或副本，不参与比赛裁决。 |
| `tests/test_*.gd`、`tests/fixtures/` | SceneTree 行为测试与真实 ENet 多进程测试。Fixture 是被测试脚本启动的辅助进程。 |

`addons/pas_map_runtime/` 是 PAS 自己的地图运行层，包含包校验、安装确认、房间、门路由、机关和联机小怪；其他插件应按各自目录区分。阅读角色和战斗逻辑从 `scene/script/` 开始。

### 当前模块分类与调用方向

| 分类 | 位置 | 谁拥有状态 | 谁可以调用 |
| --- | --- | --- | --- |
| 场景编排 | `main.gd`、`pvp_main.gd` | 场景节点及角色实例 | 输入、UI 与网络模块的公开接口 |
| 角色规则 | `components/`、`combat/`、`weapons/`、`items/` | 各角色或物品实例 | 场景编排、武器和权威规则 |
| 联机裁决与传输 | `network/` | 房主权威状态、会话身份和客户端副本各自分离 | 场景编排只提交意图、读取快照 |
| 本地表现 | `ui/`、`effects/`、显示用 Shader | 面板状态、镜头目标和短暂特效 | 只读取角色或比赛状态，不决定伤害、撤离与身份 |
| 验证 | `tests/`、`tests/fixtures/` | 临时测试场景与多进程结果 | 通过公开接口观察规则和网络行为 |

联机场景的观战镜头和房间面板已从 `pvp_main.gd` 拆出。新增 UI 模块的接口分别是 `update_view/cycle_target/reset_view` 和房间操作信号及 `set_status/set_connecting`；场景仍负责角色生成、会话与比赛开始。后续拆分时应优先移动拥有完整状态和规则的代码，再更新调用方，避免只增加一层转发函数。

角色脚本的副本生命代际判定已移入 `replica_life_tracker.gd`，权威背包记录应用已移入 `inventory_replica.gd`；`Player` 仍负责实际动画、节点状态和兼容入口。`client_motion_view.gd` 中远端样本的断点判断与区间采样已移入 `remote_sample_policy.gd`，缓冲、显示时钟和诊断计数仍由客户端表现层持有。下一批适合处理的集中点：本地预测状态与远端样本缓冲、`match_network_bridge.gd` 的快照发送与战斗事件路由。每批先固定现有测试和场景节点路径，再移动同一职责的状态与实现；保持房主裁决、客户端表现和本地输入各自独立。16 人本机收敛测试已修正结束时序；网络桥接层拆分前仍应补充长时间与真实局域网验证。

本次基线整理时，重复 baseline 的拒绝原因曾受快照到达时序影响；副本现单独记录最近一次 baseline 的 tick。相应晚加入测试修正后连续通过三次。PvP 状态、比赛生命周期、撤离和导入地图测试仍应随改动继续运行。

## 4. 一次操作怎样穿过代码

### 单机开枪

本机输入模块读取鼠标 → `WeaponController` 确认当前装备 → `Gun` 检查射击间隔并生成 5 颗弹丸 → `Bullet` 沿方向运动、轻微下坠并在碰撞后销毁 → 命中对象的 `CombatReceiver` 结算格挡/伤害 → `HealthComponent` 改变当前生命格 → 独立受击表现收到事件后显示动画。枪口火光和像素 Shader 只改变画面，不改变伤害。

### 联机操作

客户端只提交操作意图和序号 → `NetworkSession` 根据 RPC 实际发送者确定玩家身份、验证比赛/生命代际和序号 → `MatchNetworkBridge` 交给房主 `MatchAuthority` → 房主固定步进模拟移动、攻击、物品和撤离 → 高频移动状态分片发送，可靠通道发送战斗和重要事件 → 客户端在完整批次到齐后更新 `SnapshotReplica`，本地预测受纠正，远端角色经 `ClientMotionView` 插值。客户端传来的“命中结果”或“最终伤害”不作为裁决依据。

### 死亡与复活

生命耗尽后，`RespawnComponent` 记录死亡与倒计时。房主的比赛时间、其他玩家和弹丸继续前进；背包物品与星星按各自规则掉落一次。复活时玩家恢复默认 5 格生命、格挡与可用状态，已有的额外跳跃机会被清除。UI 通过 `bind_actor` 只跟随本地角色。

## 5. 规则与进度边界

- PvP 规则：最多 16 席；开局星星配额 `ceil(开局人数 / 4)`；地图定义撤离点；交付者在点内停留 30 秒成功撤离，其他人继续；10 分钟、星星耗尽或无人参赛结束本局。中途加入不增加配额。房主离开结束房间。
- 断线角色保留约 30 秒并留在场内；成功重连恢复当前权威状态。快照按稳定 ID、tick、revision 和代际处理，避免旧包重放。
- Ticket 08 的 16 席本机自动测试在修正关闭时序后连续通过 4 次；仍需 10 分钟 soak、真实网络抓包、双机局域网与 UI 手工验收。当前只提供输入 IP 的简易房间入口，不提供房间列表、公网发现、NAT 穿透或自动选主。
- 单机入口仍使用原场景；PvP 可选导入 `.pasmap`。独立项目 `D:\develop\godot\pas-map-editor` 编辑 `.tscn` 草稿并导出地图包；房主选图，客户端确认下载和安装后按地图 ID 与 SHA-256 加载同一版本。门目标在开局和拾星时可重抽；房主裁决出生、陷阱、敌人和撤离。当前地图小怪的联机物品掉落仍关闭，人工界面验收与大量敌人的带宽测试尚未完成。

## 6. 怎样验证改动

先运行与改动最接近的 `tests/test_*.gd`。测试脚本通常继承 `SceneTree`，用 `PASS:`/`FAIL:` 描述可观察行为，最后输出 `RESULT: N failures`。真实 ENet 测试会启动房主、客户端与 fixture 子进程，需顺序运行以避免端口冲突。

在 Windows PowerShell 中可把以下路径替换为自己的 Godot 安装位置：

```powershell
$godot = 'D:\games\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
$project = 'D:\develop\godot\new-game-project'
& $godot --headless --path $project --script res://tests/test_network_scale_enet.gd
& $godot --headless --path $project --editor --quit
```

通过条件是进程退出码为 0、测试输出 `RESULT: 0 failures`、无脚本解析错误。修改联机包格式后至少跑会话、baseline、重连、战斗、撤离和 16 席测试；修改角色/武器/物品后跑相关单机回归。`git diff --check` 检查补丁格式；最后在编辑器运行场景检查节点路径、Inspector 与 UI。

## 7. 注释阅读方式

项目脚本中的教学注释解释 **为什么存在这个模块、函数输入输出、状态归属、时序和不能破坏的约束**。Godot 的 `_ready`、`_process`、`_physics_process` 与 `_unhandled_input` 分别处理装配、逐帧画面、固定物理步进和未消费输入；看到这些生命周期方法时，先核对它们是否只在本地或权威端执行。测试脚本记录预期行为，能和源码中的注释互相对照。第三方 `addons/` 代码保持原样，可按插件自身文档阅读。
