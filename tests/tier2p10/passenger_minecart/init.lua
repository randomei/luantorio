local api, loading = luantorio.railway, luantorio.maploading
local V = vector
local storage = core.get_mod_storage()
local wagon = "luantorio:passenger_minecart"
local locomotive = "luantorio:biofuel_locomotive"
local route_begin, route_end = V.new(8, -32, 0), V.new(8, -32, 140)
local owner, guest = "pm_owner", "pm_guest"
local observed = {}
local show = core.show_formspec
core.show_formspec = function(name, form, spec)
    observed[name] = {form = form, spec = spec}
    return show(name, form, spec)
end

local function log(message)
    core.log("action", "PASSENGER " .. message)
end

local function wait_for(check, done, seconds)
    local deadline = core.get_us_time() + (seconds or 35) * 1000000
    local function step()
        local result = check()
        if result then done(result); return end
        assert(core.get_us_time() < deadline, "passenger fixture timed out")
        core.after(.1, step)
    end
    step()
end

local function player(name)
    return core.get_player_by_name(name)
end

local function context(p, id)
    return {player = p, generation = id and api.get_vehicle(id).generation}
end

local function fields(p, values)
    local form = assert(observed[p:get_player_name()]).form
    for _, callback in ipairs(core.registered_on_player_receive_fields) do
        if callback(p, form, values) then return end
    end
    error("unhandled form")
end

local function nearby(p, z)
    p:set_pos(V.new(10, -32.48, z))
end

local function attached(name, id)
    local p = player(name)
    local parent = p and p:get_attach()
    local entity = parent and parent:get_luaentity()
    return entity and entity.vehicle == id and p
end

local function no_loading()
    local metrics = loading.get_data_statistics()
    assert(metrics.owners == 0 and metrics.pending == 0)
    assert(loading.get_statistics().active == 0)
    assert(api.get_statistics().passengers.restoring == 0)
end

local function test_recipe()
    local rows = {
        "luantorio:iron_plate", "wool:red", "luantorio:iron_plate",
        "default:wood", "luantorio:industrial_casing", "default:junglewood",
        "luantorio:bronze_bushing", "luantorio:iron_rod", "luantorio:bronze_bushing",
    }
    for i, item in ipairs(rows) do rows[i] = ItemStack(item); assert(rows[i]:is_known()) end
    assert(core.get_item_group("wool:red", "wool") > 0 and core.get_item_group("default:junglewood", "wood") > 0)
    local output = core.get_craft_result({method = "normal", width = 3, items = rows})
    assert(output.item:get_name() == wagon and output.item:get_count() == 1)
    for id, material in pairs({
        iron_plate = "default:steel_ingot", iron_rod = "default:steel_ingot",
        iron_gear = "default:steel_ingot", bronze_bushing = "default:bronze_ingot",
    }) do
        assert(luantorio.recipes.get_constructing(id).input == material)
    end
    local casing_items = {
        "", "default:steel_ingot", "",
        "default:steel_ingot", "luantorio:iron_gear", "default:steel_ingot",
        "", "default:steel_ingot", "",
    }
    for i, item in ipairs(casing_items) do casing_items[i] = ItemStack(item) end
    local casing = core.get_craft_result({method = "normal", width = 3, items = casing_items})
    assert(casing.item:get_name() == "luantorio:industrial_casing", casing.item:to_string())
    assert(core.registered_items[wagon].stack_max == 1)
    local recipe = assert(core.get_craft_recipe(wagon))
    assert(recipe.width == 3 and recipe.items[2] == "group:wool")
    assert(recipe.items[4] == "group:wood" and recipe.items[6] == "group:wood")
    log("PASS recipe and installed wool and wood groups")
end

