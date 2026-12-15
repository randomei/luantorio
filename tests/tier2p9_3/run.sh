#!/usr/bin/env bash
# Run a Task 09.3 fixture in a disposable Minetest Game world.
set -euo pipefail

suite=${1:-core}
case "$suite" in
    core|live|restart) ;;
    *) echo "Usage: bash tests/tier2p9_3/run.sh [core|live|restart]" >&2; exit 2 ;;
esac
fixture=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$fixture/../.." && pwd)
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT

world="$run/world"
mkdir -p "$world/worldmods/sawmill_test" "$world/worldmods/saw_woods"
ln -s -- "$repo" "$world/worldmods/luantorio"
ln -s -- "$repo/addons/luantorio_warfare" "$world/worldmods/luantorio_warfare"
cp -- "$fixture/init.lua" "$world/worldmods/sawmill_test/init.lua"
cp -- "$fixture/addon.lua" "$world/worldmods/saw_woods/init.lua"
cat > "$world/worldmods/saw_woods/mod.conf" <<'EOT'
name = saw_woods
depends = luantorio, default
EOT
cat > "$world/worldmods/sawmill_test/mod.conf" <<'EOT'
name = sawmill_test
depends = luantorio, default, luantorio_warfare, saw_woods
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
sawmill_test_suite = $suite
EOT

log_path=${LUANTI_TEST_LOG:-"$run/log"}
launch() {
    if ! timeout 100s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$run/server.conf" \
        --port "${LUANTI_TEST_PORT:-30587}" --logfile '' --color never >>"$log_path" 2>&1; then
        cat -- "$log_path" >&2
        exit 1
    fi
}
launch
if [[ "$suite" == restart ]]; then launch; fi
if ! grep -Fq "SAWMILL TEST PASS suite $suite" "$log_path"; then
    cat -- "$log_path" >&2
    exit 1
fi
sed -n -e '/SAWMILL TEST/p' -e '/index: /p' "$log_path"
if [[ -n ${LUANTI_TEST_DEFINITION:-} && "$suite" == core ]]; then
    cp -- "$world/definition.json" "$LUANTI_TEST_DEFINITION"
fi

if [[ -n ${LUANTI_TEST_AUDIT:-} && "$suite" == core ]]; then
    cp -- "$world/audit.json" "$LUANTI_TEST_AUDIT"
fi
