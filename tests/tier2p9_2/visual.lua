local mb, machine = luantorio.multiblock, luantorio.industrial_sieve
local prefix, controller = "luantorio:", "luantorio:sieve_controller"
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
        if member.role ~= "controller" then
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
                place(outside, prefix .. "cable_lv")
                luantorio.energy.on_node_placed(outside)
            else
                local direction = port.role == "item_input" and port.direction or vector.multiply(port.direction, -1)
                place(outside, prefix .. "conveyor", core.dir_to_facedir(direction))
            end
        end
    end
end

local function seed(input, product, secondary, fe)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    inv:set_stack("src", 1, input)
    inv:set_stack("dst_product", 1, product)
    inv:set_stack("dst_gravel", 1, secondary)
    meta:set_int("energy", fe)
    mb.resource_changed(pos, "on_inventory_changed", "src")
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
        player:add_velocity(vector.multiply(player:get_velocity(), -1))
        look(player, p(2.94, .94, -4.01), p(0, -.18, .42))
    end
    local function open()
        local node = core.get_node(pos)
        core.registered_nodes[node.name].on_rightclick(pos, node, player, ItemStack(""))
    end
    camera()
    local stages = {}
    local function add(id, fn, delay) stages[#stages + 1] = {id, fn, delay or .85} end
    local ore, dust = prefix .. "crushed_iron_ore", prefix .. "iron_dust"
    if lang == "en" then
        add("construction", function() scene(0, false); camera() end)
        for i = 0, 3 do add("rotation-" .. i, function() scene(i, true); camera() end) end
        add("active", function() scene(0, true); camera(); seed(ore .. " 30", "", "", 1850) end, 1.5)
        add("ore-processing", function() open() end)
        add("dirt-processing", function() seed("default:dirt 25", "", "", 1250); open() end, 1.6)
        add("output-blocked", function()
            seed("default:dirt 10", "default:clay_lump 2", "default:gravel 99", 1700)
            open()
        end)
        add("dual-output", function()
            seed(ore .. " 10", dust .. " 8", "default:gravel 4", 1880)
            machine.enable(pos, false)
            local pinv = player:get_inventory()
            pinv:set_stack("main", 1, ore .. " 2")
            pinv:set_stack("main", 2, "default:sand 2")
            open()
        end)
        add("restore", function()
            local inv, pinv = core.get_meta(pos):get_inventory(), player:get_inventory()
            assert(inv:get_stack("src", 1):get_count() == 12, "shift-click did not load crushed ore")
            assert(pinv:get_stack("main", 2):equals(ItemStack("default:sand 2")), "shift-click loaded unrelated sand")
            assert(inv:is_empty("dst_product") and pinv:contains_item("main", dust .. " 8"))
            assert(inv:is_empty("dst_gravel") and pinv:contains_item("main", "default:gravel 4"))
            core.log("action", "SIEVE CLIENT PASS input filtering and independent shift-click outputs")
            machine.ui.close(pos)
            local blocked = p(-1, 0, 1)
            local formed = core.get_node(blocked).name
            player:set_pos(p(-1.29, .32, .91))
            core.remove_node(p(1, 0, 1))
            mb.notify_node_changed(p(1, 0, 1))
            assert(mb.get_state(pos) == "invalid")
            assert(core.get_node(blocked).name == formed, "restoration must defer inside player collision box")
            camera()
            core.after(.75, function()
                assert(core.get_node(blocked).name == prefix .. "industrial_casing")
                core.log("action", "SIEVE CLIENT PASS deferred restoration")
            end)
        end, 1.1)
    else
        add("ui-ru", function()
            scene(0, true)
            camera()
            seed("default:dirt 27", "", "", 1960)
            open()
        end, 1.55)
    end
    local function stage(index)
        local entry = stages[index]
        if not player:is_player() or not entry then return end
        entry[2]()
        core.after(entry[3], function()
            if entry[1] == "active" then assert(core.get_node(pos).name == controller .. "_active") end
            core.log("action", "SIEVE CAPTURE " .. name .. " " .. entry[1])
        end)
        core.after(entry[1] == "dual-output" and 7 or 2.85, stage, index + 1)
    end
    core.after(.8, stage, 1)
end

core.register_on_joinplayer(function(player)
    core.after(0, function()
        core.emerge_area(p(-10, -3, -10), p(10, 7, 10), function(_, _, left)
            if left == 0 then core.after(.6, begin, player) end
        end)
    end)
end)
