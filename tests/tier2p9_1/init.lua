local drills, chargeable = luantorio.drills, luantorio.chargeable
local saved = core.get_mod_storage()
local prefix, marker = "luantorio:", "TIER2P9.1 "
local scene = vector.new(0, 1000, 0)
local function p(x, y, z) return vector.offset(scene, x, y, z) end
local function place(pos, name) core.set_node(pos, {name = name}) end

local function tool(tier, mode, head, remaining, energy, fuel)
    local stack = ItemStack(prefix .. "drill_t" .. tier)
    local state = drills.new_state(false)
    state.mode, state.head_type, state.head_remaining = mode, head, remaining
    state.energy, state.fuel_remaining = tier == 3 and (energy or 0) or 0, fuel or 0
    state.biofuel,state.auto_refuel = tier == 2 and (energy or 0) or 0,true
    stack:get_meta():set_string("fixture_other_data", "preserved")
    return assert(drills.write(stack, state))
end

local function assert_state(stack, mode, head, remaining, energy, fuel)
    local state, tier = drills.read(stack)
    assert(state)
    local resource = tier.tier == 2 and state.biofuel or state.energy
    assert(state.mode == mode and state.head_type == head and state.head_remaining == remaining
        and resource == energy and state.fuel_remaining == fuel, core.serialize(state))
    return state
end

local function timer_step(pos)
    local node = core.get_node(pos)
    return core.registered_nodes[node.name].on_timer(pos, 1)
end

local old_protection = core.is_protected
core.is_protected = function(pos, name)
    return (pos.y == scene.y + 1 and core.get_meta(pos):get_int("test_protected") == 1)
        or old_protection(pos, name)
end

local custom_mode
core.register_node("drill_test:custom", {
    description = "Drill callback fixture", tiles = {"default_stone.png"}, groups = {cracky = 3},
    on_dig = function(pos, node, player)
        if custom_mode == "move" then
            local inv = player:get_inventory()
            inv:set_stack("main", 2, player:get_wielded_item())
            player:set_wielded_item(ItemStack("default:stick"))
            return false
        elseif custom_mode == "refuse" then
            return false
        end
        local other = vector.offset(pos, 1, 0, 0)
        local neighbor = core.get_node(other)
        assert(core.registered_nodes[neighbor.name].on_dig(other, neighbor, player) == false)
        return core.node_dig(pos, node, player)
    end,
})

