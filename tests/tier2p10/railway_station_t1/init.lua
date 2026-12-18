local api, V = luantorio.railway, vector
local storage, fault = core.get_mod_storage(), core._checkpoint_fault_test
local driver = "station_driver"
local id, coal, engine = "luantorio:railway_station_t1", "default:coal_lump", "luantorio:coal_locomotive"
local with_ethanol = core.settings:get_bool("station_test_t2", false)
if with_ethanol then id = "luantorio:railway_station_t2" end
local main = V.new(1, 0, 24)
local rail = V.new(0, 0, 24)
local rear = V.new(2, 0, 24)
local outpost = V.new(96, 0, 24)
local phase = storage:get_string("phase")
local station_def = core.registered_nodes[id]
local stored_protection = core.is_protected
local form, rendered

local function log(message)
    core.log("action", "STATION " .. message)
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
    local until_time = core.get_us_time() + seconds * 1e6
    wait_for(function() return core.get_us_time() > until_time end, seconds + 2, "sleep")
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

local function read_store()
    return assert(core.parse_json(fault.read("railway:v1")))
end

local function set_rail(pos, name)
    core.set_node(V.offset(pos, 0, -1, 0), {name = "default:stone"})
    core.set_node(pos, {name = name or "carts:rail"})
end

local function keep_route_resident()
    for _, x in ipairs({-1, 0}) do
        for _, y in ipairs({-1, 0}) do
            for _, z in ipairs({-1, 0, 16, 32, 48}) do
                assert(core.forceload_block(V.new(x, y, z), true))
            end
        end
    end
end

local function near(player, p, towards)
    player:set_pos(p)
    player:set_look_horizontal(towards or 0)
    player:set_look_vertical(0)
end

local function place(player, pos, rotation)
    local back = core.facedir_to_dir(rotation)
    near(player, V.subtract(pos, V.multiply(back, 2)))
    local below = V.offset(pos, 0, -1, 0)
    core.set_node(below, {name = "default:stone"})
    local stack = station_def.on_place(ItemStack(id), player, {type = "node", under = below, above = pos})
    assert(stack:is_empty() and core.get_node(pos).param2 == rotation, "place and face player")
    return assert(api.get_station_at(pos, {player = player}))
end

local function open(player, pos)
    station_def.on_rightclick(pos, core.get_node(pos), player, ItemStack(""))
    assert(form and rendered:find("Station name", 1, true))
end

local function send(player, fields, name)
    for _, callback in ipairs(core.registered_on_player_receive_fields) do
        if callback(player, name or form, fields) then return end
    end
    error("unhandled station form")
end

local function configure(player, fields)
    near(player, V.new(3, -.4, 25))
    open(player, main)
    send(player, fields)
end

local show = core.show_formspec
core.show_formspec = function(name, formname, spec)
    if name == driver and formname:find("luantorio:railway_station:", 1, true) == 1 then
        form, rendered = formname, spec
    end
    return show(name, formname, spec)
end

