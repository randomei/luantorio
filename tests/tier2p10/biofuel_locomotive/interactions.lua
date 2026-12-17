-- Run with a native Luanti client. The fixture invokes the registered server
-- callbacks with the client's actual ObjectRef, InvRef and rolling-stock body.
local railway = luantorio.railway
local coal = core.settings:get_bool("coal_locomotive_fixture", false)
local profile = coal and luantorio.coal_rolling_stock or luantorio.biofuel_rolling_stock
local locomotive = core.registered_items[profile.id]
local wrench = core.registered_items["luantorio:wrench"]
local full = coal and "default:coal_lump" or "luantorio:ethanol_canister"
local empty = coal and "" or "luantorio:empty_fuel_canister"
local units = coal and 400 or 2000
local last_whole_load = profile.propulsion.capacity - units
local stone = "default:stone"
local player_name = "biofuel_driver"
local first, last = vector.new(0, 0, 0), vector.new(0, 0, 30)
local unreserved = vector.new(10, 0, 0)
local short_last = vector.offset(unreserved, 0, 0, 1)
local mod = core.get_modpath("biofuel_interactions")
local wagon = dofile(mod .. "/profiles.lua").freight
assert(railway.register_vehicle(wagon))
core.register_entity("biofuel_interactions:obstacle", {
    initial_properties = {physical = true, collide_with_objects = true, static_save = false,
        visual = "cube", textures = {"default_stone.png"}},
})
local displayed, formspec
local real_show = core.show_formspec
core.show_formspec = function(name, form, spec)
    if name == player_name and (form:find("^" .. profile.id .. "_") or form:find("^luantorio:biofuel_locomotive_")) then
        displayed, formspec = form, spec
    end
    return real_show(name, form, spec)
end

local function wait_for(check, done)
    local deadline = core.get_us_time() + 20000000
    local function step()
        local result = check()
        if result then done(result); return end
        assert(core.get_us_time() < deadline, "timed out waiting for locomotive interaction")
        core.after(.1, step)
    end
    step()
end

local function form_action(player, field, token)
    assert(token or displayed)
    for _, callback in ipairs(core.registered_on_player_receive_fields) do
        if callback(player, token or displayed, {[field] = "true"}) then return end
    end
end

local function point(pos)
    return {type = "node", under = pos, above = vector.offset(pos, 0, 1, 0)}
end

local function locomotive_projection(pos)
    local objects = core.get_objects_inside_radius(pos, 6)
    for _, ref in ipairs(objects) do
        if not ref:is_player() and ref:get_pos() then
            local entity = ref:get_luaentity()
            if entity and entity.name == "luantorio:railway_projection" and entity.vehicle then return entity end
        end
    end
end

local function open_projection(player, entity)
    displayed = nil
    entity:on_rightclick(player)
    assert(displayed, "projection did not open a current control panel")
end

local function recipes()
    if coal then
        assert(locomotive.stack_max == 1)
        assert(core.get_translated_string("en", locomotive.description) == "Coal Locomotive")
        assert(core.get_translated_string("ru", locomotive.description) == "Угольный локомотив")
        return
    end
    local plate, tube = "luantorio:reinforced_plate", "luantorio:brass_tube"
    local gear, bearing = "luantorio:steel_gear", "luantorio:bearing"
    local casing, engine = "luantorio:industrial_casing", "luantorio:ethanol_engine"
    local inputs = {
        {plate, tube, plate, bearing, "luantorio:steel_shaft", bearing, gear, "luantorio:basic_control_circuit", gear},
        {plate, tube, plate, casing, engine, casing, bearing, gear, bearing},
    }
    for i, recipe in ipairs(inputs) do
        for index, item in ipairs(recipe) do
            assert(core.registered_items[item])
            recipe[index] = ItemStack(item)
        end
        local result = core.get_craft_result({method = "normal", width = 3, items = recipe}).item
        assert(result:get_name() == (i == 1 and engine or profile.id))
        assert(result:get_count() == 1 and luantorio.storage.is_plain_stack(result))
    end
    assert(core.get_translated_string("en", locomotive.description) == "Biofuel Locomotive")
    assert(core.get_translated_string("ru", locomotive.description) == "Биотопливный локомотив")
    local description = core.registered_items[engine].description
    assert(core.get_translated_string("en", description) == "Ethanol Engine")
    assert(core.get_translated_string("ru", description) == "Этаноловый двигатель")
end

