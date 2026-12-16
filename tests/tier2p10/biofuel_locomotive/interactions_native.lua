local railway = luantorio.railway
local profile = luantorio.biofuel_rolling_stock
local player_name = "biofuel_driver"
local incline = core.settings:get_bool("biofuel_interaction_incline", false)
local first, last = vector.new(0, 0, 0), vector.new(0, incline and 16 or 0, 16)
local full, empty = "luantorio:ethanol_canister", "luantorio:empty_fuel_canister"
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
    wait_for(function() return fuel() == 2000 end, function()
        stage("refueled_once")
        wait_for(function() return fuel() == 4000 end, function()
            stage("refueled_twice")
            wait_for(function() return fuel() < 3999.999 and status().speed > .2 end, function()
                stage("moving")
                wait_for(function() return status().state == "stopped" end, function()
                    stage("stopped")
                    wait_for(function() return status().direction == -1 end, function()
                        assert(fuel() > 2000 and fuel() < 4000)
                        stage("reversed")
                        wait_for(function() return fuel() < 2000 end, function()
                            assert(inv:contains_item("main", full) and inv:contains_item("main", empty))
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

local function start(player)
    player:set_pos(vector.offset(first, -2, -.5, 0))
    local inv = player:get_inventory()
    inv:set_list("main", {})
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
