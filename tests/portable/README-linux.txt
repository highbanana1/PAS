PAS 异地自动测试包 | Linux x86_64

1. 完整解压 ZIP，例如 unzip PAS-Remote-Input-Test-linux-x86_64-20261201-v1.zip。
2. 房主在解压目录里运行 ./Start-Host.sh。默认监听 UDP 24577，等待 3 分钟。
3. 异地电脑运行 ./Start-Bot.sh，输入房主可访问的 IP 或域名。也可以直接传参：
   ./Start-Bot.sh 房主地址 24577
4. 机器人加入并准备后自动开局。测试通过标准为房主 HOST_RESULT 和机器人
   BOT_RESULT 均显示 ok=true，且 moved、jumped、shot 都是 true。
5. 两台电脑各自回传 logs 目录的本次 host-*.log 与 bot-*.log。失败也保留日志。

此包自带 Linux x86_64 Godot 4.7.2，后台运行。机器人在 Godot 进程里生成 A、D、
空格和鼠标左键事件。异地电脑需要能访问房主的 UDP 端口，例如通过已有虚拟局域网
或已转发的公网端口。自定义端口改用 ./Start-Host.sh 24600，机器人也传相同端口。
如解压工具未保留可执行权限，在解压目录运行：
    chmod +x runtime/godot Start-Host.sh Start-Bot.sh Start-Test.sh Relay-Probe/Start-Relay-Probe.sh

Relay-Probe 中另附 NodeTunnel/WebRTC 测试。两端分别运行：
    ./Relay-Probe/Start-Relay-Probe.sh host
    ./Relay-Probe/Start-Relay-Probe.sh join 房间码
两端在隐藏输入中填写同一个 Application ID。该探针只测试独立数据通道，
PAS 的自动对局使用上面的 ENet 入口。
