PAS 异地自动测试包 | Windows x64

1. 两台电脑都完整解压 ZIP。这个测试包自带 Godot，无需安装。
2. 房主电脑双击 Start-Host.cmd。默认监听 UDP 24577，等待机器人 3 分钟。
3. 异地电脑双击 Start-Bot.cmd，输入能从异地访问的房主 IP 或域名，回车。
   可使用已有的虚拟局域网地址，或已经转发 UDP 24577 的公网地址。
   默认端口不同的话，两端通过 PowerShell 启动 Start-Test.ps1 并传入相同的 -Port。
4. 地图加载完成后自动开始。机器人在独立进程里生成 A、D、空格与鼠标左键事件。
   房主把角色放到固定测试起点，随后只负责正常模拟和检查结果。
5. 等两边都结束，把各自 logs 目录中本次 host-*.log 和 bot-*.log 带回。
   确认 HOST_RESULT 和 BOT_RESULT 均为 ok=true，且 moved、jumped、shot 都为 true。
   失败时同时保留对应的 *-errors.log。

换端口的示例（在解压目录执行）：
    powershell -NoProfile -ExecutionPolicy Bypass -File .\Start-Test.ps1 -Role host -Port 24600
    powershell -NoProfile -ExecutionPolicy Bypass -File .\Start-Test.ps1 -Role bot -Port 24600 -Address 房主地址

机器人在 Godot 进程内模拟键鼠事件，不操控 Windows 桌面或实体鼠标。
本轮验收覆盖 ENet 加入、地图准备、移动、跳跃和射击。
若包内有 Relay-Probe 文件夹，可独立测试 NodeTunnel 房间码和 WebRTC 数据通道。
该探针不承载 PAS 的对局流量；应用 ID 由两端在探针的隐藏输入中各自填写。
