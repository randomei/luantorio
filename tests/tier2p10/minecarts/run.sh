#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=$(realpath -m "${1:-$(mktemp -d)}")
port=${LUANTI_TEST_PORT:-30997}
world="$output/world"
mkdir -p "$output"
mkdir "$world"
mod="$world/worldmods/minecart_fixture"
fault="$world/worldmods/checkpoint_fault_support"
mkdir -p "$mod" "$fault" "$output/client"
cp "$fixture/init.lua" "$mod/"
cp "$fixture/../biofuel_locomotive/checkpoint_fault_support.lua" "$fault/init.lua"
ln -s "$repo" "$world/worldmods/luantorio"
printf 'name = checkpoint_fault_support\n' > "$fault/mod.conf"
printf 'name = minecart_fixture\ndepends = luantorio, carts, checkpoint_fault_support\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\nmod_load_order = checkpoint_fault_support, luantorio\n' > "$world/world.mt"
cat > "$output/server.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
active_block_range = 1
enable_damage = true
minecart_fixture_native = ${MINECART_NATIVE:-true}
default_privs = interact, shout
EOT
printf 'enable_sound = false\nscreen_w = 1100\nscreen_h = 820\nfps_max = 30\n' > "$output/client.conf"
pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
"${XVFB:-Xvfb}" -displayfd 3 -screen 0 1280x900x24 -ac 3>"$output/display" >"$output/xvfb.log" 2>&1 &
pids+=("$!")
for _ in {1..100}; do [[ -s "$output/display" ]] && break; sleep .1; done
export DISPLAY=":$(cat "$output/display")"
timeout 140 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
    --port "$port" --logfile '' --color never >"$output/server.log" 2>&1 &
server=$!
pids+=("$server")
for _ in {1..200}; do
    rg -q "127.0.0.1:$port" "$output/server.log" && break
    kill -0 "$server" 2>/dev/null || { tail -30 "$output/server.log"; exit 1; }
    sleep .1
done
env -u WAYLAND_DISPLAY SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
    LUANTI_USER_PATH="$output/client" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
    --port "$port" --name minecart_driver --config "$output/client.conf" \
    --logfile '' --color never >"$output/client.log" 2>&1 &
pids+=("$!")
if [[ ${MINECART_NATIVE:-true} == true ]]; then
    python "$fixture/clicks.py" "$output"
else
    mkdir "$output/guest"
    env -u WAYLAND_DISPLAY SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        LUANTI_USER_PATH="$output/guest" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
        --port "$port" --name minecart_guest --config "$output/client.conf" \
        --logfile '' --color never >"$output/guest.log" 2>&1 &
    pids+=("$!")
fi
wait "$server" || { tail -45 "$output/server.log"; exit 1; }
rg 'MINECART (PASS|STEP)' "$output/server.log"
rg -q 'MINECART PASS' "$output/server.log"
if [[ ${MINECART_VERIFY_SAVE:-false} == true ]]; then
    python - "$world" <<'PY'
import json
from pathlib import Path
import sqlite3
import sys

with sqlite3.connect(Path(sys.argv[1]) / "mod_storage.sqlite") as db:
    key, payload = db.execute(
        "SELECT key,value FROM entries WHERE modname='luantorio' AND CAST(key AS TEXT)='railway:v1'"
    ).fetchone()
    store = json.loads(payload)
    wagon = next(
        v for g in store["groups"].values() for v in g["vehicles"]
        if v["type"] == "luantorio:minecart_t1" and v["cargo"][0] and v["cargo"][1]
    )
    wagon["cargo"][0] = "missing_mod:retained_stack 3 0"
    db.execute("UPDATE entries SET value=? WHERE modname='luantorio' AND key=?",
               (json.dumps(store).encode(), key))
PY
    printf 'minecart_fixture_verify_quarantine = true\n' >> "$output/server.conf"
    timeout 25 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
        --port "$port" --logfile '' --color never >"$output/quarantine.log" 2>&1 || {
        tail -45 "$output/quarantine.log"
        exit 1
    }
    rg 'MINECART QUARANTINE PASS' "$output/quarantine.log"
fi