local function checkpoint_phase(player)
    local info = {player = player}
    local expected = assert(core.parse_json(storage:get_string("expected")))
    local remote = assert(api.get_station(expected.outpost, info))
    assert(not remote.connected and remote.reason == "unavailable_map" and remote.coal == 7)
    core.load_area(V.offset(outpost, -2, -2, -2), V.offset(outpost, 2, 2, 2))
    remote = assert(api.get_station(expected.outpost, info))
    assert(remote.reason == "missing_rail" and remote.coal == 7)
    core.load_area(V.new(-3, -2, 18), V.new(6, 5, 37))
    keep_route_resident()
    local state = assert(api.get_station(expected.station, info))
    assert(state.id == expected.station and state.name == expected.name
        and state.coal == expected.coal and state.connected and not state.enabled)
    local v = assert(api.get_vehicle(expected.engine))
    assert(v.fuel == expected.units and v.fuel_credit == expected.credit)
    wait_for(function()
        local snapshot = api.get_station(expected.station, info)
        return snapshot and snapshot.consist == v.consist_id
    end, 10, "reconstructed service claim")
    log("RESULT restart recovered the claim, UTF-8 name, exact resources and unloaded outpost")
    configure(player, {toggle = true})
    fault.set_mode("third")
    wait_for(function() return api.get_statistics().failure == "ambiguous_checkpoint" end, 5, "ambiguous fuel checkpoint")
    local saved = read_store()
    assert(saved.stations[expected.station].coal == expected.coal - 1)
    assert(api.get_vehicle(expected.engine).fuel == expected.units)
    assert(api.get_statistics().maploading.owners == 0)
    assert(luantorio.storage.insert(main, coal, 1, rear) == 1)
    pause(.6)
    assert(read_store().stations[expected.station].coal == expected.coal - 1)
    storage:set_string("phase", "fenced")
    log("PASS restart")
    core.request_shutdown("Station checkpoint verified", false, 0)
end

if phase == "fenced" then
    core.after(.5, function()
        local expected = assert(core.parse_json(storage:get_string("expected")))
        assert(api.get_statistics().failure == "ambiguous_checkpoint")
        assert(read_store().stations[expected.station].coal == expected.coal - 1)
        assert(api.get_statistics().maploading.owners == 0)
        log("PASS fenced")
        core.request_shutdown("Station persistence fence verified", false, 0)
    end)
    return
end

