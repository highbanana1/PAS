#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
role=${1:-}
shift || true
case "$role" in
    host)
        port=${1:-24577}
        wait_seconds=${2:-180}
        [[ $wait_seconds =~ ^[0-9]{1,4}$ ]] && (( 10#$wait_seconds >= 5 && 10#$wait_seconds <= 1800 )) ||
            { echo "Wait time must be 5 to 1800 seconds." >&2; exit 2; }
        script=res://tests/pas_remote_host.gd
        arguments=("--wait-seconds=$wait_seconds")
        ;;
    bot)
        address=${1:-}
        port=${2:-24577}
        if [[ -z $address ]]; then read -r -p 'Host IP address or network name: ' address; fi
        [[ $address =~ ^[A-Za-z0-9.:-]{1,253}$ ]] ||
            { echo "Enter a host name or IP address without a port." >&2; exit 2; }
        script=res://tests/pas_bot.gd
        arguments=("--address=$address" --scripted)
        ;;
    *) echo "Usage: Start-Test.sh host [port] [wait] | bot [address] [port]" >&2; exit 2 ;;
esac
[[ $port =~ ^[0-9]{1,5}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 )) ||
    { echo "Port must be 1 to 65535." >&2; exit 2; }
[[ -x $root/runtime/godot && -f $root/project/project.godot ]] ||
    { echo "Extract the complete Linux ZIP and preserve executable permissions." >&2; exit 2; }
mkdir -p -- "$root/logs"
log=$(mktemp -- "$root/logs/$role-$(date +%Y%m%d-%H%M%S)-XXXXXX.log")
printf 'PAS %s log: %s\n' "$role" "$log"
"$root/runtime/godot" --headless --path "$root/project" --script "$script" -- \
    "--port=$port" "${arguments[@]}" 2>&1 | tee -- "$log"
