#!/usr/bin/env bash
set -euo pipefail

zip_path=${1:?Linux ZIP path}
logs=$(realpath -- "${2:?existing log directory}")
fresh=$(mktemp -d "${RUNNER_TEMP:-/tmp}/PAS fresh unzip.XXXXXX")
unzip -q "$zip_path" -d "$fresh"
bundle="$fresh/PAS-Remote-Input-Test-linux-x86_64-20261201-v1"
port=$(python3 -c 'import socket; s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
timeout 45 "$bundle/Start-Host.sh" "$port" 20 > "$logs/host.log" 2>&1 &
host=$!
bot=
trap 'kill "$host" ${bot:+"$bot"} 2>/dev/null || true' EXIT
for _ in {1..100}; do
    if grep -q '^HOST_READY port=' "$logs/host.log"; then break; fi
    if ! kill -0 "$host" 2>/dev/null; then break; fi
    sleep 0.1
done
if ! grep -q '^HOST_READY port=' "$logs/host.log"; then cat "$logs/host.log"; exit 1; fi
timeout 40 "$bundle/Start-Bot.sh" 127.0.0.1 "$port" > "$logs/bot.log" 2>&1 &
bot=$!
host_status=0
bot_status=0
wait "$host" || host_status=$?
wait "$bot" || bot_status=$?
cat "$logs/host.log" "$logs/bot.log"
(( host_status == 0 && bot_status == 0 ))
grep -q '^HOST_RESULT=.*"ok":true' "$logs/host.log"
grep -q '^BOT_RESULT=.*"ok":true' "$logs/bot.log"

cat > "$fresh/relay-native-check.gd" <<'GD'
extends SceneTree

func _initialize() -> void:
	var native_peer: Object = ClassDB.instantiate("NodeTunnelPeer")
	var peer := WebRTCPeerConnection.new()
	var initialized := peer.initialize() == OK
	var ok := native_peer is MultiplayerPeer and initialized \
		and peer.create_data_channel("pas-test") != null
	print("LINUX_RELAY_NATIVE=", "PASS" if ok else "FAIL")
	peer.close()
	quit(0 if ok else 1)
GD
timeout 10 "$bundle/runtime/godot" --headless --path "$bundle/Relay-Probe/project" \
    --script "$fresh/relay-native-check.gd" 2>&1 | tee "$logs/relay-native.log"
grep -q '^LINUX_RELAY_NATIVE=PASS' "$logs/relay-native.log"