local function direct_tests(player)
    local inv = player:get_inventory()
    local stone = "default:stone"
    local function prepare(tier, mode, head, rem, fe, fuel)
        inv:set_list("main", {})
        inv:set_stack("main", 1, tool(tier, mode, head, rem, fe, fuel))
    end
    local target = p(0, 1, 0)
    local function attempt(expected, done, on_time)
        local node = core.get_node(target)
        local def = core.registered_nodes[node.name]
        def.on_punch(target, node, player, {type = "node", under = target, above = p(0, 1, -1)})
        local function finish()
            def.on_dig(target, node, player)
            assert((core.get_node(target).name ~= node.name) == expected, "Unexpected dig outcome: " .. node.name)
            done()
        end
        local dp = core.get_dig_params(def.groups, player:get_wielded_item():get_tool_capabilities(), 0)
        if on_time == false then finish() else core.after(dp.time + 0.065, finish) end
    end
    local cases = {
        function(next_case)
            prepare(2, "2x3", "iron", 25, 9)
            for _, item in ipairs({stone, "default:dirt", "default:stonebrick", prefix .. "charging_station"}) do
                place(target, item)
                local node = core.get_node(target)
                core.registered_nodes[node.name].on_dig(target, node, player)
                assert(core.get_node(target).name == item, "Completion without a start was accepted")
            end
            place(target, stone)
            attempt(false, function()
                assert_state(inv:get_stack("main", 1), "2x3", "iron", 25, 9, 0)
                next_case()
            end)
        end,
        function(next_case)
            prepare(3, "3x3", "diamond", 20, 200)
            place(target, stone)
            attempt(false, function()
                assert_state(inv:get_stack("main", 1), "3x3", "diamond", 20, 200, 0)
                next_case()
            end, false)
        end,
        function(next_case)
            prepare(3, "3x3", "steel", 10, 200)
            place(target, stone)
            core.get_meta(target):set_int("test_protected", 1)
            attempt(false, function()
                assert_state(inv:get_stack("main", 1), "3x3", "steel", 10, 200, 0)
                core.get_meta(target):set_int("test_protected", 0)
                next_case()
            end)
        end,
        function(next_case)
            prepare(2, "1x1", "iron", 1, 40)
            place(target, "default:stone_with_coal")
            attempt(false, function()
                assert_state(inv:get_stack("main", 1), "1x1", "iron", 1, 40, 0)
                next_case()
            end)
        end,
        function(next_case)
            prepare(3, "3x3", "diamond", 22, 400)
            place(target, stone)
            for x = -1, 1 do
                for y = 0, 2 do
                    if x ~= 0 or y ~= 1 then place(p(x, y, 0), "air") end
                end
            end
            place(p(1, 1, 0), stone)
            core.get_meta(p(1, 1, 0)):set_int("test_protected", 1)
            place(p(-1, 1, 0), "default:obsidian")
            place(p(1, 2, 0), "default:stonebrick")
            place(p(0, 2, 0), "default:stone_with_coal")
            attempt(true, function()
                assert_state(inv:get_stack("main", 1), "3x3", "diamond", 19, 360, 0)
                assert(inv:contains_item("main", "default:coal_lump"))
                assert(core.get_node(p(1, 1, 0)).name == stone)
                assert(core.get_node(p(-1, 1, 0)).name == "default:obsidian")
                assert(core.get_node(p(1, 2, 0)).name == "default:stonebrick")
                core.get_meta(p(1, 1, 0)):set_int("test_protected", 0)
                next_case()
            end)
        end,
        function(next_case)
            prepare(3, "3x3", "diamond", 22, 400)
            place(target, stone)
            place(p(1, 1, 0), stone)
            player:set_pos(p(0, -0.5, -4.49))
            attempt(true, function()
                assert_state(inv:get_stack("main", 1), "3x3", "diamond", 21, 380, 0)
                assert(core.get_node(p(1, 1, 0)).name == stone)
                player:set_pos(p(0, -0.5, -2.5))
                next_case()
            end)
        end,
        function(next_case)
            prepare(2, "1x3", "steel", 1, 40)
            place(target, stone)
            place(p(0, 0, 0), stone)
            place(p(0, 2, 0), stone)
            attempt(true, function()
                local updated = inv:get_stack("main", 1)
                assert_state(updated, "1x3", "steel", 0, 30, 0)
                assert(updated:get_wear() == 65535)
                assert(core.get_node(p(0, 0, 0)).name == stone and core.get_node(p(0, 2, 0)).name == stone)
                next_case()
            end)
        end,
        function(next_case)
            prepare(2, "1x3", "iron", 10, 10)
            place(target, stone)
            place(p(0, 0, 0), stone)
            place(p(0, 2, 0), stone)
            attempt(true, function()
                assert_state(inv:get_stack("main", 1), "1x3", "iron", 9, 0, 0)
                assert(core.get_node(p(0, 0, 0)).name == stone and core.get_node(p(0, 2, 0)).name == stone)
                next_case()
            end)
        end,
        function(next_case)
            prepare(2, "1x1", "iron", 10, 200)
            place(target, prefix .. "charging_station")
            core.get_meta(target):set_int("energy", 3)
            attempt(false, function()
                assert_state(inv:get_stack("main", 1), "1x1", "iron", 10, 200, 0)
                next_case()
            end)
        end,
        function(next_case)
            custom_mode = "move"
            prepare(2, "1x1", "iron", 10, 200)
            place(target, "drill_test:custom")
            attempt(false, function()
                assert(inv:get_stack("main", 1):get_name() == "default:stick")
                assert_state(inv:get_stack("main", 2), "1x1", "iron", 10, 200, 0)
                next_case()
            end)
        end,
        function(next_case)
            custom_mode = "dig"
            prepare(3, "3x3", "diamond", 200, 200)
            place(target, "drill_test:custom")
            place(p(1, 1, 0), stone)
            attempt(true, function()
                assert(core.get_node(p(1, 1, 0)).name == stone, "Custom primary expanded")
                assert_state(inv:get_stack("main", 1), "3x3", "diamond", 199, 180, 0)
                next_case()
            end)
        end,
        function(next_case)
            prepare(1, "1x3", "iron", 100, 0, 0)
            inv:set_stack("main", 2, "default:coal_lump")
            local n = 0
            local function cycle()
                n = n + 1
                place(target, stone)
                place(p(0, 0, 0), stone)
                place(p(0, 2, 0), stone)
                attempt(true, function()
                    if n < 20 then cycle(); return end
                    assert_state(inv:get_stack("main", 1), "1x3", "iron", 40, 0, 0)
                    assert(not inv:contains_item("main", "default:coal_lump"))
                    assert(inv:contains_item("main", "default:cobble 60"))
                    next_case()
                end)
            end
            cycle()
        end,
    }
    player:set_pos(p(0, -0.5, -2.5))
    local function run(i)
        if cases[i] then cases[i](function() run(i + 1) end)
        else core.log("action", marker .. "DIRECT PASS") end
    end
    run(1)
