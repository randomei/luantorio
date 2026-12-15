#!/usr/bin/env bash
# Disposable Minetest Game world for deterministic detection and harvesting checks.
set -euo pipefail
fixture=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$fixture/../.." && pwd)
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT
world="$run/world"
mkdir -p "$world/worldmods/forestry_test"
ln -s -- "$repo" "$world/worldmods/luantorio"
ln -s -- "$repo/addons/luantorio_warfare" "$world/worldmods/luantorio_warfare"
cp -- "$fixture/init.lua" "$fixture/comparison.lua" "$world/worldmods/forestry_test/"
cat > "$world/worldmods/forestry_test/mod.conf" <<'EOT'
name = forestry_test
depends = luantorio, default
EOT
cat > "$world/world.mt" <<'EOT'
gameid = minetest
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
EOT
suite=${1:-all}
generator=singlenode
if [[ "$suite" == mapgen ]]; then generator=v7; fi
cat > "$run/server.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = $generator
fixed_map_seed = 90237
dedicated_server_step = 0.05
max_forceloaded_blocks = 256
forestry_suite = $suite
EOT
log=${LUANTI_TEST_LOG:-"$run/log"}
if ! timeout 150s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$run/server.conf" \
    --port "${LUANTI_TEST_PORT:-30564}" --logfile '' --color never >"$log" 2>&1 || ! rg -q 'FORESTRY PASS' "$log"; then
    cat "$log" >&2
    exit 1
fi
rg 'FORESTRY' "$log"
