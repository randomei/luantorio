local l = luantorio
local mb, machine = l.multiblock, l.industrial_sawmill
local prefix, controller = "luantorio:", "luantorio:sawmill_controller"
local pos = vector.new(0, 1000, 0)
local function p(x, y, z) return vector.offset(pos, x, y, z) end
local function place(where, name, rotation) core.set_node(where, {name = name, param2 = rotation or 0}) end
local function facing(flow) return core.dir_to_facedir(vector.multiply(flow, -1)) end
local function inv(where) return core.get_meta(where):get_inventory() end

local function look(player, eye, target)
    player:add_velocity(vector.multiply(player:get_velocity(), -1))
    player:set_pos(eye)
    local origin = vector.offset(eye, 0, player:get_properties().eye_height or 1.625, 0)
    local direction = vector.subtract(target, origin)
    player:set_look_horizontal(core.dir_to_yaw(direction))
    player:set_look_vertical(math.atan2(-direction.y, math.sqrt(direction.x^2 + direction.z^2)))
end

local function path(positions, target)
    for i, where in ipairs(positions) do
        place(where, prefix .. "conveyor", facing(vector.subtract(positions[i + 1] or target, where)))
    end
    l.conveyor.rebuild_line_at(positions[1])
end

local function scene(rotation, formed)
    if mb.get_instance(pos) then assert(mb.unform(pos)) end
    for x = -6, 8 do
        for y = -1, 2 do
            for z = -5, 6 do
                local where = p(x, y, z)
                local node = core.get_node(where)
                if l.conveyor.is_conveyor(node.name) then
                    local old = core.get_meta(where):to_table()
                    core.remove_node(where)
                    l.conveyor.remove_at(where, old)
                else
                    place(where, "air")
                end
            end
        end
    end
    place(pos, controller, rotation)
    for _, member in ipairs(mb.validate(pos).members) do
        if member.role ~= "controller" then
            place(member.pos, member.nodes[1], member.direction and facing(member.direction))
        end
    end
    if not formed then return end
    assert(mb.form(pos))
    for _, port in ipairs(mb.get_ports(pos)) do
        for n = 1, 2 do
            local outside = vector.add(port.pos, vector.multiply(port.direction, n))
            if port.port_id == "power" then
                place(outside, prefix .. "cable_lv")
                l.energy.on_node_placed(outside)
            else
                local direction = port.role == "item_input" and port.direction or vector.multiply(port.direction, -1)
                place(outside, prefix .. "conveyor", core.dir_to_facedir(direction))
            end
        end
    end
end

local function seed(input, product, dust, bark, fe)
    local meta = core.get_meta(pos)
    local inventory = meta:get_inventory()
    inventory:set_stack("src", 1, input)
    inventory:set_stack("dst_product", 1, product)
    inventory:set_stack("dst_sawdust", 1, dust)
    inventory:set_stack("dst_bark", 1, bark)
    meta:set_int("energy", fe)
    mb.resource_changed(pos, "on_inventory_changed", "src")
end

