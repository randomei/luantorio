local api = luantorio.railway
local V = vector
local path = core.get_modpath("railway_fixture")
local profiles = dofile(path .. "/profiles.lua")
local storage = core.get_mod_storage()
local suite = core.settings:get("railway_core_suite") or "native"
local layout = core.settings:get("railway_core_layout") or "grades"
local speed = tonumber(core.settings:get("railway_core_speed")) or 8
local grade_speed = tonumber(core.settings:get("railway_core_grade_speed")) or 4
local passenger_faults = core.settings:get_bool("railway_core_passenger_faults", false)
local passenger_only = core.settings:get_bool("railway_core_passenger_only", false)
local grade_exit = core.settings:get_bool("railway_core_grade_exit", false)
local production = (suite == "native" or suite == "faults")
    and core.settings:get_bool("railway_core_production_engine", false)
local coal = core.settings:get_bool("railway_core_coal_engine", false)
if suite == "shared" then
    dofile(path .. "/shared_test.lua")
    return
end
if suite == "geometry" then
    core.after(0, function()
        local profile = coal and luantorio.coal_rolling_stock
            or core.settings:get_bool("railway_core_production_engine", false) and luantorio.biofuel_rolling_stock
        dofile(path .. "/geometry_test.lua")(profile)
        core.request_shutdown("geometry test complete", false, 0)
    end)
    return
end

if suite == "native" then
    profiles.locomotive.propulsion.level = speed
    profiles.locomotive.propulsion.uphill = grade_speed
    profiles.locomotive.propulsion.downhill = grade_speed
    if speed == 16 then profiles.locomotive.propulsion.acceleration = 8 end
end
for _, def in pairs(profiles) do assert(api.register_vehicle(def)) end
if coal then
    profiles.locomotive = luantorio.coal_rolling_stock
elseif production then
    profiles.locomotive = luantorio.biofuel_rolling_stock
end
assert(not api.register_vehicle({id = "railway_fixture:invalid", version = 1, role = "wagon"}))

local function log(fmt, ...)
    core.log("action", "RAILWAY " .. fmt:format(...))
end

local function wait_for(check, done, seconds)
    local deadline = core.get_us_time() + (seconds or 35) * 1000000
    local function step()
        local result = check()
        if result then done(result); return end
        assert(core.get_us_time() < deadline, "timed out waiting for railway fixture")
        core.after(.1, step)
    end
    step()
end

local function owner()
    return core.get_player_by_name("rail_dispatch")
end

local function rider()
    return core.get_player_by_name("rail_rider")
end

local cargo_item = "default:steel_ingot"
local endpoint_name = "railway_fixture:locked_counter"
local endpoint_file = core.get_worldpath() .. "/railway_fixture_endpoint.json"
local function endpoint_state()
    local file = io.open(endpoint_file, "r")
    if not file then return {amount = 4800, identity = "fixture_bin_v1"} end
    local state = assert(core.parse_json(file:read("*a")))
    file:close()
    return state
end

local function save_endpoint(state)
    return core.safe_file_write(endpoint_file, core.write_json(state))
end

if suite == "faults" then
    assert(api.register_transfer_endpoint(endpoint_name, {
        lock = function(intent)
            local state = endpoint_state()
            if state.lock then return nil end
            state.lock = intent.id
            assert(save_endpoint(state))
            return state.identity
        end,
        read = function(intent)
            local state = endpoint_state()
            if (state.lock == intent.id or state.released == intent.id) and state.identity == intent.identity then
                return state.amount
            end
        end,
        apply = function(intent)
            local state = endpoint_state()
            if state.lock ~= intent.id or state.amount ~= intent.external_before or state.identity ~= intent.identity then
                return nil
            end
            state.amount = state.amount + intent.count
            assert(save_endpoint(state))
            error("injected failure after the external write")
        end,
        unlock = function(intent)
            local state = endpoint_state()
            if state.released == intent.id then return true end
            if state.lock ~= intent.id or state.identity ~= intent.identity then return nil end
            state.lock, state.released = nil, intent.id
            return save_endpoint(state)
        end,
    }))
end

