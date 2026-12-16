local railway = luantorio.railway
local coal = core.settings:get_bool("coal_locomotive_fixture", false)
local profile = coal and luantorio.coal_rolling_stock or luantorio.biofuel_rolling_stock
local player_name = "biofuel_driver"
local incline = core.settings:get_bool("biofuel_interaction_incline", false)
local first, last = vector.new(0, 0, 0), vector.new(0, incline and 16 or 0, 16)
local full = coal and "default:coal_lump" or "luantorio:ethanol_canister"
local units = coal and 400 or 2000
local plate, tube = "luantorio:reinforced_plate", "luantorio:brass_tube"
local gear, bearing = "luantorio:steel_gear", "luantorio:bearing"
local casing, engine = "luantorio:industrial_casing", "luantorio:ethanol_engine"

local function stage(name)
    core.log("action", "BIOFUEL CLICKS " .. name)
end

local function wait_for(check, done)
    local deadline = core.get_us_time() + 20000000
    local function step()
        local result = check()
        if result then done(result); return end
        assert(core.get_us_time() < deadline, "timed out waiting for native interaction")
        core.after(.05, step)
    end
    step()
end

local function aim(player, target, distance, height)
    local pos = vector.offset(target, -distance, height, 0)
    player:set_pos(pos)
    player:set_look_horizontal(-math.pi / 2)
    player:set_look_vertical(math.atan((pos.y + player:get_properties().eye_height - target.y) / distance))
end

local function projection()
    for _, object in ipairs(core.get_objects_inside_radius(first, 4)) do
        if not object:is_player() and object:get_pos() then
            local entity = object:get_luaentity()
            if entity and entity.name == "luantorio:railway_projection" and entity.vehicle then return entity end
        end
    end
end

