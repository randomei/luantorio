#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=$(realpath -m "${1:-$(mktemp -d)}")
port=${LUANTI_TEST_PORT:-32408}
world="$output/world"
mods="$world/worldmods"
mkdir -p "$output"
mkdir "$world"
mkdir -p "$mods/freight_fault" "$mods/freight_fixture" "$output/client"
cp "$fixture/../railway_integration/fleet.lua" "$mods/freight_fixture/"
cp "$fixture/../railway_integration/availability.lua" "$mods/freight_fixture/"
cp "$fixture/init.lua" "$mods/freight_fixture/"
cp "$fixture/fault.lua" "$mods/freight_fault/init.lua"
ln -s "$repo" "$mods/luantorio"
printf 'name = freight_fault\n' > "$mods/freight_fault/mod.conf"
printf 'name = freight_fixture\ndepends = luantorio, carts, freight_fault\n' > "$mods/freight_fixture/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nplayer_backend = sqlite3\nauth_backend = sqlite3\nmod_load_order = freight_fault, luantorio\n' > "$world/world.mt"
cat > "$output/server.conf" <<'EOT'
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
active_block_range = 1
server_unload_unused_data_timeout = 4
disallow_empty_password = false
default_privs = interact, shout
EOT
printf 'freight_test_uncertain = %s\nfreight_test_native = %s\n' "${FREIGHT_TEST_UNCERTAIN:-false}" "${FREIGHT_TEST_NATIVE:-false}" >> "$output/server.conf"
printf 'freight_timeout = %s\n' "${FREIGHT_TEST_TIMEOUT:-false}" >> "$output/server.conf"
printf 'freight_fleet = %s\n' "${FREIGHT_TEST_FLEET:-false}" >> "$output/server.conf"
printf 'freight_availability = %s\n' "${FREIGHT_TEST_AVAILABILITY:-false}" >> "$output/server.conf"
printf 'freight_test_station_t2 = %s\n' "${FREIGHT_TEST_STATION_T2:-false}" >> "$output/server.conf"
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
[[ $display != : ]] || { head -30 "$output/xvfb.log"; exit 1; }

start_client() {
    local log=$1
    env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1         LUANTI_USER_PATH="$output/client" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1         --port "$port" --name freight_driver --config "$output/client.conf"         --logfile '' --color never >"$output/$log-client.log" 2>&1 &
    client=$!
    pids+=("$client")
}

wait_marker() {
    local marker=$1 file=$2
    for _ in {1..900}; do
        if rg -q "$marker" "$file"; then return; fi
        kill -0 "$server" 2>/dev/null || break
        sleep .1
    done
    tail -80 "$file"
    return 1
}

for phase in first restart; do
    timeout 155 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf"         --port "$port" --logfile '' --color never >"$output/$phase.log" 2>&1 &
    server=$!
    pids+=("$server")
    wait_marker "FREIGHT READY $phase" "$output/$phase.log"
    if [[ $phase == first ]]; then
        start_client first
        if [[ ${FREIGHT_TEST_NATIVE:-false} == true ]]; then
            DISPLAY="$display" python3 "$fixture/native.py" "$output" setup
        fi
    fi
    if [[ $phase == first && ${FREIGHT_TEST_FLEET:-false} != true && ${FREIGHT_TEST_AVAILABILITY:-false} != true ]]; then
        wait_marker 'FREIGHT RECONNECT' "$output/first.log"
        kill "$client" 2>/dev/null || true
        wait "$client" 2>/dev/null || true
        start_client reconnected
        if [[ ${FREIGHT_TEST_NATIVE:-false} == true ]]; then
            DISPLAY="$display" python3 "$fixture/native.py" "$output" wait
        fi
    fi
    wait "$server" || { tail -100 "$output/$phase.log"; exit 1; }
    rg 'FREIGHT (PASS|RESULT)' "$output/$phase.log"
    rg -q "FREIGHT PASS $phase" "$output/$phase.log"
done
printf 'Evidence directory %s\n' "$output"
