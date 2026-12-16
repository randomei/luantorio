local railway, maploading = luantorio.railway, luantorio.maploading
local storage = core.get_mod_storage()
local coal = core.settings:get_bool("coal_locomotive_fixture", false)
local profile = coal and luantorio.coal_rolling_stock or luantorio.biofuel_rolling_stock
local fixture = core.get_modpath("biofuel_locomotive_fixture")
local wagon = dofile(fixture .. "/profiles.lua").freight
assert(railway.register_vehicle(wagon))
local minecarts = core.settings:get_bool("minecart_freight_fixture", false)
local bend = minecarts and core.settings:get_bool("minecart_bend_fixture", false)
local depth = tonumber(core.settings:get("biofuel_locomotive_test_depth")) or 512
local saved = storage:get_string("runs")
local runs = saved ~= "" and assert(core.parse_json(saved)) or {}
local restoring = next(runs) ~= nil
local checkpointing = false
local cargo = "default:steel_ingot"
local capacity = coal and 8000 or 20000
local cases = coal and {{1, 0}, {4, 0}, {1, depth}, {4, depth}, {4, depth * 2}}
    or {{1, depth}, {4, depth}, {8, depth * 2}}
if bend then cases = {{profile.max_wagons, 0}} end
local forceload, forced_calls = core.forceload_block, 0
core.forceload_block = function(...)
    forced_calls = forced_calls + 1
    return forceload(...)
end

local function log(message, ...)
    core.log("action", (coal and "COAL LOCOMOTIVE " or "BIOFUEL LOCOMOTIVE ") .. message:format(...))
end

local function wait_for(check, done)
    local function step()
        local result = check()
        if result then done(result) else core.after(.1, step) end
    end
    step()
end

local function read_fuel(id)
    local engine = assert(railway.get_vehicle(id))
    return engine.fuel + engine.fuel_credit, engine
end

local function close(actual, expected)
    assert(math.abs(actual - expected) < 1e-6, ("%.9f != %.9f"):format(actual, expected))
end

-- A deliberately independent reference integrates the distance on every
-- route edge for every vehicle and then evaluates the approved rates.
local function reference(route, group, engine, from, to)
    local grade_distance = {up = 0, down = 0, level = 0}
    local expectation = 0
    for _, v in ipairs(group.vehicles) do
        local distance = {up = 0, down = 0, level = 0}
        for i = 1, #route.distances - 1 do
            local left = math.max(route.distances[i], math.min(from, to) + v.offset)
            local right = math.min(route.distances[i + 1], math.max(from, to) + v.offset)
            local change = route.positions[i + 1].y - route.positions[i].y
            if from > to then change = -change end
            local kind = change > 0 and "up" or change < 0 and "down" or "level"
            distance[kind] = distance[kind] + math.max(0, right - left)
        end
        local rate = v.id == engine and (coal and .60 or .20) or (coal and .15 or .05)
        expectation = expectation + rate * (distance.level + 2 * distance.up + .5 * distance.down)
        if v.id == engine then grade_distance = distance end
    end
    return expectation, grade_distance
end