local function exercise(player, entity, route_id)
    local v = assert(railway.get_vehicle(entity.vehicle))
    local id = v.id
    local ctx = {player = player, generation = v.generation}
    local inv = player:get_inventory()
    local function vehicle() return assert(railway.get_vehicle(id)) end
    local function fuel() local engine = vehicle(); return engine.fuel + engine.fuel_credit end

    assert(fuel() == 0 and inv:is_empty("main"))
    assert(entity.object:get_properties().mesh == profile.visuals.mesh)
    assert(entity.object:get_properties().pointable)
    local stale = core.add_entity(entity.object:get_pos(), entity.name):get_luaentity()
    stale.vehicle, stale.consist, stale.generation = id, v.consist_id, v.generation
    displayed = nil
    stale:on_rightclick(player)
    assert(not displayed)
    stale.object:remove()
    open_projection(player, entity)

    inv:set_size("main", 2)
    if coal then
        local localized = core.get_translated_string("en", formspec)
        assert(localized:find("Coal equivalent", 1, true) and localized:find("Wagons 0 / 4", 1, true), localized)
        assert(not localized:find("Ethanol", 1, true))
    end
    local wrong = coal and {"luantorio:ethanol_canister", "luantorio:coal_coke", "luantorio:coal_dust", "default:tree"}
        or {"default:coal_lump"}
    for _, item in ipairs(wrong) do
        inv:set_stack("main", 1, item)
        form_action(player, "refuel")
        assert(fuel() == 0 and inv:get_stack("main", 1):equals(ItemStack(item)))
    end
    if not coal then
        inv:set_stack("main", 1, full .. " 2")
        inv:set_stack("main", 2, stone)
        form_action(player, "refuel")
        assert(fuel() == 0 and inv:get_stack("main", 1):get_count() == 2, "full inventory rejected")
    end
    local worn, custom = ItemStack(full), ItemStack(full)
    worn:set_wear(1)
    custom:get_meta():set_string("fixture", "untouched")
    inv:set_stack("main", 1, worn)
    inv:set_stack("main", 2, custom)
    form_action(player, "refuel")
    assert(fuel() == 0 and inv:get_stack("main", 1):equals(worn) and inv:get_stack("main", 2):equals(custom))

    inv:set_stack("main", 1, full)
    inv:set_stack("main", 2, stone)
    local original_privs = core.get_player_privs(player_name)
    core.set_player_privs(player_name, {shout = true})
    form_action(player, "refuel")
    core.set_player_privs(player_name, original_privs)
    assert(fuel() == 0 and inv:get_stack("main", 1):equals(ItemStack(full)))
    open_projection(player, entity)
    core.set_player_privs(player_name, {shout = true})
    form_action(player, "pickup")
    core.set_player_privs(player_name, original_privs)
    assert(vehicle())
    open_projection(player, entity)
    local old = displayed
    form_action(player, "refuel")
    assert(fuel() == units and inv:get_stack("main", 1):get_name() == empty)
    form_action(player, "recover", old)
    assert(fuel() == units and inv:get_stack("main", 1):get_name() == empty, "stale form rejected")
    form_action(player, "pickup")
    assert(railway.get_vehicle(id), "fueled retrieval rejected")
    if coal then
        inv:set_stack("main", 1, stone)
        form_action(player, "recover")
        assert(fuel() == units and inv:get_stack("main", 1):equals(ItemStack(stone)))
        inv:set_stack("main", 1, "")
    end
    form_action(player, "recover")
    assert(fuel() == 0 and inv:get_stack("main", 1):get_name() == full)

    if coal then
        assert(railway.change_fuel(id, last_whole_load, ctx, true) == last_whole_load)
        form_action(player, "refuel")
        assert(fuel() == profile.propulsion.capacity and inv:get_stack("main", 1):is_empty())
        form_action(player, "recover")
        assert(fuel() == last_whole_load and inv:get_stack("main", 1):equals(ItemStack(full)))
        assert(railway.change_fuel(id, -last_whole_load, ctx, true) == -last_whole_load)
    end
    local almost_full = last_whole_load + 1
    assert(railway.change_fuel(id, almost_full, ctx, true) == almost_full)
    form_action(player, "refuel")
    assert(fuel() == almost_full and inv:get_stack("main", 1):get_name() == full)
    assert(railway.change_fuel(id, -almost_full, ctx, true) == -almost_full)

    local real_fuel = railway.change_fuel
    railway.change_fuel = function() return 0, "checkpoint_failed" end
    form_action(player, "refuel")
    railway.change_fuel = real_fuel
    assert(fuel() == 0 and inv:get_stack("main", 1):get_name() == full, "railway rejection restored inventory")
    form_action(player, "refuel")
    form_action(player, "start")
    inv:set_stack("main", 2, full)
    form_action(player, "refuel")
    assert(fuel() == units and inv:get_stack("main", 2):get_name() == full, "active departure refuel rejected")

    wait_for(function() return railway.get_status(v.consist_id).speed > .2 end, function()
        form_action(player, "stop")
        wait_for(function() return railway.get_status(v.consist_id).state == "stopped" end, function()
            assert(fuel() < units and fuel() > 0 and vehicle().fuel_credit > 0)
            local refill = last_whole_load - vehicle().fuel
            local credit = vehicle().fuel_credit
            assert(railway.change_fuel(id, refill, ctx, true) == refill)
            form_action(player, "refuel")
            assert(vehicle().fuel == last_whole_load and vehicle().fuel_credit == credit
                and inv:get_stack("main", 2):equals(ItemStack(full)), "fractional capacity must reject the whole load")
            assert(railway.change_fuel(id, -refill, ctx, true) == -refill)
            form_action(player, "reverse")
            assert(railway.get_status(v.consist_id).direction == -1)
            form_action(player, "dispose")
            assert(formspec:find("Confirm disposal", 1, true))
            local confirm = displayed
            form_action(player, "back")
            form_action(player, "confirm", confirm)
            assert(fuel() > 0, "stale disposal rejected")
            form_action(player, "dispose")
            form_action(player, "confirm")
            assert(fuel() == 0 and vehicle().fuel_credit == 0, "confirmed disposal clears exact fractional balance")

            local engine_group = railway.get_consist(v.consist_id)
            local wagon_id = assert(railway.create_vehicle(wagon.id, {
                route_id = route_id, distance = engine_group.distance + 1.95,
            }, ctx))
            local group_id = assert(railway.couple(id, "front", wagon_id, "rear", ctx))
            form_action(player, "refuel")
            assert(fuel() == 0 and inv:get_stack("main", 2):equals(ItemStack(full)), "stale consist form rejected")
            wait_for(function() return locomotive_projection(first) end, function(coupled)
                assert(coupled.generation ~= v.generation)
                open_projection(player, coupled)
                form_action(player, "pickup")
                assert(railway.get_vehicle(id), "coupled retrieval rejected")
                ctx.generation = vehicle().generation
                assert(railway.uncouple(group_id, 1, ctx))
                local wagon_vehicle = railway.get_vehicle(wagon_id)
                assert(railway.remove_vehicle(wagon_id, {player = player, generation = wagon_vehicle.generation}))
                wait_for(function() return locomotive_projection(first) end, function(isolated)
                    open_projection(player, isolated)
                    if coal then inv:set_stack("main", 1, stone) end
                    form_action(player, "pickup")
                    assert(railway.get_vehicle(id) and not inv:contains_item("main", profile.id), "full retrieval rejected")
                    inv:set_stack("main", 2, "")
                    form_action(player, "pickup")
                    assert(not railway.get_vehicle(id) and inv:get_stack("main", 2):get_name() == profile.id)
                    assert(inv:get_stack("main", 2):get_count() == 1)
                    core.log("action", "BIOFUEL INTERACTIONS SURVIVAL recipes locale commission placement projection fuel stop reverse pickup")

                    -- Exercise a new vehicle with an uncertain inventory rollback.
                    inv:set_stack("main", 1, profile.id)
                    inv:set_stack("main", 2, full)
                    player:set_pos(vector.offset(last, -2, 0, 0))
                    locomotive.on_place(player:get_wielded_item(), player, point(last))
                    wait_for(function() return locomotive_projection(player:get_pos()) end, function(replacement)
                        local new_id = replacement.vehicle
                        local new_vehicle = railway.get_vehicle(new_id)
                        local group = railway.get_consist(new_vehicle.consist_id)
                        assert(new_id ~= id and not group.route)
                        assert(railway.assign_route(group.id, route_id, {player = player, generation = new_vehicle.generation}))
                        assert(railway.get_consist(group.id).direction == -1, "finish placement dispatches inward")
                        wait_for(function() return locomotive_projection(player:get_pos()) end, function(replacement)
                            open_projection(player, replacement)
                            local real_commit = luantorio.drills.commit_slots
                            local calls = 0
                            luantorio.drills.commit_slots = function(inventory, changes)
                                calls = calls + 1
                                return calls == 1 and real_commit(inventory, changes)
                            end
                            railway.change_fuel = function() return 0, "checkpoint_failed" end
                            form_action(player, "refuel")
                            luantorio.drills.commit_slots, railway.change_fuel = real_commit, real_fuel
                            assert(calls == 2 and railway.get_status(group.id).reason == "inventory_conflict")
                            assert(railway.get_vehicle(new_id).fuel == 0)
                            assert(not railway.remove_vehicle(new_id, {player = player, generation = 1}))
                            core.log("action", "BIOFUEL INTERACTIONS PASS rollback and quarantine")
                            core.request_shutdown("locomotive interaction verification complete", false, 0)
                        end)
                    end)
                end)
            end)
        end)
    end)
