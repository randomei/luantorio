local api, V = luantorio.railway, vector
local storage, fault = core.get_mod_storage(), core._freight_fixture
local driver = "freight_driver"
local loader, unloader = "luantorio:minecart_loader", "luantorio:minecart_unloader"
local t1, t2, passenger = "luantorio:minecart_t1", "luantorio:minecart_t2", "luantorio:passenger_minecart"
local locomotive, station = "luantorio:coal_locomotive", "luantorio:railway_station_t1"
if core.settings:get_bool("freight_test_station_t2", false) then station = "luantorio:railway_station_t2" end
local small_ore, iron = "freight_fixture:ore", "default:iron_lump"
local uncertain = core.settings:get_bool("freight_test_uncertain", false)
local native = core.settings:get_bool("freight_test_native", false)
local protection, form, rendered
local stock_protection = core.is_protected
core.is_protected = function(pos, name)
    return (protection and V.equals(protection, pos)) or stock_protection(pos, name)
end
assert(api.register_transit_authorizer(function(pos, name) return not core.is_protected(pos, name) end))

core.register_craftitem(small_ore, {description = "Fixture Ore", inventory_image = "default_iron_lump.png", stack_max = 4})
local function log(message) core.log("action", "FREIGHT " .. message) end

local show = core.show_formspec
core.show_formspec = function(name, token, spec)
    if name == driver then
        form, rendered = token, spec
        if native and spec:find("Make room in the unloader buffer", 1, true) then log("NATIVE reason") end
    end
    return show(name, token, spec)
end

local function wait_for(check, seconds, label)
    local deadline = core.get_us_time() + seconds * 1e6
    repeat
        local ok = check()
        if ok then return ok end
        assert(core.get_us_time() < deadline, "timed out: " .. label)
        coroutine.yield()
    until false
end

local function pause(seconds)
    local deadline = core.get_us_time() + seconds * 1e6
    wait_for(function() return core.get_us_time() >= deadline end, seconds + 1, "pause")
end

local function run(body)
    local worker = coroutine.create(body)
    local function step()
        local ok, err = coroutine.resume(worker)
        assert(ok, debug.traceback(worker, tostring(err)))
        if coroutine.status(worker) ~= "dead" then core.after(.03, step) end
    end
    step()
end

local function place(pos, name, player)
    local below = V.offset(pos, 0, -1, 0)
    core.set_node(below, {name = "default:stone"})
    player:set_pos(V.offset(pos, -2, 0, 0))
    local left = core.registered_nodes[name].on_place(ItemStack(name), player,
        {type = "node", under = below, above = pos})
    assert(left:is_empty() and core.get_node(pos).param2 == 1, "device placement")
end

local function open(pos, player)
    player:set_pos(V.offset(pos, -2, 0, 0))
    local node = core.get_node(pos)
    core.registered_nodes[node.name].on_rightclick(pos, node, player, ItemStack(""))
end

local function submit(player, fields, token)
    for _, callback in ipairs(core.registered_on_player_receive_fields) do
        if callback(player, token or form, fields) then return end
    end
    error("unhandled formspec")
end

local function device(pos, player)
    return assert(api.get_freight_device(pos, {player = player}), "freight device " .. core.pos_to_string(pos))
end

local function saved()
    return assert(core.parse_json(fault.read()))
end

local function tally(slots, item)
    local total = 0
    for _, slot in ipairs(slots or {}) do
        local name, count = slot:match("^(%S+) (%d+)")
        if name == item then total = total + tonumber(count) end
    end
    return total
end

local function exact(a, b)
    return table.concat(a, "|") == table.concat(b, "|")
end

local function set_box(pos, slots)
    core.set_node(pos, {name = "luantorio:strongbox"})
    local inv = core.get_meta(pos):get_inventory()
    for i, stack in ipairs(slots or {}) do inv:set_stack("main", i, stack) end
    return inv
end

local function set_cache(pos, name, count)
    core.set_node(pos, {name = "luantorio:cache"})
    if count > 0 then assert(luantorio.storage.insert(pos, name, count) == 0) end