local function test_local_drive(p, done)
    nearby(p, 3)
    wait_for(function() return core.compare_block_status(route_begin, "active") end, function()
        local engine, group = api.create_vehicle(locomotive, {position = V.offset(route_begin, 0, 0, 2),
            toward = V.offset(route_begin, 0, 0, 3)}, context(p))
        assert(engine, group)
        local seat = assert(api.create_coupled_vehicle(wagon, engine, "front", context(p, engine)))
        assert(api.change_fuel(engine, 8000, context(p, engine), true) == 8000)
        local target, reason = api.request_departure(group, "end", context(p))
        assert(not target and reason == "route_required")
        assert(api.board(p, seat, "main", context(p, seat)))
        assert(core.registered_chatcommands.train.func(owner, ""))
        assert(observed[owner].spec:find("Local track", 1, true))
        local loads = loading.get_data_statistics().loads
        fields(p, {start = "true"})
        wait_for(function()
            local rider = assert(attached(owner, seat))
            local status = api.get_status(group)
            assert(status.state == "preparing" or status.state == "moving" or status.state == "braking",
                status.reason or status.state)
            return rider:get_attach():get_pos().z > 46
        end, function()
            local distance = p:get_attach():get_pos().z - 3.95
            local balance = api.get_vehicle(engine)
            assert(math.abs(8000 - balance.fuel - balance.fuel_credit - distance * .25) < .1)
            assert(not api.get_consist(group).route)
            no_loading()
            assert(loading.get_data_statistics().loads == loads)
            local previous_form = observed[owner].form
            p:get_attach():right_click(p)
            assert(observed[owner].form ~= previous_form and observed[owner].spec:find("Local track", 1, true))
            fields(p, {locomotive = "true"})
            assert(observed[owner].spec:find(";refuel;", 1, true))
            fields(p, {stop = "true"})
            wait_for(function() return api.get_status(group).state == "stopped" end, function()
                assert(api.request_exit(p, context(p)))
                log("PASS seated owner boarded and drove an unassigned Biofuel consist across local windows")
                done()
            end)
        end)
    end)
end

local function start_route(done)
    core.emerge_area(V.offset(route_begin, -5, -4, -4), V.offset(route_end, 5, 5, 4), function(_, _, left)
        if left ~= 0 then return end
        core.after(0, function()
            for z = -2, 142 do
                for x = 4, 12 do core.set_node(V.new(x, -33, z), {name = "default:stone"}) end
                if z >= 28 and z <= 40 then
                    core.set_node(V.new(8, -31, z), {name = "default:stone"})
                    for _, x in ipairs({7, 9}) do
                        core.set_node(V.new(x, -32, z), {name = "default:stone"})
                        core.set_node(V.new(x, -31, z), {name = "default:stone"})
                    end
                end
                if z >= 0 and z <= 140 then core.set_node(V.new(8, -32, z), {name = "carts:rail"}) end
            end
            log("READY")
            wait_for(function() return player(owner) and player(guest) end, function()
                local p = player(owner)
                nearby(player(guest), 5)
                test_local_drive(p, function()
                    nearby(p, 1)
                    local job = assert(api.request_route(route_begin, route_end, context(p)))
                    wait_for(function()
                        local result = assert(api.get_route_job(job))
                        assert(result.state ~= "rejected", result.reason)
                        return result.route_id
                    end, done)
                end)
            end)
        end)
    end)
end

local function running(group)
    local status = assert(api.get_status(group))
    assert(status.state ~= "blocked" and status.state ~= "recovery", status.reason)
    return status
end

local function finish()
    log("DONE")
    core.request_shutdown("passenger fixture complete", false, 0)
end

local function opposite_trains(p, rider)
    nearby(p, 1)
    local job = assert(api.request_route(route_begin, route_end, context(p)))
    wait_for(function()
        local result = assert(api.get_route_job(job))
        assert(result.state ~= "rejected", result.reason)
        return result.route_id
    end, function(route)
        local front, a = api.create_vehicle(locomotive, {route_id = route, distance = .55}, context(p))
        assert(front, a)
        local back, b = api.create_vehicle(locomotive, {route_id = route, distance = 20}, context(p))
        assert(back, b)
        local first = assert(api.create_coupled_vehicle(wagon, front, "front", context(p, front)))
        local second = assert(api.create_coupled_vehicle(wagon, back, "front", context(p, back)))
        assert(api.change_fuel(front, 8000, context(p, front), true) == 8000)
        assert(api.change_fuel(back, 8000, context(p, back), true) == 8000)
        assert(api.set_rider_access(b, guest, true, context(p)))
        nearby(p, 2.5)
        nearby(rider, 22)
        core.after(.6, function()
            local owner_hp, guest_hp = p:get_hp(), rider:get_hp()
            assert(api.board(p, first, "main", context(p, first)))
            assert(api.board(rider, second, "main", context(rider, second)))
            assert(api.request_reverse(b, context(p)))
            assert(api.request_departure(a, "end", context(p)))
            assert(api.request_departure(b, "start", context(p)))
            wait_for(function()
                assert(attached(owner, first) and attached(guest, second))
                assert(p:get_hp() == owner_hp and rider:get_hp() == guest_hp)
                return running(a).distance > running(b).distance + 2
            end, function()
                assert(api.request_exit(p, context(p)))
                assert(api.request_exit(rider, context(rider)))
                log("PASS two occupied production consists passed each other on shared rails")
                finish()
            end)
        end)
    end)
