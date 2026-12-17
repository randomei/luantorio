#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=${1:-$(mktemp -d)}
mkdir -p -- "$output"
output=$(realpath -- "$output")
world="$output/world"
mkdir -- "$world"
mod="$world/worldmods/passenger_fixture"
mkdir -p "$mod"
cp "$fixture/init.lua" "$mod/"
ln -s "$repo" "$world/worldmods/luantorio"
printf 'name = passenger_fixture\ndepends = luantorio, carts, wool, player_api\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
port=${LUANTI_TEST_PORT:-30998}
cat > "$output/server.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
active_block_range = 1
server_unload_unused_data_timeout = 4
enable_damage = true
default_privs = interact, shout
passenger_fixture_keys = ${PASSENGER_NATIVE_KEYS:-false}
EOT
pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
display=${RAIL_TEST_DISPLAY:-}
if [[ -z "$display" ]]; then
    "${XVFB:-Xvfb}" -displayfd 3 -screen 0 1280x720x24 -ac 3>"$output/display" \
        > "$output/xvfb.log" 2>&1 &
    pids+=("$!")
    for _ in {1..100}; do [[ -s "$output/display" ]] && break; sleep .1; done
    display=":$(cat "$output/display")"
fi
server_start() {
    logfile="$output/server-$1.log"
    timeout 110 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
        --port "$port" --logfile '' --color never > "$logfile" 2>&1 &
    server=$!
    pids+=("$server")
}
until_log() {
    until rg -q "PASSENGER $1" "$logfile"; do
        kill -0 "$server" 2>/dev/null || { tail -60 "$logfile"; exit 1; }
        sleep .15
    done
}
client_start() {
    local player=$1
    mkdir -p "$output/$player"
    printf 'enable_sound = false\nscreen_w = 720\nscreen_h = 480\nfps_max = 30\n' > "$output/$player/client.conf"
    env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        LUANTI_USER_PATH="$output/$player" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
        --port "$port" --name "$player" --config "$output/$player/client.conf" \
        --logfile '' --color never >> "$output/$player.log" 2>&1 &
    client=$!
    pids+=("$client")
}
server_start 1
until_log READY
client_start pm_owner
owner_pid=$client
client_start pm_guest
guest_pid=$client
if [[ ${PASSENGER_NATIVE_KEYS:-false} == true ]]; then
    DISPLAY="$display" python3 "$fixture/keys.py" "$logfile" "$owner_pid"
fi
until_log CONNECT_GUEST
kill "$guest_pid" 2>/dev/null || true
wait "$guest_pid" 2>/dev/null || true
client_start pm_guest
guest_pid=$client
until_log RESTART
wait "$server" || { tail -60 "$logfile"; exit 1; }
kill "$owner_pid" "$guest_pid" 2>/dev/null || true
wait "$owner_pid" "$guest_pid" 2>/dev/null || true
if [[ ${PASSENGER_LEGACY_TICKETS:-false} == true ]]; then
    # Rewrite only the disposable fixture's saved passenger records.
    python3 - "$world/mod_storage.sqlite" <<'PYTHON'
import json
import sqlite3
import sys

with sqlite3.connect(sys.argv[1]) as db:
    key = b"railway:v1"
    (raw,) = db.execute("SELECT value FROM entries WHERE modname = 'luantorio' AND key = ?", (key,)).fetchone()
    record = json.loads(raw)
    assert len(record["tickets"]) == 2
    for ticket in record["tickets"].values():
        ticket.update(consist="retired_consist", generation=1, route="retired_route", revision=1,
                      distance=.55, anchor={"x": 8, "y": -32, "z": 2})
    db.execute("UPDATE entries SET value = ? WHERE modname = 'luantorio' AND key = ?",
               (json.dumps(record).encode(), key))
PYTHON
fi
server_start 2
until_log CONNECT_BOTH
client_start pm_owner
client_start pm_guest
guest_pid=$client
for stage in CONNECT_FAILURE CONNECT_CANCEL CONNECT_UNASSIGNED CONNECT_NO_INTERACT; do
    until_log "$stage"
    kill "$guest_pid" 2>/dev/null || true
    wait "$guest_pid" 2>/dev/null || true
    client_start pm_guest
    guest_pid=$client
done
until_log DONE
wait "$server" || { tail -60 "$logfile"; exit 1; }
rg 'PASSENGER PASS' "$output"/server-*.log
