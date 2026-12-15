#!/usr/bin/env bash
# Run against a temporary Minetest Game world with its own loopback port.
# The shared-owner suite exercises Section 17 through synthetic Energy API ports.
set -euo pipefail

suite=${1:-lv}
case "$suite" in
    lv|shared-owner|fault|transformer|restart|scale) ;;
    *) echo "Usage: bash tests/tier2p6/run.sh [lv|shared-owner|fault|transformer|restart|scale]" >&2; exit 2 ;;
esac

fixture=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$fixture/../.." && pwd)
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT

world="$run/world"
mkdir -p "$world/worldmods/tier2p6_test"
ln -s -- "$repo" "$world/worldmods/luantorio"
case "$suite" in
    lv|shared-owner|fault) cp -- "$fixture/init.lua" "$world/worldmods/tier2p6_test/init.lua" ;;
    *) cp -- "$fixture/gameplay.lua" "$world/worldmods/tier2p6_test/init.lua" ;;
esac
cat > "$world/worldmods/tier2p6_test/mod.conf" <<'EOF'
name = tier2p6_test
depends = luantorio, default
EOF
cat > "$world/world.mt" <<'EOF'
gameid = minetest
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
EOF
cat > "$run/server.conf" <<EOF
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
active_block_mgmt_interval = 0.25
max_forceloaded_blocks = 256
tier2p6_test_suite = $suite
EOF

launch() {
    if ! timeout 45s "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$run/server.conf" \
        --port "${LUANTI_TEST_PORT:-30260}" --logfile '' --color never >"$run/server.log" 2>&1; then
        cat -- "$run/server.log" >&2
        exit 1
    fi
}

launch
if [[ "$suite" == restart ]] && grep -Fq 'TIER2P6 TEST PASS restart saved' "$run/server.log"; then
    sed -n '/TIER2P6 TEST/p' "$run/server.log"
    launch
fi
if ! grep -Fq "TIER2P6 TEST PASS suite $suite" "$run/server.log"; then
    cat -- "$run/server.log" >&2
    exit 1
fi
sed -n '/TIER2P6 TEST/p' "$run/server.log"
