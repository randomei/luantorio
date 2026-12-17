local api, V = luantorio.railway, vector
local fixture_name = "rail_dispatch"
local engine_type = "luantorio:biofuel_locomotive"
local cart_type = "luantorio:minecart_t1"

local function wait_for(check, done)
    local deadline = core.get_us_time() + 18000000
    local function step()
        local result = check()
        if result then done(result); return end
        assert(core.get_us_time() < deadline, "shared railway fixture timed out")
        core.after(.05, step)
    end
    step()
end

local function log(fmt, ...)
    core.log("action", "RAILWAY " .. fmt:format(...))
end

local storage = core.get_mod_storage()
local restored = storage:get_string("shared_railway")
if restored ~= "" then
    local expected = assert(core.parse_json(restored))
    core.after(0, function()
        local engine = assert(api.get_vehicle(expected.engine))
        local group = assert(api.get_consist(engine.consist_id))
        assert(group.path and not group.route and group.state == "stopped" and group.distance == expected.distance)
        assert(engine.fuel == expected.fuel and engine.fuel_credit == expected.credit)
        local coal = assert(api.get_vehicle(expected.coal))
        local local_run = assert(api.get_consist(coal.consist_id))
        assert(not local_run.route and local_run.state == "stopped" and local_run.speed == 0)
        local travelled = expected.coal_distance - local_run.distance
        local spent = expected.coal_fuel + expected.coal_credit - coal.fuel - coal.fuel_credit
        assert(travelled >= 0 and travelled < .25 and math.abs(spent - travelled * .60) < 1e-8)
        local tails = assert(core.parse_json(storage:get_string("tail_placement")))
        for _, record in ipairs(tails) do
            local consist = assert(api.get_consist(record.group))
            assert(#consist.vehicles == record.size and api.get_vehicle(record.last).consist_id == record.group)
        end
        wait_for(function()
            local a, b = api.get_route(expected.first, true), api.get_route(expected.second, true)
            return a and b and not a.reason and not b.reason
        end, function()
            log("PASS shared_restart unassigned position and fuel preserved and local drive stayed stopped")
            core.request_shutdown("shared railway restart verified", false, 0)
        end)
    end)
    return
end

core.register_entity("railway_fixture:contact", {
    initial_properties = {
        visual = "cube", textures = {"default_stone.png"}, visual_size = V.new(.4, .4, .4),
        hp_max = 60, physical = true, collide_with_objects = false,
        collisionbox = {-.2, -.2, -.2, .2, .2, .2},
    },
    on_activate = function(self) self.object:set_armor_groups({fleshy = 100}) end,
    on_punch = function(self, _, _, _, _, damage) self.strike = damage end,
})

local function pose_of(id)
    for object in core.objects_inside_radius(core.get_player_by_name(fixture_name):get_pos(), 31) do
        local ent = object:get_luaentity()
        if ent and ent.vehicle == id then return object end
    end
end

local function aim(player, pos, direction)
    player:set_pos(pos)
    player:set_look_horizontal(direction == 1 and 0 or math.pi)
    player:set_look_vertical(0)
end

local function test_wrench_take(player, done)
    local rail = V.new(0, 0, 7)
    local wrench = ItemStack("luantorio:wrench")
    local inv = player:get_inventory()
    local stock = {"luantorio:minecart_t1", "luantorio:minecart_t2", "luantorio:passenger_minecart",
        "luantorio:coal_locomotive", "luantorio:biofuel_locomotive"}
    local form, spec
    local show = core.show_formspec
    core.show_formspec = function(name, formname, formspec)
        if name == fixture_name then form, spec = formname, formspec end
        show(name, formname, formspec)
    end
    local function take()
        for _, callback in ipairs(core.registered_on_player_receive_fields) do
            if callback(player, form, {take = true, quit = true}) then break end
        end
    end
    local function next_stock(index)
        local item = stock[index]
        if not item then
            core.show_formspec = show
            log("PASS wrench_take returned all production stock once and respected cargo, seats and fuel")
            done()
            return
        end
        local id = assert(api.create_vehicle(item, {position = rail}, {player = player}))
        local context = {player = player, generation = api.get_vehicle(id).generation}
        wait_for(function() return pose_of(id) end, function(ref)
            local function open()
                local previous = form
                ref:right_click(player)
                assert(form ~= previous and spec:find(";take;", 1, true), item)
            end
            local stored = ItemStack("default:pick_steel")
            stored:set_wear(412)
            if index == 1 then
                assert(api.insert_stack(id, stored, context):is_empty())
                open()
                take()
                assert(api.get_inventory_snapshot(id, context)[1]:equals(stored))
                assert(api.extract_stack(id, 1, 1, context):equals(stored))
            elseif index == 3 then
                open()
                assert(api.board(player, id, "main", context))
                take()
                assert(api.get_passenger_seat(player) == id)
                assert(api.request_exit(player, context))
                aim(player, V.offset(rail, 2, -.5, 0), 1)
            elseif index >= 4 then
                assert(api.change_fuel(id, 1, context, true) == 1)
                open()
                take()
                assert(api.get_vehicle(id).fuel == 1)
                assert(api.change_fuel(id, -1, context, true) == -1)
            end
            assert(not inv:contains_item("main", item))
            open()
            take()
            take()
            assert(not api.get_vehicle(id))
            assert(inv:remove_item("main", item):equals(ItemStack(item)) and not inv:contains_item("main", item))
            next_stock(index + 1)
        end)
    end
    player:set_physics_override({gravity = 0})
    aim(player, V.offset(rail, 2, -.5, 0), 1)
    player:set_wielded_item(wrench)
    next_stock(1)
end

local function test_tail_placement(player, done)
    local info = {player = player}
    local stack = ItemStack(cart_type)
    local function fill(z)
        local rail = V.new(-4, 0, z)
        core.set_node(V.offset(rail, 0, -1, 0), {name = "default:stone"})
        core.set_node(rail, {name = "carts:rail"})
    end
    for z = 10, 55 do fill(z) end
    aim(player, V.new(-2, -.5, 10), 1)
    local engine, train = api.create_vehicle("luantorio:coal_locomotive", {position = V.new(-4, 0, 10)}, info)
    assert(engine, train)
    local function click(id, after, wielded)
        wait_for(function() return pose_of(id) end, function(ref)
            player:set_wielded_item(wielded or stack)
            ref:right_click(player)
            after()
        end)
    end
    local function check(engine_id, group_id, direction, limit, finished)
        local engine_pos = assert(pose_of(engine_id)):get_pos()
        local interior
        local function add(index)
            local item = index == 2 and "luantorio:passenger_minecart" or index == 3 and "luantorio:minecart_t2"
                or cart_type
            local wielded = ItemStack(item)
            click(index > 2 and interior or engine_id, function()
                local group = api.get_consist(group_id)
                if index > limit then
                    assert(player:get_wielded_item():equals(wielded) and #group.vehicles == limit + 1)
                    finished(group.vehicles[direction == 1 and 1 or #group.vehicles].id)
                    return
                end
                assert(player:get_wielded_item():is_empty() and #group.vehicles == index + 1)
                local tail = group.vehicles[direction == 1 and 1 or #group.vehicles]
                assert(tail.type == item)
                wait_for(function() return pose_of(tail.id) end, function(ref)
                    assert(math.abs(ref:get_pos().z - (engine_pos.z - direction * index * 1.95)) < .001)
                    assert(V.distance(assert(pose_of(engine_id)):get_pos(), engine_pos) < .001)
                    if index == 1 then interior = tail.id end
                    add(index + 1)
                end)
            end, wielded)
        end
        add(1)
    end
    click(engine, function()
        assert(player:get_wielded_item():equals(stack) and #api.get_consist(train).vehicles == 1)
        for z = 0, 9 do fill(z) end
        local blocker = assert(api.create_vehicle(cart_type, {position = V.new(-4, 0, 9)}, info))
        click(engine, function()
            assert(player:get_wielded_item():equals(stack) and #api.get_consist(train).vehicles == 1)
            assert(api.remove_vehicle(blocker, info))
            assert(api.request_reverse(train, info))
            check(engine, train, 1, 4, function(coal_tail)
                aim(player, V.new(-2, -.5, 30), -1)
                local job = assert(api.request_route(V.new(-4, 0, 24), V.new(-4, 0, 55), info))
                wait_for(function() return api.get_route_job(job).route_id end, function(route)
                    local biofuel, group = api.create_vehicle(engine_type, {
                        route_id = route, distance = 6, orientation = -1, direction = -1,
                    }, info)
                    assert(biofuel, group)
                    wait_for(function() return pose_of(biofuel) end, function()
                        check(biofuel, group, -1, 8, function(biofuel_tail)
                            assert(api.get_consist(group).route == route)
                            storage:set_string("tail_placement", core.write_json({
                                {group = train, last = coal_tail, size = 5},
                                {group = group, last = biofuel_tail, size = 9},
                            }))
                            log("PASS tail_placement both locomotives, free rails and limits")
                            done()
                        end)
                    end)
                end)
            end)
        end)
    end)
end

local function route_job(player, a, b, done)
    local job = assert(api.request_route(V.new(0, 0, a), V.new(0, 0, b), {player = player}))
    wait_for(function()
        local state = api.get_route_job(job)
        assert(state.state ~= "rejected", state.reason)
        return state.route_id
    end, done)
end

local function test_loop_tail(player, done)
    local info = {player = player}
    for x = 4, 6 do
        for z = 0, 4 do
            if x == 4 or x == 6 or z == 0 or z == 4 then
                core.set_node(V.new(x, -1, z), {name = "default:stone"})
                core.set_node(V.new(x, 0, z), {name = "carts:rail"})
            end
        end
    end
    aim(player, V.new(2, -.5, 2), -1)
    local job = assert(api.request_route(V.new(4, 0, 0), V.new(4, 0, 2), info))
    wait_for(function() return api.get_route_job(job).route_id end, function(route)
        local engine, train = api.create_vehicle("luantorio:coal_locomotive",
            {route_id = route, distance = 1.45, orientation = -1, direction = -1}, info)
        assert(engine, train)
        assert(api.release_route(route, info))
        local parked = api.get_consist(train)
        assert(parked.path.length == 2)
        wait_for(function() return pose_of(engine) end, function(ref)
            local before = ref:get_pos()
            player:set_wielded_item(ItemStack(cart_type))
            ref:right_click(player)
            local group = api.get_consist(train)
            assert(player:get_wielded_item():is_empty() and #group.vehicles == 2)
            local cart = group.vehicles[2].id
            wait_for(function() return pose_of(cart) end, function(new)
                assert(V.distance(assert(pose_of(engine)):get_pos(), before) < .001)
                assert(math.abs(new:get_pos().z - before.z - 1.95) < .001)
                assert(group.path.length == 11)
                log("PASS loop_tail used connected rail behind the parked locomotive")
                done()
            end)
        end)
    end)
end

local function main(player)
    local info = {player = player}
    local function context(id)
        return {player = player, generation = api.get_vehicle(id).generation}
    end
    local function place_item(name, track)
        player:set_wielded_item(ItemStack(name))
        core.registered_items[name].on_place(player:get_wielded_item(), player, {type = "node", under = track})
        assert(player:get_wielded_item():is_empty(), "placement did not consume the item")
        return function()
            for object in core.objects_inside_radius(track, 1) do
                local ent = object:get_luaentity()
                local v = ent and ent.vehicle and api.get_vehicle(ent.vehicle)
                if v and v.type == name then return v end
            end
        end
    end

    local function test_local_coal(done)
        aim(player, V.new(2, -.5, 6), 1)
        wait_for(place_item("luantorio:coal_locomotive", V.new(4, 0, 6)), function(engine)
            local group = engine.consist_id
            assert(api.change_fuel(engine.id, 400, context(engine.id), true) == 400)
            local active = core.compare_block_status
            core.compare_block_status = function(pos, state)
                if state == "active" and pos.x == 4 and pos.z >= 11 then return false end
                return active(pos, state)
            end
            local before = pose_of(engine.id):get_pos().z
            local data = luantorio.maploading.get_data_statistics()
            assert(api.request_departure(group, nil, context(engine.id)))
            wait_for(function()
                local status = api.get_status(group)
                assert(status.state ~= "blocked" and status.state ~= "recovery", status.reason)
                return status.state == "stopped"
            end, function()
                core.compare_block_status = active
                local after = pose_of(engine.id):get_pos().z
                local fuel = api.get_vehicle(engine.id)
                assert(math.abs(after - 9.45) < .02 and after > before)
                assert(math.abs((400 - fuel.fuel - fuel.fuel_credit) - (after - before) * .60) < .02)
                local current = luantorio.maploading.get_data_statistics()
                assert(current.owners == data.owners and current.loads == data.loads)
                log("PASS local_coal fuel accounted and stopped before inactive track")
                done(engine.id)
            end)
        end)
    end

    local function test_routes(engine, low, group, coal)
        assert(low:get_velocity().x > 0 or low:get_pos().x > .1)
        assert(low:get_hp() == 60 and api.get_vehicle(engine).fuel == 0)
        log("SHARED hand push moved an entity without damage or fuel")
        route_job(player, 0, 56, function(primary)
            route_job(player, 0, 42, function(shorter)
                local routes = assert(api.get_routes_at(V.new(0, 0, 0), info))
                assert(#routes == 2)
                local selected = assert(api.get_compatible_routes(group, context(engine)))
                assert(#selected == 2)
                local inactive_cart = assert(api.create_vehicle(cart_type, {route_id = primary, distance = 14}, info))
                local overlap, reason = api.create_vehicle(cart_type, {route_id = primary, distance = 14}, info)
                assert(not overlap and reason == "route_occupied", reason)
                local local_overlap, local_reason = api.create_vehicle(cart_type, {position = V.new(0, 0, 14)}, info)
                assert(not local_overlap and local_reason == "route_occupied", local_reason)
                local engine_pos = pose_of(engine):get_pos()
                player:set_pos(V.offset(engine_pos, 2, -.4, 0))
                local forms, display = {}, core.show_formspec
                core.show_formspec = function(name, form, spec)
                    forms.name, forms.spec = form, spec
                    display(name, form, spec)
                end
                local function fields(values)
                    for _, callback in ipairs(core.registered_on_player_receive_fields) do
                        if callback(player, forms.name, values) then break end
                    end
                end
                player:set_wielded_item(ItemStack(""))
                pose_of(engine):right_click(player)
                assert(forms.spec:find("No route selected", 1, true))
                fields({route = true})
                assert(forms.spec:find("selected_route", 1, true))
                local choice = selected[1].id == primary and 1 or 2
                fields({selected_route = tostring(choice), assign = true})
                assert(api.get_consist(group).route == primary)
                fields({back = true})
                assert(api.change_fuel(engine, 8000, context(engine), true) == 8000)
                local slower = assert(core.add_entity(V.new(0, -.25, engine_pos.z + 3.2), "railway_fixture:contact"))
                local faster = assert(core.add_entity(V.new(0, -.25, engine_pos.z + 12), "railway_fixture:contact"))
                fields({start = true})
                assert(api.get_status(group).state == "preparing")
                assert(not api.release_route(primary, info))
                wait_for(function()
                    local a, b = slower:get_luaentity(), faster:get_luaentity()
                    return a.strike and b.strike
                end, function()
                    assert(faster:get_luaentity().strike > slower:get_luaentity().strike)
                    assert(faster:get_hp() < slower:get_hp())
                    assert(api.get_vehicle(inactive_cart))
                    player:set_pos(V.offset(pose_of(engine):get_pos(), 2, -.4, 0))
                    fields({stop = true})
                    wait_for(function()
                        local status = api.get_status(group)
                        assert(status.state ~= "blocked" and status.state ~= "recovery", status.reason)
                        return status.state == "stopped"
                    end, function()
                        local before = pose_of(engine):get_pos()
                        local fuel = api.get_vehicle(engine).fuel
                        local rail = V.new(0, 0, math.floor(before.z + .5))
                        player:set_pos(V.offset(rail, 2, 0, 0))
                        local wrench = ItemStack("luantorio:wrench")
                        player:set_wielded_item(wrench)
                        core.set_node(rail, {name = "carts:brakerail"})
                        assert(#api.get_routes_at(rail, info) == 0)
                        core.registered_items[wrench:get_name()].on_place(wrench, player, {type = "node", under = rail})
                        assert(forms.spec:find(";release;", 1, true) and forms.spec:find(";select_rail;", 1, true))
                        local owned = assert(api.get_routes_at(rail, info, true))
                        assert(#owned == 2)
                        fields({selected_route = tostring(owned[1].id == primary and 1 or 2), release = true})
                        assert(not api.get_route(primary) and forms.spec:find("Route removed", 1, true))
                        core.set_node(rail, {name = "carts:rail"})
                        core.show_formspec = display
                        assert(not api.get_consist(group).route and api.get_vehicle(engine).fuel == fuel)
                        assert(not api.get_consist(api.get_vehicle(inactive_cart).consist_id).route)
                        assert(api.get_route(shorter))
                        wait_for(function() return pose_of(engine) end, function(ref)
                            assert(V.distance(before, ref:get_pos()) < 1e-5)
                            route_job(player, 0, 56, function(recreated)
                                assert(recreated ~= primary and #api.get_routes_at(V.new(0, 0, 0), info) == 2)
                                local record = api.get_vehicle(engine)
                                local coal_record = api.get_vehicle(coal)
                                assert(api.request_reverse(coal_record.consist_id, context(coal)))
                                assert(api.request_departure(coal_record.consist_id, nil, context(coal)))
                                local coal_distance = api.get_consist(coal_record.consist_id).distance
                                assert(api.get_status(coal_record.consist_id).state == "preparing")
                                storage:set_string("shared_railway", core.write_json({
                                    engine = engine, distance = api.get_consist(group).distance,
                                    fuel = record.fuel, credit = record.fuel_credit, first = shorter, second = recreated,
                                    coal = coal, coal_distance = coal_distance, coal_fuel = coal_record.fuel,
                                    coal_credit = coal_record.fuel_credit,
                                }))
                                log("PASS shared rolling_stock_overlap low=%d high=%d",
                                    slower:get_luaentity().strike, faster:get_luaentity().strike)
                                log("PASS duplicate placement denied and wrench removed a route from a replaced rail")
                                core.request_shutdown("shared routes fixture complete", false, 0)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end

    player:set_physics_override({gravity = 0})
    aim(player, V.new(2, -.5, 6), 1)
    wait_for(place_item(cart_type, V.new(4, 0, 6)), function(cart)
        assert(api.get_consist(cart.consist_id).path.parking_only)
        local pushed, reason = api.push_vehicle(cart.id, context(cart.id))
        assert(not pushed and reason == "missing_connected_rail", reason)
        for x = 5, 10 do
            core.set_node(V.new(x, -1, 6), {name = "default:stone"})
            core.set_node(V.new(x, 0, 6), {name = "carts:rail"})
        end
        player:set_look_horizontal(-math.pi * .5)
        assert(api.push_vehicle(cart.id, context(cart.id)))
        wait_for(function() return api.get_status(cart.consist_id).state == "stopped" end, function()
            assert(not api.get_consist(cart.consist_id).path.parking_only)
            assert(pose_of(cart.id):get_pos().x > 6)
            assert(api.remove_vehicle(cart.id, context(cart.id)))
            log("PASS isolated cart realigned and moved on a perpendicular track extension")
            for x = 5, 10 do core.remove_node(V.new(x, 0, 6)) end
            for z = 7, 12 do
                core.set_node(V.new(4, -1, z), {name = "default:stone"})
                core.set_node(V.new(4, 0, z), {name = "carts:rail"})
            end
            test_local_coal(function(coal)
                wait_for(place_item(engine_type, V.new(0, 0, 5)), function(v)
                    local engine, group = v.id, v.consist_id
                    assert(not api.get_consist(group).route and v.fuel == 0)
                    wait_for(place_item(cart_type, V.new(0, 0, 7)), function(cart)
                        assert(not api.get_consist(cart.consist_id).route)
                        local target = assert(core.add_entity(V.new(.06, -.25, 6.7), "railway_fixture:contact"))
                        pose_of(engine):punch(player, 1, {damage_groups = {fleshy = 1}}, V.new(0, 0, 1))
                        assert(api.get_status(group).state == "preparing")
                        wait_for(function() return api.get_status(group).state == "stopped" end, function()
                            assert(api.get_status(group).distance > 6 and api.get_consist(cart.consist_id).speed == 0)
                            test_routes(engine, target, group, coal)
                        end)
                    end)
                end)
            end)
        end)
    end)
end

core.after(0, function()
    core.emerge_area(V.new(-5, -5, -5), V.new(5, 5, 72), function(_, _, left)
        if left ~= 0 then return end
        core.after(0, function()
            for z = 0, 65 do
                core.set_node(V.new(0, -1, z), {name = "default:stone"})
                core.set_node(V.new(0, 0, z), {name = "carts:rail"})
            end
            core.set_node(V.new(4, -1, 6), {name = "default:stone"})
            core.set_node(V.new(4, 0, 6), {name = "carts:rail"})
            log("READY shared")
            wait_for(function() return core.get_player_by_name(fixture_name) end, function(player)
                test_wrench_take(player, function()
                    test_tail_placement(player, function()
                        test_loop_tail(player, function() main(player) end)
                    end)
                end)
            end)
        end)
    end)
end)
