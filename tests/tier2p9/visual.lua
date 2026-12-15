local conveyor, lifts, storage = luantorio.conveyor, luantorio.lifts, luantorio.storage
local origin = vector.new(0, 1000, 0)
local belt, upgraded = "luantorio:conveyor", "luantorio:conveyor_t2"
local east, west = vector.new(1, 0, 0), vector.new(-1, 0, 0)
local logistics_item = "luantorio:gearbox"

local function p(x, y, z) return vector.offset(origin, x, y, z) end
local function place(pos, name, rotation) core.set_node(pos, {name = name, param2 = rotation or 0}) end
local function face(flow) return core.dir_to_facedir(vector.multiply(flow, -1)) end

local function cache(pos, count)
    place(pos, "luantorio:cache")
    if count then assert(storage.insert(pos, logistics_item, count) == 0) end
end

local function path(name, nodes, target)
    for i, pos in ipairs(nodes) do
        place(pos, name, face(vector.subtract(nodes[i + 1] or target, pos)))
    end
    conveyor.rebuild_line_at(nodes[1])
end

local function clear()
    for x = -6, 6 do
        for y = 0, 5 do
            for z = -6, 6 do
                local pos = p(x, y, z)
                local name = core.get_node(pos).name
                if name ~= "air" then
                    local old = core.get_meta(pos):to_table()
                    core.remove_node(pos)
                    if conveyor.is_conveyor(name) then conveyor.remove_at(pos, old) end
                end
            end
        end
    end
    for _, object in ipairs(core.get_objects_in_area(p(-8,-2,-8), p(8,6,8))) do
        local entity = object:get_luaentity()
        if entity and entity.name == "__builtin:item" then object:remove() end
    end
end

local function look(player, eye, target)
    player:add_velocity(vector.multiply(player:get_velocity(), -1))
    player:set_pos(eye)
    local cam = vector.offset(eye, 0, player:get_properties().eye_height or 1.625, 0)
    local direction = vector.subtract(target, cam)
    player:set_look_horizontal(core.dir_to_yaw(direction))
    player:set_look_vertical(math.atan2(-direction.y, math.sqrt(direction.x^2 + direction.z^2)))
end