end

local station_t1 = p(-7, 0, 1)
local station_t3 = p(10, 0, 1)
local function station_tests(full)
    local energy = luantorio.energy
    local node_name = prefix .. "charging_station"
    local function station(pos, stack, buffer)
        place(pos, node_name)
        local meta = core.get_meta(pos)
        meta:set_int("energy", buffer)
        meta:get_inventory():set_stack("tool", 1, stack)
        return meta, meta:get_inventory()
    end
    local meta, inv = station(station_t1, tool(3, "3x2", "steel", 0, 0), 37)
    timer_step(station_t1)
    assert_state(inv:get_stack("tool", 1), "3x2", "steel", 0, 37, 0)
    assert(meta:get_int("energy") == 0)
    meta, inv = station(station_t1, tool(3, "3x2", "steel", 100, 0), 2000)
    assert(timer_step(station_t1))
    assert_state(inv:get_stack("tool", 1), "3x2", "steel", 100, 400, 0)
    assert(meta:get_int("energy") == 1600)
    local t3 = tool(3, "3x3", "diamond", 543, 15975)
    meta, inv = station(station_t1, t3, 2000)
    assert(not timer_step(station_t1))
    assert_state(inv:get_stack("tool", 1), "3x3", "diamond", 543, 16000, 0)
    assert(inv:get_stack("tool", 1):get_meta():get_string("fixture_other_data") == "preserved")
    assert(meta:get_int("energy") == 1975)
    assert(not timer_step(station_t1) and meta:get_int("energy") == 1975)
    inv:set_stack("tool", 1, tool(1, "1x3", "iron", 200))
    assert(not timer_step(station_t1) and meta:get_int("energy") == 1975)
    inv:set_stack("tool", 1, tool(2, "2x3", "iron", 200))
    meta:set_int("enabled", 0)
    assert(not timer_step(station_t1) and meta:get_int("energy") == 1975)
    assert_state(inv:get_stack("tool", 1), "2x3", "iron", 200, 0, 0)
    for tier, capacity in pairs({[3] = 16000}) do
        local empty = ItemStack(prefix .. "drill_t" .. tier)
        local info = assert(chargeable.inspect(empty))
        assert(info.energy == 0 and info.capacity == capacity and info.max_input == 400 and not drills.read(empty))
        local accepted, charged = chargeable.insert(empty, 37)
        assert(accepted == 37 and not drills.read(empty))
        assert_state(charged, "1x3", "iron", 0, 37, 0)
        empty:get_meta():set_string("drill_version", "99")
        assert(not chargeable.inspect(empty) and not drills.initialize_empty_electric(empty))
        empty = ItemStack(prefix .. "drill_t" .. tier)
        empty:set_wear(1)
        assert(not chargeable.inspect(empty) and not drills.initialize_empty_electric(empty))
    end
    assert(not chargeable.inspect(ItemStack("default:diamond")))
    assert(not chargeable.inspect(ItemStack(prefix .. "drill_t2")))
    assert(not chargeable.inspect(tool(1, "1x1", "iron", 200)))
    assert(luantorio.energy.nodes[node_name].max_input == 400)
    assert(luantorio.energy.nodes[node_name].tier == 1)
    assert(not luantorio.conveyor.machine_ports[node_name])
    assert(not luantorio.conveyor.machine_ports[node_name .. "_active"])
    place(p(-6, 0, 1), prefix .. "cable_mv")
    assert(not energy.get_neighbor(station_t1, vector.new(1, 0, 0)))
    if not full then return end
    for tier, pos in pairs({[3] = station_t3}) do
        assert(core.forceload_block(pos, true))
        local station_meta, station_inv = station(pos, tool(tier, "1x3", "iron", 1), 2000)
        local cable = vector.offset(pos, 0, 0, 1)
        place(cable, prefix .. "cable_lv")
        for _, offset in ipairs({{-1, 0, 1}, {1, 0, 1}, {0, 1, 1}, {0, -1, 1}, {0, 0, 2}}) do
            local generator = vector.offset(pos, unpack(offset))
            place(generator, prefix .. "solid_generator")
            energy.on_node_placed(generator)
            core.get_meta(generator):set_int("energy", 5000)
        end
        local grid = assert(energy.get_grid(pos))
        assert(grid.tier == 1 and #grid.generators == 5)
        local start = core.get_us_time()
        local function sample()
            local info = assert(chargeable.inspect(station_inv:get_stack("tool", 1)))
            if info.free == 0 then
                local elapsed = (core.get_us_time() - start) / 1000000
                local nominal = info.capacity / 400
                assert(elapsed >= nominal - 2 and elapsed <= nominal + 4, "Charging time " .. elapsed)
                core.log("action", marker .. ("CHARGING PASS T%d %.3f seconds, buffer %d FE"):format(
                    tier, elapsed, station_meta:get_int("energy")))
            else
                core.after(.25, sample)
            end
        end
        core.after(.25, sample)
    end
end

local function transformer_test()
    local mb, energy, fluid = luantorio.multiblock, luantorio.energy, luantorio.fluids
    local plant, transformer, station = p(-10, 0, 4), p(-7, 0, 9), p(-4, 0, 9)
    for _, pos in ipairs({plant, transformer, station}) do assert(core.forceload_block(pos, true)) end
    local function form(pos, id)
        place(pos, prefix .. id)
        for _, member in ipairs(mb.validate(pos).members) do
            if member.role ~= "air" and member.role ~= "controller" then
                local facedir = member.direction and core.dir_to_facedir(vector.multiply(member.direction, -1)) or 0
                core.set_node(member.pos, {name = member.nodes[1], param2 = facedir})
            end
        end
        assert(mb.form(pos))
    end
    form(plant, "coal_power_plant_controller")
    form(transformer, "transformer_mv_lv_controller")
    for z = 7, 9 do place(p(-9, 0, z), prefix .. "cable_mv") end
    place(p(-5, 0, 9), prefix .. "cable_lv")
    place(station, prefix .. "charging_station")
    energy.on_node_placed(p(-9, 0, 7))
    energy.on_node_placed(station)
    assert(energy.get_grid(station).tier == 1)
    local meta = core.get_meta(plant)
    meta:get_inventory():set_stack("fuel", 1, "default:coal_lump 2")
    assert(fluid.insert(plant, "water", "water", 10, {kind = "internal"}) == 0)
    luantorio.coal_power_plant.enable(plant, true)
    local inv = core.get_meta(station):get_inventory()
    inv:set_stack("tool", 1, tool(3, "2x3", "steel", 10, 0))
    core.get_node_timer(station):start(1)
    local attempts = 0
    local function verify_charge()
        local info = assert(chargeable.inspect(inv:get_stack("tool", 1)))
        attempts = attempts + 1
        if info.energy == 0 and attempts < 12 then
            core.after(1, verify_charge)
            return
        end
        assert(info.energy > 0 and fluid.get_amount(plant, "water") < 10,
            "Expected transformer charge after " .. attempts .. " seconds, tool FE " .. info.energy
            .. ", station FE " .. core.get_meta(station):get_int("energy")
            .. ", plant Water " .. fluid.get_amount(plant, "water"))
        core.log("action", marker .. "COAL PLANT TRANSFORMER PASS")
    end
    core.after(1, verify_charge)
end

local function craft_recipes(t1)
    return {
        drill_t1 = {"", prefix .. "iron_drill_head", "", prefix .. "induction_coil", prefix .. "brass_bushing",
            prefix .. "induction_coil", prefix .. "insulating_substrate", prefix .. "brass_tube", ""},
        drill_t2 = {t1 or prefix .. "drill_t1", prefix .. "steel_shaft", prefix .. "reinforced_plate"},

    }
end

local function static_tests()
    local base = {cracky = "default:pick_diamond", crumbly = "default:shovel_diamond"}
    for tier, speed in ipairs({1, 1.5, 2}) do
        local drill = ItemStack(prefix .. "drill_t" .. tier)
        assert(drill:get_stack_max() == 1 and core.get_item_group(drill:get_name(), "disable_repair") == 1)
        local tool_caps = drill:get_tool_capabilities()
        assert(tool_caps.punch_attack_uses == 0 and not next(tool_caps.damage_groups))
        local hit = core.get_hit_params({fleshy = 100}, tool_caps, 1, 65535)
        assert(hit.wear == 0 and hit.hp == 0)
        for group, comparison in pairs(base) do
            local caps = ItemStack(comparison):get_tool_capabilities()
            assert(tool_caps.groupcaps[group].maxlevel == caps.groupcaps[group].maxlevel)
            assert(tool_caps.groupcaps[group].uses == 0)
            for rating = 1, 3 do
                for level = 0, 3 do
                    local groups = {[group] = rating, level = level}
                    local expected = core.get_dig_params(groups, caps, 0).time / speed
                    assert(math.abs(core.get_dig_params(groups, tool_caps, 65535).time - expected) < .00001)
                end
            end
        end
    end
    local vector_cases = {
        {vector.new(0, 0, -1), vector.new(1, 0, 0), vector.new(0, 1, 0)},
        {vector.new(0, 0, 1), vector.new(-1, 0, 0), vector.new(0, 1, 0)},
        {vector.new(-1, 0, 0), vector.new(0, 0, -1), vector.new(0, 1, 0)},
        {vector.new(1, 0, 0), vector.new(0, 0, 1), vector.new(0, 1, 0)},
    }
    for _, normal in ipairs({vector.new(0, 1, 0), vector.new(0, -1, 0)}) do
        for _, forward in ipairs({vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, 0, 1),
            vector.new(0, 0, -1), vector.new(1, 0, 1), vector.new(1e-10, 0, 1)}) do
            local cardinal = math.abs(forward.x) > math.abs(forward.z) and forward or vector.new(0, 0, 1)
            if forward.z == -1 then cardinal = forward end
            vector_cases[#vector_cases + 1] = {
                normal, vector.cross(vector.new(0, 1, 0), cardinal), cardinal, forward,
            }
        end
    end
    for _, v in ipairs(vector_cases) do
        local normal, right, forward, yaw = v[1], v[2], v[3], v[4] or vector.new(1, 0, 0)
        for id, count in pairs({["1x1"] = 1, ["1x3"] = 3, ["2x3"] = 6, ["3x2"] = 6, ["3x3"] = 9}) do
            local out = drills.pattern(scene, normal, yaw, id)
            assert(#out == count and vector.equals(out[1], scene))
            local seen, u_max, v_max, v_min = {}, 0, 0, 0
            for _, pos in ipairs(out) do
                local offset = vector.subtract(pos, scene)
                assert(vector.dot(offset, normal) == 0 and not seen[core.hash_node_position(pos)])
                seen[core.hash_node_position(pos)] = true
                u_max = math.max(u_max, vector.dot(offset, right))
                v_max = math.max(v_max, vector.dot(offset, forward))
                v_min = math.min(v_min, vector.dot(offset, forward))
            end
            assert((u_max == 1) == (count > 3))
            assert((v_max == 1) == (id ~= "1x1" and id ~= "3x2"))
            assert((v_min == -1) == (id ~= "1x1"))
        end
    end
    assert(#drills.pattern(scene, vector.new(1, 1, 0), vector.new(1, 0, 0), "3x3") == 1)
    assert(drills.material_cost("default:stone", {cracky = 3}) == 1)
    assert(drills.material_cost("default:stone_with_diamond", {cracky = 1}) == 2)
    assert(drills.material_cost("default:obsidian", {cracky = 1}) == 3)
    assert(drills.material_cost(prefix .. "stone_with_zinc", {cracky = 2}) == 2)
    local a = luantorio.recipes.get_constructing("iron_drill_head")
    local b = luantorio.recipes.get_constructing("steel_drill_head")
    local c = luantorio.recipes.get_assembling("diamond_drill_head")
    local diamond_dust = luantorio.recipes.get_crushing("default:diamond")
    assert(a.input == "default:steel_ingot" and a.input_count == 2 and a.energy == 240)
    assert(b.input == prefix .. "steel_ingot" and b.input_count == 2 and b.energy == 480)
    assert(c.input_a.items[1] == prefix .. "steel_drill_head" and c.input_a.count == 1
        and c.input_b.items[1] == prefix .. "diamond_dust" and c.input_b.count == 3 and c.energy == 960)
    assert(diamond_dust.output == prefix .. "diamond_dust" and diamond_dust.energy == 240)
    for name, grid in pairs(craft_recipes()) do
        local result = core.get_craft_result({method = "normal", width = 3, items = grid})
        assert(result.item:get_name() == prefix .. name)
    end
    assert(not core.get_all_craft_recipes(prefix.."drill_t3"))
    assert(not core.get_all_craft_recipes(prefix.."charging_station"))
    assert(core.get_craft_result({method = "normal", width = 2, items = {
        tool(1, "1x1", "iron", 3), tool(1, "1x1", "iron", 4),
    }}).item:is_empty(), "Native repair accepts drills")
    core.log("action", marker .. "STATIC PASS")
end

local function look(player, pos, target)
    player:set_pos(pos)
    local diff = vector.subtract(target, vector.offset(pos, 0, player:get_properties().eye_height, 0))
    player:set_look_horizontal(core.dir_to_yaw(diff))
    player:set_look_vertical(math.atan2(-diff.y, math.sqrt(diff.x^2 + diff.z^2)))
end

local stage, started_at, station_tool_id
local extracted, inserted
local crafting
local charging_started, transformer_started
local function build(player)
    for x = -12, 12 do
        for z = -6, 8 do
            place(p(x, -1, z), "default:stonebrick")
        end
    end
    core.set_timeofday(0.32)
    player:hud_set_flags({healthbar = false, breathbar = false})
    look(player, p(0, -0.5, -2.6), p(0, 1, 0))
    local full = not charging_started and core.settings:get_bool("drill_test_full", false)
    station_tests(full)
    charging_started = charging_started or full
    static_tests()
    if not transformer_started and not core.settings:get_bool("drill_test_empty_only", false) then
        transformer_test()
        transformer_started = true
    end
    core.log("action", marker .. "READY " .. player:get_player_name())
end

local function craft_stage(player, param)
    local inv = player:get_inventory()
    local suffix = param:sub(7)
    local t1 = tool(1, "1x1", "steel", 317, 0, 25)
    local grid = craft_recipes(t1)["drill_t" .. suffix]
    for i = 1, 9 do grid[i] = grid[i] or "" end
    inv:set_list("main", {})
    inv:set_stack("craftresult", 1, "")
    inv:set_list("craft", grid)
    crafting = {
        tier = tonumber(suffix), name = player:get_player_name(), before = t1,
    }
    core.show_formspec(player:get_player_name(), "drill_test:craft", "formspec_version[8]size[9.2,8.0]"
        .. "list[current_player;craft;0.6,0.5;3,3;]list[current_player;craftpreview;5.5,1.75;1,1;]"
        .. "list[current_player;main;0.6,4.0;7,3;]listring[current_player;main]listring[current_player;craft]")
    core.after(.25, function() core.log("action", marker .. "STAGE " .. param) end)
end

core.register_on_craft(function(stack, player)
    if not crafting or crafting.name ~= player:get_player_name() or stack:get_name() ~= prefix .. "drill_t" .. crafting.tier then return end
    local tier = crafting.tier
    if tier == 1 then
        assert_state(stack, "1x3", "iron", 600, 0, 0)
    elseif tier == 2 then
        local state = assert_state(stack, "1x1", "steel", 317, 0, 0)
        assert(state.id == drills.read(crafting.before).id)
    elseif tier == 3 then
        local state = assert_state(stack, "3x2", "diamond", 0, 4517, 0)
        assert(state.id == drills.read(crafting.before).id)
    end
    core.log("action", marker .. "CRAFT PASS T" .. tier)
    crafting = nil
end)

local function drill_stage(player, param)
    local inv = player:get_inventory()
    inv:set_list("main", {})
    inv:set_stack("main", 2, "luantorio:iron_drill_head 5")
    inv:set_stack("main", 3, "luantorio:steel_drill_head 2")
    inv:set_stack("main", 4, "luantorio:diamond_drill_head")
    for x = -2, 2 do
        for y = 0, 4 do
            for z = 0, 2 do place(p(x, y, z), "air") end
        end
    end
    core.get_meta(p(0, 1, 0)):set_int("test_protected", 0)
    local tier = tonumber(param:match("^t([123])")) or 3
    local battery = (tier == 1 and 0) or (tier == 2 and 500) or 1000
    local material = param:find("dirt", 1, true) and "default:dirt" or "default:stone"
    local mode = ({
        t1_tunnel = "1x3", t1_walk = "1x3", t2_wide = "2x3", t2_horizontal = "3x2",
        t3_tunnel = "3x3", floor = "3x3", ceiling = "3x3", no_fuel = "1x3",
    })[param] or "1x1"
    if param == "no_fuel" then tier, battery = 1, 0 end
    if param == "no_energy" then battery = 19 end
    if param == "diamond_stone" or param == "diamond_dirt" then
        inv:set_stack("main", 1, material == "default:dirt" and "default:shovel_diamond" or "default:pick_diamond")
    else
        local head_remaining = param == "exhausted" and 0 or 192
        inv:set_stack("main", 1, tool(tier, mode, "iron", head_remaining, battery))
    end
    local target = p(0, 1, 0)
    local origin = p(0, -0.5, -2.6)
    if param == "floor" or param == "ceiling" then
        local y = param == "floor" and -1 or 3
        target = p(0, y, 0)
        origin = p(0, -.5, -1.60)
        for x = -1, 1 do for z = -1, 1 do place(p(x, y, z), material) end end
    elseif param == "selector" then
        target = p(0, 4, 0)
    elseif param == "station" then
        target = station_t1
        origin = vector.offset(target, 0, -0.5, -2.4)
        local meta = core.get_meta(station_t1)
        meta:set_int("energy", 1231)
        meta:set_int("enabled", 1)
        local plugged = tool(3, "3x2", "steel", 1200, 7370)
        station_tool_id = drills.read(plugged).id
        extracted, inserted = false, false
        meta:get_inventory():set_stack("tool", 1, plugged)
        core.get_node_timer(station_t1):start(1)
        if player:get_player_name() == "drill_en" then
            core.after(6, function()
                local stored_tool = meta:get_inventory():get_stack("tool", 1)
                local state = assert(drills.read(stored_tool))
                assert(extracted and inserted, "Expected an extraction and reinsertion through the real formspec")
                assert(state.id == station_tool_id and state.head_remaining == 1200 and state.mode == "3x2")
                assert(meta:get_int("enabled") == 0 and state.energy >= 7770)
                assert(inv:contains_item("main", prefix .. "iron_drill_head 5"))
                core.log("action", marker .. "STATION MANUAL PASS")
            end)
        end
    else
        local depth = (param == "t1_tunnel" or param == "t1_walk") and 3 or 1
        for z = 0, depth - 1 do
            for x = -2, 2 do
                for y = 0, 3 do place(p(x, y, z), material) end
            end
        end
        if param ~= "no_fuel" then inv:set_stack("main", 5, "default:coal_lump 2") end
    end
    look(player, origin, target)
    local normal = param == "floor" and vector.new(0, 1, 0) or (param == "ceiling" and vector.new(0, -1, 0)
        or vector.new(0, 0, -1))
    stage, started_at = {id = param, target = target, mode = mode, normal = normal}, nil
    core.after(.3, function()
        if core.get_player_by_name(player:get_player_name()) then core.log("action", marker .. "STAGE " .. param) end
    end)
end

local function empty_drill_stage(player, param)
    local tier = tonumber(param:sub(-1))
    local inv = player:get_inventory()
    inv:set_list("main", {})
    inv:set_stack("main", 1, prefix .. "drill_t" .. (tier or 2))
    local meta = core.get_meta(station_t1)
    core.get_node_timer(station_t1):stop()
    meta:get_inventory():set_stack("tool", 1, "")
    meta:set_int("energy", 200)
    meta:set_int("enabled", 1)
    local target = tier and station_t1 or vector.offset(station_t1, 0, 4, 0)
    look(player, vector.offset(station_t1, 0, -0.5, -2.4), target)
    stage, started_at = nil, nil
    core.after(.35, function() core.log("action", marker .. "STAGE " .. param) end)
    core.after(3.5, function()
        if tier then
            local stack = meta:get_inventory():get_stack("tool", 1)
            assert(stack:get_name() == prefix .. "drill_t" .. tier)
            local state = assert(drills.read(stack))
            assert(state.energy > 0 and state.head_remaining == 0 and state.mode == "1x3")
            assert(meta:get_int("energy") + state.energy == 200)
        else
            assert_state(player:get_wielded_item(), "1x3", "iron", 0, 0, 0)
        end
        core.log("action", marker .. "EMPTY DRILL PASS " .. param)
    end)
end

core.register_on_punchnode(function(pos, node)
    if stage and vector.equals(pos, stage.target) and not started_at then started_at = core.get_us_time() end
end)
core.register_on_player_inventory_action(function(_, action, _, info)
    if not stage or stage.id ~= "station" or not info.stack then return end
    local state = drills.read(info.stack)
    if not state or state.id ~= station_tool_id then return end
    if action == "put" then extracted = true end
    if action == "take" then inserted = true end
end)
core.register_on_dignode(function(pos, node, player)
    if stage and vector.equals(pos, stage.target) and started_at then
        local elapsed = (core.get_us_time() - started_at) / 1000000
        local id = stage.id
        started_at = nil
        local state = drills.read(player:get_wielded_item())
        if state then assert(state.mode == stage.mode) end
        core.log("action", marker .. ("DIG %s %.4f seconds"):format(id, elapsed))
        local target, normal, mode = stage.target, stage.normal, stage.mode
        if mode ~= "1x1" and id ~= "no_fuel" then
            core.after(0, function()
                local pattern = drills.pattern(target, normal, vector.new(0, 0, 1), mode)
                for _, expected in ipairs(pattern) do
                    assert(core.get_node(expected).name == "air", "Pattern did not dig " .. core.pos_to_string(expected))
                end
                local current, def = drills.read(player:get_wielded_item())
                if def and def.tier == 2 then
                    assert(current.biofuel == 500 - 10 * #pattern, "Unexpected expanded mining Ethanol debit")
                elseif def and def.tier == 3 then
                    assert(current.energy == 1000 - 20 * #pattern, "Unexpected expanded mining FE debit")
                end
                core.log("action", marker .. "PATTERN PASS " .. id)
            end)
        end
    end
end)

core.register_chatcommand("drill_test", {
    params = "<stage>", privs = {interact = true},
    func = function(name, param)
        local player = core.get_player_by_name(name)
        if player:get_wield_index() ~= 1 then return false, "Select hotbar slot 1." end
        if param == "selector_check" then
            assert_state(player:get_wielded_item(), "3x3", "steel", 1800, 1000, 0)
            assert(player:get_inventory():get_stack("main", 3):get_count() == 1)
            core.log("action", marker .. "REPLACEMENT PASS")
        elseif param == "walk_check" then
            assert(player:get_pos().z > .6, "Tunnel progression stopped early")
            core.log("action", marker .. "WALK PASS")
        elseif param == "persist_prepare" then
            local inv = player:get_inventory()
            inv:set_stack("main", 1, tool(3, "3x2", "steel", 37, 9211))
            local meta = core.get_meta(station_t1)
            meta:set_int("energy", 439)
            meta:set_int("enabled", 0)
            meta:get_inventory():set_stack("tool", 1, tool(3, "2x3", "diamond", 0, 71))
            core.get_node_timer(station_t1):stop()
            saved:set_string("persist_player", name)
            core.log("action", marker .. "STAGE persist_prepare")
        elseif param:match("^craft_[12]$") then
            craft_stage(player, param)
        elseif param:match("^empty_charger_3$") or param == "empty_maintenance" then
            empty_drill_stage(player, param)
        elseif param == "direct" then
            stage, started_at = nil, nil
            direct_tests(player)
        else
            drill_stage(player, param)
        end
        return true
    end,
})
core.register_on_joinplayer(function(player)
    core.set_player_privs(player:get_player_name(), {interact = true, shout = true})
    core.emerge_area(p(-16, -16, -16), p(16, 16, 16), function(_, _, pending)
        if pending == 0 then
            core.after(.2, function()
                if not player:is_player() then return end
                if saved:get_string("persist_player") == player:get_player_name() then
                    local held = player:get_inventory():get_stack("main", 1)
                    local meta = core.get_meta(station_t1)
                    local plugged = meta:get_inventory():get_stack("tool", 1)
                    assert_state(held, "3x2", "steel", 37, 9211, 0)
                    assert_state(plugged, "2x3", "diamond", 0, 71, 0)
                    assert(held:get_meta():get_string("fixture_other_data") == "preserved")
                    assert(plugged:get_meta():get_string("fixture_other_data") == "preserved")
                    assert(meta:get_int("energy") == 439 and meta:get_int("enabled") == 0)
                    core.log("action", marker .. "RESTART PASS")
                else
                    build(player)
                end
            end)
        end
    end)
end)