local function begin(player)
    local name = player:get_player_name()
    local lang = name:sub(-2)
    for x = -13, 13 do
        for z = -12, 12 do
            place(p(x, -2, z), (x + z) % 8 == 0 and "default:stone_block" or "default:stonebrick")
        end
    end
    core.set_timeofday(.38)
    player:set_physics_override({gravity = 0})
    player:hud_set_flags({hotbar = false, healthbar = false, crosshair = false, wielditem = false, chat = false})
    local function camera()
        look(player, p(3.35, 1.00, -4.58), p(0, -.18, .72))
    end
    local function open()
        local node = core.get_node(pos)
        core.registered_nodes[node.name].on_rightclick(pos, node, player, ItemStack(""))
    end
    local function open_crusher(where)
        core.show_formspec(name, "sawmill_visual:crusher",
            core.get_meta(where):get_string("formspec"):gsub("%[context;", "[nodemeta:" .. where.x .. "," ..
                where.y .. "," .. where.z .. ";"))
    end
    local stages = {}
    local function add(id, fn, delay, duration) stages[#stages + 1] = {id, fn, delay or .85, duration or 2.85} end
    local wood, plank = "default:pine_tree", "default:pine_wood"
    local dust, bark = prefix .. "sawdust", prefix .. "bark"
    camera()
    if lang == "en" then
        add("construction", function() scene(0, false); camera() end)
        for i = 0, 3 do add(i == 0 and "formed" or "rotation-" .. i, function() scene(i, true); camera() end) end
        add("active", function() scene(0, true); camera(); seed(wood .. " 30", "", "", "", 3300) end, 1.5)
        add("log-processing", function() open() end)
        add("plank-processing", function() seed(plank .. " 24", "", "", bark .. " 99", 3000); open() end, 1.5)
        add("bark-blocked", function()
            seed(wood .. " 12", plank .. " 6", dust .. " 2", bark .. " 99", 3500)
            open()
        end)
        add("ui-en", function()
            seed("default:jungletree 16", "", "", "", 3200)
            open()
        end, 1.55)
        add("three-outputs", function()
            seed(wood .. " 10", plank .. " 6", dust .. " 2", bark .. " 2", 3460)
            machine.enable(pos, false)
            local pinv = player:get_inventory()
            pinv:set_stack("main", 1, wood .. " 2")
            pinv:set_stack("main", 2, "default:sand 2")
            open()
        end, .85, 7)
        add("restore", function()
            local inventory, pinv = inv(pos), player:get_inventory()
            assert(inventory:get_stack("src", 1):get_count() == 12, "shift-click did not load log")
            assert(pinv:get_stack("main", 2):equals(ItemStack("default:sand 2")), "shift-click loaded unrelated sand")
            assert(inventory:is_empty("dst_product") and pinv:contains_item("main", plank .. " 6"))
            assert(inventory:is_empty("dst_sawdust") and pinv:contains_item("main", dust .. " 2"))
            assert(inventory:is_empty("dst_bark") and pinv:contains_item("main", bark .. " 2"))
            core.log("action", "SAWMILL CLIENT PASS independent shift-click outputs")
            machine.ui.close(pos)
            local blocked = p(-1, 0, 2)
            local formed = core.get_node(blocked).name
            player:set_pos(p(-1.25, .31, 2.03))
            core.remove_node(p(1, 0, 2))
            mb.notify_node_changed(p(1, 0, 2))
            assert(mb.get_state(pos) == "invalid")
            assert(core.get_node(blocked).name == formed, "expanded collision must defer restoration")
            camera()
            core.after(.75, function()
                assert(core.get_node(blocked).name == prefix .. "industrial_casing")
                core.log("action", "SAWMILL CLIENT PASS deferred restoration")
            end)
        end, 1.1)
        add("wood-recycling-crusher", function()
            local crusher = p(5, 0, 1)
            place(crusher, prefix .. "electric_crusher")
            look(player, p(5.85, .24, -2.95), crusher)
            local tool = ItemStack("default:pick_wood")
            tool:set_wear(23000)
            inv(crusher):set_stack("src", 1, tool)
            inv(crusher):set_stack("dst", 1, dust .. " 40")
            core.get_meta(crusher):set_int("energy", 1150)
            core.registered_nodes[prefix .. "electric_crusher"].on_timer(crusher, 1)
            open_crusher(crusher)
        end)
        add("mulch-production-line", function()
            core.close_formspec(name, "sawmill_visual:crusher")
            scene(0, true)
            local crusher, destination = p(5, 0, 2), p(7, 0, 2)
            place(crusher, prefix .. "electric_crusher")
            place(destination, prefix .. "cache")
            path({p(2, 0, 2), p(3, 0, 2), p(4, 0, 2)}, crusher)
            path({p(6, 0, 2)}, destination)
            seed(wood .. " 24", "", "", bark .. " 10", 3900)
            core.get_meta(crusher):set_int("energy", 1500)
            local label = player:hud_add({type = "text", position = {x = .5, y = .90}, alignment = {x = 0, y = 0},
                number = 0xe7e2cf, text = "Bark → Electric Crusher → Mulch"})
            look(player, p(5.2, 2.25, -5.7), p(2, -.15, 1.45))
            core.after(4.5, function()
                if player:is_player() then player:hud_remove(label) end
            end)
            core.after(3.3, function()
                local _, item, count = l.storage.get_cache_network(destination)
                assert(item == prefix .. "mulch" and count > 0, "Mulch line must visibly work")
                core.log("action", "SAWMILL CLIENT PASS live Mulch line")
            end)
        end, 3.75, 5)
    else
        add("ui-ru", function()
            scene(0, true)
            camera()
            seed(plank .. " 24", "", "", bark .. " 99", 3300)
            open()
        end, 1.55)
    end
    local function stage(index)
        local entry = stages[index]
        if not player:is_player() or not entry then return end
        entry[2]()
        core.after(entry[3], function()
            if entry[1] == "active" then assert(core.get_node(pos).name == controller .. "_active") end
            core.log("action", "SAWMILL CAPTURE " .. name .. " " .. entry[1])
        end)
        core.after(entry[4], stage, index + 1)
    end
    core.after(.8, stage, 1)
end

core.register_on_joinplayer(function(player)
    core.after(0, function()
        core.emerge_area(p(-14, -3, -13), p(14, 7, 13), function(_, _, left)
            if left == 0 then core.after(.6, begin, player) end
        end)
    end)
end)
