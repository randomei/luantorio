#!/usr/bin/env bash
set -eu
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
world="$tmp/world"
mkdir -p "$world/worldmods/metallurgy_test"
ln -s "$repo" "$world/worldmods/luantorio"
cp "$fixture/init.lua" "$world/worldmods/metallurgy_test/"
cp "$fixture/audit.lua" "$fixture/network.lua" "$world/worldmods/metallurgy_test/"
printf 'name = metallurgy_test\ndepends = luantorio, default\n' > "$world/worldmods/metallurgy_test/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
printf 'bind_address = 127.0.0.1\nserver_announce = false\nmg_name = v7\nfixed_map_seed = %s\nmetallurgy_test_suite = %s\nmax_forceloaded_blocks = 256\nactive_block_mgmt_interval = 0.1\ndedicated_server_step = 0.05\n' "${2:-9056}" "${1:-core}" > "$tmp/test.conf"
run() {
    timeout 110 luantiserver --world "$world" --config "$tmp/test.conf" --port "${LUANTI_TEST_PORT:-30742}" --logfile '' --color never > "$tmp/log" 2>&1 || { tail -30 "$tmp/log"; return 1; }
    rg 'METALLURGY' "$tmp/log"
}
run
if [[ ${1:-core} = restart ]]; then run; fi