end

local function box_count(pos, item)
    local total = 0
    local inv = core.get_meta(pos):get_inventory()
    for _, stack in ipairs(inv:get_list("main") or {}) do
        if stack:get_name() == item then total = total + stack:get_count() end
    end
    return total
end

local function special(item, count)
    local stack = ItemStack(item .. " " .. count)
    stack:get_meta():set_string("manifest", "Sealed [с]; A")
    return stack
end

local function manual_and_logistics(player)
    local a, b = V.new(8, 0, 4), V.new(8, 0, 10)
    local source, target = V.offset(a, 1, 0, 0), V.offset(b, 1, 0, 0)
    local belt_loader, belt_unloader = V.new(8, 0, 16), V.new(8, 0, 22)
    if native then
        for _, spec in ipairs({{a, loader}, {b, unloader}}) do
            local pos, node = spec[1], spec[2]
            core.set_node(V.offset(pos, 0, -1, 0), {name = "default:stone"})
            core.set_node(V.offset(pos, -2, 1, 0), {name = "default:stone"})
            player:set_pos(V.offset(pos, -2, 1.51, 0))
            player:set_look_horizontal(core.dir_to_yaw(V.new(1, 0, 0)))
            player:set_look_vertical(math.atan(3.63 / 2))
            player:get_inventory():set_stack("main", 1, node)
            log("NATIVE place_" .. (node == loader and "loader" or "unloader"))
            wait_for(function() return api.get_freight_device(pos, {player = player}) end, 35, node .. " native placement")
            assert(core.get_node(pos).param2 == 1)
            log("NATIVE placed_" .. (node == loader and "loader" or "unloader"))
            wait_for(function() return rendered and rendered:find(ItemStack(node):get_description(), 1, true) end,
                35, node .. " native right-click")
            if node == loader then
                player:get_inventory():set_stack("main", 1, iron .. " 8")
                log("NATIVE controls")
                wait_for(function() return device(pos, player).mode == "selected" end, 35, "native filter")
                wait_for(function() return tally(device(pos, player).slots, iron) == 8 end, 35, "native deposit")
                log("NATIVE deposited")
                wait_for(function() return tally(device(pos, player).slots, iron) == 0 end, 35, "native withdrawal")
                log("NATIVE withdrew")
                pause(.6)
            else
                pause(2)
            end
        end
    else
        place(a, loader, player)
        place(b, unloader, player)
    end
    open(a, player)
    local initial = device(a, player)
    submit(player, {apply = true, mode = "2", filter = iron})
    local marked = special(iron, 1)
    local src = set_box(source, {marked, "default:copper_lump 2", iron .. " 15"})
    wait_for(function() return tally(device(a, player).slots, iron) == 15 end, 6, "filtered direct Strongbox input")
    assert(src:get_stack("main", 1):equals(marked) and src:get_stack("main", 2):get_count() == 2)
    submit(player, {apply = true, mode = "3", filter = iron})
    src:set_stack("main", 3, iron .. " 10")
    pause(.6)
    assert(tally(device(a, player).slots, iron) == 15 and src:get_stack("main", 3):get_count() == 10)
    assert(not core.registered_nodes[loader].can_dig(a, player))
    core.set_node(a, {name = "air"})
    place(a, loader, player)
    assert(initial.id ~= device(a, player).id and tally(device(a, player).slots, iron) == 0)
    src:set_stack("main", 3, "")
    src:set_stack("main", 2, "")
    local ok = core.registered_chatcommands.recover_minecart_buffer.func(driver, initial.id)
    assert(ok and not saved().freight_devices[initial.id])
    place(belt_loader, loader, player)
    place(belt_unloader, unloader, player)
    local belt_in, belt_out = V.offset(belt_loader, 1, 0, 0), V.offset(belt_unloader, 1, 0, 0)
    local belt_source, belt_target = V.offset(belt_in, 1, 0, 0), V.offset(belt_out, 1, 0, 0)
    local conveyor = luantorio.conveyor
    core.set_node(belt_in, {name = "luantorio:conveyor", param2 = 1})
    core.set_node(belt_out, {name = "luantorio:conveyor_t2", param2 = 3})
    set_cache(belt_source, iron, 9)
    local target_inventory = set_box(belt_target)
    conveyor.rebuild_line_at(belt_in)
    conveyor.rebuild_line_at(belt_out)
    open(belt_unloader, player)
    player:get_inventory():set_stack("main", 1, iron .. " 9")
    -- Select a different item first. Changes to the filter preserve the buffer.
    submit(player, {apply = true, mode = "2", filter = "default:copper_lump"})
    submit(player, {deposit = true})
    assert(tally(device(belt_unloader, player).slots, iron) == 9)
    pause(.5)
    assert(target_inventory:is_empty("main"))
    submit(player, {apply = true, mode = "1", filter = ""})
    wait_for(function() return box_count(belt_target, iron) == 9 end, 8, "T2 conveyor output")
    player:set_pos(V.offset(belt_loader, -2, 0, 0))
    wait_for(function() return tally(device(belt_loader, player).slots, iron) == 9 end, 12, "T1 conveyor input")
    assert(luantorio.storage.insert(belt_loader, iron, 1, V.offset(belt_loader, -1, 0, 0)) == 1)
    assert(not luantorio.storage.extract_any(belt_unloader, 1, V.offset(belt_unloader, -1, 0, 0)))
    -- Direct output into a nearly full Cache must leave the exact remainder.
    set_cache(target, iron, 4995)
    open(b, player)
    player:get_inventory():set_stack("main", 1, iron .. " 13")
    submit(player, {deposit = true})
    wait_for(function() return core.get_meta(target):get_int("item_count") == 5000 end, 8, "partial Cache acceptance")
    assert(tally(device(b, player).slots, iron) == 8)
    log("RESULT manual controls, orphan recovery, direct Strongbox and Cache, T1 delivery and T2 extraction")
