#!/usr/bin/env bash
# Run a Task 09.2 fixture in a disposable Minetest Game world.
set -euo pipefail

suite=${1:-core}
case "$suite" in
    core|live|restart) ;;
    *) echo "Usage: bash tests/tier2p9_2/run.sh [core|live|restart]" >&2; exit 2 ;;
esac
fixture=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$fixture/../.." && pwd)
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT

world="$run/world"
mkdir -p "$world/worldmods/sieve_test"
ln -s -- "$repo" "$world/worldmods/luantorio"
ln -s -- "$repo/addons/luantorio_warfare" "$world/worldmods/luantorio_warfare"
cp -- "$fixture/init.lua" "$world/worldmods/sieve_test/init.lua"
cat > "$world/worldmods/sieve_test/mod.conf" <<'EOT'
name = sieve_test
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
sieve_test_suite = $suite
EOT

log_path=${LUANTI_TEST_LOG:-"$run/log"}
launch() {
    if ! timeout 100s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$run/server.conf" \
        --port "${LUANTI_TEST_PORT:-30592}" --logfile '' --color never >>"$log_path" 2>&1; then
        cat -- "$log_path" >&2
        exit 1
    fi
}
launch
if [[ "$suite" == restart ]]; then launch; fi
if ! grep -Fq "SIEVE TEST PASS suite $suite" "$log_path"; then
    cat -- "$log_path" >&2
    exit 1
fi
sed -n '/SIEVE TEST/p' "$log_path"
if [[ -n ${LUANTI_TEST_DEFINITION:-} && "$suite" == core ]]; then
    cp -- "$world/definition.json" "$LUANTI_TEST_DEFINITION"
fi
