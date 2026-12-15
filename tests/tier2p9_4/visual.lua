local l = luantorio
local mb, furnace, oven = l.multiblock, l.alloy_furnace, l.coke_oven
local prefix = "luantorio:"
local origin = vector.new(0, 1000, 0)
local baseline = core.settings:get_bool("thermal_baseline", false)
local function p(x, y, z) return vector.offset(origin, x, y, z) end
local function place(pos, name, param2) core.set_node(pos, {name = name, param2 = param2 or 0}) end
local function direction_param(dir) return core.dir_to_facedir(vector.multiply(dir, -1)) end

local function look(player, eye, target)
    player:add_velocity(vector.multiply(player:get_velocity(), -1))
    player:set_pos(eye)
    local height = player:get_properties().eye_height or 1.625
    local dir = vector.subtract(target, vector.offset(eye, 0, height, 0))
    player:set_look_horizontal(core.dir_to_yaw(dir))
    player:set_look_vertical(math.atan2(-dir.y, math.sqrt(dir.x^2 + dir.z^2)))
end

local function connect(ports)
    for _, port in ipairs(ports) do
        if port.role == "energy_input" then
            for n = 1, 2 do
                local where = vector.add(port.pos, vector.multiply(port.direction, n))
                place(where, prefix .. "cable_lv")
                l.energy.on_node_placed(where)
            end
        elseif port.role == "fluid_output" then
            for n = 1, 2 do place(vector.add(port.pos, vector.multiply(port.direction, n)), prefix .. "brass_pipe") end
            local tank = vector.add(port.pos, vector.multiply(port.direction, 3))
            place(tank, prefix .. "fluid_tank", direction_param(port.direction))
            l.fluid_transfer.touch(port.pos)
            l.fluid_transfer.touch(tank)
        elseif port.role == "item_input" or port.role == "item_output" then
            local flow = port.role == "item_input" and vector.multiply(port.direction, -1) or port.direction
            for n = 1, 2 do
                local where = vector.add(port.pos, vector.multiply(port.direction, n))
                place(where, prefix .. "conveyor", direction_param(flow))
                l.conveyor.rebuild_line_at(where)
            end
        end
    end
end