end

local function await_route(job)
    return wait_for(function()
        local state = assert(api.get_route_job(job))
        assert(state.state ~= "rejected", state.reason)
        return state.route_id
    end, 16, "route compilation")
end

local function competing_trains(player)
    local ctx = {player = player}
    local a, b = V.new(-7, 0, 0), V.new(-7, 0, 40)
    local station_pos = V.new(-6, 0, 21)
    place(station_pos, station, player)
    local stop = assert(api.get_station_at(station_pos, ctx))
    local route_id = await_route(assert(api.request_route(a, b, ctx)))
    local route = assert(api.get_route(route_id))
    local eastward = route.positions[2].z > route.positions[1].z and 1 or -1
    local function prepare(z, direction)
        local engine, train = api.create_vehicle(locomotive, {route_id = route_id,
            distance = math.abs(z - route.positions[1].z), direction = direction, orientation = direction}, ctx)
        assert(engine, train)
        local function info() return {player = player, generation = api.get_vehicle(engine).generation} end
        assert(api.change_fuel(engine, 800, info(), true) == 800)
        local cart = assert(api.create_coupled_vehicle(t1, engine, "tail", info()))
        assert(api.insert_stack(cart, ItemStack(small_ore .. " 4"), info()):is_empty())
        local goal = assert(api.get_station_stop(stop.id, train, direction, ctx))
        local distance = goal + api.get_vehicle(cart).offset
        local rail = route.positions[math.floor(distance + .5) + 1]
        local port = V.offset(rail, 1, 0, 0)
        place(port, unloader, player)
        return train, cart, goal, port
    end
    local first_train, first_cart, first_goal = prepare(13, eastward)
    local second_train, second_cart, second_goal, second_port = prepare(29, -eastward)
    local function arrival(train, goal)
        assert(api.request_departure(train, goal, ctx))
        wait_for(function() return api.get_status(train).state == "at_station" end, 16, "manual arrival")
    end
    arrival(first_train, first_goal)
    wait_for(function() return tally(api.get_vehicle(first_cart).cargo, small_ore) == 0 end, 8, "first claim freight")
    arrival(second_train, second_goal)
    assert(api.get_consist(second_train).station_arrival.station == stop.id)
    assert(api.get_station(stop.id, ctx).consist == first_train)
    pause(.45)
    assert(tally(api.get_vehicle(second_cart).cargo, small_ore) == 4)
    local get_node = core.get_node_or_nil
    core.get_node_or_nil = function(pos)
        if V.equals(pos, second_port) then return {name = "ignore"} end
        return get_node(pos)
    end
    assert(api.release_station_service(first_train, ctx))
    pause(.5)
    assert(tally(api.get_vehicle(second_cart).cargo, small_ore) == 4)
    core.get_node_or_nil = get_node
    wait_for(function() return api.get_station(stop.id, ctx).consist == second_train end, 6, "claim handoff")
    wait_for(function() return tally(api.get_vehicle(second_cart).cargo, small_ore) == 0 end, 8, "map recovery")
    assert(api.release_station_service(second_train, ctx))
    log("RESULT competing trains kept cargo isolated until claim handoff and device map recovery")
