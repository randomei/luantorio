#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=$(realpath -m "${1:-$(mktemp -d)}")
depth=${BIOFUEL_TEST_DEPTH:-512}
port=${LUANTI_TEST_PORT:-30998}
marker='BIOFUEL LOCOMOTIVE'
seconds_per_depth=4
if [[ ${RAIL_TEST_COAL_ENGINE:-false} == true ]]; then
    marker='COAL LOCOMOTIVE'
    seconds_per_depth=7
fi
deadline=${BIOFUEL_TEST_TIMEOUT:-$((180 + seconds_per_depth * depth))}
world="$output/world"
mkdir -p "$output"
mkdir "$world"
mod="$world/worldmods/biofuel_locomotive_fixture"
mkdir -p "$mod" "$output/client"
cp "$fixture/motion.lua" "$mod/init.lua"
cp "$fixture/../railway_core/profiles.lua" "$mod/"
ln -s "$repo" "$world/worldmods/luantorio"
printf 'name = biofuel_locomotive_fixture\ndepends = luantorio, carts\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
cat > "$output/server.conf" <<EOT
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
active_block_range = 1
server_unload_unused_data_timeout = 4
disallow_empty_password = false
enable_damage = false
biofuel_locomotive_test_depth = $depth
coal_locomotive_fixture = ${RAIL_TEST_COAL_ENGINE:-false}
minecart_freight_fixture = ${RAIL_TEST_MINECARTS:-false}
minecart_bend_fixture = ${RAIL_TEST_MINECART_BEND:-false}
default_privs = interact, shout
EOT
printf 'enable_sound = false\nscreen_w = 720\nscreen_h = 480\nfps_max = 15\n' > "$output/client.conf"

pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT

display=${RAIL_TEST_DISPLAY:-}
if [[ -z "$display" ]]; then
    "${XVFB:-Xvfb}" -displayfd 3 -screen 0 1280x720x24 -ac 3>"$output/display" >"$output/xvfb.log" 2>&1 &
    pids+=("$!")
    for _ in {1..100}; do [[ -s "$output/display" ]] && break; sleep .1; done
    display=":$(cat "$output/display")"
fi

for boot in first restart; do
    timeout "$deadline" "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
        --port "$port" --logfile '' --color never >"$output/$boot.log" 2>&1 &
    server=$!
    pids+=("$server")
    for _ in {1..200}; do
        rg -q "127.0.0.1:$port" "$output/$boot.log" && break
        kill -0 "$server" 2>/dev/null || { tail -30 "$output/$boot.log"; exit 1; }
        sleep .1
    done
    env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        LUANTI_USER_PATH="$output/client" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
        --port "$port" --name biofuel_driver --config "$output/client.conf" \
        --logfile '' --color never >"$output/$boot-client.log" 2>&1 &
    client=$!
    pids+=("$client")
    wait "$server" || { tail -45 "$output/$boot.log"; exit 1; }
    kill "$client" 2>/dev/null || true
    wait "$client" 2>/dev/null || true
    if [[ $boot == first ]]; then rg "$marker (STATIONARY PASS|CHECKPOINT)" "$output/$boot.log"; fi
done
rg "$marker (RESTART PASS|LEG|MOTION PASS)" "$output/restart.log"
rg -q "$marker MOTION PASS" "$output/restart.log"
