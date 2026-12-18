local api, V = luantorio.railway, vector
local fluid, network = luantorio.fluids, luantorio.fluid_network
local fault, storage = core._station_t2_test, core.get_mod_storage()
local T2, T1 = "luantorio:railway_station_t2", "luantorio:railway_station_t1"
local coal, bio = "default:coal_lump", "luantorio:biofuel_locomotive"
local empty, full = "luantorio:empty_fuel_canister", "luantorio:ethanol_canister"
local station, first = core.registered_nodes[T2], storage:get_string("phase") == ""
local uncertain = core.settings:get_bool("station_t2_uncertain", false)
local native = core.settings:get_bool("station_t2_native", false)
local capacity = core.settings:get_bool("station_t2_capacity", false)
local docked = core.settings:get_bool("station_t2_docked", false)
local receipt = core.settings:get_bool("station_t2_receipt", false)
local rail_uncertain = core.settings:get_bool("station_t2_rail_uncertain", false)
local intermediate = core.settings:get_bool("station_t2_intermediate", false)
local offline = core.settings:get_bool("station_t2_offline", false)
local driver, main = "station_t2_driver", V.new(1, 0, 20)
local form, rendered, native_forms = nil, nil, 0
local show = core.show_formspec
core.show_formspec = function(name, id, spec)
    if name == driver and id:find("luantorio:railway_station:", 1, true) == 1 then
        form, rendered = id, spec
        native_forms = native_forms + 1
    end
    return show(name, id, spec)
end

local function wait_for(check, seconds, label)
    local deadline = core.get_us_time() + (seconds or 9) * 1e6
    repeat
        local value = check()
        if value then return value end
        assert(core.get_us_time() < deadline, "timed out: " .. label)
        coroutine.yield()
    until false
end

local function pause(seconds)
    local end_at = core.get_us_time() + seconds * 1e6
    wait_for(function() return core.get_us_time() >= end_at end, seconds + 2, "pause")
end

local function log(s) core.log("action", "STATION T2 " .. s) end
local function state(player, pos)
    return assert(api.get_station_at(pos or main, {player = player}))
end
local function place(player, pos, facedir, kind)
    local below = V.offset(pos, 0, -1, 0)
    local back = core.facedir_to_dir(facedir)
    player:set_pos(V.subtract(pos, V.multiply(back, 2)))
    core.set_node(below, {name = "default:stone"})
    local result = core.registered_nodes[kind].on_place(ItemStack(kind), player,
        {type = "node", under = below, above = pos})
    assert(result:is_empty() and core.get_node(pos).param2 == facedir)
    return state(player, pos)
end

local function submit(player, fields)
    assert(form, "station formspec has not opened")
    for _, cb in ipairs(core.registered_on_player_receive_fields) do
        if cb(player, form, fields) then return end
    end
    error("unhandled station fields")
end

local function pipe_line(start, dir, count)
    for i = 0, count - 1 do core.set_node(V.add(start, V.multiply(dir, i)), {name = "luantorio:brass_pipe"}) end
    assert(network.rebuild(start))
    return wait_for(function() return network.ref(start) end, 5, "ready pipe network")
end

local function feed(pipe, id, count, player)
    local ref = assert(network.ref(pipe))
    assert(fluid.insert_ref(ref, id, count, {kind = "admin", player = player}) == 0)
end

local function load_scene()
    for _, x in ipairs({-16, 0, 16}) do
        for _, z in ipairs({-16, 0, 16, 32, 48}) do
            for _, y in ipairs({-16, 0}) do assert(core.forceload_block(V.new(x, y, z), true)) end
        end
    end
    core.load_area(V.new(-7, -3, -7), V.new(10, 4, 49))
end

