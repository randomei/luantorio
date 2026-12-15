#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
world="$tmp/world"
mod="$world/worldmods/quarry_test"
mkdir -p "$mod"
ln -s "$repo" "$world/worldmods/luantorio"
cp "$fixture/init.lua" "$fixture/factory.lua" "$mod/"
printf 'name = quarry_test\ndepends = luantorio, default\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
engine_limit=64
if [[ ${1:-core} = limits ]]; then engine_limit=2; fi
printf 'bind_address = 127.0.0.1\nserver_announce = false\nmg_name = singlenode\nquarry_test_suite = %s\nmax_forceloaded_blocks = %s\nactive_block_mgmt_interval = 0.1\ndedicated_server_step = 0.05\n' "${1:-core}" "$engine_limit" > "$tmp/test.conf"
run() {
    timeout 155 luantiserver --world "$world" --config "$tmp/test.conf" --port "${LUANTI_TEST_PORT:-30797}" --logfile '' --color never > "$tmp/log" 2>&1 || { tail -45 "$tmp/log"; return 1; }
    rg 'QUARRY TEST' "$tmp/log"
}
run
if [[ ${1:-core} = restart ]]; then run; fi
