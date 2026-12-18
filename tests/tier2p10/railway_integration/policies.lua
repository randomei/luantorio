-- Real timetable cursor and clock, simulated service opportunities at 4 Hz.
local function noop() end
local function yes() return true end
core = {get_modpath = function() return "." end, get_us_time = function() return 0 end}
luantorio = {maploading = {cancel_data = noop}}
vector = {equals = function(a, b) return a == b end}
function table.copy(t)
    local result = {}
    for k, v in pairs(t) do result[k] = type(v) == "table" and table.copy(v) or v end
    return result
end
local load_timetable = dofile("railway_timetables.lua")
local function fixture(policy)
    local id = "timetable_1_aa"
    local a, b = "station_1_a", "station_2_b"
    local refs = {{id = a, index = 1, revision = 1}, {id = b, index = 2, revision = 1}}
    local record = {id = id, owner = "test", name = "Test", mode = "single", revision = 1, plan_revision = 1,
        stops = {{station = a}, {station = b, service = policy}},
        compiled = {revision = 1, route = "line", route_revision = 1, stations = refs}}
    local entry = {station = b, arrival = refs[2]}
    local x = {id = id, serial = "execution_3_c", leg = 1, phase = "docked", generation = 1,
        revision = 1, enabled = true, traversal = 1, index = 2, seconds = policy.seconds, stage = "unload"}
    local g = {id = "test", owner = "test", timetable = x, generation = 1, route = "line",
        revision = 1, station_arrival = entry.arrival}
    local env = {store = {groups = {test = g}, timetables = {[id] = record},
        routes = {line = {owner = "test", id = "line", revision = 1, timetable = id, positions = {a, b}}}},
        routes = {is_held = noop}, stations = {pause = noop, leave = noop,
            reference = function(name) return true, name end, service = function() return entry end},
        available = yes, stationary = yes, commit = yes, changed = noop, failure = noop}
    return load_timetable({}, env), env, record, g, entry
end

for _, row in ipairs({
    {"automatic", 5, 5}, {"timeout", 5, 5}, {"timeout", 40, 20},
    {"minimum", 5, 20}, {"minimum", 40, 40}, {"automatic", 0, 0},
    {"minimum", 0, 20}, {"timeout", 40, 0, 0},
}) do
    local mode, work, expected, limit = table.unpack(row)
    local t, _, _, g, entry = fixture({mode = mode, seconds = mode ~= "automatic" and (limit or 20) or nil})
    assert(t.restore())
    for i = 0, expected * 4 do
        local now = i / 4
        local open = t.window(g, entry, now)
        if open then
            assert(now <= work)
            if mode == "timeout" then assert(now < (limit or 20)) end
            if now == work then assert(t.transition(g.timetable, "complete")) end
        end
        t.step(now)
        assert((g.timetable.phase == "completed") == (now == expected))
    end
end

for _, kind in ipairs({"time", "manual", "full_cargo", "empty_cargo", "refuel"}) do
    local t, _, record, g = fixture({})
    local stop = record.stops[2]
    stop.service, stop.condition = nil, {kind = kind, seconds = 100, target = 50}
    g.timetable.stage, g.timetable.seconds = nil, kind == "time" and 3.75 or nil
    assert(t.restore())
    assert(record.stops[2].service.mode == (kind == "time" and "minimum" or "automatic"))
    assert(g.timetable.enabled == (kind ~= "manual"))
    if kind == "time" then assert(g.timetable.seconds == 3.75 and record.stops[2].service.seconds == 100) end
end

local t, env, _, g, entry = fixture({mode = "timeout", seconds = 1})
assert(t.restore())
env.commit = function() return nil, "checkpoint_failed" end
assert(not t.transition(g.timetable, "load") and g.timetable.stage == "unload")
assert(t.window(g, entry, 0))
assert(t.window(g, entry, 500) and g.timetable.seconds == .75)
assert(t.window(g, entry, 501) and t.window(g, entry, 502))
assert(not t.window(g, entry, 503) and g.timetable.stage == "unload")
env.commit = yes
assert(not t.window(g, entry, 504) and g.timetable.stage == "expired")
print("PASS timing matrix, bounded clock, rejected phase and timeout checkpoints, five legacy conversions")