local nodes, total = {}, 0
local x = -17
local z0, z1 = -12, suite == "native" and (speed == 16 and 104 or 77) or 163
local corner = 48
local function elev(z)
    if suite == "faults" and layout == "uphill" then return math.min(28, z - z0) end
    if suite ~= "native" or layout ~= "grades" then return 0 end
    return math.max(0, math.min(13, z - 14) - math.max(0, math.min(13, z - 35)))
end
for z = z0, z1 do
    local p = layout == "bend" and z > corner and V.new(x + z - corner, 0, corner) or V.new(x, elev(z), z)
    nodes[#nodes + 1] = p
    if #nodes > 1 then total = total + V.distance(p, nodes[#nodes - 1]) end
end

local function prepare(done)
    local reach = layout == "bend" and z1 - corner or 0
    local lo, hi = V.new(x - 6, -6, z0 - 4), V.new(x + 6 + reach, 19, z1 + 4)
    core.emerge_area(lo, hi, function(_, _, left)
        if left ~= 0 then return end
        core.after(0, function()
            local rocks, openings = {}, {}
            for i, p in ipairs(nodes) do
                local station = i < 10 or i > #nodes - 10
                local previous, following = nodes[i - 1], nodes[i + 1]
                local axis = previous and V.subtract(p, previous) or V.subtract(following, p)
                local level = V.new(axis.x, 0, axis.z)
                local normal = V.new(level.z, 0, -level.x)
                for lateral = -3, 3 do
                    local floor = V.add(V.offset(p, 0, -1, 0), V.multiply(normal, lateral))
                    rocks[core.hash_node_position(floor)] = floor
                end
                if suite == "native" and not station and not (grade_exit and axis.y ~= 0) then
                    local mode = axis.y == 1 and "tunnel_up" or axis.y == -1 and "tunnel_down" or "tunnel_horizontal"
                    local aim = V.offset(p, 0, axis.y == 1 and 0 or axis.y == -1 and 2 or 1, 0)
                    for _, node in ipairs(luantorio.drills.pattern(aim, V.multiply(level, -1), nil, mode, 2)) do
                        openings[core.hash_node_position(node)] = true
                    end
                    for lateral = -2, 2 do
                        for height = 0, 3 do
                            local rock = V.add(V.offset(p, 0, height, 0), V.multiply(normal, lateral))
                            rocks[core.hash_node_position(rock)] = rock
                        end
                    end
                    if layout == "bend" and math.abs(i - (corner - z0 + 1)) <= 2 then
                        for dx = -1, 1 do for dz = -1, 1 do for y = 0, 2 do
                            openings[core.hash_node_position(V.offset(p, dx, y, dz))] = true
                        end end end
                    end
                end
            end
            for _, p in ipairs(nodes) do openings[core.hash_node_position(V.offset(p, 0, -1, 0))] = nil end
            for hash, p in pairs(rocks) do
                if not openings[hash] then assert(core.set_node(p, {name = "default:stone"})) end
            end
            for i, p in ipairs(nodes) do
                local rail = i == 8 and "carts:powerrail" or i == #nodes - 7 and "carts:brakerail" or "carts:rail"
                assert(core.set_node(p, {name = rail}))
            end
            log("READY %s", suite)
            done()
        end)
    end)
end

local function request(player, done)
    assert(api.get_track(nodes[1]).name == "carts:rail")
    assert(not api.request_route({x = 0.5, y = 0, z = 0}, nodes[#nodes], {player = player}))
    local job = assert(api.request_route(nodes[1], nodes[#nodes], {player = player}))
    wait_for(function()
        local state = assert(api.get_route_job(job))
        assert(state.state ~= "rejected", state.reason)
        return state.state == "completed" and state.route_id
    end, function(route)
        local record = assert(api.get_route(route))
        assert(#record.positions == #nodes and math.abs(record.length - total) < 1e-8)
        record.positions[1].x = 0
        assert(api.get_route(route).positions[1].x == x)
        local metrics = assert(api.get_route_job(job))
        log("COMPILE rails=%d elapsed_us=%s bytes=%d", #nodes, tostring(metrics.elapsed_us), #core.write_json(record))
        done(route)
    end)
end

local function make_group(route, player, layout)
    local ctx = {player = player}
    local ids, groups = {}, {}
    for i, def in ipairs(layout) do
        ids[i], groups[i] = api.create_vehicle(def.id, {route_id = route, distance = .55 + (i - 1) * 1.95}, ctx)
        assert(ids[i], groups[i])
    end
    for i = 2, #ids do
        assert(api.couple(ids[i - 1], "front", ids[i], "rear", ctx))
    end
    local g = assert(api.get_consist(groups[1]))
    local _, latter = api.uncouple(g.id, #ids - 1, ctx)
    assert(latter and api.get_vehicle(ids[#ids]).consist_id == latter)
    assert(api.couple(ids[#ids - 1], "front", ids[#ids], "rear", ctx))
    return ids, groups[1]
end

local function load_resources(ids, player)
    local ctx = {player = player, generation = api.get_vehicle(ids[1]).generation}
    local customized = ItemStack(cargo_item .. " 2")
    customized:get_meta():set_string("railway_fixture", "custom")
    assert(api.insert_cargo(ids[2], customized, 2, ctx) == 0)
    local inserted, remaining = api.insert_cargo(ids[2], cargo_item, 540, ctx)
    assert(inserted == 512 and remaining == 28)
    assert(api.extract_cargo(ids[2], cargo_item, 419, ctx) == 419)
    assert(api.change_fuel(ids[1], 500, ctx) == 500)
end

local function arrived(group, target, keep, done)
    local max_speed = 0
    local shown_at = core.get_us_time()
    wait_for(function()
        local g = api.get_status(group)
        assert(g.state ~= "blocked" and g.state ~= "recovery", g.reason)
        assert(g.distance >= 0 and g.distance <= total)
        max_speed = math.max(max_speed, g.speed)
        if keep then keep() end
        if core.get_us_time() - shown_at > 10000000 then
            shown_at = core.get_us_time()
            local stats = api.get_statistics()
            log("PROGRESS %s distance=%.3f speed=%.3f state=%s reason=%s reads=%d data_loads=%d",
                suite, g.distance, g.speed, g.state, tostring(g.reason), stats.validation, stats.maploading.loads)
        end
        if g.state == "at_station" then
            assert(math.abs(g.distance - target) < 1e-8)
            log("ARRIVAL distance=%.6f speed=%.3f", g.distance, max_speed)
            return {max_speed = max_speed}
        end
    end, done, 100)
end

local function moving_grade_exit(group, ids, seat, a, b)
    local ctx = {player = a}
    assert(api.board(a, ids[3], seat, ctx))
    assert(api.board(b, ids[4], seat, {player = b}))
    assert(api.request_reverse(group, ctx))
    assert(api.request_departure(group, "end", ctx))
    local function on_grade(player, uphill, done)
        wait_for(function()
            local parent = assert(player:get_attach())
            local status = api.get_status(group)
            assert(status.state ~= "blocked" and status.state ~= "recovery", status.reason)
            local grade = parent:get_rotation().x
            local z = parent:get_pos().z
            return math.abs(grade) > .7 and (uphill and z > 18 and z < 22 or not uphill and z > 39 and z < 43)
                and status.speed >= 3.8 and status
        end, function(status)
            local ok, reason = api.request_exit(player, {player = player})
            assert(ok and not player:get_attach(), reason)
            assert(api.get_status(group).speed == status.speed)
            log("PASS moving_exit grade=%s speed=%.3f", uphill and "ascent" or "descent", status.speed)
            done()
        end)
    end
    on_grade(a, true, function()
        on_grade(b, false, function() core.request_shutdown("graded exit test complete", false, 0) end)
    end)
end

local function native(route, a, b)
    local ctx = {player = a}
    local legacy = core.settings:get_bool("railway_core_legacy_wagon", false)
    local wagon = legacy and profiles.passenger or {id = "luantorio:passenger_minecart"}
    local seat = legacy and "seat_1" or "main"
    local middle = passenger_only and wagon or profiles.freight
    local ids, group = make_group(route, a, {profiles.locomotive, middle, wagon, wagon})
    if passenger_only then
        assert(api.change_fuel(ids[1], 500, {player = a, generation = api.get_vehicle(ids[1]).generation}, true) == 500)
    else
        load_resources(ids, a)
    end
    assert(api.set_rider_access(group, b:get_player_name(), true, ctx))
    local denied = {player = b, generation = api.get_vehicle(ids[1]).generation}
    local changed, reason = api.change_fuel(ids[1], 400, denied, true)
    assert(changed == 0 and reason == "access_denied")
    local removed
    removed, reason = api.remove_vehicle(ids[1], denied)
    assert(not removed and reason == "access_denied")
    a:set_pos(V.new(x + 1, -.48, z0 + 4))
    b:set_pos(V.new(x + 1, -.48, z0 + 6))
    core.after(.6, function()
        local hp_a, hp_b = a:get_hp(), b:get_hp()
        assert(api.board(a, ids[3], seat, ctx))
        local ok, reason = api.board(b, ids[3], seat, {player = b})
        assert(not ok and reason == "seat_claimed")
        assert(api.board(b, ids[4], seat, {player = b}))
        local parent_a, _, relative_a = a:get_attach()
        local parent_b = b:get_attach()
        assert(parent_a and parent_b and parent_a ~= parent_b)
        assert(parent_a:get_luaentity().name == "luantorio:railway_projection")
        assert(parent_a:get_properties().visual == "mesh" and vector.length(relative_a) > 0)
        assert(api.request_departure(group, "end", ctx))
        assert(not api.uncouple(group, 1, ctx))
        local max_pitch, max_grade_speed = 0, 0
        local function keep()
            assert(a:get_attach() == parent_a and b:get_attach() == parent_b)
            assert(a:get_hp() == hp_a and b:get_hp() == hp_b)
            local props = a:get_properties()
            assert(math.abs(props.eye_height - .8) < 1e-5 and props.collisionbox[5] == 1)
            assert(api.get_cargo(ids[2])[cargo_item] == (not passenger_only and 93 or nil))
            local pitch = math.max(math.abs(parent_a:get_rotation().x), math.abs(parent_b:get_rotation().x))
            max_pitch = math.max(max_pitch, pitch)
            if pitch > .7 then max_grade_speed = math.max(max_grade_speed, api.get_status(group).speed) end
        end
        arrived(group, total - .55 - 3 * 1.95, keep, function(forward)
            assert(api.request_reverse(group, ctx))
            assert(api.request_departure(group, "start", ctx))
            arrived(group, .55, keep, function(reverse)
                local function finish(already_exited)
                    if not already_exited then
                        assert(api.request_exit(a, ctx))
                        assert(api.request_exit(b, {player = b}))
                    end
                    assert(not a:get_attach() and not b:get_attach())
                    assert(a:get_properties().collisionbox[5] > 1)
                    local engine, stats = api.get_vehicle(ids[1]), api.get_statistics()
                    local end_distance = total - .55 - 3 * 1.95
                    local used = 2 * (end_distance - .55)
                    if production or coal then
                        local record, group_record = api.get_route(route), api.get_consist(group)
                        used = 0
                        for _, vehicle in ipairs(group_record.vehicles) do
                            local rate = vehicle.id == ids[1] and (coal and .60 or .20) or (coal and .15 or .05)
                            for i = 1, #record.positions - 1 do
                                local lower = math.max(record.distances[i], .55 + vehicle.offset)
                                local upper = math.min(record.distances[i + 1], end_distance + vehicle.offset)
                                local round_trip = record.positions[i].y == record.positions[i + 1].y and 2 or 2.5
                                used = used + math.max(0, upper - lower) * rate * round_trip
                            end
                        end
                    end
                    assert(math.abs(engine.fuel + engine.fuel_credit - (500 - used)) < 1e-5)
                    if layout == "grades" then assert(max_pitch > .7) end
                    assert(math.max(forward.max_speed, reverse.max_speed) >= speed * .95)
                    log("PASS native layout=%s requested=%d peak=%.3f grade_peak=%.3f pitch_deg=%.2f hp=%d/%d cargo=%d p95_us=%d entities=%d",
                        layout, speed, math.max(forward.max_speed, reverse.max_speed), max_grade_speed, math.deg(max_pitch),
                        hp_a, hp_b, passenger_only and 0 or 93, stats.p95_us, stats.entity_count)
                    log("PASS metrics sweeps=%d work=%d attachment_checks=%d loads=%d activation_requests=%d",
                        stats.geometry.calls, stats.geometry.work, stats.passengers.attachment_checks,
                        stats.maploading.loads, stats.passengers.activation_requests)
                    if production or coal then log("PRODUCTION FUEL used=%.9f credit=%.9f", used, engine.fuel_credit) end
                    if grade_exit then
                        moving_grade_exit(group, ids, seat, a, b)
                    else
                        core.request_shutdown("railway test complete", false, 0)
                    end
                end
                if not passenger_faults then finish(); return end
                local check_protection = core.is_protected
                core.is_protected = function() return true end
                local ok, reason = api.request_exit(a, ctx)
                core.is_protected = check_protection
                assert(not ok and reason == "no_safe_exit" and a:get_attach() == parent_a)
                a:set_properties({eye_height = .9})
                assert(api.request_exit(a, ctx))
                assert(math.abs(a:get_properties().eye_height - .9) < 1e-5)
                local foreign = assert(core.add_entity(b:get_pos(), "luantorio:railway_projection"))
                b:set_attach(foreign, "", V.zero(), V.zero())
                wait_for(function() return api.get_status(group).reason == "attachment_lost" end, function()
                    ok, reason = api.request_exit(b, {player = b})
                    assert(not ok and reason == "external_attachment" and b:get_attach() == foreign)
                    b:set_detach()
                    foreign:remove()
                    assert(api.request_exit(b, {player = b}))
                    assert(not player_api.player_attached[b:get_player_name()])
                    assert(api.board(a, ids[3], seat, ctx))
                    a:set_hp(0)
                    assert(api.get_status(group).reason == "passenger_death")
                    assert(api.get_statistics().passengers.reservations == 0)
                    a:respawn()
                    wait_for(function() return a:get_hp() > 0 and not a:get_attach() end, function()
                        log("PASS passenger_faults blocked_exit foreign_parent cosmetic_restoration death_respawn")
                        finish(true)
                    end)
                end)
            end)
        end)
    end)
end

local function freight(route, a)
    local ctx = {player = a}
    local ids, group = make_group(route, a, {profiles.locomotive, profiles.freight, profiles.freight,
        profiles.freight, profiles.freight, profiles.freight, profiles.freight, profiles.freight, profiles.freight})
    load_resources(ids, a)
    a:set_pos(V.new(x + 3, -.48, z0 + 1))
    assert(api.request_departure(group, "end", ctx))
    wait_for(function()
        local g = api.get_status(group)
        assert(g.state ~= "blocked" and g.state ~= "recovery", g.reason)
        return g.distance > 8
    end, function()
        local g = api.get_status(group)
        storage:set_string("freight", core.write_json({ids = ids, group = group, distance = g.distance}))
        log("CHECKPOINT freight %.6f", g.distance)
        core.request_shutdown("restart freight", false, 0)
    end)
end

local function faults(route, a)
    local ctx = {player = a}
    local rate = coal and .75 or production and .25 or 1
    if (production or coal) and layout == "uphill" then rate = rate * 2 end
    local ids, group = make_group(route, a, {profiles.locomotive, profiles.freight})
    load_resources(ids, a)
    a:set_pos(V.new(x + 3, -.48, z0 + 1))
    local damaged = V.offset(nodes[3], 0, -1, 0)
    assert(api.request_departure(group, "end", ctx))
    assert(core.remove_node(damaged))
    wait_for(function()
        local g = api.get_status(group)
        if g.state == "blocked" then
            assert(g.reason == "missing_support" and g.distance == .55, g.reason)
            assert(api.get_vehicle(ids[1]).fuel == 500)
            return true
        end
    end, function()
        assert(core.set_node(damaged, {name = "default:stone"}))
        assert(api.request_departure(group, "end", ctx))
        wait_for(function() return api.get_status(group).speed >= (coal and 1.5 or 3) end, function()
            assert(api.request_stop(group, ctx))
            wait_for(function()
                local g = api.get_status(group)
                return g.state == "stopped" and g
            end, function(g)
                assert(g.distance > .55 and g.speed == 0)
                ctx.generation = g.generation
                local engine = api.get_vehicle(ids[1])
                local fuel, prepaid = engine.fuel, engine.fuel_credit
                assert(api.change_fuel(ids[1], -fuel, ctx) == -fuel)
                assert(api.change_fuel(ids[1], 1, ctx) == 1)
                assert(api.request_departure(group, "end", ctx))
                wait_for(function()
                    local state = api.get_status(group)
                    if state.state ~= "blocked" then return nil end
                    local travelled = state.distance - g.distance
                    assert(state.reason == "out_of_fuel" and travelled > 0)
                    local empty = api.get_vehicle(ids[1])
                    assert(empty.fuel == 0 and empty.fuel_credit < 1e-8)
                    assert(math.abs(travelled * rate - (1 + prepaid)) < 1e-8)
                    return state
                end, function(state)
                    core.after(.5, function()
                        local stopped = api.get_status(group)
                        assert(stopped.distance == state.distance and stopped.speed == 0
                            and stopped.reason == "out_of_fuel")
                        local snapshot = api.get_route(route)
                        local rail = 1
                        while snapshot.distances[rail + 1] <= state.distance + 1.95 do rail = rail + 1 end
                        local pos = V.offset(snapshot.positions[rail], 2, 0, 0)
                        local intent, reason = api.transfer_cargo(ids[2], endpoint_name, pos, cargo_item, 20, ctx)
                        assert(intent and reason == "checkpoint_pending", reason)
                        assert(not api.get_cargo(ids[2]) and endpoint_state().lock == intent)
                        local ok
                        ok, reason = api.reconcile_transfer(intent, "deliver", ctx)
                        assert(not ok and reason == "checkpoint_pending" and endpoint_state().amount == 4800, reason)
                        storage:set_string("faults", core.write_json({ids = ids, group = group, intent = intent, pos = pos}))
                        log("CHECKPOINT faults missing_support service_brake fuel_exhaustion transfer_fence")
                        core.request_shutdown("restart transfer fixture", false, 0)
                    end)
                end)
            end)
        end)
    end)
end

local checkpoint = storage:get_string("freight")
local saved = checkpoint ~= "" and core.parse_json(checkpoint)
local fault_checkpoint = storage:get_string("faults")
local saved_fault = fault_checkpoint ~= "" and core.parse_json(fault_checkpoint)
if suite == "freight" and saved then
    core.after(0, function()
        assert(math.abs(api.get_status(saved.group).distance - saved.distance) < .6)
        assert(#core.get_connected_players() == 0)
        arrived(saved.group, total - .55 - 8 * 1.95, function()
            assert(api.get_cargo(saved.ids[2])[cargo_item] == 93)
            assert(luantorio.maploading.get_statistics().active == 0)
        end, function()
            local stats = api.get_statistics()
            assert(stats.maploading.loads > 0)
            log("PASS freight cold_data_loads=%d active_leases=0 p95_us=%d", stats.maploading.loads, stats.p95_us)
            core.request_shutdown("railway test complete", false, 0)
        end)
    end)
elseif suite == "faults" and saved_fault then
    core.after(0, function()
        log("RECONCILE faults")
        wait_for(owner, function(a)
            core.load_area(saved_fault.pos)
            local ctx = {player = a, generation = api.get_vehicle(saved_fault.ids[2]).generation}
            local intent = assert(api.get_transfer_intent(saved_fault.intent, ctx))
            assert(intent.phase == "source_debited" and endpoint_state().amount == 4800)
            local ok, reason = api.reconcile_transfer(intent.id, "deliver", ctx)
            assert(not ok and reason == "ambiguous_transaction")
            assert(endpoint_state().lock == intent.id and endpoint_state().amount == 4820)
            assert(not api.get_cargo(saved_fault.ids[2]))
            assert(api.reconcile_transfer(intent.id, "deliver", ctx))
            assert(not endpoint_state().lock and api.get_cargo(saved_fault.ids[2])[cargo_item] == 73)
            assert(93 + 4800 == 73 + endpoint_state().amount)
            log("PASS faults transfer_total=%d", 73 + endpoint_state().amount)
            core.request_shutdown("railway fault test complete", false, 0)
        end)
    end)
else
    core.after(0, function()
        prepare(function()
            wait_for(function() return owner() and (suite ~= "native" or rider()) end, function()
                local a, b = owner(), rider()
                a:set_pos(V.new(x + 3, -.48, z0 + 1))
                if b then b:set_pos(V.new(x + 3, -.48, z0 + 3)) end
                core.after(.5, function()
                    request(a, function(route)
                        if suite == "native" then
                            native(route, a, b)
                        elseif suite == "faults" then
                            faults(route, a)
                        else
                            freight(route, a)
                        end
                    end)
                end)
            end, 45)
        end)
    end)
end