local function lifecycle(player)
    local info = {player = player}
    local state = place(player, main, 1)
    assert(not state.connected and state.reason == "missing_rail" and state.enabled)
    assert(not luantorio.energy.get_grid(main))
    assert(station_def.mesh == ("luantorio_railway_station_t%s.obj"):format(with_ethanol and "2" or "1")
        and station_def.paramtype2 == "facedir")
    for rotation = 0, 3 do
        local pos = V.new(20 + rotation * 5, 0, 20)
        local back = core.facedir_to_dir(rotation)
        local front = V.subtract(pos, back)
        local tangent = V.new(back.z, 0, back.x)
        set_rail(front, "carts:powerrail")
        set_rail(V.add(front, tangent), "carts:brakerail")
        local facing = place(player, pos, rotation)
        assert(facing.connected and V.equals(facing.rail, front), "all orientations and terminal")
        assert(luantorio.conveyor.get_neighbor_role(pos, V.add(pos, back)) == "machine_input")
        assert(luantorio.storage.insert(pos, coal, 1, front) == 1)
        assert(luantorio.storage.insert(pos, coal, 1, V.add(pos, back)) == 0)
    end
    for z = 0, 50 do set_rail(V.new(0, 0, z)) end
    assert(api.get_station(state.id, info).connected)
    core.remove_node(rail)
    assert(not api.get_station(state.id, info).connected)
    set_rail(rail)
    assert(api.get_station(state.id, info).connected)
    core.remove_node(V.offset(rail, 0, 0, 1))
    core.remove_node(V.offset(rail, 0, 0, -1))
    local slope = V.offset(rail, 0, 1, 1)
    set_rail(slope)
    assert(api.get_station(state.id, info).reason == "invalid_station_track")
    core.remove_node(slope)
    set_rail(V.offset(rail, 0, 0, 1))
    local turn = V.offset(rail, -1, 0, 0)
    set_rail(turn)
    assert(api.get_station(state.id, info).reason == "invalid_station_track")
    set_rail(V.offset(rail, 0, 0, -1))
    assert(api.get_station(state.id, info).reason == "ambiguous_junction")
    core.remove_node(turn)
    assert(api.get_station(state.id, info).connected)
    local duplicate = place(player, turn, 3)
    assert(not duplicate.connected and duplicate.reason == "rail_in_use")
    assert(station_def.on_dig(turn, core.get_node(turn), player))
    assert(player:get_inventory():remove_item("main", id):equals(ItemStack(id)))
    assert(not api.get_station(duplicate.id, info))
    local again = place(player, turn, 2)
    assert(again.id ~= duplicate.id)
    near(player, V.new(-2, -.4, 25))
    local ok, denied = api.rotate_station(turn, player)
    assert(not ok and denied == "rail_in_use")
    assert(station_def.on_dig(turn, core.get_node(turn), player))
    near(player, V.new(3, -.4, 25))
    local wrench = core.registered_items["luantorio:wrench"]
    for _ = 1, 4 do
        wrench.on_place(ItemStack("luantorio:wrench"), player,
            {type = "node", under = main, above = V.offset(main, 0, 1, 0)})
    end
    assert(api.get_station_at(main, info).id == state.id and core.get_node(main).param2 == 1)
    local detached = api.list_stations(info)
    assert(#detached == 5)
    detached[1].coal, detached[1].pos.x = 55, 1000
    assert(api.get_station(state.id, info).coal == 0)

    local replace_pos = V.new(35, 0, 20)
    local superseded = assert(api.get_station_at(replace_pos, info))
    core.remove_node(replace_pos)
    assert(not api.get_station(superseded.id, info))
    local replacement = place(player, replace_pos, 3)
    assert(replacement.id ~= superseded.id and replacement.coal == 0)
    if with_ethanol then
        wait_for(function() return not read_store().stations[superseded.id] end, 6, "replaced T2 buffers")
    else
        assert(read_store().stations[superseded.id].coal == 1)
    end

    near(player, V.new(3, -.4, 25))
    open(player, main)
    local bad_form = form
    local name = "Уголь [Север]; 1"
    send(player, {rename = true, station_name = name})
    assert(api.get_station(state.id, info).name == name)
    assert(rendered:find(core.formspec_escape(name), 1, true))
    send(player, {rename = true, station_name = string.rep("a", 97)})
    assert(api.get_station(state.id, info).name == name)
    open(player, main)
    send(player, {rename = true, station_name = "Stale"}, bad_form)
    assert(api.get_station(state.id, info).name == name)
    local inv = player:get_inventory()
    local custom = ItemStack(coal .. " 2")
    custom:get_meta():set_string("mark", "keep")
    inv:set_stack("main", 1, custom)
    send(player, {deposit = true})
    assert(api.get_station(state.id, info).coal == 0 and inv:get_stack("main", 1):equals(custom))
    inv:set_stack("main", 2, ItemStack(coal .. " 12"))
    local exchange = luantorio.railway_player_inventory
    local commit_slots = exchange.commit
    exchange.commit = function(...)
        assert(not station_def.can_dig(main, player))
        local rotated, why = api.rotate_station(main, player)
        assert(not rotated and why == "station_busy")
        return commit_slots(...)
    end
    fault.set_mode("before")
    send(player, {deposit = true})
    exchange.commit = commit_slots
    assert(api.get_station(state.id, info).coal == 0 and inv:get_stack("main", 2):get_count() == 12)
    send(player, {deposit = true})
    assert(api.get_station(state.id, info).coal == 12 and inv:get_stack("main", 2):is_empty())
    assert(not station_def.can_dig(main, player))
    send(player, {recover = true})
    assert(api.get_station(state.id, info).coal == 0 and inv:get_stack("main", 2):get_count() == 12)
    assert(inv:get_stack("main", 1):equals(custom))
    assert(luantorio.storage.insert(main, "default:wood", 7, rear) == 7)
    assert(luantorio.storage.insert(main, coal, 1) == 1)
    assert(luantorio.storage.insert(main, coal, 105, rear) == 6)
    assert(api.get_station(state.id, info).coal == 99 and luantorio.storage.insert(main, coal, 1, rear) == 1)
    send(player, {recover = true})
    assert(api.get_station(state.id, info).coal == 0)
    core.is_protected = function(pos, owner)
        return V.equals(pos, main) or stored_protection(pos, owner)
    end
    send(player, {rename = true, station_name = "Forbidden"})
    local _, protected = api.get_station(state.id, info)
    assert(protected == "protected" and not station_def.can_dig(main, player))
    assert(luantorio.storage.insert(main, coal, 1, rear) == 1)
    core.is_protected = stored_protection
    assert(api.get_station(state.id, info).name == name)

    local belt = {name = "luantorio:conveyor", param2 = 1}
    local box = V.offset(rear, 1, 0, 0)
    core.set_node(box, {name = "luantorio:strongbox"})
    local box_inv = core.get_meta(box):get_inventory()
    box_inv:set_stack("main", 1, custom)
    box_inv:set_stack("main", 2, ItemStack(coal))
    core.set_node(rear, belt)
    luantorio.conveyor.on_placed(rear)
    wait_for(function() return api.get_station(state.id, info).coal == 1 end, 8, "belt delivery to back")
    assert(box_inv:get_stack("main", 1):equals(custom) and box_inv:get_stack("main", 2):is_empty())
    configure(player, {recover = true})
    assert(api.get_station(state.id, info).coal == 0)
    local remote = place(player, outpost, 1)
    assert(luantorio.storage.insert(outpost, coal, 7, V.offset(outpost, 1, 0, 0)) == 0)
    log("RESULT placement, topology, wrench, name escaping, dig/drop, protection, inventory and conveyor")
    return state.id, name, remote.id
end

local function travel(player, station_id, name, outpost_id)
    local info = {player = player}
    local function state() return assert(api.get_station(station_id, info)) end
    local function train(id) return assert(api.get_consist(id)) end
    local function vehicle(id) return assert(api.get_vehicle(id)) end
    keep_route_resident()
    local job = assert(api.request_route(V.new(0, 0, 0), V.new(0, 0, 50), info))
    local route_id = wait_for(function() return api.get_route_job(job).route_id end, 12, "route compilation")
    local function create(kind, distance, direction, fuel)
        local v, g = api.create_vehicle(kind, {route_id = route_id, distance = distance,
            direction = direction, orientation = direction}, info)
        assert(v, g)
        assert(api.change_fuel(v, fuel, {player = player, generation = train(g).generation}, true) == fuel)
        return v, g
    end
    local function moving(id)
        local state = api.get_status(id).state
        return state == "moving" or state == "braking"
    end
    local function arrive(id, target)
        assert(api.request_departure(id, target, info))
        wait_for(function()
            local status = api.get_status(id)
            assert(status.state ~= "blocked", status.reason)
            return status.state == "at_station" and math.abs(status.distance - target) < 1e-8
        end, 24, ("numeric arrival %.2f"):format(target))
    end

    near(player, V.new(3, -.3, 25))
    local v, g = create(engine, 12, 1, 500)
    local cargo
    for _, suffix in ipairs({"minecart_t1", "passenger_minecart", "minecart_t2", "passenger_minecart"}) do
        local wagon = assert(api.create_coupled_vehicle("luantorio:" .. suffix, v, "tail",
            {player = player, generation = train(g).generation}))
        cargo = cargo or wagon
    end
    local g_context = {player = player, generation = train(g).generation}
    local crate = ItemStack("default:stone 9")
    crate:get_meta():set_string("freight", "exact")
    assert(api.insert_stack(cargo, crate, g_context):is_empty())
    assert(luantorio.storage.insert(main, coal, 30, rear) == 0)
    arrive(g, 27)
    assert(state().coal == 30 and not state().consist, "passing and unrelated stop")
    assert(api.request_reverse(g, info))
    configure(player, {toggle = true})
    local target = assert(api.get_station_stop(station_id, g, -1, info))
    arrive(g, target)
    wait_for(function() return state().consist == g end, 4, "reverse arrival claim")
    assert(state().coal == 30 and state().service == "refueling_disabled")
    assert(#train(g).vehicles == 5 and train(g).vehicles[1].id ~= v)
    local before_reverse = train(g).distance
    assert(api.request_reverse(g, info))
    assert(train(g).distance == before_reverse and state().consist == g)
    assert(api.get_inventory_snapshot(cargo, g_context)[1]:equals(crate))
    local before = vehicle(v)
    assert(api.change_fuel(v, -before.fuel, g_context, true) == -before.fuel)
    assert(api.discard_residual_fuel(v, 400, 0, before.fuel_credit, g_context))

    local other, other_g = create(engine, 17, 1, 400)
    local other_target = assert(api.get_station_stop(station_id, other_g, 1, info))
    arrive(other_g, other_target)
    assert(state().consist == g and state().coal == 30)
    core.is_protected = function(pos, owner)
        return pos.x == 0 and pos.z >= 22 and pos.z <= 32 or stored_protection(pos, owner)
    end
    configure(player, {toggle = true})
    pause(.45)
    assert(state().coal == 30 and vehicle(v).fuel == 0)
    assert(api.release_station_service(other_g, info))
    core.is_protected = stored_protection
    local start = core.get_us_time()
    fault.set_mode("before")
    wait_for(function()
        return state().service == "checkpoint_failed"
    end, 5, "checkpoint rejection")
    assert(state().coal == 30 and vehicle(v).fuel == 0)
    fault.set_mode("after")
    wait_for(function() return vehicle(v).fuel == 8000 end, 12, "20 lump fill")
    local seconds = (core.get_us_time() - start) / 1e6
    assert(seconds >= 4.8 and seconds < 9 and state().coal == 10)
    pause(.35)
    assert(state().service == "tank_full" and state().coal == 10)
    log(("RESULT 20 lumps credited as 8000 units in %.3f s including one rejected write"):format(seconds))

    local waiting_vehicle, waiting_train = create(engine, 20, 1, 400)
    arrive(waiting_train, assert(api.get_station_stop(station_id, waiting_train, 1, info)))
    local waiting_fuel = vehicle(waiting_vehicle).fuel
    assert(state().consist == g and state().coal == 10)
    assert(api.request_departure(g, 40, info))
    wait_for(function() return moving(g) end, 5, "departure")
    wait_for(function() return state().consist == waiting_train and state().coal == 9 end, 6, "claim handoff")
    assert(vehicle(waiting_vehicle).fuel == waiting_fuel + 400)
    assert(api.release_station_service(waiting_train, info))
    wait_for(function() return api.get_status(g).state == "at_station" end, 16, "departure finish")
    local bio, bio_g = create("luantorio:biofuel_locomotive", 16, 1, 1000)
    local bio_target = assert(api.get_station_stop(station_id, bio_g, 1, info))
    if state().consist == other_g then assert(api.release_station_service(other_g, info)) end
    local stored = state().coal
    arrive(bio_g, bio_target)
    wait_for(function() return state().consist == bio_g end, 4, "biofuel dock")
    pause(.4)
    assert(state().coal == stored and state().service == (with_ethanol and "ethanol_empty" or "incompatible_fuel")
        and vehicle(bio).fuel < 1000)
    assert(api.release_station_service(bio_g, info))

    local last, last_g = create(engine, 19, 1, 8000)
    arrive(last_g, assert(api.get_station_stop(station_id, last_g, 1, info)))
    wait_for(function() return state().consist == last_g end, 6, "positive arrival claim")
    local residual = vehicle(last)
    local full = 8000 - math.ceil(residual.fuel_credit)
    assert(residual.fuel_credit > 0 and residual.fuel < full)
    assert(api.change_fuel(last, full - residual.fuel - 399, {player = player, generation = train(last_g).generation}, true)
        == full - residual.fuel - 399)
    local remaining = state().coal
    pause(.65)
    assert(state().coal == remaining and vehicle(last).fuel_credit == residual.fuel_credit)
    local last_context = {player = player, generation = train(last_g).generation}
    assert(api.change_fuel(last, -800, last_context, true) == -800)
    wait_for(function() return state().coal == remaining - 2 end, 5, "two whole lumps with credit")
    assert(vehicle(last).fuel == full - 399 and vehicle(last).fuel_credit == residual.fuel_credit)

    configure(player, {toggle = true})
    assert(api.change_fuel(last, -1600, last_context, true) == -1600)
    while state().coal > 0 do configure(player, {recover = true}) end
    assert(luantorio.storage.insert(main, coal, 3, rear) == 0)
    configure(player, {toggle = true})
    local units = vehicle(last).fuel
    local read_node = core.get_node_or_nil
    local loads = api.get_statistics().maploading.loads
    core.get_node_or_nil = function(pos)
        if V.equals(pos, main) then return {name = "ignore"} end
        return read_node(pos)
    end
    pause(.55)
    assert(state().reason == "unavailable_map" and state().coal == 3 and vehicle(last).fuel == units)
    assert(api.get_statistics().maploading.loads > loads)
    assert(luantorio.storage.insert(main, coal, 5, rear) == 5)
    core.get_node_or_nil = read_node
    core.disconnect_player(driver, "Offline station service verification", false)
    wait_for(function() return not core.get_player_by_name(driver) end, 5, "owner offline")
    wait_for(function() return vehicle(last).fuel == units + 1200 end, 6, "offline fueling")
    local saved = read_store()
    assert(saved.stations[station_id].coal == 0 and api.get_statistics().maploading.owners == 0)
    log("RESULT both directions, mixed max-length train, exclusivity, full/fractional, disabled, biofuel and offline three-lump transfer")

    -- Ask the client to reconnect for the restart preparation step.
    storage:set_string("offline_result", assert(core.write_json({
        station = station_id, name = name, engine = last, outpost = outpost_id,
    })))
    log("RESULT waiting for reconnect")
end

local function prepare_restart(player)
    local expected = assert(core.parse_json(storage:get_string("offline_result")))
    local info = {player = player}
    core.load_area(V.new(-3, -2, 18), V.new(6, 5, 37))
    configure(player, {toggle = true})
    local v = assert(api.get_vehicle(expected.engine))
    local context = {player = player, generation = v.generation}
    assert(api.change_fuel(v.id, -1600, context, true) == -1600)
    assert(luantorio.storage.insert(main, coal, 6, rear) == 0)
    local state = assert(api.get_station(expected.station, info))
    assert(state.coal == 6 and not state.enabled)
    expected.units, expected.credit, expected.coal = v.fuel - 1600, v.fuel_credit, 6
    storage:set_string("expected", assert(core.write_json(expected)))
    storage:set_string("phase", "restart")
    log("PASS first")
    core.request_shutdown("Station first boot verified", false, 0)
end

core.register_on_joinplayer(function(player)
    if player:get_player_name() ~= driver then return end
    player:set_physics_override({gravity = 0})
    if phase == "restart" then
        core.after(.4, function() run(function() checkpoint_phase(player) end) end)
    elseif storage:get_string("offline_result") ~= "" then
        core.after(.4, function() run(function() prepare_restart(player) end) end)
    else
        core.after(.5, function()
            run(function()
                core.load_area(V.new(-8, -3, -3), V.new(101, 8, 54))
                local station_id, name, outpost_id = lifecycle(player)
                travel(player, station_id, name, outpost_id)
            end)
        end)
    end
end)

core.after(0, function()
    if phase == "restart" then log("READY"); return end
    core.emerge_area(V.new(-8, -3, -3), V.new(101, 8, 54), function(_, _, left)
        if left == 0 then log("READY") end
    end)
end)