local function full_capacity(player)
    local stop = place(player, main, 1, T2)
    local pipe = V.new(1, 0, 19)
    local tank = V.new(2, 0, 19)
    pipe_line(pipe, V.new(0, 0, -1), 2)
    core.set_node(tank, {name = "luantorio:fluid_tank", param2 = 1})
    luantorio.fluid_transfer.touch(tank)
    assert(fluid.insert(tank, "main", "ethanol", 6, {kind = "admin", player = player}) == 0)
    wait_for(function() return state(player).ethanol == 1 end, 6, "first upstream liter")
    local start = core.get_us_time()
    wait_for(function() return state(player).ethanol == 6 end, 8, "tank through pipe at 2 L/s")
    local upstream_seconds = (core.get_us_time() - start) / 1e6
    assert(upstream_seconds >= 2.2 and upstream_seconds <= 3.9, upstream_seconds)
    core.remove_node(tank)
    for x = 1, 11 do
        for z = 9, 18 do core.set_node(V.new(x, 0, z), {name = "luantorio:brass_pipe"}) end
    end
    assert(network.rebuild(pipe))
    feed(pipe, "ethanol", 200, player)
    wait_for(function() return state(player).ethanol == 8 end, 6, "first 2 L cycle")
    start = core.get_us_time()
    wait_for(function() return state(player).ethanol == 200 end, 70, "200 L station cap")
    local seconds = (core.get_us_time() - start) / 1e6
    assert(seconds >= 46 and seconds <= 63, seconds)
    pause(1)
    assert(state(player).ethanol == 200 and network.get_network(pipe).amount == 6)
    storage:set_string("expected", core.write_json({id = stop.id, ethanol = 200}))
    storage:set_string("phase", "capacity")
    log(("RESULT 5 L transferred in %.3f s from the tank; 192 L in %.3f s from the pipe"):format(upstream_seconds, seconds))
end

