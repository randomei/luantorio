#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../.." && pwd)
suite=${1:-core}
case "$suite" in
    core|restart|unload|redo|natural|benchmark|industry) ;;
    *) echo "Usage: bash tests/tier2p10/run.sh [core|restart|unload|redo|natural|benchmark|industry]" >&2; exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
world="$tmp/world"
mod="$world/worldmods/agriculture_test"
mkdir -p "$mod"
ln -s "$repo" "$world/worldmods/luantorio"
if [[ ${LUANTI_TEST_WARFARE:-0} == 1 ]]; then
    ln -s "$repo/addons/luantorio_warfare" "$world/worldmods/luantorio_warfare"
fi
cp "$fixture/"{init,measure,industry,progression}.lua "$mod/"
printf 'name = agriculture_test\ndepends = luantorio, default, farming\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
if [[ "$suite" == redo ]]; then
    ln -s "${LUANTI_TEST_REDO:?point to the verified unpacked Farming Redo mod}" "$world/worldmods/farming"
fi
cat > "$tmp/test.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
agriculture_test_suite = $suite
max_forceloaded_blocks = 256
active_block_mgmt_interval = 0.1
active_block_range = 1
dedicated_server_step = 0.05
time_speed = 0
EOT
if [[ "$suite" == unload ]]; then
    printf 'server_unload_unused_data_timeout = 2\n' >> "$tmp/test.conf"
fi
log=${LUANTI_TEST_LOG:-"$tmp/log"}
run() {
    timeout 345 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$tmp/test.conf" \
        --port "${LUANTI_TEST_PORT:-30910}" --logfile '' --color never > "$log" 2>&1 || { tail -45 "$log"; return 1; }
    rg 'AGRICULTURE (TEST|MEASURE)' "$log"
    rg -q "AGRICULTURE TEST PASS $suite" "$log"
}
run
if [[ "$suite" == restart ]]; then run; fi
if [[ -n ${LUANTI_TEST_GRAPH:-} && -f "$world/progression.json" ]]; then
    cp -- "$world/progression.json" "$LUANTI_TEST_GRAPH"
fi
