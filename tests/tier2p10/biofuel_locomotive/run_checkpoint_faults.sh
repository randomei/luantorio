#!/usr/bin/env bash
set -euo pipefail

fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=$(realpath -m "${1:-$(mktemp -d)}")
port=${LUANTI_TEST_PORT:-32018}
world="$output/world"
mkdir -p "$output"
mkdir "$world"
support="$world/worldmods/aaa_checkpoint_fault_support"
test_mod="$world/worldmods/checkpoint_fault_fixture"
mkdir -p "$support" "$test_mod" "$output/client"
cp "$fixture/checkpoint_fault_support.lua" "$support/init.lua"
cp "$fixture/checkpoint_fault.lua" "$test_mod/init.lua"
ln -s "$repo" "$world/worldmods/luantorio"
printf 'name = aaa_checkpoint_fault_support\n' > "$support/mod.conf"
printf 'name = checkpoint_fault_fixture\ndepends = luantorio, carts\n' > "$test_mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
cat > "$output/server.conf" <<'EOT'
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
disallow_empty_password = false
default_privs = interact, shout
EOT
printf 'coal_locomotive_fixture = %s\n' "${RAIL_TEST_COAL_ENGINE:-false}" >> "$output/server.conf"
printf 'enable_sound = false\nscreen_w = 720\nscreen_h = 480\nfps_max = 20\n' > "$output/client.conf"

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
    timeout 90 luantiserver --world "$world" --config "$output/server.conf" --port "$port" \
        --logfile '' --color never >"$output/$boot.log" 2>&1 &
    server=$!
    pids+=("$server")
    for _ in {1..200}; do
        rg -q "127.0.0.1:$port" "$output/$boot.log" && break
        kill -0 "$server" 2>/dev/null || { tail -35 "$output/$boot.log"; exit 1; }
        sleep .1
    done
    env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        LUANTI_USER_PATH="$output/client" luanti --go --address 127.0.0.1 --port "$port" \
        --name checkpoint_driver --config "$output/client.conf" --logfile '' --color never \
        >"$output/$boot-client.log" 2>&1 &
    client=$!
    pids+=("$client")
    wait "$server" || { tail -45 "$output/$boot.log"; exit 1; }
    kill "$client" 2>/dev/null || true
    wait "$client" 2>/dev/null || true
done

rg -q 'CHECKPOINT FIXTURE FIRST PASS' "$output/first.log"
rg -q 'CHECKPOINT FIXTURE RESTART PASS' "$output/restart.log"
rg 'CHECKPOINT FIXTURE (FIRST PASS|RESTART PASS)' "$output/"{first,restart}.log
