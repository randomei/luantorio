local l = luantorio
local trees, saw = l.trees, l.chainsaws
local wood, leaf, dirt = "default:tree", "default:leaves", "default:dirt"
local marker = "luantorio:player_placed_tree_node"
local suite = core.settings:get("forestry_suite")
local function p(x, y, z) return vector.new(x, 1000 + y, z) end
local function n(pos) return core.get_node(pos).name end
local function place(pos, name, param2) core.set_node(pos, {name = name, param2 = param2 or 0}) end
local function equal(a, b, label) assert(a == b, ("%s expected %s, got %s"):format(label, tostring(b), tostring(a))) end
local function log(message) core.log("action", "FORESTRY " .. message) end
local function done() log("PASS " .. suite); core.request_shutdown("Forestry fixture passed") end
local function offset(pos, x, y, z) return vector.offset(pos, x, y, z) end
local comparison = dofile(core.get_modpath("forestry_test") .. "/comparison.lua")

local blocked, invisible, players, action = {}, {}, {}, nil
local heard
local play_sound, stop_sound = core.sound_play, core.sound_stop
core.sound_play = function(spec, parameters, ephemeral)
    if heard then
        heard[#heard + 1] = {name = type(spec) == "table" and spec.name or spec, loop = parameters and parameters.loop}
        if spec == "luantorio_chainsaw_work" then return -10 end
    end
    return play_sound(spec, parameters, ephemeral)
end
core.sound_stop = function(handle)
    if heard and handle == -10 then
        heard[#heard + 1] = {name = "stop"}
        return
    end
    return stop_sound(handle)
end
local hash = core.hash_node_position
local is_protected, get_node = core.is_protected, core.get_node_or_nil
core.is_protected = function(pos, name) return blocked[hash(pos)] or is_protected(pos, name) end
core.get_node_or_nil = function(pos)
    if invisible[hash(pos)] then return nil end
    return get_node(pos)
end
local function actor(name, pos)
    local inv = core.create_detached_inventory("forestry_" .. name, {})
    inv:set_size("main", 32)
    local player = {name = name, index = 1, pos = offset(pos, 0, -1, -2), hp = 20}
    function player:is_player() return true end
    function player:get_player_name() return self.name end
    function player:get_inventory() return inv end
    function player:get_pos() return self.pos end
    function player:get_look_dir()
        local eye = offset(self.pos,0,1.625,0)
        return vector.direction(eye,self.aim or pos)
    end
    function player:get_properties() return {eye_height = 1.625} end
    function player:get_wield_index() return self.index end
    function player:get_wield_list() return "main" end
    function player:get_wielded_item() return inv:get_stack("main", self.index) end
    function player:set_wielded_item(stack) inv:set_stack("main", self.index, stack); return true end
    function player:get_hp() return self.hp end
    function player:get_player_control() return {dig = self.digging ~= false} end
    players[name] = player
    return player, inv
end
local original_is_player, original_get_player, original_privs = core.is_player, core.get_player_by_name, core.check_player_privs
core.is_player = function(player)
    return type(player) == "table" and player.name ~= nil or original_is_player(player)
end
core.get_player_by_name = function(name) return players[name] or original_get_player(name) end
core.check_player_privs = function(who, wanted, ...)
    return players[who] ~= nil and wanted == "interact" or original_privs(who, wanted, ...)
end

core.register_node(":forestry_extra:timber", {tiles = {"default_tree.png"}, groups = {tree = 1, choppy = 2}})
core.register_node(":forestry_extra:foliage", {tiles = {"default_leaves.png"}, groups = {leaves = 1}, drop = ""})
core.register_node(":forestry_odd:rootwood", {
    tiles = {"default_tree.png"}, groups = {choppy = 2},
    can_dig = function(pos) return not blocked[hash(pos)] end,
    on_dig = function(pos, node, player)
        if action and action(pos, node, player) then return false end
        return core.node_dig(pos, node, player)
    end,
})
core.register_node(":forestry_odd:crown", {tiles = {"default_leaves.png"}, drop = "default:acacia_sapling"})
core.register_node(":forestry_unknown:a", {tiles = {"default_tree.png"}, groups = {tree = 1, choppy = 2}})
core.register_node(":forestry_unknown:b", {tiles = {"default_tree.png"}, groups = {tree = 1, choppy = 2}})
core.register_node(":forestry_unknown:c", {tiles = {"default_leaves.png"}, groups = {leaves = 1}})
trees.register_species({id = "forestry_odd", logs = {"forestry_odd:rootwood"}, leaves = {"forestry_odd:crown"},
    soil = {"default:stone"}, rooting = "square", custom_log_dig = true})

local function seed(pos, logs, leaves, wood_name, leaf_name, soil)
    local label = {logs = {}, leaves = {} }
    for i = 0, logs - 1 do
        local where = offset(pos, 0, i, 0)
        place(where, wood_name or wood)
        label.logs[hash(where)] = where
    end
    place(offset(pos, 0, -1, 0), soil or dirt)
    local count = 0
    for y = logs - 1, logs + 2 do
        for z = -2, 2 do
            for x = -2, 2 do
                if count < leaves and not (y == logs - 1 and x == 0 and z == 0) then
                    local where = offset(pos, x, y, z)
                    place(where, leaf_name or leaf)
                    label.leaves[hash(where)] = where
                    count = count + 1
                end
            end
        end
    end
    return label
end

local function stats(plan, label)
    local good_wood, good_leaf = 0, 0
    for _, rec in ipairs(plan.logs) do if label.logs[hash(rec.pos)] then good_wood = good_wood + 1 end end
    for _, rec in ipairs(plan.leaves) do if label.leaves[hash(rec.pos)] then good_leaf = good_leaf + 1 end end
    return good_wood, good_leaf, #plan.logs - good_wood, #plan.leaves - good_leaf
end

local function detect(pos, status, label, expected_wood, expected_leaf)
    local plan = trees.detect_tree(pos)
    equal(plan.status, status, "detector at " .. core.pos_to_string(pos) .. " " .. core.serialize(plan.diagnostics))
    if label and status == "valid" then
        local good_wood, good_leaf, bad_wood, bad_leaf = stats(plan, label)
        equal(bad_wood, 0, "foreign wood")
        equal(bad_leaf, 0, "foreign leaves")
        if expected_wood then equal(good_wood, expected_wood, "target wood") end
        if expected_leaf then equal(good_leaf, expected_leaf, "target foliage") end
    end
    return plan
end

local function benchmark(fixtures)
    local cases = {face = comparison.face, species = comparison.species, timber = comparison.timber, ownership = trees.detect_tree}
    for name, run in pairs(cases) do
        local micros, largest, memory, selected_wood, selected_leaves, foreign_wood, foreign_leaves, reads, visited = 0,0,0,0,0,0,0,0,0
        local refusals, ambiguous, expected_wood, expected_leaf, all_wood, all_leaf = 0,0,0,0,0,0
        for _, case in ipairs(fixtures) do
            local plan
            for _ = 1, 5 do
                collectgarbage("collect"); collectgarbage("stop")
                local allocated = collectgarbage("count")
                local start = core.get_us_time()
                plan = run(case.pos)
                local elapsed = core.get_us_time() - start
                micros, largest = micros + elapsed, math.max(largest, elapsed)
                memory = math.max(memory, collectgarbage("count") - allocated)
                collectgarbage("restart")
            end
            local logs, leaves = 0, 0
            for _ in pairs(case.label.logs) do logs = logs + 1 end
            for _ in pairs(case.label.leaves) do leaves = leaves + 1 end
            all_wood, all_leaf = all_wood + logs, all_leaf + leaves
            if plan.status ~= "valid" then refusals = refusals + 1 else
                local a, b, c, d = stats(plan, case.label)
                selected_wood, selected_leaves, foreign_wood, foreign_leaves = selected_wood+a, selected_leaves+b, foreign_wood+c, foreign_leaves+d
                expected_wood, expected_leaf = expected_wood + logs, expected_leaf + leaves
            end
            local diag = plan.diagnostics or {}
            reads, visited = reads + (diag.node_reads or 0), visited + (diag.graph_visits or 0)
            ambiguous = ambiguous + (diag.ambiguous_leaves or 0)
        end
        log(("BENCH %s runs %d target %d/%d/%d wood %d/%d/%d leaves foreign %d/%d refusals %d shared %d reads %d visits %d mean %.1f us max %d us allocated %.1f KiB")
            :format(name, #fixtures * 5, selected_wood, expected_wood, all_wood, selected_leaves, expected_leaf, all_leaf,
                foreign_wood, foreign_leaves, refusals, ambiguous, reads, visited, micros / (#fixtures * 5), largest, memory))
    end
end

local function detection()
    local base = p(-48, 0, -48)
    local fixtures = {}
    local function test(pos, status, label, logs, leaves)
        local plan = detect(pos, status, label, logs, leaves)
        fixtures[#fixtures + 1] = {pos = pos, label = label}
        return plan
    end
    test(base, "valid", seed(base, 10, 50), 10, 50)
    local touching = p(-33,0,-48)
    local target = seed(touching, 7, 37)
    seed(offset(touching, 5, 0, 0), 7, 37)
    local plan = test(touching, "valid", target, 7)
    assert(plan.ambiguous and #plan.leaves < 37)
    local overlapping = p(-14,0,-48)
    target = seed(overlapping, 6, 43)
    local rival = seed(offset(overlapping, 3, 0, 0), 6, 42)
    for key in pairs(rival.leaves) do target.leaves[key] = nil end
    assert(test(overlapping, "valid", target, 6).ambiguous)
    local mixed = p(5,0,-48)
    target = seed(mixed, 8, 41)
    rival = seed(offset(mixed, 3, 0, 0), 8, 39, "default:pine_tree", "default:pine_needles")
    for key in pairs(rival.leaves) do target.leaves[key] = nil end
    local distinct = 0
    for _ in pairs(target.leaves) do distinct = distinct + 1 end
    test(mixed, "valid", target, 8, distinct)
    local trunks = p(24,0,-48)
    target = seed(trunks, 5, 16)
    place(offset(trunks, 1, -1, 0), dirt)
    for y = 0, 4 do place(offset(trunks, 1, y, 0), wood) end
    test(trunks, "ambiguous_trunk", target)
    local diagonal = p(45,0,-48)
    target = seed(diagonal, 6, 25)
    for i = 1, 3 do
        local pos = offset(diagonal, i, 4 + i, 0)
        place(pos, wood, 12)
        target.logs[hash(pos)] = pos
        target.leaves[hash(pos)] = nil
    end
    test(diagonal, "valid", target, 9)
    place(offset(diagonal, 5,-1,0), dirt)
    for y = 0, 7 do place(offset(diagonal, 5, y, 0), wood) end
    place(offset(diagonal, 4, 7, 0), wood)
    detect(diagonal, "ambiguous_trunk")
    place(offset(diagonal, 4, 7, 0), "air")
    place(offset(diagonal, 5,-1,0), "air")
    for y = 0, 7 do place(offset(diagonal, 5, y, 0), "air") end
    local square = p(-44,0,-26)
    target = seed(square, 5, 20, "forestry_odd:rootwood", "forestry_odd:crown", "default:stone")
    for _, shift in ipairs({{1,0}, {0,1},{1,1}}) do
        place(offset(square, shift[1], -1, shift[2]), "default:stone")
        for y = 0, 3 do
            local pos = offset(square, shift[1], y, shift[2])
            place(pos, "forestry_odd:rootwood")
            target.logs[hash(pos)] = pos
        end
    end
    test(square, "valid", target, 17, 20)
    local building = p(-22,0,-26)
    target = seed(building, 6, 32)
    for z = 1, 4 do
        for y = -1, 6 do
            local pos = offset(building, 1, y, z)
            place(pos, y == -1 and "default:wood" or wood)
            if y >= 0 then core.get_meta(pos):set_string(marker, wood) end
            target.leaves[hash(pos)] = nil
        end
    end
    test(building, "valid", target, 6)
    local marked = offset(building, 1, 0, 1)
    detect(marked, "player_placed")
    local old_leaf = next(target.leaves)
    place(target.leaves[old_leaf], leaf, 1)
    local protected_leaf = trees.detect_tree(building)
    for _, item in ipairs(protected_leaf.leaves) do assert(hash(item.pos) ~= old_leaf, "pre-existing placed foliage") end
    local pillar = p(3,0,-26)
    target = seed(pillar, 5, 0)
    test(pillar, "ambiguous_trunk", target)
    local addon = p(24,0,-26)
    target = seed(addon, 4, 20, "forestry_extra:timber", "forestry_extra:foliage")
    test(addon, "valid", target, 4, 20)
    local unknown = p(46,0,-26)
    place(unknown, "forestry_unknown:a")
    detect(unknown, "unsupported_species")
    local crown = offset(addon, 0, 3, 0)
    invisible[hash(crown)] = true
    detect(addon, "unloaded")
    invisible[hash(crown)] = nil
    local top = offset(addon, 0, 2, 0)
    invisible[hash(top)] = true
    detect(addon, "unloaded")
    invisible[hash(top)] = nil
    local addon_leaf = next(target.leaves)
    blocked[addon_leaf] = true
    local fake = actor("inspection", addon)
    local ok, reason = trees.validate_plan(trees.detect_tree(addon), fake)
    assert(not ok and reason == "protected")
    blocked[addon_leaf] = nil
    benchmark(fixtures)
    log("synthetic ownership, foliage, terrain, addons and safe-refusal fixtures passed")
end

local function installed_trees()
    local base = p(-52,0,-6)
    local path = core.get_modpath("default") .. "/schematics/"
    local families = {
        {"apple_tree", wood, leaf, default.grow_new_apple_tree},
        {"jungle_tree", "default:jungletree", "default:jungleleaves", default.grow_new_jungle_tree},
        {"pine_tree", "default:pine_tree", "default:pine_needles", default.grow_new_pine_tree},
        {"acacia_tree", "default:acacia_tree", "default:acacia_leaves", default.grow_new_acacia_tree},
        {"aspen_tree", "default:aspen_tree", "default:aspen_leaves", default.grow_new_aspen_tree},
    }
    for column, family in ipairs(families) do
        for row = 1, 3 do
            local pos = offset(base, (column-1)*23, 0, (row-1)*15)
            for x = -5, 5 do for z = -5, 5 do for y = -3, -1 do place(offset(pos,x,y,z), dirt) end end end
            if row == 1 then
                local half = ({3,2,2,4,2})[column]
                core.place_schematic(offset(pos,-half,-1,-half), path .. family[1] .. ".mts", "90", nil, false)
            else
                family[4](pos)
            end
            local expected = {logs = {}, leaves = {}}
            local positions = core.find_nodes_in_area(offset(pos,-7,-3,-7), offset(pos,7,31,7), {family[2], family[3]})
            for _, where in ipairs(positions) do
                local items = n(where) == family[2] and expected.logs or expected.leaves
                items[hash(where)] = where
            end
            local found = trees.detect_tree(pos)
            local a,b,c,d = stats(found, expected)
            log(("STANDARD %s shape %d %s %d wood %d foliage vs %d generated foreign %d/%d reads %d")
                :format(family[1], row, found.status, a, b, #positions, c, d, found.diagnostics.node_reads))
            equal(found.status, "valid", family[1])
            equal(c + d, 0, "installed foreign nodes")
            equal(a + b, #positions, "installed tree complete " .. family[1])
        end
    end
    local tall = p(55,0,0)
    for x = -6, 6 do for z = -6, 6 do for y = -7, -1 do place(offset(tall,x,y,z), dirt) end end end
    default.grow_new_emergent_jungle_tree(tall)
    local oversized = trees.detect_tree(tall)
    assert(oversized.status ~= "valid", "emergent Jungle exceeds the supported footprint")
    log("oversized emergent Jungle refused with " .. oversized.status)
    local short = p(53,0,24)
    local short_tree = seed(short,2,10,"default:acacia_tree","default:acacia_leaves")
    local branch = offset(short,1,2,-1)
    place(branch,"default:acacia_tree")
    short_tree.logs[hash(branch)] = branch
    detect(short,"valid",short_tree,3,10)
    log("installed standard schematics, engine sapling functions, and oversized emergent Jungle checked")
end

local function make_saw(tier, mode, amount, id)
    local output = ItemStack("luantorio:chainsaw_t" .. tier)
    return assert(saw.write(output, {id = tostring(id or 501), mode = mode or "whole_tree",
        energy = tier == 3 and amount or 0, fuel = tier == 1 and amount or 0,
        biofuel = tier == 2 and amount or 0, auto_refuel = true}))
end

local function charge_and_craft()
    local recipes = l.recipes
    local recipe = assert(recipes.get_constructing("saw_chain"))
    equal(recipe.input, "default:steel_ingot", "chain Iron")
    equal(recipe.input_count, 2, "chain batch count")
    equal(recipe.energy, 320, "chain FE")
    assert(not recipes.get_forging("saw_chain"))
    local warfare = "luantorio_warfare:"
    local casing, tip = warfare .. "bullet_casing", warfare .. "bullet_tip"
    assert(recipes.get_constructing(casing) and recipes.get_constructing(tip))
    local ammo = core.get_craft_result({method="normal",width=3,items={ItemStack(casing),ItemStack(tip),ItemStack("tnt:gunpowder")}}).item
    equal(ammo:get_name(),warfare .. "turret_ammo","Warfare crafting preserved")
    local function craft(grid, player, wanted)
        local items = {}; for i, name in ipairs(grid) do items[i] = ItemStack(name) end
        local raw = core.get_craft_result({method = "normal", width = 3, items = items}).item
        equal(raw:get_name(), wanted, "shaped craft")
        local inv = player:get_inventory()
        return core.craft_predict(raw, player, items, inv), core.on_craft(raw, player, items, inv)
    end
    local ply = actor("crafting", p(0,0,0))
    local predicted, made = craft({"luantorio:iron_plate", "luantorio:saw_chain", "luantorio:iron_plate", "luantorio:iron_gear",
        "luantorio:bronze_bushing", "luantorio:induction_coil", "", "luantorio:insulating_substrate", ""}, ply, "luantorio:chainsaw_t1")
    equal(saw.read(predicted).mode, "whole_tree", "prediction default")
    equal(saw.read(made).fuel, 0, "T1 starts empty")
    local t1 = make_saw(1, "single", 317)
    predicted, made = craft({t1, "luantorio:steel_shaft", "luantorio:reinforced_plate"}, ply, "luantorio:chainsaw_t2")
    equal(saw.read(predicted).energy, 0, "no coal conversion")
    equal(saw.read(made).mode, "single", "mode retained")
    equal(saw.read(made).fuel, 0, "no coal reserve retained")
    equal(saw.read(made).biofuel,0,"new T2 reservoir starts empty")
    local t2 = make_saw(2,"single",2700)
    assert(not core.get_all_craft_recipes("luantorio:chainsaw_t3"))
    assert(not l.chargeable.inspect(t1) and not l.chargeable.inspect(t2))
    t2:get_meta():set_string("chainsaw_ethanol","invalid")
    assert(not saw.read(t2))
    for tier = 1, 3 do
        local def = core.registered_tools["luantorio:chainsaw_t" .. tier]
        local original = core.registered_tools["default:axe_diamond"].tool_capabilities.groupcaps.choppy
        local caps = def.tool_capabilities.groupcaps
        for rating, time in pairs(original.times) do equal(caps.choppy.times[rating], time / ({1,1.5,2})[tier], "cut times") end
        equal(def.range, 4, "reach")
        assert(not caps.cracky and not caps.crumbly and caps.choppy.uses == 0 and def.groups.disable_repair == 1)
    end
    local normal_axe = ItemStack("default:axe_diamond")
    normal_axe:set_wear(40000)
    local repaired = core.get_craft_result({method="normal",width=2,items={normal_axe,normal_axe}}).item
    assert(repaired:get_name()==normal_axe:get_name() and repaired:get_wear()<normal_axe:get_wear(),"ordinary repair retained")
    assert(core.get_craft_result({method="normal",width=2,items={t1,t1}}).item:is_empty(),"chainsaw repair rejected")
    assert(not l.storage.is_plain_stack(t1),"owned chainsaw remains a metadata-bearing stack")
    do
        local tier, capacity = 3, 16000
        local stack = make_saw(tier, "single", capacity - 500)
        local actual, updated = l.chargeable.insert(stack, 600)
        equal(actual, 400, "station term rate")
        equal(saw.read(updated).energy, capacity - 100, "energy stored")
        equal(saw.read(updated).mode, "single", "charging retains mode")
        equal(l.chargeable.insert(updated, 400), 100, "capacity clamp")
        local station = p(51+tier,0,24)
        place(station, "luantorio:charging_station")
        local meta = core.get_meta(station)
        meta:set_int("energy", 800)
        local inv = meta:get_inventory()
        local lists = inv:get_lists()
        local slot = lists.tool and "tool" or "src"
        inv:set_stack(slot, 1, make_saw(tier, "whole_tree", 0))
        core.registered_nodes[n(station)].on_timer(station, 1)
        equal(saw.read(inv:get_stack(slot,1)).energy, 400, "charging station integration")
        equal(meta:get_int("energy"), 400, "station accounting")
    end
    log("manufacturing, upgrade snapshots, capabilities, charge adapters and actual station timer passed")
end

local function begin_cut(player, pos, live)
    local def = core.registered_nodes[n(pos)]
    local item = player:get_wielded_item():get_definition()
    local base = core.get_dig_params(def.groups, player:get_wielded_item():get_tool_capabilities(), 0).time
    local clock, after = core.get_us_time, core.after
    local pending, start
    local function capture(delay, callback, context, ...)
        if type(context) == "table" and context.player == player and context.duration_us then
            pending, start = callback, context
            if not live then return end
        end
        return after(delay, callback, context, ...)
    end
    core.after = capture
    item.on_use(player:get_wielded_item(), player, {type = "node", under = pos, above = offset(pos, 0, 0, -1)})
    core.after = after
    local time = start and start.duration_us / 1000000 or base
    local function finish(elapsed)
        if not pending then return false end
        local callback = pending
        pending = nil
        core.after = capture
        core.get_us_time = function() return start.time + (elapsed or time + .1)*1000000 end
        local result = callback(start)
        core.after, core.get_us_time = after, clock
        return result
    end
    return finish, time, base
end

local function chop(player,pos)
    local finish = begin_cut(player,pos)
    return finish()
end

local function total(inv, item)
    local result = 0
    for _, stack in ipairs(inv:get_list("main")) do
        if stack:get_name() == item then result = result + stack:get_count() end
    end
    return result
end

local function maximum_tree(pos)
    local label = {logs = {}, leaves = {}}
    place(offset(pos,0,-1,0),dirt)
    for y = 0, 8 do
        local node = offset(pos,0,y,0)
        place(node,wood)
        label.logs[hash(node)] = node
    end
    local length = 9
    for y = 9, 10 do for z = -5, 5 do for x = -5, 5 do
        if math.abs(x)+math.abs(z) <= 7 and length < 128 then
            local node = offset(pos,x,y,z)
            place(node,wood)
            label.logs[hash(node)] = node
            length = length + 1
        end
    end end end
    local count = 0
    for y = 9, 15 do for z = -7, 7 do for x = -7, 7 do
        local node = offset(pos,x,y,z)
        if not label.logs[hash(node)] and count < 1024 then
            place(node,leaf)
            label.leaves[hash(node)] = node
            count = count + 1
        end
    end end end
    return label
end

local function performance()
    local max_step, phases, step_min = 0, 0, math.huge
    local step_count = 0
    core.register_globalstep(function(dtime)
        if phases > 0 then
            max_step, step_min = math.max(max_step, dtime), math.min(step_min,dtime)
            step_count = step_count + 1
        end
    end)
    local function prepare(x,z, logs, leaves, tier, charge, full)
        local pos = p(x,0,z)
        local label = logs == 128 and maximum_tree(pos) or seed(pos,logs,leaves)
        place(offset(pos,0,-2,-2),dirt)
        local before = core.get_us_time()
        local plan = detect(pos,"valid",label,logs,leaves)
        local detect_us = core.get_us_time() - before
        local player, inv = actor("perf" .. x .. "_" .. z,pos)
        player:set_wielded_item(make_saw(tier,"whole_tree",charge,880+x+z))
        if tier == 1 then inv:set_stack("main",2,"default:coal_lump 6") end
        if full then for i=2,32 do inv:set_stack("main",i,"default:cobble 99") end end
        return {pos=pos, player=player, inv=inv, logs=logs, leaves=leaves, tier=tier, full=full,
            last=plan.logs[#plan.logs].pos, detect_us=detect_us, reads=plan.diagnostics.node_reads}
    end

    local function run(sequence, finish)
        phases, max_step, step_count, step_min = 1, 0, 0, math.huge
        local drop_count = {}
        local add_item = core.add_item
        core.add_item = function(pos, stack)
            local item = ItemStack(stack)
            local name = item:get_name()
            if name == wood or name == leaf then drop_count[name] = (drop_count[name] or 0) + item:get_count() end
            return add_item(pos, stack)
        end
        for _, work in ipairs(sequence) do
            local complete, hold, base = begin_cut(work.player, work.pos)
            local extra = ((work.logs - 1) * .20 + work.leaves * .025) / ({1, 1.5, 2})[work.tier]
            assert(math.abs(hold - base - extra) < .001, "size-scaled hold time")
            work.complete, work.hold = complete, hold
        end
        for _, work in ipairs(sequence) do
            local before = core.get_us_time()
            assert(work.complete())
            assert(n(work.last) == "air", "all wood must be cut by the time the first cut returns")
            work.harvest_us = core.get_us_time() - before
        end
        local function poll()
            if step_count == 0 then core.after(.03, poll); return end
            for _, subject in ipairs(sequence) do
                local state = assert(saw.read(subject.player:get_wielded_item()))
                equal(subject.tier == 1 and state.fuel or subject.tier == 2 and state.biofuel or state.energy, subject.tier == 1 and 106 or 0, "performance balance")
                if subject.full then
                    equal(drop_count[wood],subject.logs,"aggregated wood overflow")
                    equal(drop_count[leaf],subject.leaves,"aggregated foliage overflow")
                else
                    equal(total(subject.inv,wood),subject.logs,"performance stock")
                    equal(total(subject.inv,leaf),subject.leaves,"performance foliage")
                end
                log(("PERF %d players %d/%d target, detection %.2f ms (%d reads), hold %.3f s, harvest callback %.2f ms; steps %d min %.1f ms max %.1f ms")
                    :format(#sequence, subject.logs, subject.leaves, subject.detect_us/1000, subject.reads,
                        subject.hold, subject.harvest_us/1000, step_count,step_min*1000,max_step*1000))
            end
            core.add_item = add_item
            phases = 0
            finish()
        end
        core.after(.03,poll)
    end

    run({prepare(-42,10,3,7,3,74,false)},function()
        run({prepare(-18,10,10,50,2,150,false)},function()
            run({prepare(9,10,128,1024,1,0,false)},function()
                run({prepare(-34,37,128,1024,3,4608,true), prepare(-9,37,16,75,2,235,false),
                    prepare(14,37,10,50,3,300,false)},done)
            end)
        end)
    end)
end

local function execution(finish)
    local function setup(x, z, tier, charge, fuel, mode, logname, leafname, soil)
        local pos = p(x,0,z)
        local label = seed(pos, 10, 50, logname, leafname, soil)
        local player, inv = actor("actor" .. x .. "_" .. z, pos)
        player:set_wielded_item(make_saw(tier, mode, charge, 700 + x + z * 2))
        if fuel then inv:set_stack("main", 2, fuel) end
        return pos, player, inv, label
    end
    local cases = {}
    local function add(fn) cases[#cases+1] = fn end
    add(function(next_case)
        local pos, ply, inv = setup(-47,39,1,0,"default:coal_lump 2")
        heard = {}
        local finish, duration, base = begin_cut(ply,pos)
        equal(#heard, 1, "one active sound")
        equal(heard[1].name, "luantorio_chainsaw_work", "chainsaw starts with the motor")
        assert(heard[1].loop, "motor runs while the cut is held")
        assert(math.abs(duration - base - (9*.20+50*.025)) < .001, "tree size determines initial dig time")
        assert(not finish(base), "ordinary digging time must not fell the tree")
        equal(n(pos), wood, "primary log remains while cutting")
        equal(total(inv, wood) + total(inv, leaf), 0, "no early drops")
        equal(saw.read(ply:get_wielded_item()).fuel, 0, "no early debit")
        assert(finish())
        equal(saw.read(ply:get_wielded_item()).fuel, 260, "10 wood/50 leaf fuel")
        equal(total(inv, "default:coal_lump"), 1, "one incremental refuel")
        equal(total(inv, wood), 10, "all wood from the same cut")
        equal(total(inv, leaf), 50, "every leaf from the same cut")
        equal(#heard, 2, "whole tree plays no chopping sounds")
        equal(heard[2].name, "stop", "motor stops at completion")
        place(pos, wood)
        ply:set_wielded_item("default:axe_diamond")
        core.registered_nodes[wood].on_dig(pos, core.get_node(pos), ply)
        equal(heard[3].name, core.registered_nodes[wood].sounds.dug.name, "ordinary axe break sound")
        heard = nil
        assert(not ply:get_wielded_item():get_meta():contains("chainsaw_cut_timing"))
        log(("PACING 10 logs and 50 leaves require a %.2f-second T1 initial cut"):format(duration))
        next_case()
    end)
    add(function(next_case)
        local pos, ply, inv = setup(-31,39,2,149)
        assert(not chop(ply,pos)); equal(n(pos), wood, "one fuel unit short preserves primary")
        equal(saw.read(ply:get_wielded_item()).biofuel, 149, "no rejected fuel debit")
        ply:set_wielded_item(make_saw(2,"whole_tree",150))
        assert(chop(ply,pos))
        equal(saw.read(ply:get_wielded_item()).biofuel, 0, "exact-fuel harvest")
        equal(total(inv, wood), 10, "all electric wood")
        equal(total(inv, leaf), 50, "all electric foliage")
        next_case()
    end)
    add(function(next_case)
        local pos, ply, inv, label = setup(-15,39,1,139,nil)
        assert(not chop(ply,pos)); equal(n(pos), wood, "some fuel but short")
        ply:set_wielded_item(make_saw(1,"whole_tree",0))
        local coal = ItemStack("default:coal_lump")
        coal:get_meta():set_string("label", "customized")
        inv:set_stack("main",2,coal)
        assert(chop(ply,pos))
        equal(n(offset(pos,0,1,0)), wood, "zero fuel fallback")
        assert(inv:get_stack("main",2):equals(coal))
        local ref, p2 = setup(1,39,3,300)
        blocked[hash(ref)] = true
        assert(not chop(p2,ref)); equal(n(ref), wood, "protected primary")
        blocked[hash(ref)] = nil
        blocked[hash(offset(ref,0,3,0))] = true
        assert(not chop(p2,ref)); equal(n(ref), wood, "protected branch blocks operation")
        blocked[hash(offset(ref,0,3,0))] = nil
        blocked[hash(offset(ref,1,9,0))] = true
        assert(not chop(p2,ref)); equal(n(ref), wood, "protected crown blocks operation")
        blocked[hash(offset(ref,1,9,0))] = nil
        equal(saw.read(p2:get_wielded_item()).energy,300,"protected plan spends nothing")
        next_case()
    end)
    add(function(next_case)
        local pos, ply, inv = setup(17,39,2,150,nil,nil,"forestry_odd:rootwood","forestry_odd:crown","default:stone")
        action = function() return true end
        assert(not chop(ply,pos))
        equal(saw.read(ply:get_wielded_item()).biofuel,150,"refused callback refund")
        local other = offset(pos,0,1,0)
        action = function(where, _, player)
            if not vector.equals(pos, where) then return end
            local node = core.get_node(other)
            assert(core.registered_nodes[node.name].on_dig(other,node,player) == false, "recursive dig rejected")
        end
        assert(chop(ply,pos))
        action = nil
        equal(total(inv,"forestry_odd:crown"),50,"guaranteed addon foliage")
        equal(total(inv,"default:acacia_sapling"),50,"ordinary alternative drop preserved")
        equal(saw.read(ply:get_wielded_item()).biofuel,0,"addon fuel")
        next_case()
    end)
    add(function(next_case)
        local pos, ply, inv = setup(33,39,3,300)
        local original = ply:get_wielded_item()
        local _, hold, base = begin_cut(ply,pos,true)
        assert(hold > base, "initial dig uses size-scaled timing")
        ply.index = 2
        inv:set_stack("main",2,"default:stick")
        core.after(.35,function()
            equal(n(offset(pos,0,1,0)),wood,"switch stops job")
            assert(inv:get_stack("main",1):equals(original) and ply:get_wielded_item():get_name() == "default:stick")
            equal(n(pos),wood,"switch before first cut leaves the entire tree intact")
            local ref, p2 = setup(48,39,3,19,nil,"single")
            assert(not chop(p2,ref)); equal(n(ref),wood,"empty primary check")
            p2:set_wielded_item(make_saw(3,"single",20))
            local nearby = p2.pos
            p2.pos = offset(ref,0,0,-6)
            assert(not chop(p2,ref),"primary target beyond four-node reach")
            p2.pos = nearby
            local complete, duration = begin_cut(p2,ref)
            assert(not complete(duration / 2),"early completion")
            assert(chop(p2,ref)); equal(n(offset(ref,0,1,0)),wood,"single mode")
            equal(p2:get_wielded_item():get_wear(),0,"wear remains zero")
            next_case()
        end)
    end)
    add(function(next_case)
        local pos, ply, inv = setup(-42,54,2,150)
        local first = trees.detect_tree(pos).leaves[1].pos
        local finish = begin_cut(ply,pos)
        blocked[hash(first)] = true
        assert(not finish())
        equal(n(first),leaf,"newly protected foliage remains")
        equal(n(pos),wood,"changed protection prevents the first cut")
        equal(saw.read(ply:get_wielded_item()).biofuel,150,"changed protection spends no fuel")
        equal(total(inv,leaf),0,"no rejected foliage drops")
        blocked[hash(first)] = nil
        local second, p2 = setup(-24,54,2,150)
        local absent = trees.detect_tree(second).leaves[1].pos
        local complete = begin_cut(p2,second)
        invisible[hash(absent)] = true
        assert(not complete())
        invisible[hash(absent)] = nil
        equal(n(absent),leaf,"unloaded during the initial cut")
        equal(n(second),wood,"unavailability prevents the first cut")
        equal(saw.read(p2:get_wielded_item()).biofuel,150,"unavailable node was not charged")
        next_case()
    end)
    add(function(next_case)
        local pos, ply, inv = setup(-6,54,2,150,nil,nil,"forestry_odd:rootwood","forestry_odd:crown","default:stone")
        local first = trees.detect_tree(pos).leaves[1].pos
        action = function(where)
            if vector.equals(where,pos) then core.remove_node(first) end
        end
        assert(chop(ply,pos))
        action = nil
        core.after(.25,function()
            equal(saw.read(ply:get_wielded_item()).biofuel,140,"another callback removed the foliage")
            equal(total(inv,"forestry_odd:crown"),0,"absent node generated no duplicate drop")
            local ref, p2, slots = setup(12,54,2,150,nil,"single","forestry_odd:rootwood","forestry_odd:crown","default:stone")
            action = function(_, _, player)
                slots:set_stack("main",3,player:get_wielded_item())
                player:set_wielded_item("default:stick")
                error("fixture: interrupted callback")
            end
            assert(not chop(p2,ref))
            action = nil
            equal(p2:get_wielded_item():get_name(),"default:stick","refund leaves replacement wield alone")
            equal(saw.read(slots:get_stack("main",3)).biofuel,150,"refund returns to the source saw")
            local third, p3 = setup(30,54,3,300)
            local disconnected = begin_cut(p3,third,true)
            players[p3.name] = nil
            core.after(.3,function()
                assert(not disconnected())
                equal(n(third),wood,"disconnected player cannot start harvesting")
                equal(saw.read(p3:get_wielded_item()).energy,300,"logout leaves charge intact")
                next_case()
            end)
        end)
    end)
    add(function(next_case)
        local pos, ply, inv = setup(48,54,3,300)
        local original = ply:get_wielded_item()
        local complete = begin_cut(ply,pos,true)
        ply.digging = false
        core.after(.35,function()
            assert(ply:get_wielded_item():equals(original), "releasing preserves the tool state")
            assert(not complete())
            equal(n(pos),wood,"releasing before completion leaves the first block intact")
            equal(total(inv,wood) + total(inv,leaf),0,"releasing produces no drops")
            next_case()
        end)
    end)
    local cursor = 0
    local function advance()
        cursor = cursor + 1
        if cases[cursor] then cases[cursor](advance) else
            log("actual engine drops, exact fuel/FE, guards, protection and first-cut cancellation passed")
            finish()
        end
    end
    advance()
end

local function generated_world()
    local names = {wood,"default:jungletree","default:pine_tree","default:acacia_tree","default:aspen_tree"}
    local areas = {{0,0},{-963,541},{1094,1024},{1511,-901},{-1271,-1930},{2080,973},
        {2312,3039},{-3011,2412},{593,-3701},{-3170,-1533},{3333,-2031},{3920,1441},
        {-1134,4932},{-4931,-3263},{3447,4110},{5925,-822},{4930,3907},{-5204,3900}}
    local wanted = {savanna = 4, rainforest_swamp = 3}
    for z = -7800, 7800, 317 do
        for x = -7800, 7800, 397 do
            for name, count in pairs(wanted) do
                if count > 0 then
                    local y = name == "savanna" and 10 or 0
                    local info = core.get_biome_data(vector.new(x,y,z))
                    if info and core.get_biome_name(info.biome) == name then
                        areas[#areas+1] = {x,z}
                        wanted[name] = count - 1
                    end
                end
            end
        end
    end
    local outcomes, index = {}, 0
    local function stage()
        index = index + 1
        local area = areas[index]
        if not area then
            local accepted = 0
            for name, result in pairs(outcomes) do
                accepted = accepted + result.valid
                local refusals = {}
                for reason, count in pairs(result.reasons) do refusals[#refusals+1] = reason .. "=" .. count end
                table.sort(refusals)
                log(("MAPGEN %s sampled %d separated root candidates, accepted %d and refused %d (%s)")
                    :format(name,result.sampled,result.valid,result.sampled-result.valid,table.concat(refusals,", ")))
            end
            assert(accepted > 0, "expected actual v7 tree samples")
            done()
            return
        end
        local x,z = area[1], area[2]
        local low,high = vector.new(x-45,-16,z-45),vector.new(x+45,85,z+45)
        core.emerge_area(low,high,function(_,_,remaining)
            if remaining ~= 0 then return end
            core.after(0,function()
                core.load_area(low,high)
                local found = core.find_nodes_in_area(vector.offset(low,10,9,10),vector.offset(high,-10,-14,-10),names)
                local sampled_here = {}
                for _, pos in ipairs(found) do
                    local node = core.get_node(pos)
                    local info = outcomes[node.name] or {sampled=0,valid=0,roots={},reasons={}}
                    outcomes[node.name] = info
                    local below = core.get_node(vector.offset(pos,0,-1,0)).name
                    local distinct = true
                    if info.sampled < 12 then
                        for _, other in ipairs(info.roots) do
                            if math.max(math.abs(pos.x-other.x),math.abs(pos.z-other.z)) < 5 then distinct = false; break end
                        end
                    end
                    if distinct and info.sampled < 12 and (sampled_here[node.name] or 0) < 4
                            and (core.get_item_group(below,"soil") > 0 or core.get_item_group(below,"sand") > 0) then
                        info.sampled = info.sampled + 1
                        sampled_here[node.name] = (sampled_here[node.name] or 0) + 1
                        info.roots[#info.roots+1] = pos
                        local plan = trees.detect_tree(pos)
                        if plan.status == "valid" then
                            info.valid = info.valid + 1
                            assert(#plan.logs >= 3 and trees.validate_plan(plan),"native mapgen harvest plan")
                        else
                            info.reasons[plan.status] = (info.reasons[plan.status] or 0) + 1
                        end
                    end
                end
                stage()
            end)
        end)
    end
    stage()
end

core.after(0, function()
    if suite == "mapgen" then generated_world(); return end
    local low, high = p(-64,-8,-64), p(63,47,63)
    core.emerge_area(low, high, function(_, _, left)
        if left ~= 0 then return end
        for x=-64,63,16 do for y=992,1047,16 do for z=-64,63,16 do
            assert(core.forceload_block(vector.new(x,y,z),true))
        end end end
        core.after(.75, function()
            if suite == "all" then
                charge_and_craft()
                execution(function() detection(); installed_trees(); done() end)
            elseif suite == "execute" then charge_and_craft(); execution(done)
            elseif suite == "detect" then detection(); installed_trees(); done()
            elseif suite == "perf" then performance()
            else done() end
        end)
    end)
end)