local function initial(player)
    local ctx = {player = player}
    local items = {"luantorio:reinforced_plate", "luantorio:brass_tube", "luantorio:reinforced_plate",
        "luantorio:bearing", T1, "luantorio:steel_impeller", "luantorio:reinforced_plate",
        "luantorio:fluid_tank", "luantorio:reinforced_plate"}
    for _, name in ipairs(items) do assert(core.registered_items[name], name) end
    local craft = core.get_craft_result({method = "normal", width = 3, items = items})
    assert(craft.item:get_name() == T2 and craft.item:get_count() == 1)
    assert(station.mesh == "luantorio_railway_station_t2.obj" and station.collision_box.fixed[4] == .5)
    for z = 0, 47 do
        core.set_node(V.new(0, -1, z), {name = "default:stone"})
        core.set_node(V.new(0, 0, z), {name = "carts:rail"})
    end
    local other = place(player, V.new(1, 0, 35), 1, T1)
    local stop = place(player, main, 1, T2)
    assert(stop.connected and stop.tier == 2 and stop.ethanol == 0 and stop.ethanol_capacity == 200)
    assert(not luantorio.energy.get_grid(main))
    local probe = V.new(5, 0, 20)
    place(player, probe, 0, T2)
    for facedir = 0, 3 do
        local node = core.get_node(probe)
        local back = core.facedir_to_dir(facedir)
        assert(node.param2 == facedir)
        local def = fluid.endpoint(probe)
        assert(V.equals(def.faces(probe, node)[1], V.new(back.z, 0, -back.x)))
        assert(api.rotate_station(probe, player))
    end
    assert(station.can_dig(probe, player) and station.on_dig(probe, core.get_node(probe), player))
    local back = V.new(1, 0, 0)
    local right = V.new(0, 0, -1)
    local pipe = V.add(main, right)
    local wrong = V.subtract(main, right)
    pipe_line(wrong, V.new(0, 0, 1), 1)
    feed(wrong, "ethanol", 2, player)
    pause(.6)
    assert(network.get_network(wrong).amount == 2 and state(player).ethanol == 0)
    pipe_line(pipe, V.new(1, 0, 0), 8)
    for _, id in ipairs({"water", "creosote"}) do
        feed(pipe, id, 2, player)
        pause(.6)
        assert(network.get_network(pipe).amount == 2 and state(player).ethanol == 0)
        assert(fluid.extract_ref(network.ref(pipe), id, 2, {kind = "admin", player = player}) == 2)
    end
    local protected = core.is_protected
    core.is_protected = function(pos, name)
        return V.equals(pos, pipe) or protected(pos, name)
    end
    feed(pipe, "ethanol", 2, player)
    pause(.6)
    assert(network.get_network(pipe).amount == 2 and state(player).ethanol == 0)
    core.is_protected = protected
    local endpoint = assert(fluid.endpoint(main))
    local stale = assert(endpoint.requests(main)[1])
    core.set_node(V.new(-1, 0, 20), {name = "default:stone"})
    player:set_pos(V.new(-1, .51, 20))
    for _ = 1, 4 do assert(api.rotate_station(main, player)) end
    assert(endpoint.commit_intake(main, stale.source, stale.target, 1) == 0)
    assert(network.get_network(pipe).amount == 2 and state(player).ethanol == 0)
    assert(fluid.extract_ref(network.ref(pipe), "ethanol", 2, {kind = "admin", player = player}) == 2)
    if receipt then
        fault.fault("railway:v1", function(saved)
            local old = fault.read("railway:v1").stations[stop.id]
            return old.intake and old.intake.credited and not saved.stations[stop.id].intake
        end, "repeat_before")
        feed(pipe, "ethanol", 2, player)
        wait_for(function() return fault.hits() > 0 end, 5, "receipt retirement rejection")
        assert(state(player).ethanol == 2 and state(player).ethanol_pending)
        assert(network.get_network(pipe).amount == 0 and not network.ref(pipe))
        storage:set_string("expected", core.write_json({id = stop.id}))
        storage:set_string("phase", "receipt")
        log("RESULT source receipt finished but railway intent retirement was rejected")
        return
    end
    fault.fault("fluid_networks", function(s)
        for _, item in pairs(s.networks) do if item.intake and not item.intake.finished then return true end end
    end, uncertain and "third" or "before")
    feed(pipe, "ethanol", 8, player)
    wait_for(function() return fault.hits() == 1 end, 5, "source fault")
    if uncertain then
        assert(state(player).ethanol == 0 and state(player).ethanol_pending)
        assert(not network.ref(pipe) and not station.can_dig(main, player))
        storage:set_string("phase", "uncertain")
        log("RESULT ambiguous pipe write fenced before credit")
        return
    end
    assert(state(player).ethanol == 0 and network.get_network(pipe).amount == 8)
    fault.fault("railway:v1", function(s)
        local intake = s.stations[stop.id].intake
        return intake and intake.credited
    end, "before")
    wait_for(function() return fault.hits() == 2 end, 5, "railway credit fault")
    local during = state(player)
    assert(network.get_network(pipe).amount == 6)
    assert((during.ethanol == 0 and during.ethanol_pending and not network.ref(pipe))
        or (during.ethanol == 2 and not during.ethanol_pending))
    wait_for(function() return state(player).ethanol == 8 and not state(player).ethanol_pending end, 6, "all pipe liters")
    assert(network.get_network(pipe).amount == 0)
    log("RESULT recipe, orientations, fluid guards and checkpoint rollback/retry")

    player:set_pos(V.new(-2, 0, 20))
    local inv = player:get_inventory()
    inv:set_stack("main", 1, empty)
    if native then
        -- Put the client on a supported observation platform. A zero-gravity
        -- teleport can retain the downward velocity from its previous spawn.
        local observer = V.new(-1, .51, 18)
        core.set_node(V.new(-1, 0, 18), {name = "default:stone"})
        player:set_physics_override({gravity = 1})
        player:set_pos(observer)
        player:set_look_horizontal(core.dir_to_yaw(V.new(1, 0, 1)))
        player:set_look_vertical(math.atan(1.6 / math.sqrt(8)))
        log("NATIVE aim")
        wait_for(function() return native_forms > 0 end, 24, "native right click")
    else
        station.on_rightclick(main, core.get_node(main), player, ItemStack(""))
    end
    assert(rendered:find("Ethanol", 1, true) and rendered:find("200", 1, true))
    if not native then
        local inventory_before = inv:get_list("main")
        local special = ItemStack(empty)
        special:get_meta():set_string("fixture", "keep")
        inv:set_stack("main", 1, special)
        submit(player, {fill_canister = true})
        assert(state(player).ethanol == 8 and inv:get_stack("main", 1):get_meta():get_string("fixture") == "keep")
        for i = 1, inv:get_size("main") do inv:set_stack("main", i, ItemStack("default:stone 99")) end
        inv:set_stack("main", 1, ItemStack(empty .. " 2"))
        submit(player, {fill_canister = true})
        assert(state(player).ethanol == 8 and inv:get_stack("main", 1):get_count() == 2)
        inv:set_list("main", inventory_before)
        fault.fault("railway:v1", function(saved) return saved.stations[stop.id].ethanol == 1200 end, "before")
        submit(player, {fill_canister = true})
        assert(state(player).ethanol == 8 and inv:get_stack("main", 1):get_name() == empty)
    end
    if native then
        log("NATIVE controls")
        wait_for(function() return state(player).ethanol == 3 end, 25, "native fill canister")
        log("NATIVE canister")
        wait_for(function() return rendered:find("confirm_discard", 1, true) end, 25, "native disposal prompt")
        log("NATIVE disposal")
        wait_for(function() return not rendered:find("confirm_discard", 1, true) end, 25, "native cancel")
    else
        submit(player, {fill_canister = true})
        submit(player, {discard_ethanol = true})
        submit(player, {cancel_discard = true})
    end
    assert(inv:get_stack("main", 1):get_name() == full and state(player).ethanol == 3)
    assert(state(player).ethanol == 3 and not station.can_dig(main, player))
    submit(player, {discard_ethanol = true})
    feed(pipe, "ethanol", 1, player)
    wait_for(function() return state(player).ethanol == 4 end, 5, "changed discard balance")
    submit(player, {confirm_discard = true})
    assert(state(player).ethanol == 4, "a stale confirmation spent a changed balance")
    feed(pipe, "ethanol", 1, player)
    wait_for(function() return state(player).ethanol == 5 end, 5, "exact canister denomination")
    submit(player, {discard_ethanol = true})
    assert(state(player).ethanol == 5 and not rendered:find("confirm_discard", 1, true))
    inv:set_stack("main", 2, empty)
    submit(player, {fill_canister = true})
    assert(state(player).ethanol == 0 and inv:get_stack("main", 2):get_name() == full)
    feed(pipe, "ethanol", 4, player)
    wait_for(function() return state(player).ethanol == 4 end, 5, "last residual")
    assert(luantorio.storage.insert(main, coal, 1, V.add(main, back)) == 0)
    submit(player, {discard_ethanol = true})
    assert(rendered:find("confirm_discard", 1, true), rendered)
    submit(player, {confirm_discard = true})
    assert(state(player).ethanol == 0 and not station.can_dig(main, player), rendered)
    submit(player, {recover = true})
    assert(station.can_dig(main, player))
    if not docked then
        local liters = intermediate and 16 or 2
        feed(pipe, "ethanol", liters, player)
        wait_for(function() return state(player).ethanol == liters end, 9, "fuel for timetable")
    end
    local plan = assert(api.create_timetable("Station T2 fixture", ctx))
    assert(api.update_timetable(plan, 1, {mode = "shuttle", stops = {
        {station = stop.id, condition = {kind = "refuel", target = intermediate and 75 or 100}},
        {station = other.id, condition = {kind = "manual"}},
    }}, ctx))
    local job = assert(api.compile_timetable(plan, 2, ctx))
    local route = wait_for(function()
        local result = api.get_route_job(job)
        assert(result.state ~= "rejected", result.reason)
        return result.route_id
    end, 15, "shuttle path")
    -- Use a detached approach on the same rail to give the locomotive a
    -- fractional balance before it arrives at the 100 percent stop.
    local approach_job = assert(api.request_route(V.new(0, 0, 0), V.new(0, 0, 47), ctx))
    local approach = wait_for(function() return api.get_route_job(approach_job).route_id end, 14, "approach route")
    local plan_record = assert(api.get_timetable(plan, ctx))
    local engine, train = api.create_vehicle(bio, {route_id = approach, distance = 25,
        direction = -1, orientation = -1}, ctx)
    assert(engine, train)
    local info = {player = player, generation = api.get_vehicle(engine).generation}
    local initial_fuel = intermediate and 10000 or 19989
    assert(api.change_fuel(engine, initial_fuel, info, true) == initial_fuel)
    if not docked and not intermediate then
        -- The locomotive is parked nearby on ordinary track and has no
        -- station arrival claim. The owner can still recover exact fuel.
        player:set_pos(V.new(-1, .51, 22))
        core.set_node(V.new(-1, 0, 22), {name = "default:stone"})
        station.on_rightclick(main, core.get_node(main), player, ItemStack(""))
        submit(player, {ethanol_train = "CHG:1"})
        fault.fault("railway:v1", function(saved)
            return saved.stations[stop.id].ethanol == 789
        end, "before")
        submit(player, {ethanol_transfer = true})
        assert(api.get_vehicle(engine).fuel == 19989 and state(player).ethanol == 2)
        if rail_uncertain then
            fault.fault("railway:v1", function(saved)
                return saved.stations[stop.id].ethanol == 789
            end, "third")
            submit(player, {ethanol_transfer = true})
            local _, reason = api.get_station_at(main, ctx)
            assert(reason == "ambiguous_checkpoint")
            storage:set_string("expected", core.write_json({id = stop.id, train = train, engine = engine}))
            storage:set_string("phase", "rail_uncertain")
            local saved = fault.read("railway:v1")
            assert(saved.stations[stop.id].ethanol == 789 and saved.groups[train].vehicles[1].fuel == 20000)
            log("RESULT ambiguous paired station and locomotive checkpoint fenced")
            return
        end
        submit(player, {ethanol_transfer = true})
        assert(api.get_vehicle(engine).fuel == 20000
            and math.abs(state(player).ethanol - 789 / 400) < 1e-10)
        log("RESULT owner handoff on nearby track and confirmed credit rejection")
    end
    assert(api.assign_timetable(train, plan, plan_record.revision, ctx))
    assert(api.start_timetable(train, ctx))
    if docked then
        wait_for(function()
            local current = api.get_timetable_status(train, ctx)
            return current.phase == "docked" and current.reason == "ethanol_empty"
        end, 20, "docked without ethanol")
        local vehicle = api.get_vehicle(engine)
        storage:set_string("expected", core.write_json({id = stop.id, ethanol = 0, engine = engine,
            fuel = vehicle.fuel, credit = vehicle.fuel_credit, train = train, route = approach}))
        storage:set_string("phase", "docked")
        log("RESULT exact fractional train balance saved while waiting for Ethanol")
        return
    end
    local full_seen, depart_seen = false, false
    local first_amount, first_time
    wait_for(function()
        local vehicle, current = api.get_vehicle(engine), api.get_timetable_status(train, ctx)
        assert(current.enabled, current.reason)
        if intermediate then
            local amount = state(player).ethanol
            if not first_time and amount < 16 then first_amount, first_time = amount, core.get_us_time() end
            if current.index == 2 then
                assert(vehicle.fuel + vehicle.fuel_credit >= 15000 and vehicle.fuel < 20000)
                assert(first_time)
                local rate = (first_amount - amount) * 1e6 / (core.get_us_time() - first_time)
                assert(rate >= 3.5 and rate <= 4.25, rate)
                log(("RESULT 75 percent departure with %.3f L/s docked refueling"):format(rate))
                return true
            end
            return false
        end
        if (current.phase == "docked" or current.index == 2)
                and vehicle.fuel == 20000 and vehicle.fuel_credit == 0 then full_seen = true end
        depart_seen = current.index == 2 or depart_seen
        return full_seen and depart_seen
    end, 25, "exact top-off and shuttle departure")
    local balance = state(player).ethanol
    assert(balance < (intermediate and 16 or 2) and balance > 1, balance)
    storage:set_string("expected", core.write_json({id = stop.id, ethanol = balance, engine = engine, route = approach}))
    storage:set_string("phase", "restart")
    log("RESULT canister, stale disposal, dig guards and exact shuttle departure")
