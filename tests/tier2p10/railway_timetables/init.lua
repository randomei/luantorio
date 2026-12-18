local api, V = luantorio.railway, vector
local storage, fault = core.get_mod_storage(), core._checkpoint_fault_test
local driver = "timetable_driver"
local station_node = "luantorio:railway_station_t1"
local coal, bio = "luantorio:coal_locomotive", "luantorio:biofuel_locomotive"
local station_def = core.registered_nodes[station_node]
local first_boot = storage:get_string("restart") == ""
local phase = first_boot and "first" or "restart"
local matrix_suite = core.settings:get_bool("railway_timetable_matrix", false)
local native_suite = core.settings:get_bool("railway_timetable_native", false)
local fault_suite = core.settings:get_bool("railway_timetable_faults", false)
local protected_station
if fault_suite then
    local stock_protection = core.is_protected
    core.is_protected = function(pos, name)
        return (protected_station and V.equals(protected_station, pos)) or stock_protection(pos, name)
    end
    assert(api.register_transit_authorizer(function(pos, name) return not core.is_protected(pos, name) end))
end
local original_show = core.show_formspec
local form, rendered

local function log(message)
    core.log("action", "TIMETABLE " .. message)
end

local function wait_for(check, seconds, label)
    local deadline = core.get_us_time() + (seconds or 9) * 1e6
    repeat
        local value = check()
        if value then return value end
        assert(core.get_us_time() < deadline, "timed out: " .. (label or "wait"))
        coroutine.yield()
    until false
end

local function pause(seconds)
    local deadline = core.get_us_time() + seconds * 1e6
    wait_for(function() return core.get_us_time() >= deadline end, seconds + 2, "sleep")
end

local function run(body)
    local thread = coroutine.create(body)
    local function step()
        local ok, err = coroutine.resume(thread)
        assert(ok, debug.traceback(thread, tostring(err)))
        if coroutine.status(thread) ~= "dead" then core.after(.03, step) end
    end
    step()
end

local function set_rail(z, x)
    core.set_node(V.new(x, -1, z), {name = "default:stone"})
    core.set_node(V.new(x, 0, z), {name = "carts:rail"})
end

local function place(player, z, x)
    local pos, below = V.new(x + 1, 0, z), V.new(x + 1, -1, z)
    core.load_area(V.offset(pos, -3, -2, -2), V.offset(pos, 3, 3, 2))
    player:set_pos(V.new(x - 1, 0, z))
    player:set_look_horizontal(math.pi / 2)
    core.set_node(below, {name = "default:stone"})
    local stack = station_def.on_place(ItemStack(station_node), player, {type = "node", under = below, above = pos})
    assert(stack:is_empty() and core.get_node(pos).param2 == 1, "station placement")
    return assert(api.get_station_at(pos, {player = player}))
end

core.show_formspec = function(name, formname, spec)
    if name == driver then
        form, rendered = formname, spec
        if native_suite and spec:find(";create;", 1, true) then log("NATIVE editor") end
        if native_suite and spec:find(";route;", 1, true) then log("NATIVE locomotive") end
        if native_suite and spec:find(";assign_timetable;", 1, true) then log("NATIVE route") end
    end
    return original_show(name, formname, spec)
end

local function submit(player, fields, token)
    for _, callback in ipairs(core.registered_on_player_receive_fields) do
        if callback(player, token or form, fields) then return end
    end
    error("unhandled formspec")
end

local function station_form(player, s)
    player:set_pos(V.offset(s.pos, 2, 0, 0))
    station_def.on_rightclick(s.pos, core.get_node(s.pos), player, ItemStack(""))
    assert(rendered:find("Station name", 1, true))
end

local function saved()
    return assert(core.parse_json(fault.read("railway:v1")))
end

local function expect_error(value, reason, expected)
    assert(not value and reason == expected, tostring(value) .. " / " .. tostring(reason) .. " expected " .. expected)
end

local function stop(station, kind, value)
    return {station = station.id, service = {mode = kind or "automatic", seconds = value}}
end

local function fuel(engine)
    local v = assert(api.get_vehicle(engine))
    return v.fuel + v.fuel_credit
end

local function add_train(player, kind, route, distance, direction, amount)
    local engine, train = api.create_vehicle(kind, {
        route_id = route, distance = distance, direction = direction, orientation = direction,
    }, {player = player})
    assert(engine, train)
    local moved, reason = api.change_fuel(engine, amount,
        {player = player, generation = api.get_vehicle(engine).generation}, true)
    assert(moved == amount, reason)
    return engine, train
end

local function stats()
    local s = api.get_statistics()
    local reports = {median_us = s.median_us, p95_us = s.p95_us, worst_us = s.worst_callback_us,
        geometry_work = s.geometry.work, movement_substeps = s.substeps,
        timetable_visits = s.timetables.visits, arrivals = s.timetables.arrivals,
        departures = s.timetables.departures, timetable_worst_us = s.timetables.worst_callback_us,
        compilation_us = s.routes.compilation_us, rail_checks = s.routes.track_checks,
        data_requests = s.routes.load_requests, data_loads = s.maploading.loads,
        activation_requests = s.passengers.activation_requests, pending_data = s.maploading.owners,
        activation_leases = luantorio.maploading.get_statistics().active}
    log("STATS " .. core.write_json(reports))