local function straight()
    for i, name in ipairs({belt, upgraded}) do
        local z = (i - 1) * 3 - 1
        local nodes = {}
        for x = -3, 3 do nodes[#nodes + 1] = p(x, 0, z) end
        local out = p(4, 0, z)
        cache(p(-4, 0, z), 100)
        cache(out)
        path(name, nodes, out)
    end
end

local function curves()
    local first = {p(-3,0,-2), p(-2,0,-2), p(-1,0,-2), p(-1,0,-1), p(-1,0,0)}
    local second = {p(3,0,1), p(2,0,1), p(1,0,1), p(0,0,1), p(0,0,2), p(0,0,3)}
    cache(p(-4,0,-2), 80)
    cache(p(-1,0,1))
    cache(p(4,0,1), 80)
    cache(p(0,0,4))
    path(upgraded, first, p(-1,0,1))
    path(upgraded, second, p(0,0,4))
    assert(core.get_node(p(-1,0,-2)).name == upgraded .. "_turn_left"
        or core.get_node(p(-1,0,-2)).name == upgraded .. "_turn_right")
    assert(core.get_node(p(-1,0,-2)).name ~= core.get_node(p(0,0,1)).name)
end

local function isolation()
    cache(p(-4,0,0), 100)
    cache(p(5,0,0))
    path(upgraded, {p(-3,0,0), p(-2,0,0), p(-1,0,0), p(0,0,0)}, p(1,0,0))
    path(belt, {p(1,0,0), p(2,0,0), p(3,0,0), p(4,0,0)}, p(5,0,0))
end

local function lift_scene(direction)
    for y = 0, 3 do
        place(p(0,y,0), "luantorio:conveyor_lift_t2", face(y == 3 and east or west))
    end
    lifts.rebuild_at(p(0,0,0), direction)
    if direction == 1 then
        cache(p(-4,0,0), 100)
        cache(p(4,3,0))
        path(upgraded,{p(-3,0,0),p(-2,0,0),p(-1,0,0)},p(0,0,0))
        path(upgraded,{p(1,3,0),p(2,3,0),p(3,3,0)},p(4,3,0))
    else
        cache(p(4,3,0), 100)
        cache(p(-4,0,0))
        path(upgraded,{p(3,3,0),p(2,3,0),p(1,3,0)},p(0,3,0))
        path(upgraded,{p(-1,0,0),p(-2,0,0),p(-3,0,0)},p(-4,0,0))
    end
end

local function bridge()
    cache(p(-4,0,0),100)
    cache(p(0,0,0))
    cache(p(4,0,0))
    path(belt,{p(-3,0,0),p(-2,0,0),p(-1,0,0)},p(0,0,0))
    path(upgraded,{p(1,0,0),p(2,0,0),p(3,0,0)},p(4,0,0))
end

local function run(player)
    local name = player:get_player_name()
    for x = -11, 11 do
        for z = -10, 10 do place(p(x,-1,z), (x+z)%8==0 and "default:stone_block" or "default:stonebrick") end
    end
    core.set_timeofday(.37)
    player:set_physics_override({gravity=0})
    player:hud_set_flags({hotbar=false,healthbar=false,crosshair=false,wielditem=false,chat=false})
    local function camera() look(player,p(-4,2.25,-5.7),p(0,0,.4)) end
    camera()
    local stages = {
        {"straight", straight, camera},
        {"curves", curves, camera},
        {"tier-isolation", isolation, camera},
        {"lift-up", function() lift_scene(1) end, function() look(player,p(-3.9,1.9,-6.2),p(0,1.35,0)) end},
        {"lift-down", function() lift_scene(-1) end, function() look(player,p(4.2,1.9,-6.2),p(0,1.35,0)) end},
        {"storage-bridge", bridge, camera},
        {"info", isolation, camera},
    }
    if name:sub(-2) == "ru" then stages = {stages[#stages]} end
    local function step(i)
        local stage = stages[i]
        if not stage or not player:is_player() then return end
        clear()
        stage[2]()
        stage[3]()
        core.after(1.7, function()
            if not player:is_player() then return end
            if stage[1] == "info" then
                local pos = p(-2,0,0)
                local node = core.get_node(pos)
                local id = conveyor.node_to_line[core.hash_node_position(pos)]
                assert(conveyor.lines[id].block_reason == "incompatible")
                core.registered_nodes[node.name].on_rightclick(pos,node,player,ItemStack(""))
                core.after(1.1, function()
                    assert(player:is_player() and player:get_inventory():contains_item("main", logistics_item .. " 4"),
                        "live shift-click did not recover all four queued items")
                    core.log("action", "TIER2P9 RECOVERY " .. name)
                end)
            end
            if stage[1] == "straight" or stage[1]:match("^lift") then
                local seen = {}
                for _, object in ipairs(core.get_objects_in_area(p(-6,-1,-6), p(6,5,6))) do
                    local entity = object:get_luaentity()
                    if entity and entity.name == "luantorio:visual_item" then seen[entity.speed] = true end
                end
                assert(seen[8] and (stage[1] ~= "straight" or seen[4]), "transport visual speed")
            end
            core.log("action","TIER2P9 CAPTURE " .. name .. " " .. stage[1])
        end)
        core.after(3.1, step, i+1)
    end
    core.after(1, step, 1)
end

core.register_on_joinplayer(function(player)
    core.after(0, function()
        core.emerge_area(p(-12,-3,-12), p(12,9,12), function(_,_,left)
            if left ~= 0 then return end
            for x=-16,0,16 do
                for z=-16,0,16 do assert(core.forceload_block(p(x,0,z),true)) end
            end
            core.after(.75, run, player)
        end)
    end)
end)