local function layout(index)
    local climb = cases[index][2]
    local rails, jobs = {}, {}
    local x = index * 32
    for z = 0, climb + 64 do
        rails[#rails + 1] = vector.new(x, math.max(0, math.min(climb, z - 32)), z)
    end
    if bend then
        for dx = 1, 24 do rails[#rails + 1] = vector.new(x + dx, 0, 64) end
    end
    for i = 1, #rails, 16 do
        local a, b = rails[i], rails[math.min(#rails, i + 15)]
        jobs[#jobs + 1] = {vector.offset(a, -4, -4, -3), vector.offset(b, 4, 4, 3)}
    end
    return rails, jobs
end

local function prepare(rails, jobs, done)
    local index = 1
    local function step()
        local bounds = jobs[index]
        if not bounds then
            if minecarts then
                local solids, openings = {}, {}
                for i = 2, #rails - 1 do
                    local p, previous = rails[i], rails[i - 1]
                    local axis = vector.subtract(p, previous)
                    local rise = axis.y
                    local mode = rise == 1 and "tunnel_up" or "tunnel_horizontal"
                    local start = vector.offset(p, 0, rise == 1 and 0 or 1, 0)
                    local aim = vector.new(-axis.x, 0, -axis.z)
                    for _, node in ipairs(luantorio.drills.pattern(start, aim, nil, mode, 2)) do
                        openings[core.hash_node_position(node)] = true
                    end
                    if i > 24 and i < #rails - 5 then
                        for offset = -2, 2 do
                            for y = 0, 3 do
                                local stone = vector.offset(p, -axis.z * offset, y, axis.x * offset)
                                solids[core.hash_node_position(stone)] = stone
                            end
                        end
                    end
                    if bend and math.abs(i - 65) <= 2 then
                        for dx = -1, 1 do
                            for dz = -1, 1 do
                                for y = 0, 2 do
                                    openings[core.hash_node_position(vector.offset(p, dx, y, dz))] = true
                                end
                            end
                        end
                    end
                end
                for hash, node in pairs(solids) do
                    if not openings[hash] then core.set_node(node, {name = "default:stone"}) end
                end
            end
            for i, p in ipairs(rails) do
                core.set_node(vector.offset(p, 0, -1, 0), {name = "default:stone"})
                core.set_node(p, {name = i <= 24 and "carts:powerrail" or "carts:rail"})
            end
            done()
            return
        end
        core.emerge_area(bounds[1], bounds[2], function(_, _, count)
            if count == 0 then index = index + 1; core.after(0, step) end
        end)
    end
    step()
end

local function consist(player, route, wagons)
    local ctx, ids, group, cargo_slots = {player = player}, {}, nil, minecarts and {}
    -- Place the engine at opposite ends of different trains. Its visual
    -- orientation is independent of route order and dispatch direction.
    local engine_index = wagons == 4 and wagons + 1 or 1
    for i = 1, wagons + 1 do
        local kind = i == engine_index and profile.id
            or minecarts and ("luantorio:minecart_t" .. (i % 2 + 1)) or wagon.id
        local id, next_group = railway.create_vehicle(kind, {
            route_id = route, distance = .75 + (i - 1) * 1.95, orientation = -1,
        }, ctx)
        assert(id, next_group)
        ids[i], group = id, group or next_group
    end
    for i = 2, #ids do assert(railway.couple(ids[i - 1], "rear", ids[i], "front", ctx)) end
    for i, id in ipairs(ids) do
        ctx.generation = assert(railway.get_vehicle(id)).generation
        if i ~= engine_index then
            assert(railway.insert_cargo(id, cargo, i, ctx) == i)
            if minecarts then
                local tool = ItemStack("default:pick_steel")
                tool:set_wear(i * 1234)
                tool:get_meta():set_string("manifest", "wagon " .. i)
                tool:get_meta():set_string("notes", "Keep\000intact")
                assert(railway.insert_stack(id, tool, ctx):is_empty())
                assert(railway.insert_stack(id, ItemStack("luantorio:ethanol_canister"), ctx):is_empty())
                cargo_slots[id] = railway.get_vehicle(id).cargo
            end
        end
    end
    local engine = ids[engine_index]
    assert(read_fuel(engine) == 0)
    assert(railway.change_fuel(engine, capacity, ctx, true) == capacity)
    if minecarts and wagons == profile.max_wagons then
        local before = assert(railway.get_consist(group))
        local rejected, reason = railway.create_coupled_vehicle("luantorio:minecart_t1", ids[#ids], "rear", ctx)
        assert(not rejected and reason == "consist_limit", reason)
        local unchanged = assert(railway.get_consist(group))
        assert(unchanged.distance == before.distance and unchanged.generation == before.generation
            and #unchanged.vehicles == #before.vehicles)
    end
    if coal and wagons == 4 then
        local fifth, detached = railway.create_vehicle(wagon.id, {
            route_id = route, distance = .75 + #ids * 1.95, orientation = -1,
        }, {player = player})
        assert(fifth, detached)
        local rejected, reason = railway.couple(ids[#ids], "rear", fifth, "front", {player = player})
        assert(not rejected and reason == "consist_limit", reason)
        assert(#railway.get_consist(group).vehicles == 5 and railway.get_vehicle(fifth).consist_id == detached)
        assert(railway.remove_vehicle(fifth, {player = player, generation = railway.get_vehicle(fifth).generation}))
    end
    assert(railway.assign_route(group, route, ctx))
    return {group = group, ids = ids, engine = engine, wagons = wagons, route = route,
        begin = railway.get_status(group).distance, waiting = 0, elapsed = 0, cargo_slots = cargo_slots}
end

local function check_resources(run, group, expected)
    close(capacity - read_fuel(run.engine), expected)
    for i, id in ipairs(run.ids) do
        if id ~= run.engine then
            assert(railway.get_cargo(id)[cargo] == i)
            if run.cargo_slots then
                local current, expected_slots = railway.get_vehicle(id).cargo, run.cargo_slots[id]
                assert(#current == #expected_slots)
                for slot, encoded in ipairs(expected_slots) do assert(current[slot] == encoded, "changed cargo slot") end
            end
        end
    end
    assert(group and group.speed <= (coal and 4.00001 or 8.00001))
end

local function operate(player)
    local route_data, finished = {}, 0
    local ctx = {player = player}
    local leg = {}
    for index, run in ipairs(runs) do
        route_data[index] = assert(railway.get_route(run.route))
        local group = assert(railway.get_consist(run.group))
        local from = run.turnaround or run.begin
        local outbound = run.turnaround and reference(route_data[index], group, run.engine, run.begin, from)
        local cost = reference(route_data[index], group, run.engine, from, group.distance)
        check_resources(run, group, (outbound or 0) + cost)
        leg[index] = {direction = run.turnaround and -1 or 1, from = from, outbound = outbound,
            max_speed = 0, finished = run.finished}
        if run.finished then finished = finished + 1 end
        if not restoring then assert(railway.request_departure(run.group, "end", ctx)) end
    end
    local last = core.get_us_time()
    local last_sample = last
    wait_for(function()
        local now = core.get_us_time()
        local dt = (now - last) / 1000000
        last = now
        local checkpoint = not restoring
        for i, run in ipairs(runs) do
            local state, route = leg[i], route_data[i]
            local g = assert(railway.get_consist(run.group))
            local status = assert(railway.get_status(run.group))
            assert(status.state ~= "blocked" and status.state ~= "recovery",
                ("wagons=%d distance=%.6f %s"):format(run.wagons, status.distance, tostring(status.reason)))
            if not state.finished then
                local cost, distances = reference(route, g, run.engine, state.from, g.distance)
                check_resources(run, g, (state.outbound or 0) + cost)
                state.max_speed = math.max(state.max_speed, g.speed)
                run.elapsed = run.elapsed + dt
                if status.reason == "waiting_for_map" then run.waiting = run.waiting + dt end
                if status.state == "at_station" then
                    local _, engine = read_fuel(run.engine)
                    log("LEG wagons=%d rise=%d direction=%d length=%.6f uphill=%.6f downhill=%.6f level=%.6f units=%.9f fuel=%d credit=%.17g max_speed=%.3f elapsed=%.3f waiting=%.3f",
                        run.wagons, cases[i][2], state.direction, math.abs(g.distance - state.from),
                        distances.up, distances.down, distances.level, cost, engine.fuel, engine.fuel_credit,
                        state.max_speed, run.elapsed, run.waiting)
                    run.elapsed, run.waiting = 0, 0
                    if state.direction == 1 then
                        state.direction, state.from, state.outbound = -1, g.distance, cost
                        run.turnaround = g.distance
                        -- The explicit dispatch at the endpoint needs its
                        -- existing blocks resident, even though its owner stayed below.
                        local p = route.positions[#route.positions]
                        core.load_area(vector.offset(p, bend and -22 or -4, -4, -22), vector.offset(p, 4, 4, 3))
                        assert(railway.request_reverse(run.group, ctx))
                        assert(railway.request_departure(run.group, "start", ctx))
                    else
                        state.finished = true
                        run.finished = true
                        finished = finished + 1
                    end
                end
            end
            checkpoint = checkpoint and g.distance > 22
        end
        assert(maploading.get_statistics().active == 0 and forced_calls == 0, "railway forced mapblock activation")
        if checkpoint then
            checkpointing = true
            log("CHECKPOINT loads=%d active_leases=0 forced_calls=%d", railway.get_statistics().maploading.loads,
                forced_calls)
            core.request_shutdown("orderly fuel checkpoint", false, 0)
            return true
        end
        if now - last_sample >= 5000000 or finished == #runs then
            storage:set_string("runs", core.write_json(runs))
            last_sample = now
        end
        return finished == #runs
    end, function()
        if finished == #runs then
            local stats = railway.get_statistics()
            log("MOTION PASS depth=%d loads=%d active_leases=0 forced_calls=%d median_us=%d p95_us=%d max_us=%d",
                depth, stats.maploading.loads, forced_calls, stats.median_us, stats.p95_us, stats.worst_callback_us)
            core.request_shutdown("locomotive fixture complete", false, 0)
        end
    end)
end

local function setup(player, index)
    local case = cases[index]
    if not case then
        core.after(2, function()
            for _, run in ipairs(runs) do
                assert(read_fuel(run.engine) == capacity and railway.get_status(run.group).distance == run.begin)
            end
            log("STATIONARY PASS two seconds with fuel and cargo")
            operate(player)
        end)
        return
    end
    local rails, jobs = layout(index)
    prepare(rails, jobs, function()
        local id = assert(railway.request_route(rails[1], rails[#rails], {player = player}))
        wait_for(function()
            local job = assert(railway.get_route_job(id))
            assert(job.state ~= "rejected", job.reason)
            return job.route_id
        end, function(route)
            local p = rails[1]
            core.load_area(vector.offset(p, -4, -4, -3), vector.offset(p, 4, 4, 22))
            runs[index] = consist(player, route, case[1])
            setup(player, index + 1)
        end)
    end)
end

core.register_on_shutdown(function()
    if not checkpointing then return end
    for _, run in ipairs(runs) do
        local _, engine = read_fuel(run.engine)
        run.checkpoint_units, run.checkpoint_credit = engine.fuel, engine.fuel_credit
    end
    storage:set_string("runs", core.write_json(runs))
end)

if restoring then
    core.register_on_mods_loaded(function()
        for _, run in ipairs(runs) do
            local _, engine = read_fuel(run.engine)
            assert(engine.fuel == run.checkpoint_units and engine.fuel_credit == run.checkpoint_credit,
                "orderly restart changed exact fuel balance")
        end
        log("RESTART PASS exact integer balance and fractional credit" .. (minecarts and " with slot inventories" or ""))
    end)
end

core.register_on_joinplayer(function(player)
    if player:get_player_name() ~= "biofuel_driver" then return end
    player:set_pos(vector.new(0, 8, 0))
    player:set_physics_override({gravity = 0})
    core.after(.3, function()
        if restoring then operate(player) else setup(player, 1) end
    end)
end)