end

local function test_faults(saved, p, g)
    local parent = g:get_attach()
    local before = running(saved.group).distance
    assert(core.kick_player(guest, "Test projection failure and explicit Stop"))
    p:set_pos(V.new(55, -32, 90))
    wait_for(function() return not player(guest) and running(saved.group).distance < before - 10 end, function()
        if parent:get_pos() then parent:remove() end
        local add = core.add_entity
        core.add_entity = function(pos, name, ...)
            if name == "luantorio:railway_projection" then return nil end
            return add(pos, name, ...)
        end
        log("CONNECT_FAILURE")
        wait_for(function() return running(saved.group).state == "restoring_passenger" end, function()
            local at = running(saved.group)
            local vehicle = assert(api.get_vehicle(saved.engine))
            assert(at.speed == 0 and not player(guest):get_attach())
            assert(api.request_stop(saved.group, context(p)))
            core.after(1, function()
                assert(running(saved.group).distance == at.distance)
                assert(api.get_vehicle(saved.engine).fuel == vehicle.fuel)
                local physics = player(guest):get_physics_override()
                assert(physics.gravity == 0 and physics.speed == 0 and physics.jump == 0)
                player(guest):set_physics_override({speed = .77, speed_crouch = .61})
            end)
            wait_for(function() return running(saved.group).state == "stopped" end, function()
                core.add_entity = add
                local joined = player(guest)
                local physics = joined:get_physics_override()
                assert(not joined:get_attach())
                assert(running(saved.group).distance == at.distance)
                assert(math.abs(physics.speed - .77) < .001 and math.abs(physics.speed_crouch - .61) < .001
                    and physics.gravity == 1 and physics.jump == 1)
                no_loading()
                log("PASS failed projection timed out, Stop cancelled dispatch, and temporary restrictions were cleaned up")
                assert(core.kick_player(guest, "Test restoration into an unassigned wagon"))
                wait_for(function() return not player(guest) end, function()
                    local _, detached = assert(api.uncouple(saved.group, 3, context(p)))
                    assert(api.release_route(saved.route, context(p)))
                    assert(not api.get_consist(detached).route)
                    local request_data, unavailable = loading.request_data, false
                    loading.request_data = function(key, pos)
                        if key == "railway-rider:" .. guest then unavailable = true; return "unavailable" end
                        return request_data(key, pos)
                    end
                    log("CONNECT_CANCEL")
                    wait_for(function() return unavailable and running(detached).state == "restoring_passenger" end,
                        function()
                            assert(core.kick_player(guest, "Disconnect with an unavailable restoration mapblock"))
                            wait_for(function() return not player(guest) end, function()
                                loading.request_data = request_data
                                no_loading()
                                assert(running(detached).state == "stopped")
                                log("PASS disconnect during unavailable map restoration cleaned up the pause")
                                log("CONNECT_UNASSIGNED")
                                wait_for(function() return attached(guest, saved.last) end, function(rider)
                                    assert(api.get_passenger_seat(rider) == saved.last)
                                    assert(running(detached).state == "stopped" and running(detached).speed == 0)
                                    no_loading()
                                    log("PASS restored into the unassigned wagon after offline split and route removal")
                                    assert(core.kick_player(guest, "Test reconnect after interact revocation"))
                                    wait_for(function() return not player(guest) end, function()
                                        local privileges = core.get_player_privs(guest)
                                        local revoked = table.copy(privileges)
                                        revoked.interact = nil
                                        core.set_player_privs(guest, revoked)
                                        log("CONNECT_NO_INTERACT")
                                        wait_for(function() return player(guest) end, function(joined_without_interact)
                                            assert(not core.check_player_privs(guest, "interact"))
                                            assert(not joined_without_interact:get_attach())
                                            no_loading()
                                            nearby(joined_without_interact, 134)
                                            assert(core.registered_chatcommands.rail_exit.func(guest, ""))
                                            core.set_player_privs(guest, privileges)
                                            log("PASS revoked interact stopped reconnect and allowed offline seat release")
                                            opposite_trains(p, joined_without_interact)
                                        end)
                                    end)
                                end)
                            end)
                        end)
                end)
            end, 12)
        end)
    end)
end

