#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=$(realpath -m "${1:-$(mktemp -d)}")
port=${LUANTI_TEST_PORT:-32320}
world="$output/world"
mods="$world/worldmods"
mkdir -p "$output"
mkdir "$world"
mkdir -p "$mods/checkpoint_fault_support" "$mods/timetable_fixture" "$output/client"
cp "$fixture/../railway_integration/queue.lua" "$mods/timetable_fixture/"
cp "$fixture/init.lua" "$mods/timetable_fixture/"
cp "$fixture/../biofuel_locomotive/checkpoint_fault_support.lua" "$mods/checkpoint_fault_support/init.lua"
ln -s "$repo" "$mods/luantorio"
printf 'name = checkpoint_fault_support\n' > "$mods/checkpoint_fault_support/mod.conf"
printf 'name = timetable_fixture\ndepends = luantorio, carts, checkpoint_fault_support\n' > "$mods/timetable_fixture/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nplayer_backend = sqlite3\nauth_backend = sqlite3\nmod_load_order = checkpoint_fault_support, luantorio\n' > "$world/world.mt"
cat > "$output/server.conf" <<'EOT'
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
active_block_range = 1
server_unload_unused_data_timeout = 4
max_forceloaded_blocks = 64
disallow_empty_password = false
default_privs = interact, shout
luantorio_railway_route_slice = 4
EOT
printf 'railway_queue = %s\n' "${TIMETABLE_TEST_QUEUE:-false}" >> "$output/server.conf"
printf 'railway_timetable_matrix = %s\n' "${TIMETABLE_TEST_MATRIX:-false}" >> "$output/server.conf"
printf 'railway_timetable_native = %s\n' "${TIMETABLE_TEST_NATIVE:-false}" >> "$output/server.conf"
printf 'railway_timetable_faults = %s\ncoal_locomotive_fixture = %s\n'     "${TIMETABLE_TEST_FAULTS:-false}" "${TIMETABLE_TEST_FAULTS:-false}" >> "$output/server.conf"
printf 'enable_sound = false\nscreen_w = 1100\nscreen_h = 820\nfps_max = 25\n' > "$output/client.conf"

pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
"${XVFB:-Xvfb}" -displayfd 3 -screen 0 1280x900x24 -ac 3>"$output/display" >"$output/xvfb.log" 2>&1 &
pids+=("$!")
for _ in {1..100}; do [[ -s "$output/display" ]] && break; sleep .1; done
display=":$(cat "$output/display")"
[[ $display != : ]] || { cat "$output/xvfb.log"; exit 1; }

start_client() {
    local log=$1
    env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        LUANTI_USER_PATH="$output/client" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
        --port "$port" --name timetable_driver --config "$output/client.conf" \
        --logfile '' --color never >"$output/$log-client.log" 2>&1 &
    client=$!
    pids+=("$client")
}

for phase in first restart; do
    timeout 185 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
        --port "$port" --logfile '' --color never >"$output/$phase.log" 2>&1 &
    server=$!
    pids+=("$server")
    for _ in {1..300}; do
        rg -q "TIMETABLE READY $phase" "$output/$phase.log" && break
        kill -0 "$server" 2>/dev/null || { tail -60 "$output/$phase.log"; exit 1; }
        sleep .1
    done
    if [[ $phase == first ]]; then
        start_client "$phase"
        if [[ ${TIMETABLE_TEST_FAULTS:-false} == true ]]; then
            until rg -q "TIMETABLE RECONNECT" "$output/first.log"; do
                kill -0 "$server" 2>/dev/null || { tail -80 "$output/first.log"; exit 1; }
                sleep .1
            done
            kill "$client" 2>/dev/null || true
            wait "$client" 2>/dev/null || true
            start_client reconnect
        fi
        if [[ ${TIMETABLE_TEST_NATIVE:-false} == true ]]; then
            DISPLAY="$display" python3 "$fixture/native.py" "$output"
        fi
    fi
    wait "$server" || { tail -100 "$output/$phase.log"; exit 1; }
    if [[ $phase == first ]]; then
        kill "$client" 2>/dev/null || true
        wait "$client" 2>/dev/null || true
    fi
    rg "TIMETABLE (PASS $phase|RESULT|STATS)" "$output/$phase.log"
    rg -q "TIMETABLE PASS $phase" "$output/$phase.log"
done
printf 'Evidence directory %s\n' "$output"