end

local function first(player)
    local context = {player = player}
    local a, b, skip, c, d = place(player, 0, 0), place(player, 10, 0), place(player, 14, 0),
        place(player, 20, 0), place(player, 30, 0)
    local outpost = place(player, 1, 96)
    local label = "Путь [A;B], #1"
    station_form(player, b)
    submit(player, {rename = true, station_name = label})
    station_form(player, c)
    submit(player, {rename = true, station_name = label})
    if native_suite then
        log("NATIVE station")
        wait_for(function() return rendered:find("Railway Timetables", 1, true) end, 35, "native editor button")
    else
        submit(player, {timetables = true})
    end
    assert(rendered:find("Railway Timetables", 1, true))
    local expired = form
    if native_suite then
        wait_for(function() return #api.list_timetables(context) == 1 end, 35, "native creation")
        local native = api.list_timetables(context)[1]
        assert(native.name == "Native timetable")
        submit(player, {save = true, timetable_name = label})
    else
        submit(player, {create = true, timetable_name = label})
    end
    submit(player, {create = true, timetable_name = "Stale"}, expired)
    local rows = api.list_timetables(context)
    assert(#rows == 1 and rows[1].name == label and rendered:find(core.formspec_escape(label), 1, true))
    assert(rendered:find(core.formspec_escape("(1,0,10)"), 1, true))
    assert(rendered:find(core.formspec_escape("(1,0,20)"), 1, true))
    local id = rows[1].id
    local function record() return assert(api.get_timetable(id, context)) end
    local function save(changes)
        return api.update_timetable(id, record().revision, changes, context)
    end
    local function station_row(station)
        for i, s in ipairs(api.list_stations(context)) do if s.id == station.id then return i end end
        error("station row missing")
    end
    for _, station in ipairs({b, d, a, c, skip}) do
        submit(player, {station_pick = "CHG:" .. station_row(station)})
        submit(player, {add = true})
    end
    submit(player, {stop_pick = "CHG:2"})
    submit(player, {down = true})
    submit(player, {stop_pick = "CHG:5"})
    submit(player, {remove = true})
    submit(player, {stop_pick = "CHG:1"})
    submit(player, {timetable_condition = "3"})
    submit(player, {timetable_condition = "3", condition_value = "5", set_condition = true})
    submit(player, {save = true, timetable_mode = "2"})
    local draft = record()
    assert(draft.mode == "repeat_trip" and #draft.stops == 4 and draft.stops[1].station == b.id
        and draft.stops[2].station == a.id and draft.stops[3].station == d.id and draft.stops[4].station == c.id)
    assert(draft.stops[1].service.seconds == 5 and draft.stops[2].service.mode == "automatic")
    draft.stops[1].station = outpost.id
    assert(record().stops[1].station == b.id)
    local function denied(changes, reason)
        local result, actual = save(changes)
        expect_error(result, actual, reason)
    end
    denied({stops = {stop(a), stop(a)}}, "duplicate_timetable_stop")
    denied({stops = {stop(a, "minimum", 3601), stop(b)}}, "invalid_timetable_wait")
    denied({stops = {{station = a.id, service = {mode = "minimum", seconds = 1, timeout = 5}}, stop(b)}}, "invalid_timetable_stop")
    assert(save({stops = {stop(a, "minimum", 3600), stop(outpost)}}))
    local function await_job(job)
        return wait_for(function()
            local state = assert(api.get_route_job(job))
            if state.state == "completed" or state.state == "rejected" then return state end
        end, 16, "compilation")
    end
    local job = assert(api.compile_timetable(id, record().revision, context))
    assert(api.cancel_timetable_compile(id, record().revision, context))
    assert(api.get_route_job(job).state == "cancelled")
    job = assert(api.compile_timetable(id, record().revision, context))
    assert(await_job(job).reason == "endpoint_unreachable")
    assert(save({stops = {stop(b, "minimum", 5), stop(a, "minimum", 0), stop(d, "minimum", 0), stop(c, "minimum", 0)}}))
    job = assert(api.compile_timetable(id, record().revision, context))
    local result = await_job(job)
    assert(result.state == "completed", result.reason)
    local compiled = record()
    local route_id = compiled.compiled.route
    local path = api.get_route(route_id)
    assert(path.length == 30 and #path.positions == 31)
    local manual_job = assert(api.request_route(path.positions[1], path.positions[#path.positions], context))
    local manual = assert(await_job(manual_job).route_id)
    local summary = api.get_route(route_id, true)
    assert(summary.start.z == 0 or summary.start.z == 30)
    for _, ref in ipairs(compiled.compiled.stations) do
        assert(V.equals(path.positions[ref.index], assert(api.get_station(ref.id, context)).rail))
    end
    local broken = V.new(0, 0, 23)
    core.set_node(broken, {name = "air"})
    job = assert(api.compile_timetable(id, compiled.revision, context))
    assert(await_job(job).state == "rejected" and record().compiled.route == route_id)
    set_rail(23, 0)
    local removed, reason = api.release_route(route_id, context)
    expect_error(removed, reason, "route_in_use")
    core.load_area(V.new(89, -3, -3), V.new(104, 5, 9))
    for z = 0, 5 do set_rail(z, 100) end
    for x = 97, 99 do set_rail(0, x); set_rail(5, x) end
    local other_side = place(player, 3, 100)
    local loop = assert(api.create_timetable("Unsupported loop", context))
    assert(api.update_timetable(loop, 1, {stops = {stop(outpost), stop(other_side)}}, context))
    assert(await_job(assert(api.compile_timetable(loop, 2, context))).reason == "route_loop")
    assert(api.delete_timetable(loop, 2, context))
    for z = 0, 4 do set_rail(z, 91) end
    local _, unrelated = api.create_vehicle(coal, {position = V.new(91, 0, 2)}, context)
    assert(api.get_consist(unrelated))
    local assigned, denied = api.assign_timetable(unrelated, id, compiled.revision, context)
    expect_error(assigned, denied, "route_alignment")
    log("RESULT editor, stable duplicate names, cancellation, disconnected and closed tracks, preserved path and alignment rejection")

    player:set_pos(V.new(5, 0, 10))
    local first_ref = compiled.compiled.stations[1]
    local first_distance = path.distances[first_ref.index]
    local v, g = add_train(player, coal, manual, first_distance - .55, -1, 7500)
    local v2, g2 = add_train(player, coal, route_id, first_distance + 2.5, 1, 7500)
    if native_suite then
        local engine = api.get_vehicle(v)
        local train = api.get_consist(g)
        local engine_route = api.get_route(train.route)
        local z = engine_route.positions[1].z
            + (engine_route.positions[1].z < engine_route.positions[2].z and 1 or -1) * train.distance
        core.close_formspec(driver, form)
        player:set_pos(V.new(2.5, 0, z))
        player:set_look_horizontal(math.pi / 2)
        player:set_look_vertical(math.atan(1.25 / 2.5))
        pause(.7)
        assert(api.get_vehicle(v).id == engine.id)
        log("NATIVE look_at_engine")
        wait_for(function() return api.get_consist(g).timetable end, 35, "native timetable assignment")
    else
        assert(api.assign_timetable(g, id, compiled.revision, context))
    end
    assert(api.assign_timetable(g2, id, compiled.revision, context))
    assert(api.get_consist(g).route == route_id and api.get_consist(g2).route == route_id)
    local initial_distance, initial_second_distance = api.get_consist(g).distance, api.get_consist(g2).distance
    assert(luantorio.storage.insert(b.pos, "default:coal_lump", 2, V.offset(b.pos, 1, 0, 0)) == 0)
    if native_suite then
        log("NATIVE start_ready")
        wait_for(function() return api.get_consist(g).timetable.enabled end, 15, "native automatic Start")
    else
        assert(api.start_timetable(g, context))
    end
    wait_for(function() return api.get_consist(g).timetable.phase == "docked" end, 7, "exact initial docking")
    assert(api.start_timetable(g2, context))
    wait_for(function()
        local state = api.get_timetable_status(g2, context)
        return state.phase == "docked" and state.reason == "station_contended"
    end, 10, "independent trains contending")
    assert(api.get_consist(g2).timetable.seconds == 5)
    assert(fuel(v2) < 7500 and fuel(v) == 7900)
    local changed, why = save({mode = "shuttle"})
    expect_error(changed, why, "pause_timetable_first")
    assert(save({name = "Путь [renamed]"}))
    assert(api.get_timetable_status(g, context).name == "Путь [renamed]")
    assert(api.pause_timetable(g, context))
    local remaining = api.get_consist(g).timetable.seconds
    pause(.45)
    assert(remaining == api.get_consist(g).timetable.seconds)
    assert(api.start_timetable(g, context))
    core.load_area(V.new(-2, -3, -2), V.new(3, 5, 15))
    wait_for(function() return api.get_station(b.id, context).consist == g end, 5, "resumed claim")
    fault.set_mode("before")
    local departed, rejected = api.depart_timetable_stop(g, context)
    expect_error(departed, rejected, "checkpoint_failed")
    assert(api.get_consist(g).timetable.index == 1 and api.get_consist(g).station_arrival.station == b.id)
    assert(api.depart_timetable_stop(g, context))
    wait_for(function() return api.get_status(g).speed > .7 end, 7, "automatic movement")
    assert(api.request_stop(g, context))
    wait_for(function() return api.get_status(g).speed == 0 end, 7, "service braking")
    local aborted = api.get_consist(g)
    pause(.4)
    assert(not aborted.timetable.enabled and aborted.timetable.index == 2 and aborted.timetable.phase == "traveling")
    assert(api.get_consist(g).distance == aborted.distance)
    assert(api.start_timetable(g, context))
    wait_for(function() return api.get_status(g).speed > .35 end, 7, "same leg resumed")
    assert(api.pause_timetable(g2, context))
    local g2_before = api.get_consist(g2)
    if g2_before.station_arrival then assert(api.release_station_service(g2, context)) end
    local start = api.get_consist(g)
    log("RESULT shared path, exact docking, contention, timed pause, override rollback and interrupted-leg resume")

    -- Shut down during an active leg. A second boot continues without a player
    -- until the fixture has seen two full cycles and measured the resource deltas.
    storage:set_string("restart", assert(core.write_json({
        g = g, v = v, g2 = g2, v2 = v2, pause = g2_before.timetable.seconds, id = id,
        start = start.distance, direction = start.direction, leg = start.timetable.leg, fuel = fuel(v),
        initial = initial_distance, initial_second = initial_second_distance,
        ref = compiled.compiled.stations, route = route_id, manual = manual, stations = {a, b, skip, c, d},
    })))
    stats()
    log("PASS first")
    core.request_shutdown("Timetable persistence checkpoint", false, 0)
end

local function matrix(player)
    local context = {player = player}
    local a, b, c = place(player, 0, 0), place(player, 14, 0), place(player, 30, 0)
    local x, near_end, far_end = place(player, 0, 32), place(player, 8, 32), place(player, 45, 32)

    local function await_job(job)
        return wait_for(function()
            local state = assert(api.get_route_job(job))
            assert(state.state ~= "rejected", state.reason)
            return state.route_id
        end, 16, "matrix compilation")
    end

    local function new_timetable(name, mode, stops)
        local id = assert(api.create_timetable(name, context))
        assert(api.update_timetable(id, 1, {mode = mode, stops = stops}, context))
        local route = await_job(assert(api.compile_timetable(id, 2, context)))
        return assert(api.get_timetable(id, context)), route
    end

    local function access(v)
        return {player = player, generation = api.get_vehicle(v).generation}
    end

    local function service(g, index, reason)
        return wait_for(function()
            local state = assert(api.get_timetable_status(g, context))
            if not state.enabled then error(tostring(state.reason)) end
            return state.phase == "docked" and state.index == index and (not reason or state.reason == reason) and state
        end, 20, "docked stop " .. index .. " " .. tostring(reason))
    end

    local timetable, path = new_timetable("Single freight", "single",
        {stop(b, "minimum", 2), stop(a, "minimum", 2), stop(b, "minimum", 1), stop(c, "minimum", 60)})
    local manual = await_job(assert(api.request_route(a.rail, c.rail, context)))
    player:set_pos(V.new(5, 0, 12))
    local function load_cargo_area()
        core.load_area(V.new(-3, -3, -3), V.new(4, 4, 33))
    end
    load_cargo_area()
    local engine, g = add_train(player, bio, manual, 11, 1, 9900)
    local ok, reason = api.assign_timetable(g, timetable.id, timetable.revision, context)
    assert(ok, reason)
    local freight = assert(api.create_coupled_vehicle("luantorio:minecart_t1", engine, "tail", access(engine)))
    local seat = assert(api.create_coupled_vehicle("luantorio:passenger_minecart", engine, "tail", access(engine)))
    assert(api.assign_timetable(g, timetable.id, timetable.revision, context))
    assert(api.start_timetable(g, context))
    service(g, 1, "timetable_time")
    load_cargo_area()
    local quality = ItemStack("default:pick_steel")
    quality:set_wear(1719)
    quality:get_meta():set_string("manifest", "Rust [44]")
    assert(api.insert_stack(freight, quality, access(engine)):is_empty())
    pause(.25)
    load_cargo_area()
    assert(api.get_consist(g).timetable.index == 1)
    local contents = assert(api.get_inventory_snapshot(freight, access(engine)))
    assert(contents[1]:equals(quality))
    for i = 2, #contents do
        local bulk = ItemStack("default:stone")
        bulk:set_count(bulk:get_stack_max())
        bulk:get_meta():set_int("batch", i)
        assert(api.insert_stack(freight, bulk, access(engine)):is_empty())
    end
    service(g, 2, "timetable_time")
    load_cargo_area()
    for slot = 2, #contents do assert(api.extract_stack(freight, slot, 99, access(engine))) end
    pause(.3)
    load_cargo_area()
    assert(api.get_consist(g).timetable.index == 2, "custom cargo is still present")
    local recovered = assert(api.extract_stack(freight, 1, 1, access(engine)))
    assert(recovered:equals(quality))
    service(g, 3, "timetable_time")
    load_cargo_area()
    local before = fuel(engine)
    assert(before < 10000 and before % 1 ~= 0)
    assert(api.change_fuel(engine, 200, access(engine), true) == 200)
    service(g, 4, "timetable_time")
    load_cargo_area()
    assert(api.depart_timetable_stop(g, context))
    assert(api.get_timetable_status(g, context).phase == "completed")
    pause(.35)
    assert(api.get_consist(g).speed == 0 and not api.get_consist(g).station_arrival)
    assert(api.start_timetable(g, context) == nil)
    assert(api.get_consist(g).route == path and api.get_vehicle(seat).consist_id == g)
    log("RESULT Biofuel single journey with repeated station, exact mixed cargo limits, fractional fuel and explicit departure")

    local shuttle, wide = new_timetable("Eight wagons", "shuttle", {stop(x, "minimum", 0), stop(far_end, "minimum", 0)})
    local short = new_timetable("Too close", "shuttle", {stop(x, "minimum", 0), stop(near_end, "minimum", 0), stop(far_end, "minimum", 0)})
    local wide_route = api.get_route(wide)
    local direction = wide_route.positions[1].z < wide_route.positions[#wide_route.positions].z and 1 or -1
    player:set_pos(V.new(36, 0, 20))
    core.load_area(V.new(26, -3, 0), V.new(37, 4, 28))
    local big, group = add_train(player, bio, wide, direction == 1 and 20 or 25, direction, 15000)
    for i = 1, 8 do
        local kind = i % 2 == 0 and "luantorio:passenger_minecart" or "luantorio:minecart_t2"
        assert(api.create_coupled_vehicle(kind, big, "tail", access(big)))
    end
    ok, reason = api.assign_timetable(group, short.id, short.revision, context)
    expect_error(ok, reason, "timetable_spacing")
    assert(api.assign_timetable(group, shuttle.id, shuttle.revision, context))
    assert(api.start_timetable(group, context))
    local pending = api.create_coupled_vehicle("luantorio:minecart_t1", big, "tail", access(big))
    assert(pending == nil)
    local first_leg = 1
    wait_for(function()
        local state = api.get_timetable_status(group, context)
        assert(state.enabled, state.reason)
        if state.leg == first_leg and state.phase == "docked" then
            assert(state.index == (first_leg % 2 == 1 and 1 or 2))
            first_leg = first_leg + 1
        end
        return first_leg == 4
    end, 42, "maximum-length two-station shuttle")
    assert(api.pause_timetable(group, context))
    wait_for(function() return api.get_consist(group).speed == 0 end, 8, "shuttle brake")
    local one, two = api.uncouple(group, 4, context)
    assert(one and two)
    local locomotive_group = api.get_vehicle(big).consist_id
    local detached = locomotive_group == one and two or one
    assert(not api.get_consist(detached).timetable)
    assert(api.get_consist(locomotive_group).timetable and not api.get_consist(locomotive_group).timetable.enabled)
    log("RESULT maximum-length shuttle, insufficient spacing and paused assignment follows the locomotive after splitting")

    local destination = assert(api.get_station_at(far_end.pos, context))
    player:set_pos(V.offset(destination.pos, 2, 0, 0))
    assert(api.rotate_station(destination.pos, player))
    ok, reason = api.start_timetable(locomotive_group, context)
    expect_error(ok, reason, "station_revision_changed")
    for _ = 1, 3 do assert(api.rotate_station(destination.pos, player)) end
    local refresh = assert(api.compile_timetable(shuttle.id, shuttle.revision, context))
    assert(await_job(refresh) ~= wide)
    ok, reason = api.start_timetable(locomotive_group, context)
    expect_error(ok, reason, "stale_timetable_assignment")
    assert(station_def.on_dig(destination.pos, core.get_node(destination.pos), player))
    local replacement = place(player, 45, 32)
    assert(replacement.id ~= destination.id and not api.get_timetable(shuttle.id, context).executable)
    local latest = assert(api.get_timetable(shuttle.id, context))
    local unused = latest.compiled.route
    assert(api.delete_timetable(latest.id, latest.revision, context))
    wait_for(function() return not api.get_route(unused) end, 5, "retired timetable path collected")
    assert(api.get_route(wide) and api.get_route(manual))
    log("RESULT rotation, recompile fencing, deletion/replacement and shared route cleanup")
    local extra = place(player, 23, 0)
    local runners = {}
    local function prepare(name, stops, position, mode, kind, amount)
        local record, route_id = new_timetable(name, mode or "shuttle", stops)
        local route = assert(api.get_route(route_id))
        local delta = route.positions[2].z - route.positions[1].z
        local distance = math.abs(position - route.positions[1].z)
        local direction = delta > 0 and 1 or -1
        local location = V.new(route.positions[1].x + 4, 0, position)
        player:set_pos(location)
        core.load_area(V.offset(location, -7, -3, -5), V.offset(location, 1, 4, 5))
        local v, id = add_train(player, kind or bio, route_id, distance, direction, amount or 5000)
        assert(api.assign_timetable(id, record.id, record.revision, context))
        if mode then assert(api.start_timetable(id, context)) end
        return id, v, record
    end

    local three = prepare("Three-station shuttle", {stop(a, "minimum", 0), stop(b, "minimum", 0), stop(c, "minimum", 0)}, 4)
    local four = prepare("Four-station shuttle",
        {stop(a, "minimum", 0), stop(b, "minimum", 0), stop(extra, "minimum", 0), stop(c, "minimum", 0)}, 8)
    runners[three] = {expected = {1, 2, 3, 2, 1}, i = 1}
    runners[four] = {expected = {1, 2, 3, 4, 3, 2, 1}, i = 1}
    assert(api.start_timetable(three, context))
    assert(api.start_timetable(four, context))
    wait_for(function()
        for id, runner in pairs(runners) do
            local t = api.get_timetable_status(id, context)
            if runner.i <= #runner.expected then
                assert(t.enabled, t.reason)
                if t.leg == runner.i and t.phase == "docked" then
                    assert(t.index == runner.expected[runner.i])
                    runner.i = runner.i + 1
                    if runner.i > #runner.expected then
                        assert(api.pause_timetable(id, context))
                        assert(api.release_station_service(id, context))
                    end
                end
            end
        end
        return runners[three].i == 6 and runners[four].i == 8
    end, 50, "three- and four-station shuttle")
    core.load_area(V.new(-3, -3, -3), V.new(4, 4, 6))
    local before_reset = api.get_consist(three)
    assert(api.reset_timetable(three, context))
    local reset = api.get_consist(three)
    assert(reset.distance == before_reset.distance and reset.timetable.index == 1
        and reset.timetable.leg == 0 and not reset.timetable.enabled)
    assert(api.get_consist(four).timetable.leg == 7)
    assert(api.assign_route(three, manual, context) and not api.get_consist(three).timetable)
    log("RESULT three- and four-station shuttles with independent cursors and shared markers")

    local r1, r2 = place(player, 0, 80), place(player, 20, 80)
    assert(luantorio.storage.insert(r1.pos, "default:coal_lump", 2, V.offset(r1.pos, 1, 0, 0)) == 0)
    local refueling, coal_engine = prepare("Practical coal fullness",
        {stop(r1), stop(r2, "minimum", 60)}, 4, "single", coal, 7550)
    service(refueling, 1)
    local before_refuel = api.get_consist(refueling)
    local coal_balance = fuel(coal_engine)
    assert(coal_balance < 7550 and coal_balance % 1 ~= 0)
    local fueled = wait_for(function()
        local g = api.get_consist(refueling)
        return g.timetable.index == 2 and g
    end, 10, "practical full departure")
    local used = math.abs(fueled.distance - before_refuel.distance) * .60
    assert(math.abs(fuel(coal_engine) + used - coal_balance - 400) < 1e-8)
    assert(api.get_station(r1.id, context).coal == 1 and fuel(coal_engine) < 8000)
    log("RESULT Coal departed when another lump could not fit")

    local m1, m2 = place(player, 0, 16), place(player, 30, 16)
    local f1, f2 = place(player, 0, 48), place(player, 30, 48)
    local t1, t2 = place(player, 0, 64), place(player, 30, 64)
    local manual_wait = prepare("Manual restart", {stop(m1, "minimum", 60), stop(m2)}, .55, "single")
    local fuel_wait, fuel_engine = prepare("Fuel restart", {stop(f1, "minimum", 60), stop(f2)}, .55, "single")
    local timed_wait, _, timed = prepare("Timed restart", {stop(t1, "minimum", 60), stop(t2)}, .55, "single")
    local tr = api.get_route(timed.compiled.route)
    local z = tr.positions[1].z
    local tv, waiting = add_train(player, bio, tr.id, math.abs(z - 4), 1, 5000)
    assert(tv)
    assert(api.assign_timetable(waiting, timed.id, timed.revision, context))
    assert(api.start_timetable(waiting, context))
    service(manual_wait, 1, "timetable_time")
    service(fuel_wait, 1, "timetable_time")
    service(timed_wait, 1, "timetable_time")
    service(waiting, 1, "station_contended")
    storage:set_string("restart", assert(core.write_json({
        completed = g, manual = manual_wait, fuel = fuel_wait, fuel_engine = fuel_engine,
        balance = fuel(fuel_engine), timed = timed_wait, wait = api.get_consist(timed_wait).timetable.seconds,
        contended = waiting,
    })))
    stats()
    log("PASS first")
    core.request_shutdown("Timetable condition checkpoints", false, 0)
end

local function matrix_restart()
    local old = assert(core.parse_json(storage:get_string("restart")))
    local timed = api.get_consist(old.timed).timetable
    assert(timed.enabled and timed.phase == "docked" and math.abs(timed.seconds - old.wait) <= .25)
    local saved_wait = timed.seconds
    wait_for(function() return api.get_consist(old.timed).timetable.seconds < saved_wait end, 15, "restored timed service")
    local waiting = api.get_consist(old.contended)
    local manual = api.get_consist(old.manual)
    local fuel_state = api.get_consist(old.fuel)
    local completed = api.get_consist(old.completed)
    assert(waiting.timetable.enabled and waiting.timetable.index == 1
        and waiting.timetable.seconds == 60 and waiting.station_arrival)
    assert(manual.timetable.enabled and manual.timetable.phase == "docked" and manual.timetable.index == 1
        and manual.station_arrival)
    assert(fuel_state.timetable.enabled and fuel_state.timetable.phase == "docked" and fuel_state.timetable.index == 1
        and fuel_state.station_arrival and fuel(old.fuel_engine) == old.balance)
    assert(completed.timetable.phase == "completed" and not completed.timetable.enabled
        and completed.timetable.index == 4 and not completed.station_arrival and completed.speed == 0)
    assert(luantorio.maploading.get_statistics().active == 0)
    log("RESULT restored active timer, queued station service, minimum dwell at empty and incompatible stations, and completed journey")
    stats()
    log("PASS restart")
    core.request_shutdown("Timetable condition verification complete", false, 0)
end

local function fault_cases(player)
    local context = {player = player}
    local a, b = place(player, 0, 0), place(player, 30, 0)
    local id = assert(api.create_timetable("Recovery", context))
    assert(api.update_timetable(id, 1, {mode = "shuttle", stops = {stop(b, "minimum", 3), stop(a, "minimum", 60)}}, context))
    local job = assert(api.compile_timetable(id, 2, context))
    local route_id = wait_for(function()
        local result = api.get_route_job(job)
        assert(result.state ~= "rejected", result.reason)
        return result.route_id
    end, 16, "fault fixture route")
    local path = api.get_route(route_id)
    local direction = path.positions[1].z < path.positions[2].z and 1 or -1
    player:set_pos(V.new(2.4, 0, 13))
    core.load_area(V.new(-3, -3, 0), V.new(4, 5, 33))
    local engine, train = add_train(player, coal, route_id, 15, direction, 4500)
    local wagon = assert(api.create_coupled_vehicle("luantorio:passenger_minecart", engine, "tail",
        {player = player, generation = api.get_vehicle(engine).generation}))
    local tt = api.get_timetable(id, context)
    assert(api.assign_timetable(train, id, tt.revision, context))
    wait_for(function() return core.compare_block_status(V.new(0, 0, 13), "active") end, 6, "passenger projection")
    assert(api.board(player, wagon, "main", {player = player, generation = api.get_vehicle(wagon).generation}))
    assert(api.start_timetable(train, context))
    wait_for(function() return api.get_consist(train).speed > .7 end, 7, "rider on automatic leg")
    local traveling = api.get_consist(train)
    assert(traveling.timetable.index == 1 and traveling.timetable.leg == 1)
    core.disconnect_player(driver, "Reconnect into moving automatic service", false)
    wait_for(function()
        return not core.get_player_by_name(driver) and math.abs(api.get_consist(train).distance - traveling.distance) > .3
    end, 7, "offline rider moving")
    log("RECONNECT")
    player = wait_for(function() return core.get_player_by_name(driver) end, 18, "owner reconnect")
    context.player = player
    wait_for(function() return api.get_status(train).state == "restoring_passenger" end, 8, "restoration pause")
    assert(api.request_stop(train, context))
    wait_for(function() return api.get_passenger_seat(player) == wagon end, 10, "attached after Stop")
    local parked = api.get_consist(train)
    assert(parked.goal == traveling.goal and parked.timetable.index == 1 and parked.timetable.leg == 1)
    assert(not parked.timetable.enabled and not parked.station_arrival)
    pause(.45)
    assert(api.get_consist(train).distance == parked.distance)
    log("RESULT owner Stop during automatic rider restoration kept the expected leg and native seat")
    local obstruction = V.new(0, 0, 24)
    core.set_node(obstruction, {name = "air"})
    assert(api.start_timetable(train, context))
    wait_for(function() return not api.get_consist(train).timetable.enabled end, 20, "damaged track blocks travel")
    local blocked = api.get_consist(train)
    assert(blocked.timetable.index == 1 and not blocked.station_arrival and blocked.timetable.reason)
    set_rail(24, 0)
    assert(api.start_timetable(train, context))
    local function waiting_minimum()
        return wait_for(function()
            local state = assert(api.get_timetable_status(train, context))
            return state.phase == "docked" and state.reason == "timetable_time"
        end, 20, "serviced minimum stop")
    end
    waiting_minimum()
    local dock = api.get_consist(train)
    local began = core.get_us_time()
    assert(player:get_attach() and api.get_passenger_seat(player) == wagon)
    assert(api.request_exit(player, context))
    assert(not player:get_attach())
    assert(api.board(player, wagon, "main", {player = player, generation = api.get_vehicle(wagon).generation}))
    wait_for(function() return api.get_consist(train).speed > .1 end, 9, "automatic passenger departure")
    assert(core.get_us_time() - began >= 2.5e6 and api.get_consist(train).direction == -dock.direction)
    assert(player:get_attach() and api.get_passenger_seat(player) == wagon)
    log("RESULT passenger minimum dwell, exit, boarding, automatic departure and reversal")
    waiting_minimum()
    core.load_area(V.new(-3, -3, -2), V.new(4, 5, 33))
    protected_station = a.pos
    local ok, reason = api.depart_timetable_stop(train, context)
    expect_error(ok, reason, "protected")
    assert(api.get_consist(train).timetable.index == 2)
    protected_station = nil
    local privileges = core.get_player_privs(driver)
    local revoked = table.copy(privileges)
    revoked.interact = nil
    core.set_player_privs(driver, revoked)
    wait_for(function() return not api.get_consist(train).timetable.enabled end, 6, "revoked owner")
    assert(api.get_consist(train).timetable.reason == "owner_denied")
    core.set_player_privs(driver, privileges)
    assert(api.start_timetable(train, context))
    waiting_minimum()
    core.load_area(V.new(-3, -3, -2), V.new(4, 5, 33))
    fault.set_mode("third")
    ok, reason = api.depart_timetable_stop(train, context)
    expect_error(ok, reason, "ambiguous_checkpoint")
    assert(api.get_statistics().failure == "ambiguous_checkpoint")
    assert(api.get_consist(train).timetable.index == 2 and api.get_consist(train).station_arrival.station == a.id)
    assert(api.get_vehicle(engine).fuel > 175)
    assert(fault.read("railway:checkpoint_conflict") ~= "")
    log("RESULT track repair, protection, revoked privileges and ambiguous automatic departure")
    storage:set_string("restart", assert(core.write_json({train = train, id = id})))
    log("PASS first")
    core.request_shutdown("Timetable fault checkpoint", false, 0)
end

local function fault_restart()
    assert(api.get_statistics().failure == "ambiguous_checkpoint")
    assert(luantorio.maploading.get_statistics().active == 0)
    assert(fault.read("railway:checkpoint_conflict") ~= "")
    log("RESULT indeterminate dispatch stayed fenced after restart")
    log("PASS restart")
    core.request_shutdown("Timetable fault verification complete", false, 0)
end

local function restart()
    local old = assert(core.parse_json(storage:get_string("restart")))
    local initial = api.get_consist(old.g)
    assert(initial.timetable.enabled and initial.timetable.index == 2 and initial.timetable.leg == old.leg)
    assert(not api.get_consist(old.g2).timetable.enabled)
    local expected = {2, 3, 4, 1, 2, 3, 4, 1}
    local route = assert(api.get_route(old.route))
    local direction, previous, traveled, count = old.direction, old.start, 0, 0
    local last_leg = old.leg - 1
    local reversal_count = 0
    wait_for(function()
        local g = api.get_consist(old.g)
        assert(g.timetable.enabled, g.timetable.reason)
        local x = g.timetable
        if x.leg > last_leg and x.phase == "docked" then
            last_leg = x.leg
            count = count + 1
            assert(x.index == expected[count] and g.station_arrival.station == old.ref[x.index].id)
            local target = route.distances[old.ref[x.index].index] - .55 * g.direction
            assert(math.abs(target - g.distance) < 1e-8)
            traveled, previous = traveled + math.abs(g.distance - previous), g.distance
            if direction ~= g.direction then reversal_count = reversal_count + 1; direction = g.direction end
            return count == #expected
        end
    end, 135, "two offline repeat cycles")
    local coal_buffer = saved().stations[old.stations[2].id].coal * 400
    local all_distance = traveled + math.abs(old.start - old.initial)
        + math.abs(api.get_consist(old.g2).distance - old.initial_second)
    assert(math.abs(fuel(old.v) + fuel(old.v2) + coal_buffer - (15800 - all_distance * .60)) < 1e-6)
    assert(math.abs(fuel(old.v) - (old.fuel - traveled * .60)) < 1e-6,
        ("exact fuel balance traveled=%g before=%g after=%g"):format(traveled, old.fuel, fuel(old.v)))
    assert(api.get_consist(old.g2).timetable.seconds == old.pause)
    assert(not core.get_player_by_name(driver) and reversal_count >= 4
        and api.get_statistics().maploading.loads > 0)
    assert(luantorio.maploading.get_statistics().active == 0)
    log(("RESULT two unattended repeat cycles after restart, %g traveled, %.9f fuel spent, %d reversals"):format(
        traveled, old.fuel - fuel(old.v), reversal_count))
    stats()
    log("PASS restart")
    core.request_shutdown("Timetable verification complete", false, 0)
end

if core.settings:get_bool("railway_queue", false) then
    first, restart = dofile(core.get_modpath("timetable_fixture") .. "/queue.lua")(
        api, storage, place, add_train, stop, wait_for, pause, fuel, log, stats)
end

core.register_on_mods_loaded(function()
    if first_boot then
        local minp, maxp = V.new(-6, -4, -7), V.new(104, 7, 55)
        core.after(0, function()
            core.emerge_area(minp, maxp, function(_, _, left)
                if left ~= 0 then return end
                for z = 0, 35 do set_rail(z, 0) end
                for z = 0, 5 do set_rail(z, 96) end
                for z = 0, 48 do set_rail(z, 32) end
                if matrix_suite then
                    for _, x in ipairs({16, 48, 64, 80}) do
                        for z = 0, 34 do set_rail(z, x) end
                    end
                end
                core.set_node(V.new(5, -1, 10), {name = "default:stone"})
                log("READY " .. phase)
            end)
        end)
    else
        core.after(0, function()
            log("READY " .. phase)
            run(fault_suite and fault_restart or matrix_suite and matrix_restart or restart)
        end)
    end
end)

local started = false
core.register_on_joinplayer(function(player)
    if player:get_player_name() ~= driver or started then return end
    started = true
    player:set_physics_override({gravity = 0})
    if first_boot then
        local test = fault_suite and fault_cases or matrix_suite and matrix or first
        core.after(.45, function() run(function() test(player) end) end)
    end
end)