local function restart_test(saved)
    wait_for(function()
        local status = running(saved.group)
        return status.distance < saved.distance - 8
    end, function()
        assert(not player(owner) and not player(guest))
        assert(api.get_statistics().passengers.reservations == 2)
        assert(api.get_statistics().entity_count == 0)
        log("PASS saved dispatch continued with two offline seats and zero projections")
        log("CONNECT_BOTH")
        wait_for(function()
            return attached(owner, saved.first) and attached(guest, saved.last)
        end, function(g)
            no_loading()
            local p = player(owner)
            assert(api.get_vehicle(saved.last).consist_id == saved.group)
            assert(api.get_passenger_seat(p) == saved.first)
            wait_for(function() return running(saved.group).speed >= 7.8 end, function()
                assert(api.request_exit(p, context(p)))
                assert(not p:get_attach() and running(saved.group).speed >= 7.8)
                log("PASS concurrent reconnect restored stable seats and moving exit near 8 nodes/s in reverse")
                test_faults(saved, p, g)
            end)
        end)
    end)
end

local function test_controls(p, id, done)
    if not core.settings:get_bool("passenger_fixture_keys", false) then done(); return end
    local yaw = p:get_look_horizontal()
    local parent = p:get_attach()
    local forward = parent:get_rotation().y
    local function menu_open()
        return observed[owner] and observed[owner].spec:find("Passenger Minecart", 1, true)
    end
    local function verify_aux1()
        wait_for(menu_open, function()
            assert(attached(owner, id), "Sneak, Jump or a short chord released the seat")
            assert(math.abs(p:get_look_horizontal() - yaw) > .05 and parent:get_rotation().y == forward)
            log("CONTROL_MENU")
            wait_for(function() return not p:get_attach() end, function()
                assert(api.get_statistics().passengers.reservations == 1)
                log("PASS native camera, Aux1 menu, single-key and short-chord rejection, and held-chord exit")
                nearby(p, 4.5)
                assert(api.board(p, id, "main", context(p, id)))
                done()
            end)
        end)
    end
    p:set_look_vertical(1.25)
    log("CONTROL_READY")
    wait_for(menu_open, function()
        assert(attached(owner, id))
        observed[owner] = nil
        log("CONTROL_CLICK_MENU")
        wait_for(function() return observed[owner] and observed[owner].spec:find(";refuel;", 1, true) end, function()
            assert(attached(owner, id))
            observed[owner] = nil
            log("CONTROL_LOCOMOTIVE_MENU")
            verify_aux1()
        end)
    end)
end

local function test_seated_locomotive_menu(p, seat, engine, group)
    nearby(p, 6)
    assert(api.board(p, seat, "main", context(p, seat)))
    local vehicle, reason = api.check_vehicle_access(engine, context(p, engine), 5)
    assert(not vehicle and reason == "too_far", reason)
    assert(luantorio.locomotive.open_passenger(p))
    assert(observed[owner].spec:find(";locomotive;", 1, true))
    fields(p, {locomotive = "true"})
    assert(observed[owner].spec:find(";refuel;", 1, true) and observed[owner].spec:find(";consist;", 1, true))
    local inv = p:get_inventory()
    local canister = ItemStack("luantorio:ethanol_canister")
    local initial_fuel = api.get_vehicle(engine).fuel
    assert(inv:add_item("main", canister):is_empty())
    fields(p, {refuel = "true"})
    assert(api.get_vehicle(engine).fuel == initial_fuel + 2000)
    fields(p, {recover = "true"})
    assert(api.get_vehicle(engine).fuel == initial_fuel and inv:remove_item("main", canister):equals(canister))
    fields(p, {route = "true"})
    assert(observed[owner].spec:find("Exit the passenger cart before changing routes", 1, true))
    assert(not observed[owner].spec:find(";assign;", 1, true))
    fields(p, {back = "true"})
    fields(p, {consist = "true"})
    assert(observed[owner].spec:find("Consist in route order", 1, true))
    fields(p, {back = "true"})
    fields(p, {back = "true"})
    assert(observed[owner].spec:find("Passenger Minecart", 1, true) and attached(owner, seat))
    fields(p, {locomotive = "true"})
    local stale = observed[owner].form
    assert(api.request_exit(p, context(p)))
    for _, callback in ipairs(core.registered_on_player_receive_fields) do
        assert(not callback(p, stale, {start = "true"}))
    end
    assert(running(group).state == "stopped")
    log("PASS owner used the locomotive menu beyond walk-up reach and exit invalidated it")
end

