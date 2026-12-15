local l = luantorio
local mb, machine, recipes, storage, energy = l.multiblock, l.industrial_sawmill, l.recipes, l.storage, l.energy
local prefix, controller = "luantorio:", "luantorio:sawmill_controller"
local sawdust, bark, mulch = prefix .. "sawdust", prefix .. "bark", prefix .. "mulch"
local crusher, stick, log_item, plank = prefix .. "electric_crusher", "default:stick", "default:tree", "default:wood"
local suite, saved = core.settings:get("sawmill_test_suite"), core.get_mod_storage()
local species = {
    {"default:tree", "default:wood", "default:leaves"},
    {"default:jungletree", "default:junglewood", "default:jungleleaves"},
    {"default:pine_tree", "default:pine_wood", "default:pine_needles"},
    {"default:acacia_tree", "default:acacia_wood", "default:acacia_leaves"},
    {"default:aspen_tree", "default:aspen_wood", "default:aspen_leaves"},
}
local function p(x, z) return vector.new(x, 1000, z or 0) end
local function log(message) core.log("action", "SAWMILL TEST " .. message) end
local function equal(actual, expected, message)
    assert(actual == expected, ("%s expected %s, got %s"):format(message, tostring(expected), tostring(actual)))
end
local function place(pos, name, facedir)
    core.set_node(pos, {name = name, param2 = facedir or 0})
    return pos
end
local function facing(flow) return core.dir_to_facedir(vector.multiply(flow, -1)) end
local function meta(pos) return core.get_meta(pos) end
local function inv(pos) return meta(pos):get_inventory() end
local function stack(pos, list, expected)
    local actual = inv(pos):get_stack(list, 1)
    assert(actual:equals(ItemStack(expected)), list .. ": expected " .. ItemStack(expected):to_string()
        .. ", got " .. actual:to_string())
end
local function tick(pos, seconds)
    local result = core.registered_nodes[core.get_node(pos).name].on_timer(pos, seconds or 1)
    core.get_node_timer(pos):stop()
    return result
end
local function load_input(pos, input, fe, product, dust, residue)
    local inventory = inv(pos)
    inventory:set_stack("src", 1, input)
    inventory:set_stack("dst_product", 1, product or "")
    inventory:set_stack("dst_sawdust", 1, dust or "")
    inventory:set_stack("dst_bark", 1, residue or "")
    meta(pos):set_int("energy", fe)
    if mb.get_instance(pos) then mb.resource_changed(pos, "on_inventory_changed") end
end
local function build(pos, name, rotation)
    place(pos, name, rotation)
    local ports, parts = {}, mb.validate(pos).members
    for _, part in ipairs(parts) do
        if part.role ~= "controller" and part.role ~= "air" then
            place(part.pos, part.nodes[1], part.direction and facing(part.direction))
        end
        if part.port_id then ports[part.port_id] = part end
    end
    return ports, parts
end
local function make_sawmill(pos, rotation)
    local ports, parts = build(pos, controller, rotation)
    assert(mb.form(pos))
    return ports, parts
end
local function done(message)
    log("PASS " .. (message or ("suite " .. suite)))
    core.request_shutdown("Task 09.3 fixture finished", false, 0)
end

