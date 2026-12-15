#!/usr/bin/env bash
# Run the transportation fixtures in a disposable local Minetest Game world.
set -euo pipefail

suite=${1:-timing}
case "$suite" in
    timing|isolation|machines|restart|legacy-save|legacy-restore|scale) ;;
    *) echo "Usage: bash tests/tier2p9/run.sh [timing|isolation|machines|restart|legacy-save|legacy-restore|scale]" >&2; exit 2 ;;
esac
fixture=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$fixture/../.." && pwd)
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT

world=${LUANTI_TEST_WORLD:-"$run/world"}
mkdir -p "$world/worldmods/tier2p9_test"
[[ -e "$world/worldmods/luantorio" ]] || ln -s -- "$repo" "$world/worldmods/luantorio"
[[ -e "$world/worldmods/luantorio_warfare" ]] || ln -s -- "$repo/addons/luantorio_warfare" "$world/worldmods/luantorio_warfare"
cp -- "$fixture/init.lua" "$world/worldmods/tier2p9_test/init.lua"
cat > "$world/worldmods/tier2p9_test/mod.conf" <<'EOT'
name = tier2p9_test
depends = luantorio, default, luantorio_warfare
EOT
cat > "$world/world.mt" <<'EOT'
gameid = minetest
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
EOT
cat > "$run/server.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
active_block_mgmt_interval = 0.25
dedicated_server_step = 0.05
max_forceloaded_blocks = 256
tier2p9_test_suite = $suite
tier2p9_scale_tier = ${LUANTI_TEST_TIER:-1}
EOT

log_path=${LUANTI_TEST_LOG:-"$run/log"}
launch() {
    if ! timeout 115s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$run/server.conf" \
        --port "${LUANTI_TEST_PORT:-30290}" --logfile '' --color never >"$log_path" 2>&1; then
        cat -- "$log_path" >&2
        exit 1
    fi
    sed -n '/TIER2P9 TEST/p' "$log_path"
}
launch
if [[ "$suite" == restart ]] && grep -Fq 'TIER2P9 TEST PASS restart saved' "$log_path"; then launch; fi
if ! grep -Fq "TIER2P9 TEST PASS suite $suite" "$log_path"; then
    cat -- "$log_path" >&2
    exit 1
fi
