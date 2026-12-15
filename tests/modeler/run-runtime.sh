#!/usr/bin/env bash
# A loopback server exports actual registered definitions or tests a disposable save.
set -euo pipefail

mode=${1:-export}
world=${2:?provide a disposable world directory}
case "$mode" in export|fixture|save|restore) ;; *) echo "Invalid fixture mode" >&2; exit 2 ;; esac
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
mod="$world/worldmods/modeler_runtime"
mkdir -p "$mod"
if [[ ! -e "$world/worldmods/luantorio" ]]; then ln -s "$repo" "$world/worldmods/luantorio"; fi
cp -- "$repo/tests/modeler/runtime.lua" "$mod/init.lua"
cat > "$mod/mod.conf" <<'EOT'
name = modeler_runtime
depends = luantorio, default
EOT
if [[ ! -e "$world/world.mt" ]]; then
    cat > "$world/world.mt" <<'EOT'
gameid = minetest
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
EOT
fi
if [[ "$mode" == fixture ]]; then
    assets=${3:?provide the installed service module fixture assets}
    cp -R -- "$assets/models" "$assets/textures" "$assets/service_module_geometry.lua" "$mod"
fi
cat > "$world/modeler-test.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
active_block_mgmt_interval = 0.25
modeler_fixture_mode = $mode
modeler_fixture_structure = ${MODELER_FIXTURE_STRUCTURE:-coal_power_plant}
EOT
if ! timeout 35s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$world/modeler-test.conf" \
    --port "${LUANTI_TEST_PORT:-30275}" --color never --logfile '' > "$world/modeler-test.log" 2>&1 ||
    ! grep -F "MODELER TEST PASS $mode" "$world/modeler-test.log"; then
    cat "$world/modeler-test.log" >&2
    exit 1
fi