local function controls(player, entity)
    player:set_wielded_item("")
    local target = entity.object:get_pos()
    local ground = incline and math.floor(target.z + .5) or 0
    aim(player, target, 1.8, ground - .5 - target.y)
    stage("projection")
    local id = entity.vehicle
    local v = assert(railway.get_vehicle(id))
    local function vehicle() return railway.get_vehicle(id) end
    local function status() return railway.get_status(v.consist_id) end
    local function fuel() local current = vehicle(); return current.fuel + current.fuel_credit end
    local inv = player:get_inventory()
    inv:set_stack("main", 2, full)
    inv:set_stack("main", 3, full)
    wait_for(function() return fuel() == units end, function()
        stage("refueled_once")
        wait_for(function() return fuel() == 2 * units end, function()
            stage("refueled_twice")
            wait_for(function() return fuel() < 2 * units - .001 and status().speed > .2 end, function()
                stage("moving")
                wait_for(function() return status().state == "stopped" end, function()
                    stage("stopped")
                    wait_for(function() return status().direction == -1 end, function()
                        assert(fuel() > units and fuel() < 2 * units)
                        stage("reversed")
                        wait_for(function() return fuel() < units end, function()
                            assert(inv:contains_item("main", full))
                            if not coal then assert(inv:contains_item("main", "luantorio:empty_fuel_canister")) end
                            stage("recovered")
                            wait_for(function() return fuel() == 0 end, function()
                                stage("discarded")
                                wait_for(function() return not vehicle() end, function()
                                    assert(inv:contains_item("main", profile.id))
                                    stage("PASS")
                                    core.request_shutdown("native locomotive workflow completed", false, 0)
                                end)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end

local function route(player)
    local inv = player:get_inventory()
    inv:remove_item("main", profile.id)
    player:set_wielded_item("luantorio:wrench")
    aim(player, vector.offset(first, 0, -.38, 0), 2, -.12)
    local old_chat = core.chat_send_player
    core.chat_send_player = function(name, message)
        old_chat(name, message)
        if name == player_name and message:find("Endpoint A selected", 1, true) then
            core.chat_send_player = old_chat
            aim(player, vector.offset(last, 0, -.38, 0), 2, -.12)
            stage("endpoint_b")
        end
    end
    stage("endpoint_a")
    wait_for(function() return railway.get_route_at(last, {player = player}) end, function()
        stage("commissioned")
        player:set_wielded_item(profile.id)
        aim(player, vector.offset(first, 0, -.38, 0), 2, -.12)
        wait_for(projection, function(entity)
            assert(player:get_wielded_item():is_empty())
            controls(player, entity)
        end)
    end)
end

local function coal_components(done)
    local generator, cable = vector.new(-5, 0, -2), vector.new(-4, 0, -2)
    local constructor, forge = vector.new(-3, 0, -2), vector.new(-5, 0, -4)
    core.set_node(generator, {name = "luantorio:solid_generator"})
    core.set_node(constructor, {name = "luantorio:constructor"})
    core.set_node(cable, {name = "luantorio:cable_lv"})
    core.set_node(forge, {name = "luantorio:forge"})
    luantorio.energy.on_node_placed(cable)
    assert(luantorio.energy.get_grid(generator) == luantorio.energy.get_grid(constructor))
    assert(luantorio.insert_generator_fuel(generator, ItemStack("default:coal_lump 2")):is_empty())
    core.get_meta(forge):get_inventory():set_stack("fuel", 1, "default:coal_lump 2")

    local jobs = {{forge, "iron_plate", 2}, {forge, "iron_rod", 1}, {forge, "iron_gear", 1},
        {constructor, "bronze_bushing", 1}}
    local parts = {}
    local function produce(index)
        local job = jobs[index]
        if not job then
            local ingot = "default:steel_ingot"
            local casing_result = core.get_craft_result({method = "normal", width = 3,
                items = {"", ingot, "", ingot, parts.iron_gear:take_item(), ingot, "", ingot, ""}}).item
            assert(casing_result:equals(ItemStack(casing .. " 2")))
            local cobble = "default:cobble"
            local furnace = core.get_craft_result({method = "normal", width = 3,
                items = {cobble, cobble, cobble, cobble, "", cobble, cobble, cobble, cobble}}).item
            assert(furnace:equals(ItemStack("default:furnace")))
            stage("tier_one_components")
            done({parts.iron_plate:take_item(), parts.iron_rod:take_item(), parts.iron_plate:take_item(),
                casing_result:take_item(), furnace, casing_result:take_item(), parts.bronze_bushing:take_item(),
                parts.iron_gear:take_item(), parts.bronze_bushing:take_item()})
            return
        end
        local pos, id, batches = unpack(job)
        local recipe = assert(pos == forge and luantorio.recipes.get_forging(id)
            or luantorio.recipes.get_constructing(id))
        local output = ItemStack(recipe.output)
        output:set_count(output:get_count() * batches)
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        inv:set_stack("src", 1, ItemStack(recipe.input .. " " .. recipe.input_count * batches))
        meta:set_string("recipe_id", id)
        core.get_node_timer(pos):start(.1)
        wait_for(function() return inv:get_stack("dst", 1):equals(output) end, function()
            assert(inv:is_empty("src"))
            parts[id] = inv:get_stack("dst", 1)
            inv:set_stack("dst", 1, "")
            produce(index + 1)
        end)
    end
    produce(1)
end

local function start(player)
    player:set_pos(vector.offset(first, -2, -.5, 0))
    local inv = player:get_inventory()
    inv:set_list("main", {})
    if coal then
        coal_components(function(grid)
            inv:set_list("craft", grid)
            stage("craft_locomotive")
            wait_for(function() return inv:contains_item("main", profile.id) end, function()
                stage("crafted")
                route(player)
            end)
        end)
        return
    end
    inv:set_list("craft", {plate, tube, plate, bearing, "luantorio:steel_shaft", bearing, gear,
        "luantorio:basic_control_circuit", gear})
    stage("craft_engine")
    wait_for(function() return inv:contains_item("main", engine) end, function()
        inv:remove_item("main", engine)
        inv:set_list("craft", {plate, tube, plate, casing, engine, casing, bearing, gear, bearing})
        stage("craft_locomotive")
        wait_for(function() return inv:contains_item("main", profile.id) end, function()
            stage("crafted")
            route(player)
        end)
    end)
end

local function setup()
    for z = -4, last.z + 4 do
        local y = incline and math.max(0, math.min(z, last.y)) or 0
        for x = -6, 4 do
            core.set_node(vector.new(x, y - 1, z), {name = "default:stone"})
            if incline then core.set_node(vector.new(x, y + 3, z), {name = "default:stone"}) end
        end
        if incline then
            for h = 0, 2 do
                core.set_node(vector.new(-6, y + h, z), {name = "default:stone"})
                core.set_node(vector.new(4, y + h, z), {name = "default:stone"})
            end
            if z % 4 == 0 then core.set_node(vector.new(-4, y, z), {name = "default:torch"}) end
        end
        if z >= 0 and z <= last.z then core.set_node(vector.new(0, y, z), {name = "carts:rail"}) end
    end
    core.set_timeofday(.5)
    core.log("action", "BIOFUEL INTERACTIONS READY")
    wait_for(function() return core.get_player_by_name(player_name) end, start)
end
core.after(0, function()
    core.emerge_area(vector.new(-7, -4, -6), vector.new(6, last.y + 5, last.z + 6), function(_, _, left)
        if left == 0 then core.after(0, setup) end
    end)
end)
