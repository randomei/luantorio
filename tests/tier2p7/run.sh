#!/usr/bin/env bash
# Run the Coal Power Plant fixtures in a disposable local Minetest Game world.
set -euo pipefail

suite=${1:-lifecycle}
case "$suite" in
    lifecycle|generation|automation|restart|scale) ;;
    *) echo "Usage: bash tests/tier2p7/run.sh [lifecycle|generation|automation|restart|scale]" >&2; exit 2 ;;
esac
fixture=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$fixture/../.." && pwd)
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT

world="$run/world"
mkdir -p "$world/worldmods/tier2p7_test"
ln -s -- "$repo" "$world/worldmods/luantorio"
cp -- "$fixture/init.lua" "$world/worldmods/tier2p7_test/init.lua"
cat > "$world/worldmods/tier2p7_test/mod.conf" <<'EOT'
name = tier2p7_test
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
max_forceloaded_blocks = 256
tier2p7_test_suite = $suite
EOT

launch() {
    if ! timeout 100s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$run/server.conf" \
        --port "${LUANTI_TEST_PORT:-30270}" --logfile '' --color never >"$run/log" 2>&1; then
        cat -- "$run/log" >&2
        exit 1
    fi
    sed -n '/TIER2P7 TEST/p' "$run/log"
}
launch
if [[ "$suite" == restart ]] && grep -Fq 'TIER2P7 TEST PASS restart saved' "$run/log"; then launch; fi
if ! grep -Fq "TIER2P7 TEST PASS suite $suite" "$run/log"; then
    cat -- "$run/log" >&2
    exit 1
fi