local function build(pos, name, rotation, formed)
    place(pos, prefix .. name, rotation)
    local ports = {}
    for _, member in ipairs(mb.validate(pos).members) do
        if member.role ~= "air" and member.role ~= "controller" then
            place(member.pos, member.nodes[1], member.direction and direction_param(member.direction))
        end
        if member.port_id then ports[#ports + 1] = member end
    end
    if formed then assert(mb.form(pos)) end
    connect(ports)
end

local function clear(center)
    if mb.get_instance(center) then assert(mb.unform(center)) end
    for x = -4, 4 do
        for y = -1, 2 do
            for z = -4, 4 do
                local pos = vector.offset(center, x, y, z)
                local node = core.get_node(pos)
                if l.conveyor.is_conveyor(node.name) then
                    local old = core.get_meta(pos):to_table()
                    core.remove_node(pos)
                    l.conveyor.remove_at(pos, old)
                else
                    core.remove_node(pos)
                end
            end
        end
    end
end

local function seed_furnace(pos)
    local meta = core.get_meta(pos)
    meta:get_inventory():set_stack("src_a", 1, "default:steel_ingot 15")
    meta:get_inventory():set_stack("src_b", 1, prefix .. "coal_coke 7")
    meta:set_int("energy", 3200)
    mb.resource_changed(pos, "on_inventory_changed", "src_a")
end

local function begin(player)
    for x = -14, 14 do
        for z = -10, 12 do
            place(p(x, -2, z), (x + z) % 8 == 0 and "default:stone_block" or "default:stonebrick")
        end
    end
    player:set_physics_override({gravity = 0})
    player:hud_set_flags({hotbar = false, healthbar = false, crosshair = false, wielditem = false, chat = false})
    core.set_timeofday(.38)

    local stages = {}
    local function stage(name, fn, delay) stages[#stages + 1] = {name, fn, delay or .90} end
    local function alloy_camera() look(player, p(3.1, .95, -4.25), p(0, -.18, .45)) end
    local function alloy_inputs() look(player, p(-4.1, .88, -.95), p(-.15, -.17, .50)) end
    local function coke_front() look(player, p(-4.9, 1.15, -4.9), p(-.13, -.03, .86)) end
    local function coke_rear() look(player, p(4.7, 1.15, 5.7), p(.13, -.13, 1.15)) end
    local function open_furnace()
        local node = core.get_node(origin)
        core.registered_nodes[node.name].on_rightclick(origin, node, player, ItemStack(""))
    end

    if baseline then
        stage("baseline-alloy-formed", function()
            build(origin, "alloy_furnace_controller", 0, true)
            alloy_inputs()
        end)
        stage("baseline-alloy-active", function() alloy_camera(); seed_furnace(origin) end, 1.6)
        stage("baseline-coke-input", function()
            clear(origin)
            build(origin, "coke_oven_controller", 0, true)
            coke_front()
        end)
        stage("baseline-coke-rear", coke_rear)
    else
        stage("alloy-furnace-before-formation", function()
            build(origin, "alloy_furnace_controller", 0, false)
            alloy_camera()
        end)
        stage("alloy-furnace-formed-idle", function() assert(mb.form(origin)); alloy_camera() end)
        stage("alloy-furnace-inputs", alloy_inputs)
        stage("alloy-furnace-output", function() look(player, p(4.72, .92, -.85), p(.18, -.19, .45)) end)
        stage("alloy-furnace-rear-power", function() look(player, p(4.05, .72, 4.65), p(.15, -.15, .55)) end)
        for i = 0, 3 do
            stage("alloy-furnace-orientation-" .. i, function()
                clear(origin)
                build(origin, "alloy_furnace_controller", i, true)
                alloy_camera()
            end)
        end
        stage("alloy-furnace-formed-active", function()
            clear(origin)
            build(origin, "alloy_furnace_controller", 0, true)
            alloy_camera()
            seed_furnace(origin)
        end, 1.6)
        stage("alloy-furnace-operating", open_furnace)
        stage("alloy-furnace-damaged", function()
            furnace.ui.close(origin)
            local blocked = p(-1, 0, 1)
            local formed = core.get_node(blocked).name
            player:set_pos(p(-1.27, .33, 1.22))
            core.remove_node(p(1, 0, 0))
            mb.notify_node_changed(p(1, 0, 0))
            assert(mb.get_state(origin) == "invalid")
            assert(core.get_node(blocked).name == formed, "player-overlapping restoration must defer")
            alloy_camera()
            core.after(.75, function()
                assert(core.get_node(blocked).name == prefix .. "item_input_port")
                core.log("action", "THERMAL CLIENT PASS collision-safe restoration")
            end)
        end, 1.1)
        stage("alloy-furnace-unformed", function()
            place(p(1, 0, 0), prefix .. "item_output_port", direction_param(vector.new(1, 0, 0)))
            assert(mb.form(origin) and mb.unform(origin))
            alloy_camera()
        end)
        stage("coke-oven-before-formation", function()
            clear(origin)
            build(origin, "coke_oven_controller", 0, false)
            coke_front()
        end)
        stage("coke-oven-refractory-ports", function() assert(mb.form(origin)); coke_front() end)
        stage("coke-oven-creosote-connection", coke_rear)
        stage("coke-oven-active", function()
            look(player, p(4.8, 1.05, -4.95), p(.14, -.04, .86))
            core.get_meta(origin):get_inventory():set_stack("src", 1, "default:coal_lump 6")
            mb.resource_changed(origin, "on_inventory_changed", "src")
        end)
        stage("coke-oven-unformed", function() assert(mb.unform(origin)); coke_front() end)
        stage("industrial-thermal-machines-comparison", function()
            clear(origin)
            build(p(-4, 0, 0), "coke_oven_controller", 0, true)
            build(p(3, 0, 0), "alloy_furnace_controller", 0, true)
            build(p(8, 0, 4), "sieve_controller", 0, true)
            seed_furnace(p(3, 0, 0))
            core.get_meta(p(-4, 0, 0)):get_inventory():set_stack("src", 1, "default:coal_lump 6")
            mb.resource_changed(p(-4, 0, 0), "on_inventory_changed", "src")
            look(player, p(6.7, 4.70, -9.8), p(1.7, -.1, 1.01))
        end, 1.6)
    end

    local function run(index)
        local entry = stages[index]
        if not player:is_player() or not entry then return end
        entry[2]()
        core.after(entry[3], function()
            if entry[1] == "alloy-furnace-formed-active" then
                assert(core.get_node(origin).name == prefix .. "alloy_furnace_controller_active")
            elseif entry[1] == "coke-oven-active" then
                assert(core.get_node(origin).name == prefix .. "coke_oven_controller_active")
            end
            core.log("action", "THERMAL CAPTURE " .. player:get_player_name() .. " " .. entry[1])
        end)
        core.after(2.55, run, index + 1)
    end
    core.after(.7, run, 1)
end

core.register_on_joinplayer(function(player)
    core.after(0, function()
        core.emerge_area(p(-15, -3, -12), p(15, 7, 14), function(_, _, left)
            if left == 0 then core.after(.6, begin, player) end
        end)
    end)
end)