end

local function check_recipes()
    local conveyor, chest = "luantorio:conveyor", "default:chest"
    for _, recipe in ipairs({
        {loader, {conveyor, chest, "luantorio:item_input_port"}},
        {unloader, {"luantorio:item_output_port", chest, conveyor}},
    }) do
        local output, ingredients = recipe[1], recipe[2]
        local registered = assert(core.get_all_craft_recipes(output))
        assert(#registered == 1 and registered[1].method == "normal" and registered[1].width == 3)
        assert(registered[1].output == output)
        local input = {}
        for i, name in ipairs(ingredients) do
            assert(core.registered_items[name] and registered[1].items[i] == name, name)
            input[i] = ItemStack(name .. " 2")
        end
        local craft, remainder = core.get_craft_result({method = "normal", width = 3, items = input})
        assert(craft.item:get_name() == output and craft.item:get_count() == 1)
        for i, name in ipairs(ingredients) do
            assert(remainder.items[i]:get_name() == name and remainder.items[i]:get_count() == 1)
        end
    end
    log("RESULT both Tier 1 freight recipes resolve and consume exactly one of each ingredient")
end

local function first(player)
    player:get_inventory():set_size("main", 32)
    check_recipes()
    manual_and_logistics(player)
    competing_trains(player)
    local ctx = {player = player}
    local pos_a, pos_b = V.new(1, 0, 12), V.new(1, 0, 31)
    place(pos_a, station, player)
    place(pos_b, station, player)
    local a = assert(api.get_station_at(pos_a, ctx))
    local b = assert(api.get_station_at(pos_b, ctx))
    local id = assert(api.create_timetable("Freight Shuttle", ctx))
    assert(api.update_timetable(id, 1, {mode = "shuttle", stops = {
        {station = a.id, condition = {kind = "full_cargo"}},
        {station = b.id, condition = {kind = "empty_cargo"}},
    }}, ctx))
    local route_id = await_route(assert(api.compile_timetable(id, 2, ctx)))
    local route = assert(api.get_route(route_id))
    local timetable = assert(api.get_timetable(id, ctx))
    local function info(v) return {player = player, generation = api.get_vehicle(v).generation} end
    local direction = route.positions[2].z > route.positions[1].z and 1 or -1
    local starting = direction == 1 and 9 or route.length - 9
    local engine, train = api.create_vehicle(locomotive, {
        route_id = route_id, distance = starting, direction = direction, orientation = direction,
    }, ctx)
    assert(engine, train)
    assert(api.change_fuel(engine, 6000, info(engine), true) == 6000)
    local v1 = assert(api.create_coupled_vehicle(t1, engine, "tail", info(engine)))
    local seat = assert(api.create_coupled_vehicle(passenger, engine, "tail", info(engine)))
    local v2 = assert(api.create_coupled_vehicle(t2, engine, "tail", info(engine)))
    local function beside(cart, s, dir)
        local d = assert(api.get_station_stop(s.id, train, dir, ctx)) + api.get_vehicle(cart).offset
        local best, gap = 1, math.huge
        for i, distance in ipairs(route.distances) do
            if math.abs(d - distance) < gap then best, gap = i, math.abs(d - distance) end
        end
        assert(gap <= .55 + 1e-8)
        return V.offset(route.positions[best], 1, 0, 0)
    end
    local l1, l2, lp = beside(v1, a, -direction), beside(v2, a, -direction), beside(seat, a, -direction)
    local u1, u2 = beside(v1, b, direction), beside(v2, b, direction)
    local wrong_rail = V.offset(u2, -2, 0, 0)
    place(wrong_rail, unloader, player)
    local wrong_id = core.get_meta(wrong_rail):get_string("railway_freight_id")
    place(l1, loader, player)
    place(l2, loader, player)
    place(lp, loader, player)
    place(u1, unloader, player)
    place(u2, unloader, player)
    local missing_id = core.get_meta(u2):get_string("railway_freight_id")
    core.remove_node(u2)
    local lu1, lu2 = V.offset(l1, 1, 0, 0), V.offset(l2, 1, 0, 0)
    local peer = V.offset(lp, 1, 0, 0)
    local destination1, destination2 = V.offset(u1, 1, 0, 0), V.offset(u2, 1, 0, 0)
    set_cache(lu1, small_ore, 0)
    local loading_box = set_box(lu2)
    set_cache(peer, small_ore, 12)
    set_cache(destination1, iron, 5000)
    local full_box = {}
    for i = 1, 32 do full_box[i] = "default:stone 99" end
    local receiving_box = set_box(destination2, full_box)
    local u1_id = core.get_meta(u1):get_string("railway_freight_id")
    local passenger_loader_id = core.get_meta(lp):get_string("railway_freight_id")
    local coal_source = V.offset(pos_a, 1, 0, 0)
    set_box(coal_source)
    assert(luantorio.storage.insert(pos_a, "default:coal_lump", 3, coal_source) == 0)
    local marked = special(small_ore, 4)
    assert(api.insert_stack(v2, marked, info(engine)):is_empty())
    assert(api.assign_timetable(train, id, timetable.revision, ctx))
    assert(api.start_timetable(train, ctx))

    local function cargo_count(v) return tally(api.get_vehicle(v).cargo, small_ore) end
    local function status()
        local g = api.get_consist(train)
        assert(g.timetable.enabled, g.timetable.reason)
        return g
    end
    local function docked(index)
        local g = status()
        return g.timetable.index == index and g.timetable.phase == "docked" and g
    end
    wait_for(function() return docked(1) end, 20, "loading arrival")
    wait_for(function()
        local current = assert(api.get_timetable_status(train, ctx))
        return current.cargo_wait and current.cargo_wait.reason == "no_input"
    end, 8, "loader input exhausted")
    for _, pos in ipairs({l1, l2}) do
        open(pos, player)
        for _ = 1, 4 do
            player:get_inventory():set_stack("main", 1, small_ore .. " 4")
            submit(player, {deposit = true})
        end
        assert(tally(device(pos, player).slots, small_ore) == 16)
    end
    assert(luantorio.storage.insert(lu1, small_ore, 16) == 0)
    for i = 1, 11 do loading_box:set_stack("main", i, small_ore .. " 4") end
    local start_time = core.get_us_time()
    local start1, start2 = cargo_count(v1), cargo_count(v2)
    wait_for(function() return cargo_count(v1) >= start1 + 12 and cargo_count(v2) >= start2 + 12 end, 10, "parallel loading")
    assert(core.get_us_time() - start_time >= .70e6, "16/s rate exceeded")
    assert(cargo_count(v1) < 32 and cargo_count(v2) < 64, "wagons must load concurrently")
    assert(saved().stations[a.id].coal < 3 and api.get_vehicle(engine).fuel > 6000)
    assert(tally(saved().freight_devices[passenger_loader_id].slots, small_ore) == 12)
    -- The unloader has a full downstream Cache. Stop at exactly 16 in the buffer.
    fault.arm(v1, u1_id, uncertain and "uncertain" or "reject")
    core.kick_player(driver, "Fixture switches to unattended operation")
    wait_for(function() return not core.get_player_by_name(driver) end, 5, "owner disconnected")
    wait_for(function() return status().timetable.index == 2 and status().speed > 0 end, 10, "outbound motion")
    assert(cargo_count(v1) == 32 and cargo_count(v2) == 64)
    pause(.4)
    assert(status().speed > 0 and cargo_count(v1) == 32 and cargo_count(v2) == 64)
    local injection = wait_for(fault.result, 20, "freight checkpoint injection")
    if uncertain then
        local held = fault.read("railway:checkpoint_conflict")
        assert(held ~= "" and exact(api.get_vehicle(v1).cargo, injection.before_wagon))
        local persisted = saved()
        assert(exact(persisted.freight_devices[u1_id].slots, injection.after_buffer))
        for _, wagon in ipairs(persisted.groups[train].vehicles) do
            if wagon.id == v1 then assert(exact(wagon.cargo, injection.after_wagon)) end
        end
        local frozen = fault.read()
        log("RECONNECT")
        wait_for(function() return core.get_player_by_name(driver) end, 20, "reconnected after uncertain result")
        pause(.7)
        assert(fault.read() == frozen and fault.read("railway:checkpoint_conflict") == held)
        storage:set_string("restart", assert(core.write_json({uncertain = true, checkpoint = frozen, hold = held})))
        log("RESULT uncertain paired write fenced with no replay")
        log("PASS first")
        core.request_shutdown("Freight uncertainty checkpoint", false, 0)
        return
    end
    assert(exact(api.get_vehicle(v1).cargo, injection.before_wagon))
    assert(exact(saved().freight_devices[u1_id].slots, injection.before_buffer))
    assert(cargo_count(v2) == 64)
    protection = u1
    fault.clear()
    pause(.45)
    assert(cargo_count(v1) == 32 and cargo_count(v2) == 64)
    protection = nil
    wait_for(function() return cargo_count(v1) == 16 end, 8, "offline unload reaches full buffer")
    assert(not core.get_player_by_name(driver))
    log("RECONNECT")
    player = wait_for(function() return core.get_player_by_name(driver) end, 20, "reconnected at unloader")
    ctx.player = player
    local function wait_reason(cart, reason)
        return wait_for(function()
            local current = assert(api.get_timetable_status(train, ctx))
            return current.cargo_wait and current.cargo_wait.vehicle == cart and current.cargo_wait.reason == reason
        end, 8, reason)
    end
    if native then
        local engine_center = route.positions[1].z + direction * (status().distance + api.get_vehicle(engine).offset)
        player:set_pos(V.new(-3, -.49, engine_center))
        player:set_look_horizontal(core.dir_to_yaw(V.new(1, 0, 0)))
        player:set_look_vertical(math.atan(.72 / 3))
        wait_reason(v1, "output_full")
        log("NATIVE locomotive")
        wait_for(function() return rendered and rendered:find("Make room in the unloader buffer", 1, true) end,
            35, "native wait reason")
        pause(.5)
    end
    wait_reason(v1, "output_full")
    luantorio.storage.extract(destination1, iron, 5000)
    wait_for(function() return cargo_count(v1) == 0 end, 10, "T1 cargo drainage")
    wait_reason(v2, "no_device")
    assert(tally(saved().freight_devices[wrong_id].slots, small_ore) == 0 and cargo_count(v2) == 64)
    place(u2, unloader, player)
    assert(device(u2, player).id ~= missing_id)
    open(u2, player)
    submit(player, {apply = true, mode = "2", filter = iron})
    -- The sealed stack takes precedence over a filter mismatch in the wait
    -- diagnostic. Temporarily remove it to exercise the filter reason.
    local recovered = assert(api.extract_stack(v2, 1, 4, info(engine)))
    assert(recovered:equals(marked))
    wait_reason(v2, "filter_mismatch")
    assert(api.insert_stack(v2, marked, info(engine)):is_empty())
    submit(player, {apply = true, mode = "1", filter = ""})
    for i = 1, 11 do receiving_box:set_stack("main", i, "") end
    wait_for(function() return cargo_count(v2) == 4 end, 10, "plain cargo moved and sealed cargo held")
    wait_reason(v2, "special_stack")
    assert(box_count(destination2, small_ore) == 44 and tally(device(u2, player).slots, small_ore) == 16)
    assert(api.extract_stack(v2, 1, 4, info(engine)):equals(marked))
    wait_for(function() return status().direction == -direction and status().speed > 0 end, 8, "return motion")
    assert(cargo_count(v1) == 0 and cargo_count(v2) == 0)
    core.kick_player(driver, "Fixture verifies the reverse leg unattended")
    wait_for(function() return docked(1) and status().direction == -direction end, 16, "unattended reverse arrival")
    assert(not core.get_player_by_name(driver) and api.get_status(train).speed == 0)
    local state = {train = train, v1 = v1, v2 = v2, u1 = u1, u2 = u2, destination1 = destination1,
        destination2 = destination2, u1_id = u1_id, u2_id = core.get_meta(u2):get_string("railway_freight_id"),
        direction = -direction}
    storage:set_string("restart", assert(core.write_json(state)))
    log("RESULT offline Shuttle and reverse leg, parallel freight, no passenger or moving transfers, rejection and diagnostics")
    log("PASS first")
    core.request_shutdown("Freight orderly restart", false, 0)
end

local function restart()
    local state = assert(core.parse_json(storage:get_string("restart")))
    if state.uncertain then
        assert(fault.read("railway:checkpoint_conflict") == state.hold and fault.read() == state.checkpoint)
        pause(.65)
        assert(fault.read() == state.checkpoint)
    else
        core.load_area(V.new(-2, -2, 22), V.new(5, 3, 35))
        local checkpoint = saved()
        local d1, d2 = checkpoint.freight_devices[state.u1_id], checkpoint.freight_devices[state.u2_id]
        assert(core.get_meta(state.u1):get_string("railway_freight_id") == d1.id
            and core.get_meta(state.u2):get_string("railway_freight_id") == d2.id)
        assert(tally(d1.slots, small_ore) + core.get_meta(state.destination1):get_int("item_count") == 32)
        assert(tally(d2.slots, small_ore) + box_count(state.destination2, small_ore) == 60)
        assert(tally(api.get_vehicle(state.v1).cargo, small_ore) == 0 and tally(api.get_vehicle(state.v2).cargo, small_ore) == 0)
        assert(api.get_consist(state.train).direction == state.direction)
        assert(#core.get_connected_players() == 0 and luantorio.maploading.get_statistics().active == 0)
        log("RESULT orderly restart reconciled both unloaders, wagon slots and storage")
    end
    log("PASS restart")
    core.request_shutdown("Freight verification complete", false, 0)
end

core.register_on_mods_loaded(function()
    if storage:get_string("restart") ~= "" then
        core.after(.2, function() log("READY restart"); run(restart) end)
        return
    end
    core.after(0, function()
        core.emerge_area(V.new(-12, -4, -4), V.new(13, 5, 44), function(_, _, left)
            if left ~= 0 then return end
            for z = 0, 41 do
                for x = -10, 12 do core.set_node(V.new(x, -1, z), {name = "default:stone"}) end
                core.set_node(V.new(0, 0, z), {name = "carts:rail"})
                core.set_node(V.new(-7, 0, z), {name = "carts:rail"})
                if z >= 25 and z <= 34 then core.set_node(V.new(-2, 0, z), {name = "carts:rail"}) end
            end
            log("READY first")
            run(function()
                first(wait_for(function() return core.get_player_by_name(driver) end, 25, "first client"))
            end)
        end)
    end)
end)
