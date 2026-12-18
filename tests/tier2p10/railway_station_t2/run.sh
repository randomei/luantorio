#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=$(realpath -m "${1:-$(mktemp -d)}")
world="$output/world"
mods="$world/worldmods"
port=${LUANTI_TEST_PORT:-32618}
mkdir -p "$output"
mkdir "$world"
mkdir -p "$mods/station_t2_fault" "$mods/station_t2_fixture" "$output/client"
cp "$fixture/init.lua" "$mods/station_t2_fixture/init.lua"
cp "$fixture/fault.lua" "$mods/station_t2_fault/init.lua"
ln -s "$repo" "$mods/luantorio"
printf 'name = station_t2_fault\n' > "$mods/station_t2_fault/mod.conf"
printf 'name = station_t2_fixture\ndepends = luantorio, carts, station_t2_fault\n' > "$mods/station_t2_fixture/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nplayer_backend = sqlite3\nauth_backend = sqlite3\nmod_load_order = station_t2_fault, luantorio\n' > "$world/world.mt"
cat > "$output/server.conf" <<'EOT'
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
active_block_range = 2
server_unload_unused_data_timeout = 60
max_forceloaded_blocks = 64
default_privs = interact, shout, server, fly
EOT
printf 'station_t2_uncertain = %s\nstation_t2_native = %s\n' "${STATION_T2_UNCERTAIN:-false}" "${STATION_T2_NATIVE:-false}" >> "$output/server.conf"
printf 'station_t2_capacity = %s\nstation_t2_docked = %s\n' "${STATION_T2_CAPACITY:-false}" "${STATION_T2_DOCKED:-false}" >> "$output/server.conf"
printf 'station_t2_receipt = %s\nstation_t2_rail_uncertain = %s\n' "${STATION_T2_RECEIPT:-false}" "${STATION_T2_RAIL_UNCERTAIN:-false}" >> "$output/server.conf"
printf 'station_t2_intermediate = %s\n' "${STATION_T2_INTERMEDIATE:-false}" >> "$output/server.conf"
printf 'station_t2_offline = %s\n' "${STATION_T2_OFFLINE:-false}" >> "$output/server.conf"
printf 'enable_sound = false\nscreen_w = 1100\nscreen_h = 820\nfps_max = 30\n' > "$output/client.conf"
pids=()
cleanup() { for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done; }
trap cleanup EXIT
"${XVFB:-Xvfb}" -displayfd 3 -screen 0 1280x900x24 -ac 3>"$output/display" >"$output/xvfb.log" 2>&1 &
pids+=("$!")
for _ in {1..100}; do [[ -s "$output/display" ]] && break; sleep .1; done
display=":$(cat "$output/display")"
[[ $display != : ]] || { head -30 "$output/xvfb.log"; exit 1; }
for phase in first restart; do
    timeout 140 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
        --port "$port" --logfile '' --color never >"$output/$phase.log" 2>&1 &
    server=$!
    pids+=("$server")
    for _ in {1..300}; do
        rg -q 'STATION T2 READY' "$output/$phase.log" && break
        kill -0 "$server" 2>/dev/null || { tail -60 "$output/$phase.log"; exit 1; }
        sleep .1
    done
    env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        LUANTI_USER_PATH="$output/client" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
        --port "$port" --name station_t2_driver --config "$output/client.conf" \
        --logfile '' --color never >"$output/$phase-client.log" 2>&1 &
    client=$!
    pids+=("$client")
    if [[ $phase == first && ${STATION_T2_NATIVE:-false} == true ]]; then
        DISPLAY="$display" python3 "$fixture/native.py" "$output"
    fi
    wait "$server" || { tail -80 "$output/$phase.log"; exit 1; }
    kill "$client" 2>/dev/null || true
    wait "$client" 2>/dev/null || true
    rg 'STATION T2 (PASS|RESULT)' "$output/$phase.log"
    rg -q "STATION T2 PASS $phase" "$output/$phase.log"
done