end

local function start(player)
    recipes()
    player:set_pos(vector.offset(first, -2, 0, 0))
    local inv = player:get_inventory()
    inv:set_list("main", {})
    player:set_wielded_item("luantorio:wrench")
    wrench.on_place(player:get_wielded_item(), player, point(first))
    player:set_pos(vector.offset(last, -2, 0, 0))
    wrench.on_place(player:get_wielded_item(), player, point(last))
    assert(formspec:find("Compile route", 1, true))
    form_action(player, "compile")
    wait_for(function()
        local route = railway.get_route_at(last, {player = player})
        return route
    end, function(route)
        form_action(player, "refresh")
        assert(formspec:find(route, 1, true))
        local job = assert(railway.request_route(unreserved, short_last, {player = player}))
        wait_for(function()
            local short = railway.get_route_job(job)
            assert(short.state ~= "rejected", short.reason)
            return short.route_id
        end, function()
            player:set_wielded_item(profile.id)
            local stale_placement = player:get_wielded_item()
            player:set_pos(vector.offset(first, -2, 0, 0))
            locomotive.on_place(stale_placement, player, point(unreserved))
            assert(player:get_wielded_item():get_name() == profile.id, "out-of-reach placement consumed item")
            local privs = core.get_player_privs(player_name)
            core.set_player_privs(player_name, {shout = true})
            locomotive.on_place(stale_placement, player, point(first))
            core.set_player_privs(player_name, privs)
            assert(player:get_wielded_item():get_name() == profile.id, "unauthorized placement consumed item")
            local old_protection = core.is_protected
            core.is_protected = function(pos, name)
                return vector.equals(pos, first) or old_protection(pos, name)
            end
            locomotive.on_place(stale_placement, player, point(first))
            core.is_protected = old_protection
            assert(player:get_wielded_item():get_name() == profile.id, "protected placement consumed item")
            player:set_pos(vector.offset(first, 0, -.45, .55))
            local placed, reason = railway.create_vehicle(profile.id, {position = first}, {player = player})
            assert(not placed and reason == "placer_on_track", reason)
            locomotive.on_place(stale_placement, player, point(first))
            assert(player:get_wielded_item():equals(stale_placement), "placement under the player consumed item")
            player:set_pos(vector.offset(first, -2, 0, 0))
            local obstacle = assert(core.add_entity(vector.offset(first, 0, -.2, .55), "biofuel_interactions:obstacle"))
            locomotive.on_place(stale_placement, player, point(first))
            assert(player:get_wielded_item():equals(stale_placement), "obstructed placement consumed item")
            obstacle:set_properties({collide_with_objects = false})
            locomotive.on_place(stale_placement, player, point(first))
            assert(player:get_wielded_item():is_empty(), "non-colliding entity blocked placement")
            obstacle:remove()
            locomotive.on_place(stale_placement, player, point(first))
            assert(player:get_wielded_item():is_empty(), "stale request changed the inventory")
            wait_for(function() return locomotive_projection(first) end, function(entity)
                local v = assert(railway.get_vehicle(entity.vehicle))
                assert(not railway.get_consist(v.consist_id).route)
                assert(railway.assign_route(v.consist_id, route, {player = player, generation = v.generation}))
                wait_for(function() return locomotive_projection(first) end, function(current)
                    exercise(player, current, route)
                end)
            end)
        end)
    end)
end

local function setup()
    for z = -3, 34 do
        for x = -4, 12 do core.set_node(vector.new(x, -1, z), {name = stone}) end
    end
    for z = first.z, last.z do core.set_node(vector.new(0, 0, z), {name = "carts:rail"}) end
    core.set_node(unreserved, {name = "carts:rail"})
    core.set_node(short_last, {name = "carts:rail"})
    core.set_timeofday(.5)
    core.log("action", "BIOFUEL INTERACTIONS READY")
    wait_for(function() return core.get_player_by_name(player_name) end, start)
end
core.after(0, function()
    core.emerge_area(vector.new(-6, -4, -5), vector.new(13, 5, 37), function(_, _, calls_remaining)
        if calls_remaining == 0 then core.after(0, setup) end
    end)
end)
