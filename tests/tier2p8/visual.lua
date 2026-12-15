local mb, machine = luantorio.multiblock, luantorio.assembler
local prefix, controller = "luantorio:", "luantorio:assembler_controller"
local pos = vector.new(0, 1000, 0)
local function p(x, y, z) return vector.offset(pos, x, y, z) end
local function place(where, name, rotation) core.set_node(where, {name = name, param2 = rotation or 0}) end

local function look(player, eye, target)
    player:set_pos(eye)
    local origin = vector.offset(eye, 0, player:get_properties().eye_height or 1.625, 0)
    local direction = vector.subtract(target, origin)
    player:set_look_horizontal(core.dir_to_yaw(direction))
    player:set_look_vertical(math.atan2(-direction.y, math.sqrt(direction.x^2 + direction.z^2)))
end

local function scene(rotation, formed)
    if mb.get_instance(pos) then assert(mb.unform(pos)) end
    for x = -4, 4 do
        for y = -1, 2 do
            for z = -4, 4 do place(p(x, y, z), "air") end
        end
    end
    place(pos, controller, rotation)
    for _, member in ipairs(mb.validate(pos).members) do
        if member.role ~= "air" and member.role ~= "controller" then
            local param = member.direction and core.dir_to_facedir(vector.multiply(member.direction, -1))
            place(member.pos, member.nodes[1], param)
        end
    end
    if not formed then return end
    assert(mb.form(pos))
    for _, port in ipairs(mb.get_ports(pos)) do
        for n = 1, 2 do
            local outside = vector.add(port.pos, vector.multiply(port.direction, n))
            if port.port_id == "power" then
                place(outside, prefix .. "cable_mv")
                luantorio.energy.on_node_placed(outside)
            else
                local direction = port.role == "item_input" and port.direction or vector.multiply(port.direction, -1)
                place(outside, prefix .. "conveyor", core.dir_to_facedir(direction))
            end
        end
    end
end

local function seed()
    assert(not machine.select(pos, "electric_motor"))
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    inv:set_stack("src_a", 1, prefix .. "rotor 22")
    inv:set_stack("src_b", 1, prefix .. "stator 15")
    meta:set_int("energy", 7850)
    mb.resource_changed(pos, "on_inventory_changed", "src_a")
end

local function begin(player)
    local name = player:get_player_name()
    local lang = name:sub(-2)
    for x = -9, 9 do
        for z = -9, 9 do place(p(x, -2, z), (x + z) % 8 == 0 and "default:stone_block" or "default:stonebrick") end
    end
    core.set_timeofday(.38)
    player:set_physics_override({gravity = 0})
    player:hud_set_flags({hotbar = false, healthbar = false, crosshair = false, wielditem = false, chat = false})
    local function camera()
        look(player, p(-3.2, .75, -3.54), p(0, -.10, .45))
    end
    camera()
    local stages = {}
    local function add(id, fn) stages[#stages + 1] = {id, fn} end
    if lang == "en" then
        add("before", function()
            scene(0, false)
            local function construction_camera()
                player:add_velocity(vector.multiply(player:get_velocity(), -1))
                look(player, p(-4, 1.15, -4.85), p(0, .35, .45))
            end
            construction_camera()
            core.after(.45, construction_camera)
        end)
        for i = 0, 3 do add("orientation-" .. i, function() scene(i, true); camera() end) end
        add("active", function() scene(0, true); camera(); seed() end)
    else
        scene(0, true); camera(); seed()
    end
    add("operating", function()
        local node = core.get_node(pos)
        core.registered_nodes[node.name].on_rightclick(pos, node, player, ItemStack(""))
    end)
    if lang == "en" then
        add("interaction", function()
            machine.enable(pos, false)
            for _, port in ipairs(mb.get_ports(pos)) do
                if port.role == "item_output" then
                    for n = 2, 1, -1 do
                        local belt = vector.add(port.pos, vector.multiply(port.direction, n))
                        local old = core.get_meta(belt):to_table()
                        core.remove_node(belt)
                        luantorio.conveyor.remove_at(belt, old)
                    end
                end
            end
            local inv = core.get_meta(pos):get_inventory()
            inv:set_stack("src_a", 1, prefix .. "rotor 10")
            inv:set_stack("src_b", 1, prefix .. "stator 10")
            inv:set_stack("dst", 1, prefix .. "electric_motor 2")
            inv = player:get_inventory()
            inv:set_stack("main", 1, prefix .. "rotor 2")
            inv:set_stack("main", 2, prefix .. "stator 3")
        end)
        add("damage", function()
            local inv = core.get_meta(pos):get_inventory()
            assert(inv:get_stack("src_a", 1):get_count() == 12, "unexpected Input A: " .. inv:get_stack("src_a", 1):to_string())
            assert(inv:get_stack("src_b", 1):get_count() == 13, "unexpected Input B: " .. inv:get_stack("src_b", 1):to_string())
            assert(inv:is_empty("dst") and player:get_inventory():contains_item("main", prefix .. "electric_motor 2"),
                "shift-click did not extract the product, output: " .. inv:get_stack("dst", 1):to_string())
            core.log("action", "TIER2P8 CLIENT SHIFT-CLICK PASS")
            machine.ui.close(pos)
            local blocked = p(-1, 1, 0)
            local original = core.get_node(blocked).name
            player:set_pos(p(-1.16, .60, -.28))
            core.remove_node(p(0, 1, 1))
            assert(mb.get_state(pos) == "invalid")
            assert(core.get_node(blocked).name == original, "player-overlapping restoration must defer")
            camera()
            core.after(.75, function()
                assert(core.get_node(blocked).name == prefix .. "reinforced_casing")
                core.log("action", "TIER2P8 PLAYER RESTORATION PASS")
            end)
        end)
    end
    add("construction", function()
        machine.ui.close(pos)
        scene(0, false)
        camera()
        mb.ui.open(pos, player)
    end)
    local function stage(index)
        local entry = stages[index]
        if not player:is_player() or not entry then return end
        entry[2]()
        core.after(entry[1] == "active" and 1.6 or 1.1, function()
            if not player:is_player() then return end
            if entry[1] == "operating" then
                assert(machine.view(pos).work > 0, "capture requires visible assembly progress")
            end
            core.log("action", "TIER2P8 CAPTURE " .. name .. " " .. entry[1])
        end)
        core.after(entry[1] == "interaction" and 5 or 3.2, stage, index + 1)
    end
    core.after(1.0, stage, 1)
end

core.register_on_joinplayer(function(player)
    core.after(0, function()
        core.emerge_area(p(-10, -3, -10), p(10, 7, 10), function(_, _, left)
            if left == 0 then
                assert(core.forceload_block(pos, true))
                core.after(.75, begin, player)
            end
        end)
    end)
end)
