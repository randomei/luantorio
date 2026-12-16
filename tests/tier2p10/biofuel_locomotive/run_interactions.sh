#!/usr/bin/env bash
set -euo pipefail

fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
output=${1:-$(mktemp -d)}
mkdir -p "$output"
output=$(realpath "$output")
world="$output/world"
mod="$world/worldmods/biofuel_interactions"
mkdir -p "$mod" "$output/client"
ln -s "$repo" "$world/worldmods/luantorio"
case "${BIOFUEL_CLICK_TEST:-}" in
    level|incline) cp "$fixture/interactions_native.lua" "$mod/init.lua" ;;
    "")
        cp "$fixture/interactions.lua" "$mod/init.lua"
        cp "$fixture/../railway_core/profiles.lua" "$mod/profiles.lua"
        ;;
    *) exit 2 ;;
esac
printf 'name = biofuel_interactions\ndepends = luantorio, carts\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3\n' > "$world/world.mt"
cat > "$output/server.conf" <<'EOT'
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .05
active_block_mgmt_interval = .2
disallow_empty_password = false
default_privs = interact, shout
creative_mode = false
enable_damage = false
EOT
printf 'coal_locomotive_fixture = %s\n' "${RAIL_TEST_COAL_ENGINE:-false}" >> "$output/server.conf"
if [[ ${BIOFUEL_CLICK_TEST:-} == incline ]]; then
    printf 'biofuel_interaction_incline = true\n' >> "$output/server.conf"
fi
printf 'enable_sound = false\nscreen_w = 1100\nscreen_h = 820\nfps_max = 30\n' > "$output/client.conf"
port=${LUANTI_TEST_PORT:-31995}

pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
"${XVFB:-Xvfb}" -displayfd 3 -screen 0 1280x900x24 -ac 3>"$output/display" >"$output/xvfb.log" 2>&1 &
pids+=("$!")
for _ in {1..100}; do [[ -s "$output/display" ]] && break; sleep .1; done
display=":$(cat "$output/display")"
timeout 100 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
    --port "$port" --logfile '' --color never >"$output/server.log" 2>&1 &
server=$!
pids+=("$server")
for _ in {1..200}; do
    rg -q "BIOFUEL INTERACTIONS READY" "$output/server.log" && break
    kill -0 "$server" 2>/dev/null || { tail -40 "$output/server.log"; exit 1; }
    sleep .1
done
env -u WAYLAND_DISPLAY DISPLAY="$display" SDL_VIDEODRIVER=x11 LIBGL_ALWAYS_SOFTWARE=1 \
    LUANTI_USER_PATH="$output/client" "${LUANTI_CLIENT:-luanti}" --go --address 127.0.0.1 \
    --port "$port" --name biofuel_driver --config "$output/client.conf" \
    --logfile '' --color never >"$output/client.log" 2>&1 &
pids+=("$!")
if [[ -n ${BIOFUEL_CLICK_TEST:-} ]]; then
    DISPLAY="$display" python "$fixture/click_interactions.py" "$output"
fi
wait "$server" || { tail -50 "$output/server.log"; exit 1; }
rg -q 'BIOFUEL (INTERACTIONS|CLICKS) PASS' "$output/server.log"
rg 'BIOFUEL (INTERACTIONS (SURVIVAL|PASS)|CLICKS)' "$output/server.log"
