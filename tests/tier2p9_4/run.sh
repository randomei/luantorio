#!/usr/bin/env bash
# Run the thermal-visual checks in a disposable Minetest Game world.
set -euo pipefail

suite=${1:-lifecycle}
case "$suite" in
    baseline|lifecycle|logistics|heavy|restart) ;;
    *) echo "Usage: bash tests/tier2p9_4/run.sh [baseline|lifecycle|logistics|heavy|restart]" >&2; exit 2 ;;
esac
fixture=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$fixture/../.." && pwd)
if [[ "$suite" == baseline ]]; then
    repo=${LUANTI_TEST_BASELINE:?Supply a pre-change Luantorio directory for the baseline}
fi
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT

world="$run/world"
mkdir -p "$world/worldmods/thermal_test"
ln -s -- "$repo" "$world/worldmods/luantorio"
cp -- "$fixture/init.lua" "$world/worldmods/thermal_test/init.lua"
cat > "$world/worldmods/thermal_test/mod.conf" <<'EOT'
name = thermal_test
depends = luantorio, default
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
thermal_test_suite = $suite
EOT

log_path=${LUANTI_TEST_LOG:-"$run/log"}
launch() {
    if ! timeout 100s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$run/server.conf" \
        --port "${LUANTI_TEST_PORT:-30572}" --logfile '' --color never >>"$log_path" 2>&1; then
        cat -- "$log_path" >&2
        exit 1
    fi
}
launch
if [[ "$suite" == restart ]]; then launch; fi
if ! grep -Fq "THERMAL TEST PASS suite $suite" "$log_path"; then
    cat -- "$log_path" >&2
    exit 1
fi
sed -n '/THERMAL TEST/p' "$log_path"
if [[ -n ${LUANTI_TEST_STATE:-} && ( "$suite" == baseline || "$suite" == lifecycle ) ]]; then
    cp -- "$world/invariants.json" "$LUANTI_TEST_STATE"
fi
if [[ -n ${LUANTI_TEST_DEFINITION:-} && "$suite" == lifecycle ]]; then
    cp -- "$world/definition.json" "$LUANTI_TEST_DEFINITION"
fi