end

local function restart(player)
    if uncertain then
        assert(state(player).ethanol_pending and state(player).ethanol == 0)
        assert(not network.ref(V.offset(main, 0, 0, -1)))
        log("RESULT ambiguous pipe fence survived restart")
        return
    end
    local expected = assert(core.parse_json(storage:get_string("expected")))
    if rail_uncertain then
        local saved = fault.read("railway:v1")
        assert(saved.stations[expected.id].ethanol == 789
            and saved.groups[expected.train].vehicles[1].fuel == 20000)
        assert(not api.get_station_at(main, {player = player}))
        log("RESULT paired checkpoint fence survived restart without replay")
        return
    end
    if receipt then
        local pipe = V.new(1, 0, 19)
        wait_for(function()
            local current = state(player)
            return current.id == expected.id and not current.ethanol_pending and network.ref(pipe)
        end, 10, "finish receipt after restart")
        assert(state(player).ethanol == 2 and network.get_network(pipe).amount == 0)
        log("RESULT finished source receipt settled exactly once after restart")
        return
    end
    local restored = state(player)
    assert(restored.id == expected.id and restored.ethanol == expected.ethanol)
    if capacity then
        assert(network.get_network(V.new(1, 0, 19)).amount == 6)
        log("RESULT full T2 buffer and source remainder survived restart")
        for z = 14, 26 do
            core.set_node(V.new(0, -1, z), {name = "default:stone"})
            core.set_node(V.new(0, 0, z), {name = "carts:rail"})
        end
        local ctx = {player = player}
        local job = assert(api.request_route(V.new(0, 0, 14), V.new(0, 0, 26), ctx))
        local route = wait_for(function() return api.get_route_job(job).route_id end, 12, "near-capacity route")
        local engine = assert(api.create_vehicle(bio, {route_id = route, distance = 6,
            direction = 1, orientation = 1}, ctx))
        assert(api.change_fuel(engine, 19999, {player = player, generation = api.get_vehicle(engine).generation}, true) == 19999)
        core.set_node(V.new(-1, 0, 20), {name = "default:stone"})
        player:set_pos(V.new(-1, .51, 20))
        station.on_rightclick(main, core.get_node(main), player, ItemStack(""))
        submit(player, {ethanol_train = "CHG:1"})
        submit(player, {ethanol_transfer = true})
        assert(api.get_vehicle(engine).fuel == 20000)
        pause(1)
        assert(math.abs(state(player).ethanol - 199.9975) < 1e-10
            and network.get_network(V.new(1, 0, 19)).amount == 6)
        log("RESULT whole-liter intake refused the fractional free space in a near-full station")
        return
    end
    if docked then
        local ctx = {player = player}
        wait_for(function()
            local current = api.get_timetable_status(expected.train, ctx)
            return current and current.phase == "docked" and current.reason == "ethanol_empty"
        end, 8, "docked service after restart")
        local saved = api.get_vehicle(expected.engine)
        assert(saved.fuel == expected.fuel and saved.fuel_credit == expected.credit and state(player).ethanol == 0)
        local pipe = V.new(1, 0, 19)
        wait_for(function() return network.ref(pipe) end, 6, "restored source network")
        if offline then
            local tank = V.new(1, 0, 18)
            core.set_node(tank, {name = "luantorio:fluid_tank", param2 = 2})
            luantorio.fluid_transfer.touch(tank)
            core.disconnect_player(driver, "Offline T2 fuel service verification", false)
            wait_for(function() return not core.get_player_by_name(driver) end, 5, "owner offline")
            assert(fluid.insert(tank, "main", "ethanol", 2, {kind = "internal"}) == 0)
            wait_for(function()
                local record = fault.read("railway:v1").groups[expected.train]
                return record.timetable.index == 2 and fluid.get_amount(tank, "main") == 0
                    and network.get_network(pipe).amount == 0
            end, 15, "offline shuttle departed and all supplied liters settled")
            local station_record = fault.read("railway:v1").stations[expected.id]
            local units = station_record.ethanol + station_record.ethanol_credit
            assert(math.abs(800 - units - (20000 - saved.fuel - saved.fuel_credit)) < 1e-8)
            assert(not core.get_player_by_name(driver))
            log("RESULT owner offline, tank supplied Ethanol, exact 100 percent departure and conservation")
            return
        end
        feed(pipe, "ethanol", 2, player)
        wait_for(function()
            local current = api.get_timetable_status(expected.train, ctx)
            return current and current.index == 2
        end, 10, "shuttle left the reloaded fuel stop")
        local amount = state(player).ethanol
        assert(math.abs((2 - amount) * 400 - (20000 - saved.fuel - saved.fuel_credit)) < 1e-8)
        log("RESULT docked restart, exact balance conservation and 100 percent departure")
        return
    end
    assert(api.get_vehicle(expected.engine))
    local old = restored.id
    assert(luantorio.storage.insert(main, coal, 3, V.offset(main, 1, 0, 0)) == 0)
    core.set_node(main, {name = "default:stone"})
    wait_for(function() return fault.read("railway:v1").stations[old] == nil end, 6, "forced buffer retirement")
    core.remove_node(main)
    local fresh = place(player, main, 1, T2)
    assert(fresh.id ~= old and fresh.ethanol == 0 and fresh.coal == 0)
    local pipe = V.new(1, 0, 19)
    wait_for(function() return network.ref(pipe) end, 6, "restored source network")
    feed(pipe, "ethanol", 2, player)
    wait_for(function() return state(player).ethanol == 2 end, 5, "refilled station")
    assert(luantorio.storage.insert(main, coal, 1, V.offset(main, 1, 0, 0)) == 0)
    core.set_node(main, {name = "air"})
    wait_for(function() return fault.read("railway:v1").stations[fresh.id] == nil end, 6, "forced air retirement")
    log("RESULT restart restored exact balance and both forced replacement and removal retired old buffers")
end

core.register_on_joinplayer(function(player)
    if player:get_player_name() ~= driver then return end
    local thread = coroutine.create(function()
        load_scene()
        player:set_physics_override({gravity = 0})
        if not first then restart(player)
        elseif capacity then full_capacity(player)
        else initial(player) end
        log("PASS " .. (first and "first" or "restart"))
        core.request_shutdown("Station T2 fixture finished", false, 0)
    end)
    local function step()
        local ok, err = coroutine.resume(thread)
        assert(ok, debug.traceback(thread, tostring(err)))
        if coroutine.status(thread) ~= "dead" then core.after(.03, step) end
    end
    core.after(.2, step)
end)
core.after(.3, function() log("READY") end)
