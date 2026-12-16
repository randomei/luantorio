#!/usr/bin/env bash
set -euo pipefail

fixture=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$fixture/../../.." && pwd)
source_world=$(realpath "${1:?pass the completed Coal motion fixture world path}")
output=$(realpath -m "${2:-$(mktemp -d)}")
world="$output/world"
mkdir -p "$output"
mkdir "$world"
test_mod="$world/worldmods/persisted_limit_fixture"
mkdir -p "$test_mod"
ln -s "$repo" "$world/worldmods/luantorio"
cp "$fixture/../railway_core/profiles.lua" "$test_mod/profiles.lua"
printf 'name = persisted_limit_fixture\ndepends = luantorio, carts\n' > "$test_mod/mod.conf"
printf 'gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\n' > "$world/world.mt"

python - "$source_world" "$world" <<'PY'
import json
import sqlite3
import sys
from pathlib import Path

source, fixture = (Path(arg) for arg in sys.argv[1:])
with (
    sqlite3.connect(f"{(source / 'mod_storage.sqlite').as_uri()}?mode=ro", uri=True) as original,
    sqlite3.connect(fixture / "mod_storage.sqlite") as scratch,
):
    original.backup(scratch)
    key, payload = scratch.execute(
        "SELECT key, value FROM entries WHERE modname = 'luantorio' AND CAST(key AS TEXT) = 'railway:v1'"
    ).fetchone()
    store = json.loads(payload)
    group = next(group for group in store["groups"].values()
                 if len(group["vehicles"]) == 5 and group["state"] == "at_station"
                 and any(vehicle["type"] == "luantorio:coal_locomotive" for vehicle in group["vehicles"]))
    last = group["vehicles"][-1]
    fifth = dict(next(vehicle for vehicle in group["vehicles"] if vehicle["type"] == "railway_fixture:freight"))
    fifth.update(id="vehicle_fixture_fifth", offset=last["offset"] + 1.95)
    group["vehicles"].append(fifth)
    scratch.execute(
        "UPDATE entries SET value = ? WHERE modname = 'luantorio' AND key = ?",
        (json.dumps(store).encode(), key),
    )
PY

cat > "$test_mod/init.lua" <<'LUA'
local railway = luantorio.railway
local profiles = dofile(core.get_modpath("persisted_limit_fixture") .. "/profiles.lua")
assert(railway.register_vehicle(profiles.freight))
core.register_on_mods_loaded(function()
    local saved = assert(railway.get_vehicle("vehicle_fixture_fifth"))
    local group = assert(railway.get_consist(saved.consist_id))
    local status = assert(railway.get_status(group.id))
    assert(#group.vehicles == 6 and status.state == "recovery" and status.reason == "consist_limit")
    assert(status.distance == group.distance and status.speed == 0)
    assert(next(saved.cargo) and not railway.get_cargo(saved.id))
    assert(railway.get_route(group.route))
    core.log("action", "COAL PERSISTED LIMIT PASS quarantined with resources and route retained")
    core.after(0, function() core.request_shutdown("persisted wagon limit checked", false, 0) end)
end)
LUA
printf 'bind_address = 127.0.0.1\nserver_announce = false\nmg_name = singlenode\n' > "$output/server.conf"
timeout 30 "${LUANTI_SERVER:-luantiserver}" --world "$world" --config "$output/server.conf" \
    --port "${LUANTI_TEST_PORT:-32021}" --logfile '' --color never >"$output/server.log" 2>&1 ||
    { tail -45 "$output/server.log"; exit 1; }
rg 'COAL PERSISTED LIMIT PASS' "$output/server.log"