local function prepare_restart(p, ride)
    local group, first, last = ride.group, ride.first, ride.last
    nearby(p, 138)
    assert(core.kick_player(guest, "Test offline coupling and restart"))
    wait_for(function() return not player(guest) end, function()
        local ok, reason = api.board(p, last, "main", context(p, last))
        assert(not ok and reason == "seat_claimed", reason)
        local _, detached = assert(api.uncouple(group, 3, context(p)))
        assert(api.get_vehicle(last).consist_id == detached)
        local removed, why = api.remove_vehicle(last, context(p, last))
        assert(not removed and why == "vehicle_in_use", why)
        assert(api.set_rider_access(detached, guest, false, context(p)))
        local job = assert(api.request_route(route_begin, route_end, context(p)))
        wait_for(function()
            local status = assert(api.get_route_job(job))
            assert(status.state ~= "rejected", status.reason)
            return status.route_id
        end, function(replacement)
            assert(replacement ~= ride.route)
            assert(api.assign_route(group, replacement, context(p)))
            assert(api.assign_route(detached, replacement, context(p)))
            ride.route = replacement
            assert(api.couple(first, "front", last, "rear", context(p)))
            assert(api.set_rider_access(group, guest, false, context(p)))
            nearby(p, 137)
            assert(api.board(p, first, "main", context(p, first)))
            assert(api.request_reverse(group, context(p)))
            local coal, local_group = api.create_vehicle("luantorio:coal_locomotive",
                {position = V.offset(route_begin, 0, 0, 127), toward = V.offset(route_begin, 0, 0, 128)}, context(p))
            assert(coal, local_group)
            assert(api.change_fuel(coal, 400, context(p, coal), true) == 400)
            assert(api.request_departure(local_group, nil, context(p, coal)))
            wait_for(function() return running(local_group).speed >= .5 end, function()
                assert(api.request_departure(group, "start", context(p)))
                assert(core.kick_player(owner, "Test offline owner over server restart"))
                wait_for(function()
                    local status = running(group)
                    return not player(owner) and status.speed >= 2 and status.distance
                end, function(distance)
                    assert(running(local_group).state == "stopped" and running(local_group).speed == 0)
                    log("PASS owner disconnect stopped local Coal drive while routed dispatch continued")
                    ride.distance = distance
                    storage:set_string("restart", core.write_json(ride))
                    log("PASS offline seat rejected boarding and retrieval and survived coupling and route replacement")
                    log("RESTART")
                    core.request_shutdown("test saved dispatch", false, 0)
                end)
            end)
        end)
    end)
end

local function travel_offline(p, rider, ride)
    local group, last = ride.group, ride.last
    log(("PASS occupied production wagon passed low roof, native HP %d"):format(rider:get_hp()))
    assert(attached(guest, last))
    assert(core.kick_player(guest, "Test offline virtual travel"))
    local before = running(group).distance
    local fuel = api.get_vehicle(ride.engine).fuel
    wait_for(function() return not player(guest) and running(group).distance > before + 18 end, function()
        assert(api.get_vehicle(ride.engine).fuel < fuel)
        assert(api.get_statistics().passengers.reservations == 1)
        log("CONNECT_GUEST")
        wait_for(function() return running(group).state == "restoring_passenger" end, function()
            local compare = core.compare_block_status
            core.compare_block_status = function(pos, state)
                if state == "active" then return false end
                return compare(pos, state)
            end
            local stopped = running(group).distance
            core.after(1.6, function()
                assert(running(group).distance == stopped and running(group).speed == 0)
                assert(api.get_statistics().passengers.activation_requests >= 1)
                core.compare_block_status = compare
            end)
        end)
        wait_for(function() return attached(guest, last) end, function(joined)
            assert(running(group).distance > before + 18)
            assert(api.get_passenger_seat(joined) == last)
            local again = running(group).distance
            wait_for(function() return running(group).distance > again + 5 end, function()
                no_loading()
                log("PASS remote underground reconnect and dispatch resume")
                wait_for(function() return running(group).state == "at_station" end, function()
                    prepare_restart(p, ride)
                end)
            end)
        end)
    end)
end

