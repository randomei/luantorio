#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
suite=${1:-core}
case "$suite" in core|redo|redo-disabled|restart|scale|factory) ;; *) exit 2 ;; esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
world="$tmp/world"
mod="$world/worldmods/biofuel_test"
mkdir -p "$mod"
ln -s "$repo" "$world/worldmods/luantorio"
cp "$fixture/init.lua" "$mod/"
cp "$repo/tests/tier2p10/industry.lua" "$mod/organic.lua"
if [[ -f "$fixture/factory.lua" ]]; then cp "$fixture/factory.lua" "$mod/"; fi
printf 'name = biofuel_test\ndepends = luantorio, default, farming\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\n' > "$world/world.mt"
if [[ "$suite" == redo* ]]; then
    ln -s "${LUANTI_TEST_REDO:?point to the unpacked Farming Redo mod}" "$world/worldmods/farming"
    if [[ -n ${LUANTI_TEST_BONEMEAL:-} ]]; then ln -s "$LUANTI_TEST_BONEMEAL" "$world/worldmods/bonemeal"; fi
fi
cat > "$tmp/test.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .1
max_forceloaded_blocks = 64
biofuel_test_suite = $suite
EOT
if [[ "$suite" == redo-disabled ]]; then
    printf 'farming_corn = 0\nfarming_grains = false\nfarming_rice = false\n' >> "$tmp/test.conf"
fi
log=${LUANTI_TEST_LOG:-"$tmp/log"}
run() {
    timeout 115 luantiserver --world "$world" --config "$tmp/test.conf" \
        --port "${LUANTI_TEST_PORT:-30932}" --logfile '' --color never >> "$log" 2>&1 || { tail -45 "$log"; return 1; }
    rg 'BIOFUEL TEST' "$log"
    rg -q "BIOFUEL TEST PASS $suite" "$log"
}
run
if [[ "$suite" == restart ]]; then run; fi
