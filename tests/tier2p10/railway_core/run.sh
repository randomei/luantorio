#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
suite=${1:-native}
case "$suite" in native|freight|faults|geometry|shared) ;; *) exit 2 ;; esac
output=${2:-$(mktemp -d)}
mkdir -p -- "$output"
output=$(realpath -- "$output")
world="$output/world"
mkdir -- "$world"
mod="$world/worldmods/railway_fixture"
mkdir -p "$mod"
cp "$fixture/"{init,profiles,geometry_test,shared_test}.lua "$mod/"
ln -s "$repo" "$world/worldmods/luantorio"
printf 'name = railway_fixture\ndepends = luantorio, carts, player_api\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
port=${LUANTI_TEST_PORT:-30989}
cat > "$output/server.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = ${RAIL_TEST_SERVER_STEP:-.05}
active_block_mgmt_interval = .2
active_block_range = 1
server_unload_unused_data_timeout = 4
disallow_empty_password = false
enable_damage = true
default_privs = interact, shout
railway_core_suite = $suite
railway_core_layout = ${RAIL_TEST_LAYOUT:-grades}
railway_core_speed = ${RAIL_TEST_SPEED:-8}
railway_core_grade_speed = ${RAIL_TEST_GRADE_SPEED:-4}
railway_core_passenger_faults = ${RAIL_TEST_PASSENGER_FAULTS:-false}
railway_core_production_engine = ${RAIL_TEST_PRODUCTION_ENGINE:-false}
railway_core_coal_engine = ${RAIL_TEST_COAL_ENGINE:-false}
railway_core_passenger_only = ${RAIL_TEST_PASSENGER_ONLY:-false}
EOT
pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
start_server() {
    timeout 160 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
        --port "$port" --logfile '' --color never >> "$output/server.log" 2>&1 &
    server=$!
    pids+=("$server")
}
start_client() {
    local player=$1
    mkdir -p "$output/$player"
    printf 'enable_sound = false\nscreen_w = 720\nscreen_h = 480\nfps_max = 30\n' > "$output/$player/client.conf"
    env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        LUANTI_USER_PATH="$output/$player" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
        --port "$port" --name "$player" --config "$output/$player/client.conf" \
        --logfile '' --color never >> "$output/$player.log" 2>&1 &
    last_client=$!
    pids+=("$last_client")
}
start_server
if [[ $suite != geometry ]]; then
    display=${RAIL_TEST_DISPLAY:-}
    if [[ -z "$display" ]]; then
        "${XVFB:-Xvfb}" -displayfd 3 -screen 0 1280x720x24 -ac 3>"$output/display" \
            >"$output/xvfb.log" 2>&1 &
        pids+=("$!")
        for _ in {1..100}; do [[ -s "$output/display" ]] && break; sleep .1; done
        display=":$(cat "$output/display")"
    fi
    for _ in {1..500}; do
        rg -q "RAILWAY READY $suite" "$output/server.log" && break
        kill -0 "$server" 2>/dev/null || { tail -40 "$output/server.log"; exit 1; }
        sleep .1
    done
    start_client rail_dispatch
    dispatch=$last_client
    if [[ $suite == native ]]; then start_client rail_rider; fi
fi
if [[ $suite == native && ${RAIL_TEST_PASSENGER_FAULTS:-false} == true ]]; then
    while kill -0 "$server" 2>/dev/null; do
        if rg -q 'RAILWAY RECONNECT native' "$output/server.log"; then
            kill "$dispatch" 2>/dev/null || true
            wait "$dispatch" 2>/dev/null || true
            start_client rail_dispatch
            break
        fi
        sleep .2
    done
fi
wait "$server" || { tail -50 "$output/server.log"; exit 1; }
if [[ $suite == freight || $suite == faults ]]; then
    rg "RAILWAY CHECKPOINT $suite" "$output/server.log"
    # Stop the fixture client before the second boot.
    kill "${pids[-1]}" 2>/dev/null || true
    start_server
    if [[ $suite == faults ]]; then
        for _ in {1..100}; do
            rg -q "RAILWAY RECONCILE faults" "$output/server.log" && break
            kill -0 "$server" 2>/dev/null || { tail -40 "$output/server.log"; exit 1; }
            sleep .1
        done
        start_client rail_dispatch
    fi
    wait "$server" || { tail -50 "$output/server.log"; exit 1; }
fi
if [[ $suite == shared ]]; then
    kill "$dispatch" 2>/dev/null || true
    start_server
    wait "$server" || { tail -50 "$output/server.log"; exit 1; }
    rg -q "RAILWAY PASS shared_restart" "$output/server.log"
fi
if [[ $suite == geometry ]]; then
    rg -q 'GEOMETRY PASS' "$output/server.log"
else
    rg -q "RAILWAY PASS $suite" "$output/server.log"
fi
rg 'RAILWAY (PASS|ARRIVAL|COMPILE)|GEOMETRY (PASS|TIMING|TRANSVERSE|STRICT_PROFILE|RELAXED_PROFILE|EXPERIMENT)' "$output/server.log"