local function first_test(route)
    local p, g = player(owner), player(guest)
    -- Place a production wagon through its item callback on unassigned rails.
    nearby(p, 1)
    local stack = ItemStack(wagon)
    p:set_wielded_item(stack)
    core.registered_items[wagon].on_place(stack, p,
        {type = "node", under = route_begin, above = V.offset(route_begin, 0, 1, 0)})
    assert(p:get_wielded_item():is_empty())
    wait_for(function()
        for obj in core.objects_inside_radius(route_begin, 3) do
            local entity = obj:get_luaentity()
            if entity and entity.vehicle and api.get_vehicle(entity.vehicle).type == wagon then return obj end
        end
    end, function(cart)
        local solo = cart:get_luaentity().vehicle
        local record = api.get_vehicle(solo)
        assert(record.type == wagon and not api.get_consist(record.consist_id).route)
        cart:right_click(p)
        assert(attached(owner, solo))
        p:set_wielded_item(ItemStack("luantorio:wrench"))
        local previous_form = observed[owner].form
        cart:right_click(p)
        assert(observed[owner].form ~= previous_form and observed[owner].spec:find("Passenger Minecart", 1, true))
        assert(attached(owner, solo) and api.get_statistics().passengers.reservations == 1)
        p:set_wielded_item(ItemStack(""))
        local privileges = core.get_player_privs(owner)
        local revoked = table.copy(privileges)
        revoked.interact = nil
        core.set_player_privs(owner, revoked)
        fields(p, {refresh = "true"})
        assert(not observed[owner].spec:find(";start;", 1, true))
        assert(observed[owner].spec:find(";exit;", 1, true))
        fields(p, {exit = "true"})
        assert(not p:get_attach())
        core.set_player_privs(owner, privileges)
        nearby(p, 1)
        log("PASS unassigned parked production cart boards on body right-click and exits through its menu without interact")
        assert(api.get_inventory_snapshot(solo, context(p, solo)) == nil)
        assert(luantorio.locomotive.retrieve(p, context(p, solo), record, api.get_consist(record.consist_id)))
        assert(not api.get_vehicle(solo) and p:get_inventory():contains_item("main", wagon))

        local engine, group = api.create_vehicle(locomotive, {route_id = route, distance = .55}, context(p))
        assert(engine, group)
        local freight = assert(api.create_coupled_vehicle("luantorio:minecart_t1", engine, "front", context(p, engine)))
        local first = assert(api.create_coupled_vehicle(wagon, freight, "front", context(p, freight)))
        local last = assert(api.create_coupled_vehicle(wagon, first, "front", context(p, first)))
        assert(api.change_fuel(engine, 8000, context(p, engine), true) == 8000)
        local denied, reason = api.board(g, last, "main", context(g, last))
        assert(not denied and reason == "access_denied")
        assert(luantorio.locomotive.open_passenger_access(p, engine, api.get_vehicle(engine).generation))
        fields(p, {grant = "true", rider_name = guest})
        fields(p, {quit = "true"})
        test_seated_locomotive_menu(p, last, engine, group)
        observed[owner] = nil
        nearby(p, 4.5)
        nearby(g, 6)
        assert(api.board(p, first, "main", context(p, first)))
        assert(api.board(g, last, "main", context(g, last)))
        assert(attached(owner, first) and attached(guest, last))
        assert(g:get_properties().collisionbox[5] == 1)
        local train = assert(core.registered_chatcommands.train)
        local exit = assert(core.registered_chatcommands.rail_exit)
        assert(train.func(guest, ""))
        assert(not observed[guest].spec:find(";start;", 1, true))
        assert(not observed[guest].spec:find(";locomotive;", 1, true))
        local guest_form = observed[guest].form
        fields(g, {locomotive = "true"})
        assert(observed[guest].form == guest_form)
        fields(g, {start = "true"})
        assert(running(group).state == "stopped")
        assert(not exit.func(guest, owner))
        test_controls(p, first, function()
            assert(train.func(owner, ""))
            fields(p, {start = "true"})
            wait_for(function() return running(group).speed >= 2 end, function()
                local speed = running(group).speed
                assert(exit.func(owner, ""))
                assert(not p:get_attach() and not train.func(owner, ""))
                assert(running(group).speed == speed)
                log(("PASS owner menu dispatched and moving exit at %.2f nodes/s"):format(speed))
                wait_for(function() return running(group).distance > 26 end, function()
                    local ok, why = api.request_exit(g, context(g))
                    assert(not ok and why == "no_safe_exit" and attached(guest, last), why)
                    log("PASS obstructed moving exit retained the native attachment and reservation")
                end)
                wait_for(function() return running(group).distance > 42 end, function()
                    travel_offline(p, g, {group = group, first = first, last = last, engine = engine, route = route})
                end)
            end)
        end)
    end)
end

core.after(0, function()
    test_recipe()
    local record = storage:get_string("restart")
    if record ~= "" then restart_test(assert(core.parse_json(record))) else start_route(first_test) end
end)
