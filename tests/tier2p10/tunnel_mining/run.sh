#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
world="$tmp/world"
mod="$world/worldmods/tunnel_fixture"
mkdir -p "$mod"
ln -s "$repo" "$world/worldmods/luantorio"
cp "$fixture/init.lua" "$mod/"
printf 'name = tunnel_fixture\ndepends = luantorio, default\n' > "$mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\nplayer_backend = sqlite3\nauth_backend = sqlite3\n' > "$world/world.mt"
cat > "$tmp/test.conf" <<'EOT'
bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
dedicated_server_step = .025
EOT
log=${LUANTI_TEST_LOG:-"$tmp/log"}
: > "$log"
for phase in 1 2; do
    if ! timeout 120 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$tmp/test.conf" \
        --port "${LUANTI_TEST_PORT:-30945}" --logfile '' --color never >> "$log" 2>&1 ||
        ! rg -q "TUNNEL PASS $phase" "$log"; then
        tail -65 "$log"
        exit 1
    fi
done
rg 'TUNNEL (PASS|TIMING)' "$log"
