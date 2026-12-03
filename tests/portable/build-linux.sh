#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
source_dir="$root/tests/portable"
dist=$(realpath -- "${1:?output directory}")
deps=$(realpath -- "${2:?dependency directory}")
name=PAS-Remote-Input-Test-linux-x86_64-20261201-v1
bundle="$dist/$name"
project="$bundle/project"
probe="$bundle/Relay-Probe"
mkdir -- "$bundle"
mkdir -p -- "$project" "$probe/project/addons/nodetunnel/bin" \
    "$probe/project/addons/webrtc_native/lib" "$probe/project/.godot" "$bundle/runtime"

cd "$root"
git ls-files -z -- asset config maps scene shaders addons/pas_map_runtime project.godot \
    icon.svg icon.svg.import tests/pas_bot.gd tests/pas_player_inputs.gd tests/pas_remote_host.gd |
    xargs -0 -r cp --parents --target-directory="$project" --
awk '
    /^\[/ { skip = ($0 ~ /^\[(autoload|editor_plugins)\]/) }
    !skip { sub(/^config\/name="PAS"\r?$/, "config/name=\"PAS Remote Input Test\""); print }
' "$project/project.godot" > "$project/project.godot.tmp"
mv -- "$project/project.godot.tmp" "$project/project.godot"
install -m 755 "$deps/godot" "$bundle/runtime/godot"
install -m 644 "$deps/GODOT_LICENSE.txt" "$bundle/runtime/GODOT_LICENSE.txt"
install -m 644 "$deps/GODOT_COPYRIGHT.txt" "$bundle/runtime/GODOT_COPYRIGHT.txt"
install -m 755 "$source_dir/Start-Test.sh" "$bundle/Start-Test.sh"
install -m 755 "$source_dir/Start-Relay-Probe.sh" "$probe/Start-Relay-Probe.sh"
install -m 644 "$source_dir/README-linux.txt" "$bundle/README.txt"
for role in Host Bot; do
    printf '#!/usr/bin/env bash\nexec bash "$(dirname -- "$0")/Start-Test.sh" %s "$@"\n' "${role,,}" > "$bundle/Start-$role.sh"
    chmod +x -- "$bundle/Start-$role.sh"
done

# Reuse the exact probe scripts and manifests shipped with the matching Windows ZIP.
unzip -q -j "$deps/windows-test.zip" '*/Relay-Probe/project/project.godot' \
    '*/Relay-Probe/project/webrtc_direct_probe.gd' '*/Relay-Probe/project/webrtc_signal_node.gd' -d "$probe/project"
unzip -q -j "$deps/windows-test.zip" '*/Relay-Probe/project/addons/nodetunnel/NodeTunnel.gdextension' \
    '*/Relay-Probe/project/addons/nodetunnel/LICENSE' -d "$probe/project/addons/nodetunnel"
unzip -q -j "$deps/windows-test.zip" '*/Relay-Probe/project/addons/webrtc_native/webrtc_native.gdextension' \
    '*/Relay-Probe/project/addons/webrtc_native/LICENSE*' -d "$probe/project/addons/webrtc_native"
unzip -q -j "$deps/nodetunnel.zip" '*/libnodetunnel.so' -d "$probe/project/addons/nodetunnel/bin"
unzip -q -j "$deps/webrtc.zip" '*/libwebrtc_native.linux.template_debug.x86_64.so' \
    '*/libwebrtc_native.linux.template_release.x86_64.so' \
    -d "$probe/project/addons/webrtc_native/lib"
printf '%s\n' res://addons/nodetunnel/NodeTunnel.gdextension \
    res://addons/webrtc_native/webrtc_native.gdextension > "$probe/project/.godot/extension_list.cfg"

timeout 180 "$bundle/runtime/godot" --headless --path "$project" --editor --import
test -f "$project/.godot/global_script_class_cache.cfg"
find "$project/.godot" -mindepth 1 -maxdepth 1 ! -name imported \
    ! -name uid_cache.bin ! -name global_script_class_cache.cfg -exec rm -r -- {} +
cd "$dist"
zip -q -r "$name.zip" "$name"