local function dump_definition()
    local def = mb.get_definition("industrial_sawmill")
    local out = {
        id = def.id, version = def.version, controller = def.controller, layers = def.layers,
        symbols = {}, variants = {}, orientations = {}, registered_visuals = {},
    }
    local function list(v) return {v.x, v.y, v.z} end
    for key, symbol in pairs(def.symbols) do
        out.symbols[key] = table.copy(symbol)
        out.symbols[key].node = nil
    end
    for _, variant in ipairs(def.formed_variants) do
        local entry = table.copy(variant)
        entry.offset = list(entry.offset)
        out.variants[#out.variants + 1] = entry
        for _, name in ipairs({variant.formed_node, variant.active_node}) do
            local node = assert(core.registered_nodes[name])
            out.registered_visuals[name] = {
                mesh = node.mesh, texture = node.tiles[1], collision = node.collision_box.fixed,
                selection = node.selection_box.fixed, drop = node.drop, light_source = node.light_source,
            }
        end
    end
    for rotation = 0, 3 do
        local cells = {}
        for _, cell in ipairs(def.cells) do
            local entry = {offset = list(mb.rotate_offset(cell.relative, rotation))}
            if cell.symbol.face then entry.direction = list(mb.rotate_face(cell.symbol.face, rotation)) end
            cells[#cells + 1] = entry
        end
        out.orientations[rotation + 1] = cells
    end
    assert(core.safe_file_write(core.get_worldpath() .. "/definition.json", core.write_json(out)))
end

local function craft(items, width, method)
    return core.get_craft_result({method = method or "normal", width = width, items = items}).item
end

local function registry()
    equal(#recipes.sawing, 5, "two base definitions plus three addon rules")
    local first = recipes.sawing[1]
    equal(first.outputs.product.count, 6, "dynamic source")
    first.outputs.product.count = 1
    equal(recipes.get_sawing("log_sawing").outputs.product.count, 6, "catalog snapshot")
    equal(recipes.sawing[2].id, "plank_sawing", "deterministic source ordering")
    assert(not pcall(function() recipes.sawing = {} end))
    local cedar = recipes.get_sawing_by_input("saw_woods:cedar")
    equal(cedar.outputs.product, "saw_woods:cedarwood 6", "automatic addon wood")
    cedar.outputs.product = "default:wood"
    equal(recipes.get_sawing_by_input("saw_woods:cedar").outputs.product, "saw_woods:cedarwood 6", "lookup snapshot")
    equal(recipes.get_sawing_by_input("saw_woods:no_craft").outputs.product, "default:junglewood 2", "exact override")
    equal(recipes.get_sawing_by_input("saw_woods:priority").id, "higher_group", "explicit priority")
    for _, name in ipairs({"nonwood", "atypical", "bowl_log", "unknown_result", "limited_log", "tie", "no_groups",
            "orphan_log"}) do
        assert(not recipes.get_sawing_by_input("saw_woods:" .. name), "unexpected sawing route for " .. name)
    end
    assert(not recipes.get_crushing("saw_woods:tie") and not recipes.get_crushing("saw_woods:no_groups"))
    equal(recipes.get_crushing("saw_woods:priority").output, sawdust .. " 3", "priority for crushing")
    equal(recipes.get_crushing("saw_woods:leafy_planks").output, mulch .. " 3", "exact Crusher override")
    recipes.crushing["default:tree"] = {output = "default:wood"}
    equal(recipes.get_crushing("default:tree").output, sawdust .. " 90", "Crusher catalog snapshot")
    local def = {output = sawdust, energy = 60}
    for _, selector in ipairs({"group:", "group:wood,tree", "default:tree 2", "bad"}) do
        assert(not pcall(recipes.register_crushing, selector, def))
    end
    local ok, err = pcall(recipes.register_crushing, "default:apple", def)
    assert(not ok and err:find("must register during mod loading", 1, true))
    assert(not recipes.get_crushing("default:apple"))
    assert(not recipes.get_crushing("default:sapling"))
    assert(not recipes.get_crushing("default:pick_steel"))
    assert(not recipes.get_crushing("default:chest_locked"))
    assert(not recipes.get_crushing("doors:door_wood_a"))
    assert(not recipes.get_crushing("doors:trapdoor_open"))
    for _, name in ipairs({sawdust, bark, mulch}) do
        equal(ItemStack(name):get_stack_max(), 99, "approved material slot size")
        assert(craft({name}, 1, "fuel"):is_empty())
        equal(core.get_craft_result({method = "fuel", width = 1, items = {name}}).time, 0, "no fuel recipe")
    end
    log("Exact, positive-group, priority, immutable snapshots, dynamic preview and addon resolution passed")
end

local function material_audit()
    local wood = {}
    local function value(item)
        if item == "group:wood" then return 14 end
        if item == "group:stick" then return 2 end
        if item == "group:tree" then return 90 end
        return wood[item] or 0
    end
    for _, variant in ipairs(species) do
        local trunk, planks, leaves = unpack(variant)
        wood[trunk], wood[planks] = 90, 14
        equal(craft({trunk}, 1):to_string(), planks .. " 4", "ordinary log crafting")
        equal(craft({planks}, 1):to_string(), stick .. " 4", "ordinary plank crafting")
        equal(recipes.get_crushing(trunk).output, sawdust .. " 90", "log crushing")
        equal(recipes.get_crushing(planks).output, sawdust .. " 14", "plank crushing")
        equal(recipes.get_crushing(leaves).output, mulch, "foliage")
    end
    wood[stick] = 2
    for _, char in ipairs({"log_sawing", "plank_sawing"}) do
        assert(recipes.get_sawing(char))
    end
    equal(recipes.get_crushing(stick).output, sawdust .. " 2", "stick crushing")
    assert(90 > 6 * 14 + 1 and 14 > 6 * 2 + 1 and 90 > 6 * 14 + 1 + 2)
    assert(4 * 14 < 90 and 4 * 2 < 14)
    local audited = 0
    local bounds = {}
    for name, recipe in pairs(recipes.crushing) do
        if core.registered_items[name] and not wood[name] and not name:match("^saw_woods:")
                and ItemStack(recipe.output):get_name() == sawdust then
            local bound, description = math.huge, nil
            for _, r in ipairs(core.get_all_craft_recipes(name) or {}) do
                if r.method == "normal" then
                    local ingredients, total = {}, 0
                    for _, item in pairs(r.items) do
                        total = total + value(item)
                        ingredients[#ingredients + 1] = item
                    end
                    for _, replacement in ipairs(r.replacements or {}) do
                        total = total - value(ItemStack(replacement[2]):get_name())
                            * ItemStack(replacement[2]):get_count()
                    end
                    local output = ItemStack(r.output)
                    local candidate = math.floor(total / output:get_count())
                    if candidate < bound then
                        table.sort(ingredients)
                        bound, description = candidate, table.concat(ingredients, ",")
                    end
                end
            end
            local amount = ItemStack(recipe.output):get_count()
            assert(bound < math.huge and amount <= bound, ("Unsafe %s yield %d > %d"):format(name, amount, bound))
            wood[name] = amount
            bounds[name] = {limit = bound, yield = amount, ingredients = description}
            audited = audited + 1
        end
    end
    for _, variant in ipairs(species) do
        local planks = variant[2]
        local suffix = planks:match(":(.+)$")
        local slab, stair = "stairs:slab_" .. suffix, "stairs:stair_" .. suffix
        equal(craft({slab, slab}, 1):to_string(), planks, "two slabs return one plank")
        equal(craft({stair, stair, stair, stair}, 2):to_string(), planks .. " 3", "four stairs return three planks")
        assert(wood[slab] * 6 <= 3 * 14 and wood[stair] * 8 <= 6 * 14)
    end
    for _, name in ipairs({sawdust, bark, mulch}) do assert(not core.get_all_craft_recipes(name)) end
    assert(core.safe_file_write(core.get_worldpath() .. "/audit.json", core.write_json(bounds)))
    log(("Material audit checked %d individually crafted products and tools against ordinary crafting"):format(audited))
end

local function production(pos, input, product, residual, cost)
    load_input(pos, input, cost, nil, nil, residual and bark .. " 99" or "")
    local before = core.get_us_time()
    for work = 60, cost, 60 do
        tick(pos, 12)
        equal(meta(pos):get_int("energy"), cost - work, "work callback FE cap")
        equal(meta(pos):get_int("work_progress"), work % cost, "work for recipe")
        if work < cost then stack(pos, "src", input) end
    end
    local elapsed = core.get_us_time() - before
    stack(pos, "src", "")
    stack(pos, "dst_product", product)
    stack(pos, "dst_sawdust", sawdust)
    stack(pos, "dst_bark", residual and bark .. " 99" or bark)
    return elapsed, cost / 60
end

local function verify_production()
    local pos = p(5)
    make_sawmill(pos, 0)
    local times, callbacks = 0, 0
    local craft_result, item_group = core.get_craft_result, core.get_item_group
    core.get_craft_result = function() error("Production must not query the craft registry") end
    core.get_item_group = function(name, group)
        assert(group ~= "tree" and group ~= "wood", "Production must not rescan wood groups")
        return item_group(name, group)
    end
    local ok, err = pcall(function()
        for _, variant in ipairs(species) do
            local elapsed, count = production(pos, variant[1], variant[2] .. " 6", false, 180)
            times, callbacks = times + elapsed, callbacks + count
            elapsed, count = production(pos, variant[2], stick .. " 6", true, 120)
            times, callbacks = times + elapsed, callbacks + count
        end
        production(pos, "saw_woods:cedar", "saw_woods:cedarwood 6", false, 180)
    end)
    core.get_craft_result, core.get_item_group = craft_result, item_group
    assert(ok, tostring(err))
    log(("%d server callbacks over 10 standard routes, mean %.1f us including engine validation"):format(
        callbacks, times / callbacks))

    for _, blocked in ipairs({
        {plank .. " 99", "", "", "product_full"},
        {plank .. " 94", "", "", "product_full"},
        {"", sawdust .. " 99", "", "sawdust_full"},
        {"", "", bark .. " 99", "bark_full"},
        {"default:pine_wood", "", "", "incompatible_output"},
        {stick, "", "", "incompatible_output"},
    }) do
        load_input(pos, log_item, 190, blocked[1], blocked[2], blocked[3])
        equal(machine.view(pos).status, blocked[4], "specific blockage")
        tick(pos)
        equal(meta(pos):get_int("energy"), 190, "blockage spends no FE")
        stack(pos, "src", log_item)
    end
    load_input(pos, log_item, 37)
    tick(pos)
    equal(meta(pos):get_int("work_progress"), 37, "partial supply")
    inv(pos):set_stack("src", 1, "default:pine_tree")
    equal(machine.view(pos).status, "incompatible_work", "different logs cannot share progress")
    meta(pos):set_int("energy", 61)
    tick(pos)
    equal(meta(pos):get_int("work_progress"), 60, "input changed, starts new work")
    equal(meta(pos):get_int("energy"), 1, "no refund on change")
    machine.enable(pos, false)
    tick(pos)
    equal(meta(pos):get_int("work_progress"), 60, "preserve compatible work when disabled")
    machine.enable(pos, true)
    machine.cancel(pos)
    equal(meta(pos):get_int("work_progress"), 0, "cancel")
    equal(meta(pos):get_int("energy"), 1, "no refund on cancel")
    load_input(pos, "saw_woods:priority 5", 60, nil, nil, bark .. " 99")
    tick(pos)
    stack(pos, "dst_product", stick .. " 6")
    stack(pos, "dst_sawdust", "")
    stack(pos, "dst_bark", bark .. " 99")
    equal(meta(pos):get_int("work_progress"), 9, "reuse the remaining 9 FE for the next eligible batch")
    log("All required output blockages, unused Bark, partial power, input changes and cancellation passed")
end

local function crushing()
    local pos = place(p(9), crusher)
    local inventory, m = inv(pos), meta(pos)
    local fake = {is_player = function() return true end, get_player_name = function() return "operator" end}
    local function node() return core.registered_nodes[core.get_node(pos).name] end
    local function put(input)
        local stack_in = ItemStack(input)
        equal(node().allow_metadata_inventory_put(pos, "src", 1, stack_in, fake), stack_in:get_count(), "manual insert")
        inventory:set_stack("src", 1, stack_in)
        node().on_metadata_inventory_put(pos, "src", 1, stack_in, fake)
    end
    local function recycle(input, expected, cost)
        inventory:set_stack("dst", 1, "")
        m:set_int("energy", cost)
        put(input)
        for _ = 1, (cost / 60) do tick(pos) end
        assert(inventory:is_empty("src") and m:get_int("energy") == 0)
        stack(pos, "dst", expected)
    end
    for _, variant in ipairs(species) do
        recycle(variant[1], sawdust .. " 90", 720)
        recycle(variant[2], sawdust .. " 14", 180)
        recycle(variant[3], mulch, 60)
    end
    recycle(stick, sawdust .. " 2", 60)
    recycle(sawdust, mulch, 60)
    recycle(bark, mulch .. " 2", 60)
    for name, recipe in pairs(recipes.crushing) do
        if core.registered_items[name] and not name:match("^saw_woods:") and name ~= stick
                and core.get_item_group(name, "wood") <= 0 and core.get_item_group(name, "tree") <= 0
                and ItemStack(recipe.output):get_name() == sawdust then
            recycle(name, recipe.output, recipe.energy)
        end
    end
    local worn, other = ItemStack("default:pick_wood"), ItemStack("default:axe_wood")
    worn:set_wear(22000)
    other:set_wear(11999)
    local custom = ItemStack(worn)
    custom:get_meta():set_string("origin", "engraving")
    local stored_chest = ItemStack("default:chest")
    stored_chest:get_meta():set_string("inventory", "payload")
    for _, illegal in ipairs({custom, stored_chest, ItemStack("default:pick_steel")}) do
        equal(node().allow_metadata_inventory_put(pos, "src", 1, illegal, fake), 0, "reject unsupported stack")
    end
    assert(l.machines.insert(pos, core.get_node(pos), nil, worn):equals(worn), "automation must reject wear")
    local box = place(p(11), prefix .. "strongbox")
    inv(box):set_stack("main", 1, worn)
    assert(not storage.extract_any(box, 1, pos))
    local cache = place(p(12), prefix .. "cache")
    assert(storage.insert_cache_stack(cache, ItemStack(worn)):equals(worn))
    inventory:set_stack("dst", 1, sawdust .. " 60")
    m:set_int("energy", 360)
    put(worn)
    tick(pos)
    stack(pos, "src", worn)
    equal(m:get_int("energy"), 360, "complete worn-tool yield cannot fit")
    inventory:set_stack("dst", 1, "")
    tick(pos)
    stack(pos, "src", worn)
    equal(m:get_int("work_progress"), 60, "wear did not change")
    assert(not node().can_dig(pos, fake), "occupied tool input must prevent dismantling")
    inventory:set_stack("src", 1, "")
    node().on_metadata_inventory_take(pos, "src", 1, worn, fake)
    equal(m:get_int("work_progress"), 0, "removal resets invested work")
    put(other)
    tick(pos)
    local other_wear = ItemStack(other)
    other_wear:set_wear(12000)
    inventory:set_stack("src", 1, other_wear)
    tick(pos)
    equal(m:get_int("work_progress"), 60, "wear change invalidates partial work")
    recycle(worn, sawdust .. " 40", 360)
    recycle("default:pick_wood", sawdust .. " 40", 360)
    recycle("default:stone_with_iron", prefix .. "crushed_iron_ore", 180)
    recycle("default:diamond", prefix .. "diamond_dust", 240)
    recycle("default:cobble", "default:gravel", 120)
    log("Wood, foliage, all audited products, worn-tool preservation, manual filtering and ore recipes passed")
end

local function lifecycle()
    for rotation = 0, 3 do
        local pos = p(rotation * 8, 8)
        local ports, parts = build(pos, controller, rotation)
        equal(#parts, 18, "physical member count")
        local casing = 0
        for _, part in ipairs(parts) do
            if part.role == "casing" then casing = casing + 1 end
        end
        equal(casing, 12, "casing count")
        local input = ports.input
        place(input.pos, input.nodes[1], (facing(input.direction) + 1) % 4)
        assert(not mb.form(pos))
        place(input.pos, input.nodes[1], facing(input.direction))
        local protected = core.is_protected
        core.is_protected = function(where) return vector.equals(where, input.pos) end
        assert(not mb.form(pos, {get_player_name = function() return "builder" end}))
        core.is_protected = protected
        assert(mb.form(pos))
        for _, part in ipairs(parts) do
            local block = core.get_node(part.pos)
            local def = core.registered_nodes[block.name]
            equal(def.drawtype, "mesh", "formed mesh")
            equal(def.drop, part.nodes[1], "original construction drop")
            assert(#core.get_node_boxes("selection_box", part.pos, block) > 0)
            if part.port_id then
                local port = assert(mb.get_port(part.pos))
                assert(vector.equals(port.direction, part.direction))
            end
        end
        local power = assert(mb.get_energy_port(ports.power.pos))
        equal(power.tier, 1, "LV port")
        equal(power.energy.max_input, 120, "LV intake")
        equal(power.energy.capacity, 4000, "buffer cap")
        local source = vector.add(input.pos, input.direction)
        equal(storage.insert(input.pos, "saw_woods:atypical", 1, source), 1, "unresolved automatic input is rejected")
        equal(storage.insert(input.pos, log_item, 1, vector.offset(input.pos, 0, 1, 0)), 1, "reject wrong face")
        equal(storage.insert(input.pos, log_item, 2, source), 0, "valid input face")
        meta(pos):set_int("energy", 168)
        tick(pos)
        equal(meta(pos):get_int("work_progress"), 60, "working limit")
        core.remove_node(ports.bark.pos)
        mb.notify_node_changed(ports.bark.pos)
        equal(mb.get_state(pos), "invalid", "damage invalidation")
        assert(not mb.get_port(input.pos))
        assert(not tick(pos))
        equal(meta(pos):get_int("work_progress"), 60, "damaged work preserved")
        equal(meta(pos):get_int("energy"), 108, "damaged FE preserved")
        place(ports.bark.pos, ports.bark.nodes[1], facing(ports.bark.direction))
        assert(mb.form(pos))
        assert(mb.unform(pos))
        for _, part in ipairs(parts) do equal(core.get_node(part.pos).name, part.nodes[1], "restoration") end
        equal(meta(pos):get_int("work_progress"), 60, "unformed work preserved")
        assert(mb.form(pos))
        equal(meta(pos):get_int("work_progress"), 60, "reformed work preserved")
    end
    log("All four orientations, protection, failure, original drops, manual repair and unforming passed")
end

local function rollback()
    for index, fail_at in ipairs({"src", "dst_product", "dst_sawdust", "dst_bark", "work_progress", "partial"}) do
        local pos = p(7 * index, 20)
        make_sawmill(pos, 0)
        load_input(pos, log_item, 180)
        tick(pos)
        tick(pos)
        local get_meta, failed = core.get_meta, false
        local actual_meta, actual_inv = meta(pos), inv(pos)
        local proxy_inv = setmetatable({
            set_stack = function(_, list, slot, value)
                if not failed and (list == fail_at or (list == "dst_product" and fail_at == "partial")) then
                    failed = true
                    if fail_at == "partial" then
                        actual_inv:set_stack(list, slot, value:peek_item(1))
                        return
                    end
                    error("injected " .. fail_at)
                end
                return actual_inv:set_stack(list, slot, value)
            end,
        }, {__index = function(_, key) return function(_, ...) return actual_inv[key](actual_inv, ...) end end})
        local proxy_meta = setmetatable({
            get_inventory = function() return proxy_inv end,
            set_int = function(_, key, value)
                if not failed and key == fail_at then
                    failed = true
                    error("injected " .. fail_at)
                end
                return actual_meta:set_int(key, value)
            end,
        }, {__index = function(_, key) return function(_, ...) return actual_meta[key](actual_meta, ...) end end})
        core.get_meta = function(where) return vector.equals(where, pos) and proxy_meta or get_meta(where) end
        local ok, err = pcall(tick, pos)
        core.get_meta = get_meta
        assert(ok, tostring(err))
        assert(failed, "No injection triggered")
        equal(mb.get_state(pos), "invalid", "failure shuts machine down")
        stack(pos, "src", log_item)
        for _, list in ipairs({"dst_product", "dst_sawdust", "dst_bark"}) do stack(pos, list, "") end
        equal(meta(pos):get_int("work_progress"), 120, "rollback work")
        equal(meta(pos):get_int("energy"), 60, "rollback buffer")
    end
    local pos = p(49, 20)
    make_sawmill(pos, 0)
    load_input(pos, log_item, 180)
    tick(pos)
    meta(pos):set_string("mb_uid", "controller_999999")
    assert(not tick(pos))
    stack(pos, "src", log_item)
    equal(meta(pos):get_int("energy"), 120, "invalid controller cannot commit")
    log("Six multi-output write faults rolled back and stale controller identity was rejected")
end

local function simulate_unload(pos, seconds)
    local compare, clock = core.compare_block_status, core.get_gametime
    core.compare_block_status = function(where, status)
        if vector.equals(where, pos) and status == "active" then return false end
        return compare(where, status)
    end
    local state = mb.refresh(pos)
    core.compare_block_status = compare
    equal(state, "suspended", "temporary unavailable block")
    local now = clock() + seconds
    core.get_gametime = function() return now end
    local started = core.get_us_time()
    local ok, resumed = pcall(mb.refresh, pos)
    core.get_gametime = clock
    assert(ok, tostring(resumed))
    equal(resumed, "formed", "resume validates structure")
    return core.get_us_time() - started
end

local function catch_up()
    local elapsed = 0
    local cases = {
        {input = log_item, count = 70, fe = 4000, batches = 16, remaining = 1120},
        {input = plank, count = 70, fe = 4000, batches = 16, remaining = 2080, before_bark = 99},
        {input = log_item, count = 70, fe = 4000, batches = 3, remaining = 3460, before_bark = 96},
        {input = log_item, count = 70, fe = 4000, batches = 0, remaining = 4000, product = plank .. " 94", work = 60},
        {input = log_item, count = 70, fe = 4000, batches = 0, remaining = 3940, seconds = 1, final_work = 60},
        {input = log_item, count = 70, fe = 241, batches = 1, remaining = 0, final_work = 61},
        {input = log_item, count = 2, fe = 4000, batches = 2, remaining = 3640},
        {input = log_item, count = 70, fe = 4000, batches = 0, remaining = 4000, disabled = true},
    }
    for i, case in ipairs(cases) do
        local pos = p(7 * i, 28)
        make_sawmill(pos, 0)
        load_input(pos, case.input .. " " .. case.count, case.fe, case.product, nil,
            case.before_bark and bark .. " " .. case.before_bark)
        if case.work then
            meta(pos):set_int("work_progress", case.work)
            meta(pos):set_string("sawmill_signature", recipes.get_sawing_by_input(case.input).signature)
        end
        if case.disabled then machine.enable(pos, false) end
        elapsed = elapsed + simulate_unload(pos, case.seconds or 100000)
        equal(core.get_node(pos).name, controller .. "_formed", "no historical active effect")
        local output = case.input == plank and stick or plank
        local bark_count = (case.before_bark or 0) + (case.input == plank and 0 or case.batches)
        stack(pos, "src", case.count > case.batches and case.input .. " " .. (case.count - case.batches) or "")
        stack(pos, "dst_product", case.product or (case.batches > 0 and output .. " " .. (6 * case.batches) or ""))
        stack(pos, "dst_sawdust", case.batches > 0 and sawdust .. " " .. case.batches or "")
        stack(pos, "dst_bark", bark_count > 0 and bark .. " " .. bark_count or "")
        equal(meta(pos):get_int("energy"), case.remaining, "catch-up case " .. i .. " energy")
        equal(meta(pos):get_int("work_progress"), case.final_work or case.work or 0, "catch-up work")
        mb.refresh(pos)
        equal(meta(pos):get_int("energy"), case.remaining, "no repeated elapsed-time credit")
    end
    log(("Eight catch-up cases passed including the four reference balances, mean resume %.1f us"):format(
        elapsed / #cases))
end

local function progression()
    local reachable = {
        ["default:cobble"] = true, ["default:steel_ingot"] = true, ["default:copper_ingot"] = true,
        ["default:tin_ingot"] = true, [prefix .. "lead_ingot"] = true, [prefix .. "silver_ingot"] = true,
    }
    for _, pair in ipairs({{"default:iron_lump", "default:steel_ingot"},
            {"default:copper_lump", "default:copper_ingot"}, {"default:tin_lump", "default:tin_ingot"},
            {prefix .. "lead_lump", prefix .. "lead_ingot"}, {prefix .. "silver_lump", prefix .. "silver_ingot"}}) do
        equal(craft({pair[1]}, 1, "cooking"):get_name(), pair[2], "primitive ingot")
    end
    local function build_item(name)
        for _, r in ipairs(core.get_all_craft_recipes(name) or {}) do
            if r.method == "normal" and r.width > 0 then
                local allowed, grid = true, {}
                for i = 1, r.width * 3 do
                    local item = r.items[i] or ""
                    if item == "group:stone" then item = "default:cobble" end
                    grid[i] = item
                    allowed = allowed and (item == "" or reachable[item])
                end
                if allowed and craft(grid, r.width):get_name() == name then
                    reachable[name] = true
                    return
                end
            end
        end
        error("Unreachable early craft: " .. name)
    end
    build_item("default:furnace")
    build_item(prefix .. "forge")
    local forge = place(p(52), prefix .. "forge")
    inv(forge):set_stack("fuel", 1, "default:coal_lump 2")
    for _, id in ipairs({"iron_plate", "iron_rod", "iron_screw", "iron_gear", "tin_plate", "copper_wire",
            "lead_plate", "silver_wire"}) do
        local recipe = assert(recipes.get_forging(id))
        assert(reachable[recipe.input])
        meta(forge):set_string("recipe_id", id)
        inv(forge):set_stack("src", 1, recipe.input .. " " .. recipe.input_count)
        meta(forge):set_string("updated_at", tostring(core.get_gametime() - recipe.time))
        tick(forge)
        stack(forge, "dst", recipe.output)
        inv(forge):set_stack("dst", 1, "")
        reachable[ItemStack(recipe.output):get_name()] = true
    end
    for _, id in ipairs({"wrench", "solid_generator", "constructor", "cable_lv", "industrial_casing",
            "item_input_port", "item_output_port", "energy_port_lv"}) do build_item(prefix .. id) end
    local c, t = "default:copper_ingot", "default:tin_ingot"
    equal(craft({c, c, c, c, t, c, c, c, c}, 3):to_string(), "default:bronze_ingot 9", "vanilla Bronze")
    reachable["default:bronze_ingot"] = true
    local maker = place(p(56), prefix .. "constructor")
    for _, id in ipairs({"bronze_bushing", "circular_saw_blade", "induction_coil"}) do
        local recipe = assert(recipes.get_constructing(id))
        assert(reachable[recipe.input])
        meta(maker):set_int("energy", recipe.energy)
        meta(maker):set_string("recipe_id", recipe.id)
        inv(maker):set_stack("src", 1, recipe.input .. " " .. recipe.input_count)
        for _ = 1, math.ceil(recipe.energy / 50) do tick(maker) end
        stack(maker, "dst", recipe.output)
        equal(meta(maker):get_int("energy"), 0, "Constructor recipe FE")
        reachable[ItemStack(recipe.output):get_name()] = true
        inv(maker):set_stack("dst", 1, "")
    end
    local blade = assert(recipes.get_constructing("circular_saw_blade"))
    equal(blade.energy, 320, "blade FE")
    equal(blade.input, "default:steel_ingot", "blade use of ordinary Iron")
    equal(blade.input_count, 2, "blade input count")
    assert(not recipes.get_forging("circular_saw_blade"))
    assert(not core.get_all_craft_recipes(prefix .. "circular_saw_blade"))
    build_item(controller)
    local expected = {prefix .. "iron_plate", prefix .. "circular_saw_blade", prefix .. "iron_plate",
        prefix .. "iron_gear", prefix .. "industrial_casing", prefix .. "induction_coil",
        prefix .. "bronze_bushing", prefix .. "cable_lv", prefix .. "bronze_bushing"}
    equal(table.concat(core.get_all_craft_recipes(controller)[1].items, ","), table.concat(expected, ","), "approved grid")
    make_sawmill(p(58, 8), 0)
    log("Fresh LV progression reached production with ordinary Iron and vanilla Bronze")
end

local function path(positions, target, tier)
    for i, pos in ipairs(positions) do
        place(pos, prefix .. (tier == 1 and "conveyor" or "conveyor_t2"),
            facing(vector.subtract(positions[i + 1] or target, pos)))
    end
    l.conveyor.rebuild_line_at(positions[1])
end
local function cache(pos, name, count)
    place(pos, prefix .. "cache")
    if name then equal(storage.insert(pos, name, count), 0, "source cache seed") end
    return pos
end
local function cache_count(pos, expected)
    local _, item, count = storage.get_cache_network(pos)
    return item == expected and count or 0
end
local function cable(pos, tier)
    place(pos, prefix .. (tier == 2 and "cable_mv" or "cable_lv"))
    energy.on_node_placed(pos)
end
local supplies = {}
for tier = 1, 2 do
    local name = "sawmill_test:supply_" .. tier
    supplies[tier] = name
    core.register_node(name, {tiles = {"default_steel_block.png"}})
    energy.register_node(name, {role = "generator", tier = tier, capacity = 64000, max_input = 0, max_output = 640})
end
local function supply(pos, tier)
    place(pos, supplies[tier])
    meta(pos):set_int("energy", 32000)
    energy.on_node_placed(pos)
end
local function generator(pos)
    place(pos, prefix .. "solid_generator")
    energy.on_node_placed(pos)
    assert(l.insert_generator_fuel(pos, ItemStack("default:coal_lump 3")):is_empty())
end

local function live()
    local z1, z2, z3, z4, z5 = 0, 12, 24, 34, 45
    local started = core.get_us_time()
    local lines = {}
    for _, entry in ipairs({{z1, 1, "default:pine_tree", "default:pine_wood", 18},
            {z2, 2, "default:acacia_tree", "default:acacia_wood", 18},
            {z3, 2, plank, stick, 18}}) do
        local z, tier, input, product, count = unpack(entry)
        local pos = p(4, z)
        make_sawmill(pos, 0)
        cache(p(1, z), input, 3)
        cache(p(7, z))
        path({p(2, z)}, p(3, z), tier)
        path({p(6, z)}, p(7, z), tier)
        place(p(7, z + 1), prefix .. "strongbox")
        path({p(6, z + 1)}, p(7, z + 1), tier)
        if input == plank then
            inv(pos):set_stack("dst_bark", 1, bark .. " 99")
        else
            place(p(7, z + 2), prefix .. "strongbox")
            path({p(6, z + 2)}, p(7, z + 2), tier)
        end
        cable(p(4, z + 3), 1)
        generator(p(4, z + 4))
        lines[#lines + 1] = {z = z, tier = tier, product = product, count = count}
    end

    local integrated = p(4, z4)
    make_sawmill(integrated, 0)
    cache(p(1, z4), log_item, 3)
    cache(p(7, z4))
    path({p(2, z4)}, p(3, z4), 2)
    path({p(6, z4)}, p(7, z4), 2)
    place(p(8, z4 + 1), prefix .. "merger", facing(vector.new(1, 0, 0)))
    path({p(6, z4 + 1), p(7, z4 + 1)}, p(8, z4 + 1), 2)
    path({p(6, z4 + 2), p(7, z4 + 2), p(8, z4 + 2)}, p(8, z4 + 1), 2)
    place(p(10, z4 + 1), crusher)
    path({p(9, z4 + 1)}, p(10, z4 + 1), 2)
    cache(p(12, z4 + 1))
    path({p(11, z4 + 1)}, p(12, z4 + 1), 2)
    for x = 4, 10 do cable(p(x, z4 + 3), 1) end
    cable(p(10, z4 + 2), 1)
    generator(p(4, z4 + 4))
    generator(p(10, z4 + 4))

    local wood_crusher = place(p(4, z5), crusher)
    cache(p(2, z5), log_item, 1)
    cache(p(6, z5))
    path({p(3, z5)}, wood_crusher, 2)
    path({p(5, z5)}, p(6, z5), 2)
    local organic_crusher = place(p(4, z5 + 6), crusher)
    local wood_box = place(p(2, z5 + 6), prefix .. "strongbox")
    for i, item in ipairs({sawdust .. " 3", bark .. " 2", "default:pine_needles 4"}) do
        inv(wood_box):set_stack("main", i, item)
    end
    cache(p(6, z5 + 6))
    path({p(3, z5 + 6)}, organic_crusher, 1)
    path({p(5, z5 + 6)}, p(6, z5 + 6), 1)
    for _, z in ipairs({z5, z5 + 6}) do
        cable(p(4, z + 1), 1)
        generator(p(4, z + 2))
    end

    local ore_z = 56
    local ore_sieve = p(18, ore_z)
    build(ore_sieve, prefix .. "sieve_controller", 0)
    assert(mb.form(ore_sieve))
    place(p(14, ore_z), crusher)
    cache(p(12, ore_z), "default:iron_lump", 2)
    path({p(13, ore_z)}, p(14, ore_z), 2)
    path({p(15, ore_z), p(16, ore_z)}, p(17, ore_z), 2)
    cache(p(21, ore_z))
    path({p(20, ore_z)}, p(21, ore_z), 2)
    for x = 14, 18 do cable(p(x, ore_z + 3), 1) end
    for _, pos in ipairs({p(14, ore_z + 1), p(14, ore_z + 2), p(18, ore_z + 2)}) do cable(pos, 1) end
    generator(p(18, ore_z + 4))

    local plant, transformer, powered = p(34, 32), p(38, 36), p(42, 32)
    build(plant, prefix .. "coal_power_plant_controller", 0)
    build(transformer, prefix .. "transformer_mv_lv_controller", 0)
    assert(mb.form(plant) and mb.form(transformer))
    make_sawmill(powered, 0)
    load_input(powered, "default:aspen_tree 3", 0)
    for _, pos in ipairs({p(35, 35), p(35, 36), p(36, 36)}) do cable(pos, 2) end
    for _, pos in ipairs({p(40, 36), p(41, 36), p(42, 36), p(42, 35)}) do cable(pos, 1) end
    inv(plant):set_stack("fuel", 1, "default:coal_lump 2")
    equal(l.fluids.insert(plant, "water", "water", 25, {kind = "internal"}), 0, "plant water")
    mb.resource_changed(plant, "on_inventory_changed", "fuel")

    local probes = {mv = p(24, 0), idle = p(24, 12), disabled = p(24, 24)}
    for label, probe in pairs(probes) do
        local power = make_sawmill(probe, 0).power
        local tier = label == "mv" and 2 or 1
        cable(vector.add(power.pos, power.direction), tier)
        supply(vector.add(power.pos, vector.multiply(power.direction, 2)), tier)
        if label == "disabled" then
            load_input(probe, log_item, 0)
            machine.enable(probe, false)
        end
    end
    local previous, peak, seen_cycles = 0, 0, 0
    energy.register_after_cycle(function()
        local value = meta(probes.idle):get_int("energy")
        if value > previous then seen_cycles = seen_cycles + 1 end
        peak = math.max(peak, value - previous)
        previous = value
    end)

    local benchmark = p(31, 12)
    make_sawmill(benchmark, 0)
    load_input(benchmark, log_item .. " 6", 1080)
    local isolated_start = core.get_us_time()
    local isolated_done, recycling_done
    local function sample()
        local elapsed = (core.get_us_time() - started) / 1000000
        for _, line in ipairs(lines) do
            if not line.elapsed and cache_count(p(7, line.z), line.product) == line.count then
                line.elapsed = elapsed
                log(("Conveyor T%d delivered %d %s in %.3f s including startup"):format(
                    line.tier, line.count, line.product, elapsed))
            end
        end
        if not isolated_done and inv(benchmark):is_empty("src") then
            isolated_done = (core.get_us_time() - isolated_start) / 1000000
            log(("Isolated Sawmill completed six Log batches in %.3f s"):format(isolated_done))
        end
        if not recycling_done and cache_count(p(6, z5), sawdust) == 90 then
            recycling_done = elapsed
            log(("Crusher recycled one Log into 90 Sawdust and delivered it by T2 in %.3f s"):format(elapsed))
        end
        if elapsed < 42 then core.after(.12, sample); return end
        for _, line in ipairs(lines) do
            assert(line.elapsed, "wood line did not finish")
            equal(storage.extract(p(7, line.z + 1), sawdust, 99), 3, "independent Sawdust")
            if line.z ~= z3 then
                equal(storage.extract(p(7, line.z + 2), bark, 99), 3, "independent Bark")
            else
                stack(p(4, z3), "dst_bark", bark .. " 99")
            end
        end
        assert(isolated_done and recycling_done)
        stack(benchmark, "dst_product", plank .. " 36")
        equal(cache_count(p(7, z4), plank), 18, "integrated Planks")
        equal(cache_count(p(12, z4 + 1), mulch), 9, "integrated byproducts to Mulch")
        equal(cache_count(p(6, z5 + 6), mulch), 11, "organic Crusher line")
        equal(cache_count(p(21, ore_z), prefix .. "iron_dust"), 4, "concurrent ore Crusher and Sieve")
        stack(ore_sieve, "dst_gravel", "default:gravel 2")
        stack(powered, "dst_product", "default:aspen_wood 18")
        equal(peak, 60, "LV maximum per distribution cycle")
        equal(seen_cycles, 67, "full buffer charging cycles")
        equal(meta(probes.idle):get_int("energy"), 4000, "idle LV charging cap")
        equal(meta(probes.disabled):get_int("energy"), 4000, "disabled LV charging cap")
        equal(meta(probes.disabled):get_int("work_progress"), 0, "disabled machine spends no FE")
        equal(meta(probes.mv):get_int("energy"), 0, "powered MV rejected")
        log("Both conveyor tiers, independent outputs, Merger, organic line and Transformer power passed")
        done()
    end
    core.after(.15, sample)
end

local function restart()
    local worn, saw, changed, legacy = p(5), p(12), p(20), p(28)
    local tool = ItemStack("default:pick_wood")
    tool:set_wear(22662)
    if saved:get_int("started") == 0 then
        place(worn, crusher)
        inv(worn):set_stack("src", 1, tool)
        meta(worn):set_int("energy", 60)
        tick(worn)
        equal(meta(worn):get_int("work_progress"), 60, "seed worn work")
        make_sawmill(saw, 0)
        load_input(saw, "default:pine_tree", 101)
        tick(saw)
        machine.enable(saw, false)
        make_sawmill(changed, 0)
        load_input(changed, "saw_woods:changed_log", 101)
        equal(machine.view(changed).recipe.outputs.product, "saw_woods:cedarwood 6", "original ordinary craft")
        tick(changed)
        machine.enable(changed, false)
        place(legacy, crusher .. "_active")
        inv(legacy):set_stack("src", 1, "default:cobble")
        meta(legacy):set_string("work_recipe", "default:cobble|120|default:gravel")
        meta(legacy):set_int("work_progress", 60)
        saved:set_int("started", 1)
        done("saved worn Crusher input, legacy signature and Sawmill work")
        return
    end
    stack(worn, "src", tool)
    equal(meta(worn):get_int("work_progress"), 60, "worn Crusher work survived restart")
    equal(meta(legacy):get_int("work_progress"), 60, "compatible legacy Crusher work")
    equal(meta(legacy):get_string("work_recipe"), "default:cobble|120|default:gravel", "legacy work key preserved")
    local lbm
    for _, candidate in ipairs(core.registered_lbms) do
        if candidate.name == crusher .. "_catchup" then lbm = candidate end
    end
    assert(lbm)
    meta(worn):set_int("energy", 300)
    lbm.action(worn, core.get_node(worn), 5)
    stack(worn, "src", "")
    stack(worn, "dst", sawdust .. " 40")
    equal(meta(worn):get_int("energy"), 0, "worn-input offline fee")
    mb.refresh(saw)
    mb.refresh(changed)
    equal(meta(saw):get_int("work_progress"), 60, "compatible Sawmill work survived restart")
    equal(meta(saw):get_int("energy"), 41, "Sawmill saved FE")
    equal(meta(changed):get_int("work_progress"), 0, "craft-result change clears incompatible saved work")
    equal(meta(changed):get_int("energy"), 41, "spent work was not refunded")
    equal(machine.view(changed).recipe.outputs.product, "default:acacia_wood 6", "resolved new ordinary craft")
    log("Changed ordinary craft invalidated only affected work; compatible Crusher and Sawmill work recovered")
    done()
end

core.after(0, function()
    core.emerge_area(vector.offset(p(-16, -16), 0, -3, 0), vector.offset(p(63, 63), 0, 3, 0),
        function(_, _, left)
            if left ~= 0 then return end
            for x = -16, 63, 16 do
                for y = 992, 1008, 16 do
                    for z = -16, 63, 16 do
                        assert(core.forceload_block(vector.new(x, y, z), true))
                    end
                end
            end
            core.after(.85, function()
                if suite == "core" then
                    dump_definition()
                    registry()
                    material_audit()
                    progression()
                    verify_production()
                    crushing()
                    lifecycle()
                    rollback()
                    catch_up()
                    done()
                elseif suite == "live" then live()
                elseif suite == "restart" then restart()
                else error("Unknown fixture suite") end
            end)
        end)
end)
