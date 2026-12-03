#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mode=${1:-}
code=${2:-}
if [[ -z $mode ]]; then read -r -p 'Mode (host or join): ' mode; fi
[[ $mode == host || $mode == join ]] || { echo 'Use host or join.' >&2; exit 2; }
args=("$mode")
if [[ $mode == join ]]; then
    if [[ -z $code ]]; then read -r -p 'Five-character room code: ' code; fi
    [[ $code =~ ^[A-Za-z0-9]{5}$ ]] || { echo 'Invalid room code.' >&2; exit 2; }
    args+=("${code^^}")
fi
if [[ -z ${NODETUNNEL_APP_TOKEN:-} ]]; then
    read -r -s -p 'NodeTunnel application ID: ' NODETUNNEL_APP_TOKEN
    printf '\n'
fi
[[ $NODETUNNEL_APP_TOKEN =~ ^[A-Za-z0-9]{15}$ ]] || { echo 'Invalid application ID.' >&2; exit 2; }
export NODETUNNEL_APP_TOKEN
export WEBRTC_STUN_URI="${WEBRTC_STUN_URI:-stun:stun.cloudflare.com:3478}"
mkdir -p -- "$here/../logs"
log=$(mktemp -- "$here/../logs/relay-$mode-$(date +%Y%m%d-%H%M%S)-XXXXXX.log")
"$here/../runtime/godot" --headless --path "$here/project" --script res://webrtc_direct_probe.gd \
    -- "${args[@]}" 2>&1 | tee -- "$log"
