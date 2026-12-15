local mb, machine, recipes = luantorio.multiblock, luantorio.industrial_sieve, luantorio.recipes
local storage, energy, conveyor = luantorio.storage, luantorio.energy, luantorio.conveyor
local suite = core.settings:get("sieve_test_suite")
local saved = core.get_mod_storage()
local prefix, controller = "luantorio:", "luantorio:sieve_controller"
local east, west, back = vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, 0, 1)
local crushed_iron, iron_dust = prefix .. "crushed_iron_ore", prefix .. "iron_dust"
local gravel, dirt, clay = "default:gravel", "default:dirt", "default:clay_lump"
local crusher, smelter = prefix .. "electric_crusher", prefix .. "electric_smelter"
local constructor = prefix .. "constructor"
local metals = {
    {"iron", "default:", 180, "default:steel_ingot"},
    {"copper", "default:", 180, "default:copper_ingot"},
    {"tin", "default:", 180, "default:tin_ingot"},
    {"gold", "default:", 240, "default:gold_ingot"},
    {"silver", prefix, 240, prefix .. "silver_ingot"},
    {"lead", prefix, 180, prefix .. "lead_ingot"},
    {"zinc", prefix, 180, prefix .. "zinc_ingot"},
}

local function p(x, z) return vector.new(x, 1000, z or 0) end
local function log(message) core.log("action", "SIEVE TEST " .. message) end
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
local function load_input(pos, input, fe, product, secondary)
    inv(pos):set_stack("src", 1, input)
    inv(pos):set_stack("dst_product", 1, product or "")
    inv(pos):set_stack("dst_gravel", 1, secondary or "")
    meta(pos):set_int("energy", fe)
    if mb.get_instance(pos) then mb.resource_changed(pos, "on_inventory_changed") end
end
local function build(pos, rotation)
    place(pos, controller, rotation)
    local ports = {}
    local parts = mb.validate(pos).members
    equal(#parts, 12, "construction cells")
    local casing_count = 0
    for _, part in ipairs(parts) do
        if part.role ~= "controller" then place(part.pos, part.nodes[1], part.direction and facing(part.direction)) end
        if part.role == "casing" then casing_count = casing_count + 1 end
        if part.port_id then ports[part.port_id] = part end
    end
    equal(casing_count, 7, "casings")
    return ports, parts
end
local function make_sieve(pos, rotation)
    local ports, parts = build(pos, rotation)
    assert(mb.form(pos))
    return ports, parts
end
local function done(message)
    log("PASS " .. (message or ("suite " .. suite)))
    core.request_shutdown("Task 09.2 fixture finished", false, 0)
end

local function dump_definition()
    local def = mb.get_definition("industrial_sieve")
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
local function craft_registered(name, available)
    for _, recipe in ipairs(core.get_all_craft_recipes(name) or {}) do
        local allowed = recipe.method == "normal" and recipe.width > 0
        local items = {}
        for i = 1, recipe.width * 3 do
            local item = recipe.items[i] or ""
            if item == "group:stone" then item = "default:cobble" end
            items[i] = item
            allowed = allowed and (item == "" or available[item])
        end
        if allowed then
            local output = craft(items, recipe.width)
            if output:get_name() == name then
                available[name] = true
                return output:get_count()
            end
        end
    end
    error("Unreachable progression item: " .. name)
end

local function production(pos, input, output, secondary, fe)
    load_input(pos, input, fe)
    local cost = 120
    local id = machine.view(pos).recipe.id
    for work = 40, cost, 40 do
        tick(pos, 12)
        equal(meta(pos):get_int("energy"), fe - work, id .. " elapsed callback FE")
        equal(meta(pos):get_int("work_progress"), work % cost, id .. " invested FE")
        if work < cost then
            stack(pos, "src", input)
            stack(pos, "dst_product", "")
            stack(pos, "dst_gravel", "")
        end
    end
    stack(pos, "src", "")
    stack(pos, "dst_product", output)
    stack(pos, "dst_gravel", secondary)
end

local function registry_and_progression()
    equal(#recipes.sieving, 11, "default sieving catalog")
    local pos = p(8)
    make_sieve(pos, 0)
    local progress = {
        ["default:cobble"] = true, ["default:steel_ingot"] = true, ["default:copper_ingot"] = true,
        ["default:tin_ingot"] = true, [prefix .. "lead_ingot"] = true, [prefix .. "silver_ingot"] = true,
    }
    for _, metal in ipairs(metals) do
        local short, namespace, cost, ingot = unpack(metal)
        local ore, lump = namespace .. "stone_with_" .. short, namespace .. short .. "_lump"
        local crushed, dust = prefix .. "crushed_" .. short .. "_ore", prefix .. short .. "_dust"
        equal(core.get_node_drops(ore)[1], lump, "ore drop")
        equal(craft({lump}, 1, "cooking"):to_string(), ingot, "primitive metallurgy")
        for _, input in ipairs({ore, lump}) do
            local recipe = assert(recipes.get_crushing(input))
            equal(recipe.output, crushed, "metallic Crusher output")
            equal(recipe.energy, cost, "existing metallic Crusher cost")
        end
        assert(craft({crushed}, 1, "cooking"):is_empty())
        assert(not recipes.get_smelting(crushed))
        for _, recipe in ipairs(recipes.alloying) do
            assert(table.indexof(recipe.input_a.items, crushed) == -1)
            assert(table.indexof(recipe.input_b.items, crushed) == -1)
        end
        for _, recipe in ipairs(recipes.constructing) do assert(recipe.input ~= crushed) end
        equal(recipes.get_smelting(dust).output, ingot, "dust smelting")
        production(pos, crushed, dust .. " 2", gravel, 120)
    end
    production(pos, dirt, clay, gravel, 120)
    for _, route in ipairs({
        {"default:stone", "default:cobble"}, {"default:cobble", gravel}, {gravel, "default:sand"},
        {"default:coal_lump", prefix .. "coal_dust"},
        {prefix .. "sulfur_lump", prefix .. "sulfur_dust 2"},
        {prefix .. "saltpeter_lump", prefix .. "saltpeter_dust 2"},
    }) do
        local recipe = assert(recipes.get_crushing(route[1]))
        equal(recipe.output, route[2], "nonmetallic output")
        equal(recipe.energy, 120, "nonmetallic cost")
    end

    local clean = recipes.get_sieving("dirt_sieving")
    recipes.sieving[8].energy = 99
    clean.byproduct = "default:stone"
    equal(recipes.get_sieving_by_input(dirt).energy, 120, "independent catalog snapshots")
    equal(recipes.get_sieving_by_input(dirt).byproduct, gravel, "independent getter")
    local extension = {
        id = "test_extension", label = "Test customized sand", input = "default:sand",
        input_count = 2, output = "default:glass", byproduct = ItemStack("default:stick 2"), energy = 13,
    }
    extension.byproduct:get_meta():set_string("origin", "Sieve fixture")
    assert(not pcall(recipes.register_sieving, clean))
    for field, invalid_values in pairs({
        input = {dirt, "sieve_test:missing"}, input_count = {1.5, 0, 100000}, output = {"default:glass 65537", ""},
        byproduct = {"missing:stack", "default:stick 0"}, energy = {0, math.huge, 0/0, 2.5}, label = {""},
    }) do
        for _, value in ipairs(invalid_values) do
            local invalid = table.copy(extension)
            invalid[field] = value
            assert(not pcall(recipes.register_sieving, invalid), "Accepted invalid " .. field)
        end
    end
    recipes.register_sieving(extension)
    equal(#recipes.sieving, 12, "extension catalog")
    equal(recipes.sieving[12].id, extension.id, "stable order")
    load_input(pos, "default:sand 8", 45)
    tick(pos)
    stack(pos, "dst_product", "default:glass 3")
    local custom = ItemStack(extension.byproduct)
    custom:set_count(6)
    stack(pos, "dst_gravel", custom)
    equal(meta(pos):get_int("work_progress"), 1, "remaining work budget across multiple batches")
    equal(meta(pos):get_int("energy"), 5, "extension live FE limit")
    assert(not core.registered_items[prefix .. "slag"] and not core.registered_items[prefix .. "compacted_slag"])
    log("All 14 metallic routes, ordinary smelting, eight recipes and extension validation passed")

    craft_registered("default:furnace", progress)
    craft_registered(prefix .. "forge", progress)
    local forge = place(p(13), prefix .. "forge")
    inv(forge):set_stack("fuel", 1, "default:coal_lump 2")
    for _, id in ipairs({"iron_plate", "iron_rod", "iron_screw", "iron_gear", "tin_plate", "copper_wire",
            "lead_plate", "silver_wire"}) do
        local recipe = assert(recipes.get_forging(id))
        assert(progress[recipe.input])
        meta(forge):set_string("recipe_id", id)
        inv(forge):set_stack("src", 1, recipe.input .. " " .. recipe.input_count)
        meta(forge):set_string("updated_at", tostring(core.get_gametime() - recipe.time))
        tick(forge)
        stack(forge, "dst", recipe.output)
        inv(forge):set_stack("dst", 1, "")
        progress[ItemStack(recipe.output):get_name()] = true
    end
    for _, name in ipairs({"wrench", "solid_generator", "constructor", "cable_lv", "industrial_casing",
            "item_input_port", "item_output_port", "energy_port_lv", "electric_crusher", "electric_smelter"}) do
        craft_registered(prefix .. name, progress)
    end
    local bronze = craft({
        "default:copper_ingot","default:copper_ingot","default:copper_ingot",
        "default:copper_ingot","default:tin_ingot","default:copper_ingot",
        "default:copper_ingot","default:copper_ingot","default:copper_ingot",
    }, 3)
    equal(bronze:to_string(), "default:bronze_ingot 9", "vanilla Bronze crafting")
    progress[bronze:get_name()] = true
    local maker = place(p(17), constructor)
    for _, entry in ipairs({{"induction_coil", 240, 1}, {"iron_mesh", 200, 1}, {"bronze_bushing", 160, 2}}) do
        local id, cost, count = unpack(entry)
        local recipe = assert(recipes.get_constructing(id))
        assert(progress[recipe.input])
        equal(recipe.energy, cost, id .. " cost")
        if id ~= "induction_coil" then
            assert(not recipes.get_forging(id))
            assert(not core.get_all_craft_recipes(prefix .. id))
        end
        meta(maker):set_int("energy", cost)
        meta(maker):set_string("recipe_id", id)
        inv(maker):set_stack("src", 1, recipe.input .. " " .. recipe.input_count)
        for _ = 1, math.ceil(cost / 50) do tick(maker) end
        stack(maker, "dst", prefix .. id .. " " .. count)
        equal(meta(maker):get_int("energy"), 0, id .. " Constructor FE")
        inv(maker):set_stack("dst", 1, "")
        progress[prefix .. id] = true
    end
    craft_registered(controller, progress)
    local shaped = core.get_all_craft_recipes(controller)[1].items
    equal(table.concat(shaped, ","), table.concat({
        prefix .. "iron_plate", prefix .. "iron_mesh", prefix .. "iron_plate",
        prefix .. "induction_coil", prefix .. "industrial_casing", prefix .. "iron_gear",
        prefix .. "bronze_bushing", prefix .. "cable_lv", prefix .. "bronze_bushing",
    }, ","), "approved layout and exactly two Bronze Bushings")
    assert(not progress[prefix .. "brass_ingot"] and not progress[prefix .. "steel_ingot"])
    make_sieve(p(20), 0)
    production(p(20), prefix .. "crushed_copper_ore", prefix .. "copper_dust 2", gravel, 120)
    production(p(20), prefix .. "crushed_zinc_ore", prefix .. "zinc_dust 2", gravel, 120)
    equal(craft({prefix .. "copper_dust", prefix .. "zinc_dust"}, 2):to_string(),
        prefix .. "brass_blend 2", "unchanged Brass Blend")
    equal(craft({prefix .. "brass_blend"}, 1, "cooking"):to_string(), prefix .. "brass_ingot", "Brass cooking")
    equal(recipes.get_constructing("brass_bushing").input, prefix .. "brass_ingot", "Brass Bushing preserved")
    equal(recipes.get_constructing("brass_tube").input, prefix .. "brass_ingot", "Brass Tube preserved")
    log("Fresh world recipe execution reached the Sieve from primitive ingots via Forge and Constructor, then Brass Blend")
end

local function lifecycle()
    for rotation = 0, 3 do
        local pos = p(rotation * 8, 8)
        local ports, parts = build(pos, rotation)
        equal(#mb.get_ports(pos), 0, "unformed ports")
        local input = ports.input
        place(input.pos, input.nodes[1], (facing(input.direction) + 1) % 4)
        assert(not mb.form(pos))
        place(input.pos, input.nodes[1], facing(input.direction))
        local protected = core.is_protected
        core.is_protected = function(where) return vector.equals(where, input.pos) end
        assert(not mb.form(pos, {get_player_name = function() return "builder" end}))
        core.is_protected = protected
        assert(mb.form(pos))
        local overlapping = place(vector.add(pos, mb.rotate_offset(vector.new(2, 0, 0), rotation)),
            controller, rotation)
        local claims = mb.validate(overlapping).errors
        local rejected_overlap = false
        for _, entry in ipairs(claims) do
            if entry.code == "already_claimed" then rejected_overlap = true end
        end
        assert(rejected_overlap and not mb.form(overlapping), "claimed footprint must block formation")
        core.remove_node(overlapping)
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
        assert(mb.set_active(pos, true))
        equal(core.get_node(pos).name, controller .. "_active", "active visual")
        local feeder = vector.add(input.pos, input.direction)
        equal(storage.insert(input.pos, "default:dirt_with_grass", 1, feeder), 1, "ordinary Dirt only")
        equal(storage.insert(input.pos, dirt, 1, vector.offset(input.pos, 0, 1, 0)), 1, "reject wrong face")
        equal(storage.insert(input.pos, dirt, 2, feeder), 0, "valid input face")
        meta(pos):set_int("energy", 57)
        tick(pos)
        equal(meta(pos):get_int("work_progress"), 40, "rotation work limit")
        local power = assert(mb.get_energy_port(ports.power.pos))
        equal(power.tier, 1, "LV port")
        equal(power.energy.max_input, 80, "LV intake")
        equal(power.energy.capacity, 2000, "buffer cap")
        core.remove_node(ports.gravel.pos)
        mb.notify_node_changed(ports.gravel.pos)
        equal(mb.get_state(pos), "invalid", "damage invalidation")
        assert(not mb.get_port(input.pos))
        assert(not tick(pos))
        equal(meta(pos):get_int("work_progress"), 40, "damaged work preserved")
        equal(meta(pos):get_int("energy"), 17, "damaged FE preserved")
        place(ports.gravel.pos, ports.gravel.nodes[1], facing(ports.gravel.direction))
        assert(mb.form(pos))
        tick(pos)
        equal(meta(pos):get_int("work_progress"), 57, "partial-power work")
        assert(mb.unform(pos))
        for _, part in ipairs(parts) do equal(core.get_node(part.pos).name, part.nodes[1], "restoration") end
        equal(meta(pos):get_int("work_progress"), 57, "unformed work preserved")
        assert(mb.form(pos))
        equal(meta(pos):get_int("work_progress"), 57, "reformed work preserved")
    end
    log("Four orientations, port faces, protection, damage, repair and restoration passed")
end

local function backpressure_and_rollback()
    local pos = p(8, 21)
    local ports = make_sieve(pos, 0)
    load_input(pos, crushed_iron .. " 4", 2000, iron_dust .. " 98")
    equal(machine.view(pos).status, "product_full", "partial product space")
    tick(pos)
    equal(meta(pos):get_int("energy"), 2000, "primary blockade FE")
    inv(pos):set_stack("dst_product", 1, "")
    tick(pos)
    tick(pos)
    inv(pos):set_stack("dst_gravel", 1, gravel .. " 99")
    equal(machine.view(pos).status, "gravel_full", "gravel blockade")
    tick(pos)
    equal(meta(pos):get_int("work_progress"), 80, "blocked compatible work")
    equal(meta(pos):get_int("energy"), 1920, "blocked buffer")
    local waste = ports.gravel
    equal(storage.extract(waste.pos, iron_dust, 1, vector.add(waste.pos, waste.direction)), 0, "no cross-output extraction")
    equal(storage.extract(waste.pos, gravel, 1, vector.add(waste.pos, waste.direction)), 1, "drain Gravel")
    assert(core.get_node_timer(pos):is_started())
    machine.enable(pos, false)
    tick(pos)
    equal(meta(pos):get_int("work_progress"), 80, "disabled compatible work")
    machine.enable(pos, true)
    tick(pos)
    stack(pos, "dst_product", iron_dust .. " 2")
    stack(pos, "dst_gravel", gravel .. " 99")
    inv(pos):set_stack("src", 1, dirt)
    equal(machine.view(pos).status, "incompatible_output", "Dirt beside old dust")
    tick(pos)
    stack(pos, "src", dirt)
    stack(pos, "dst_product", iron_dust .. " 2")
    load_input(pos, crushed_iron, 100)
    tick(pos)
    inv(pos):set_stack("src", 1, dirt)
    equal(machine.view(pos).status, "incompatible_work", "different input")
    tick(pos)
    equal(meta(pos):get_int("work_progress"), 40, "new work starts from zero")
    machine.cancel(pos)
    equal(meta(pos):get_int("work_progress"), 0, "cancel")
    equal(meta(pos):get_int("energy"), 20, "cancel has no refund")
    tick(pos)
    inv(pos):set_stack("src", 1, "")
    mb.resource_changed(pos, "on_inventory_changed")
    equal(meta(pos):get_int("work_progress"), 0, "removal resets work")

    for index, fail_at in ipairs({"src", "dst_product", "dst_gravel", "work_progress", "partial"}) do
        pos = p(16 + 7 * index, 21)
        make_sieve(pos, 0)
        load_input(pos, crushed_iron, 120)
        tick(pos)
        tick(pos)
        -- Fault only the first matching write, allowing production rollback to use normal engine writes.
        local get_meta, failed = core.get_meta, false
        local actual_meta, actual_inv = meta(pos), inv(pos)
        local proxy_inv = setmetatable({
            set_stack = function(_, list, slot, value)
                if not failed and (list == fail_at or (list == "dst_product" and fail_at == "partial")) then
                    failed = true
                    if fail_at == "partial" then actual_inv:set_stack(list, slot, value:peek_item(1)); return end
                    error("injected " .. fail_at)
                end
                return actual_inv:set_stack(list, slot, value)
            end,
        }, {__index = function(_, key) return function(_, ...) return actual_inv[key](actual_inv, ...) end end})
        local proxy_meta = setmetatable({
            get_inventory = function() return proxy_inv end,
            set_int = function(_, key, value)
                if not failed and key == fail_at then failed = true; error("injected " .. fail_at) end
                return actual_meta:set_int(key, value)
            end,
        }, {__index = function(_, key) return function(_, ...) return actual_meta[key](actual_meta, ...) end end})
        core.get_meta = function(where) return vector.equals(where, pos) and proxy_meta or get_meta(where) end
        local ok, err = pcall(tick, pos)
        core.get_meta = get_meta
        assert(ok, tostring(err))
        assert(failed, "No injection triggered")
        equal(mb.get_state(pos), "invalid", "failure shuts machine down")
        stack(pos, "src", crushed_iron)
        stack(pos, "dst_product", "")
        stack(pos, "dst_gravel", "")
        equal(meta(pos):get_int("work_progress"), 80, "rollback work")
        equal(meta(pos):get_int("energy"), 40, "rollback buffer")
    end
    log("Dual output backpressure, wake, disable, cancellation, input replacement and five injected rollbacks passed")
end

local catch_cases = {
    {input = crushed_iron .. " 50", fe = 0, work = 80, src = crushed_iron .. " 34", dst = iron_dust .. " 32", by = gravel .. " 16"},
    {input = crushed_iron .. " 50", gravel = gravel .. " 96", fe = 1640, work = 0, src = crushed_iron .. " 47", dst = iron_dust .. " 6", by = gravel .. " 99"},
    {input = crushed_iron .. " 50", product = iron_dust .. " 96", fe = 1880, work = 0, src = crushed_iron .. " 49", dst = iron_dust .. " 98", by = gravel},
    {input = crushed_iron .. " 50", gravel = gravel .. " 99", before_work = 80, fe = 2000, work = 80, src = crushed_iron .. " 50", dst = "", by = gravel .. " 99"},
    {input = dirt .. " 10", fe = 800, work = 0, src = "", dst = clay .. " 10", by = gravel .. " 10"},
    {input = dirt .. " 10", seconds = 2, fe = 1920, work = 80, src = dirt .. " 10", dst = "", by = ""},
    {input = dirt .. " 10", disabled = true, fe = 2000, work = 0, src = dirt .. " 10", dst = "", by = ""},
    {input = dirt .. " 10", unformed = true, fe = 2000, work = 0, src = dirt .. " 10", dst = "", by = ""},
    {input = dirt .. " 10", damaged = true, fe = 2000, work = 0, src = dirt .. " 10", dst = "", by = ""},
}

local function simulate_unload(pos, seconds)
    local compare, clock = core.compare_block_status, core.get_gametime
    core.compare_block_status = function(where, status)
        if vector.equals(where, pos) and status == "active" then return false end
        return compare(where, status)
    end
    equal(mb.refresh(pos), "suspended", "temporary unavailable block")
    core.compare_block_status = compare
    local now = clock() + seconds
    core.get_gametime = function() return now end
    local ok, state = pcall(mb.refresh, pos)
    core.get_gametime = clock
    assert(ok)
    equal(state, "formed", "resume validates structure")
end

local function catch_up()
    for i, case in ipairs(catch_cases) do
        local pos = p(7 * i, 28)
        local ports = make_sieve(pos, 0)
        load_input(pos, case.input, 2000, case.product, case.gravel)
        if case.before_work then
            meta(pos):set_int("work_progress", case.before_work)
            meta(pos):set_string("sieve_signature", assert(machine.view(pos).recipe).signature)
        end
        if case.disabled then machine.enable(pos, false) end
        if case.unformed then
            assert(mb.unform(pos))
            equal(mb.refresh(pos), "unformed", "unformed catch-up excluded")
        elseif case.damaged then
            core.remove_node(ports.gravel.pos)
            mb.notify_node_changed(ports.gravel.pos)
            equal(mb.refresh(pos), "invalid", "damaged catch-up excluded")
        else
            simulate_unload(pos, case.seconds or 100000)
            equal(core.get_node(pos).name, controller .. "_formed", "no historical active effect")
        end
        stack(pos, "src", case.src)
        stack(pos, "dst_product", case.dst)
        stack(pos, "dst_gravel", case.by)
        equal(meta(pos):get_int("energy"), case.fe, "catch-up case " .. i .. " energy")
        equal(meta(pos):get_int("work_progress"), case.work, "catch-up case " .. i .. " work")
        mb.refresh(pos)
        equal(meta(pos):get_int("energy"), case.fe, "no repeated elapsed-time credit")
    end
    log("Five specified catch-up examples plus time, disabled, unformed, invalid and repeat cases passed")
end

local function working_effects()
    local pos = p(35, 8)
    make_sieve(pos, 0)
    local sound_play, sound_stop, add_particle = core.sound_play, core.sound_stop, core.add_particle
    local starts, stops, particles = 0, 0, 0
    core.sound_play = function(name, options)
        equal(name, "luantorio_sieve_work", "working sound")
        assert(options.loop and vector.equals(options.pos, pos))
        starts = starts + 1
        return 99
    end
    core.sound_stop = function(handle)
        equal(handle, 99, "positional loop handle")
        stops = stops + 1
    end
    core.add_particle = function(spec)
        equal(spec.texture, "luantorio_sieve_dust.png", "working particle")
        assert(vector.distance(pos, spec.pos) < 1.1)
        particles = particles + 1
    end
    local ok, err = pcall(function()
        load_input(pos, dirt .. " 8", 2000)
        tick(pos)
        tick(pos)
        equal(starts, 1, "one loop across consecutive work ticks")
        equal(particles, 4, "bounded working dust")
        equal(machine.view(pos).recent, 40, "actual work display")
        simulate_unload(pos, 10)
        equal(stops, 1, "suspension stops loop")
        equal(starts, 1, "catch-up has no working sound")
        equal(particles, 4, "catch-up has no dust")
        equal(machine.view(pos).recent, 0, "catch-up is excluded from actual recent work")
        tick(pos)
        equal(starts, 2, "sound restarts during live work")
        machine.enable(pos, false)
        equal(stops, 2, "disabling stops the working loop")
    end)
    core.sound_play, core.sound_stop, core.add_particle = sound_play, sound_stop, add_particle
    assert(ok, tostring(err))
    log("Working lights, positional loop, bounded dust and silent catch-up passed")
end

local function path(positions, target, tier)
    for i, pos in ipairs(positions) do
        place(pos, prefix .. (tier == 1 and "conveyor" or "conveyor_t2"),
            facing(vector.subtract(positions[i + 1] or target, pos)))
    end
    conveyor.rebuild_line_at(positions[1])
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
    local name = "sieve_test:supply_" .. tier
    supplies[tier] = name
    core.register_node(name, {tiles = {"default_steel_block.png"}})
    energy.register_node(name, {role = "generator", tier = tier, capacity = 64000, max_input = 0, max_output = 640})
end

local function supply(pos, tier)
    place(pos, supplies[tier])
    meta(pos):set_int("energy", 32000)
    energy.on_node_placed(pos)
end

local function live()
    local function run_grid(z, has_smelter)
        for x = 0, 9 do cable(p(x, z + 3), 1) end
        for _, x in ipairs({0, 4, 8}) do cable(p(x, z + 2), 1) end
        for _, x in ipairs({0, 8}) do
            if x == 0 or has_smelter then cable(p(x, z + 1), 1) end
            local pos = place(p(x, z + 4), prefix .. "solid_generator")
            energy.on_node_placed(pos)
            assert(luantorio.insert_generator_fuel(pos, ItemStack("default:coal_lump 2")):is_empty())
        end
    end

    local chains = {}
    local started = core.get_us_time()
    for tier = 1, 2 do
        local z = (tier - 1) * 12
        local pos = p(4, z)
        make_sieve(pos, 0)
        place(p(0, z), crusher)
        place(p(8, z), smelter)
        cache(p(-2, z), "default:stone_with_iron", 3)
        cache(p(10, z))
        path({p(-1, z)}, p(0, z), tier)
        path({p(1, z), p(2, z)}, p(3, z), tier)
        path({p(6, z), p(7, z)}, p(8, z), tier)
        path({p(9, z)}, p(10, z), tier)
        path({p(6, z + 1)}, p(7, z + 1), tier)
        place(p(7, z + 1), prefix .. "strongbox")
        run_grid(z, true)
        chains[#chains + 1] = {
            tier = tier, source = p(-2, z), target = p(10, z), box = p(7, z + 1), machine = pos,
        }
    end

    local clay_pos = p(4, 24)
    make_sieve(clay_pos, 0)
    cache(p(1, 24), dirt, 6)
    cache(p(7, 24))
    cache(p(8, 25))
    inv(clay_pos):set_stack("dst_gravel", 1, gravel .. " 99")
    path({p(2, 24)}, p(3, 24), 2)
    path({p(6, 24)}, p(7, 24), 2)
    cable(p(4, 26), 1)
    supply(p(4, 27), 1)

    local sand_z = 34
    cache(p(-2, sand_z), "default:cobble", 6)
    cache(p(6, sand_z))
    place(p(0, sand_z), crusher)
    place(p(4, sand_z), crusher)
    path({p(-1, sand_z)}, p(0, sand_z), 1)
    path({p(1, sand_z), p(2, sand_z), p(3, sand_z)}, p(4, sand_z), 1)
    path({p(5, sand_z)}, p(6, sand_z), 1)
    for x = 0, 4 do cable(p(x, sand_z + 1), 1) end
    supply(p(0, sand_z + 2), 1)

    local alloy_z = 44
    local alloy_pos = place(p(10, alloy_z), prefix .. "alloy_furnace_controller")
    for _, part in ipairs(mb.validate(alloy_pos).members) do
        if part.role ~= "controller" then place(part.pos, part.nodes[1], part.direction and facing(part.direction)) end
    end
    assert(mb.form(alloy_pos))
    assert(not luantorio.alloy_furnace.select(alloy_pos, "brass"))
    cache(p(-2, alloy_z), "default:copper_lump", 2)
    cache(p(7, alloy_z + 1), prefix .. "zinc_ingot", 4)
    cache(p(13, alloy_z))
    make_sieve(p(4, alloy_z), 0)
    place(p(0, alloy_z), crusher)
    path({p(-1, alloy_z)}, p(0, alloy_z), 2)
    path({p(1, alloy_z), p(2, alloy_z)}, p(3, alloy_z), 2)
    path({p(6, alloy_z), p(7, alloy_z), p(8, alloy_z)}, p(9, alloy_z), 2)
    path({p(8, alloy_z + 1)}, p(9, alloy_z + 1), 2)
    path({p(12, alloy_z)}, p(13, alloy_z), 2)
    run_grid(alloy_z)
    cable(p(10, alloy_z + 3), 1)
    cable(p(11, alloy_z + 3), 1)
    cable(p(11, alloy_z + 2), 1)

    local plant = place(p(34, 32), prefix .. "coal_power_plant_controller")
    local transformer = place(p(38, 36), prefix .. "transformer_mv_lv_controller")
    for _, pos in ipairs({plant, transformer}) do
        for _, part in ipairs(mb.validate(pos).members) do
            if part.role ~= "controller" and part.role ~= "air" then
                place(part.pos, part.nodes[1], part.direction and facing(part.direction))
            end
        end
        assert(mb.form(pos))
    end
    local transformed_consumer = p(42, 33)
    make_sieve(transformed_consumer, 0)
    load_input(transformed_consumer, dirt .. " 3", 0)
    for _, pos in ipairs({p(35, 35), p(35, 36), p(36, 36)}) do cable(pos, 2) end
    for _, pos in ipairs({p(40, 36), p(41, 36), p(42, 36), p(42, 35)}) do cable(pos, 1) end
    inv(plant):set_stack("fuel", 1, "default:coal_lump 2")
    equal(luantorio.fluids.insert(plant, "water", "water", 25, {kind = "internal"}), 0, "plant water")
    mb.resource_changed(plant, "on_inventory_changed", "fuel")

    local probes = {mv = p(23, 0), idle = p(23, 10), disabled = p(23, 20)}
    for label, probe in pairs(probes) do
        local power = make_sieve(probe, 0).power
        local tier = label == "mv" and 2 or 1
        cable(vector.add(power.pos, back), tier)
        supply(vector.add(power.pos, vector.multiply(back, 2)), tier)
        if label == "disabled" then
            load_input(probe, dirt, 0)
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

    local throughput = p(30, 12)
    make_sieve(throughput, 0)
    load_input(throughput, crushed_iron .. " 8", 960)
    local throughput_start = core.get_us_time()
    local throughput_seconds
    core.after(5, function()
        equal(cache_count(p(7, 24), clay), 0, "blocked Gravel stalls Clay")
        equal(meta(clay_pos):get_int("work_progress"), 0, "blocked production spends zero FE")
        path({p(6, 25), p(7, 25)}, p(8, 25), 2)
    end)
    local function sample()
        local elapsed = (core.get_us_time() - started) / 1000000
        for _, chain in ipairs(chains) do
            if not chain.elapsed and cache_count(chain.target, "default:steel_ingot") == 6 then
                chain.elapsed = elapsed
                log(("T%d delivered 6 Iron Ingots and consumed 3 ore in %.3f seconds, including startup"):format(
                    chain.tier, elapsed))
            end
        end
        if not throughput_seconds and inv(throughput):is_empty("src") then
            throughput_seconds = (core.get_us_time() - throughput_start) / 1000000
            log(("Isolated Sieve completed 8 batches in %.3f seconds (%.2f batches/minute)"):format(
                throughput_seconds, 480 / throughput_seconds))
        end
        if elapsed < 50 then core.after(.1, sample); return end
        assert(throughput_seconds)
        stack(throughput, "dst_product", iron_dust .. " 16")
        stack(throughput, "dst_gravel", gravel .. " 8")
        equal(meta(throughput):get_int("energy"), 0, "eight batches consumed 960 FE")
        for _, chain in ipairs(chains) do
            assert(chain.elapsed, "metal line did not finish")
            equal(cache_count(chain.source, "default:stone_with_iron"), 0, "ore source drained")
            equal(storage.extract(chain.box, gravel, 99), 3, "independent Gravel arrived in Strongbox")
            stack(chain.machine, "dst_gravel", "")
        end
        equal(cache_count(p(7, 24), clay), 6, "Dirt-to-Clay line")
        equal(cache_count(p(6, sand_z), "default:sand"), 6, "Cobble-to-Gravel-to-Sand line")
        equal(cache_count(p(13, alloy_z), prefix .. "brass_ingot"), 8, "Sieve dust reached Alloy Furnace")
        stack(transformed_consumer, "dst_product", clay .. " 3")
        stack(transformed_consumer, "dst_gravel", gravel .. " 3")
        equal(craft({clay, clay, "default:sand"}, 3):to_string(), prefix .. "refractory_mix 3", "Refractory Mix")
        equal(peak, 40, "LV maximum per distribution cycle")
        equal(seen_cycles, 50, "50 charging cycles")
        equal(meta(probes.idle):get_int("energy"), 2000, "idle LV charging cap")
        equal(meta(probes.disabled):get_int("energy"), 2000, "disabled LV charging cap")
        equal(meta(probes.disabled):get_int("work_progress"), 0, "disabled no FE spending")
        equal(meta(probes.mv):get_int("energy"), 0, "MV rejected")
        local damaged = make_sieve(p(30, 20), 0)
        cable(vector.add(damaged.power.pos, back), 1)
        supply(vector.add(damaged.power.pos, vector.multiply(back, 2)), 1)
        core.remove_node(damaged.gravel.pos)
        mb.notify_node_changed(damaged.gravel.pos)
        assert(not mb.get_energy_port(damaged.power.pos))
        log("Both conveyor tiers, four processing chains, Refractory Mix, transformer power and exact LV charging passed")
        done()
    end
    core.after(.2, sample)
end

local function legacy_state(pos, input, output, old_result, fe, work)
    place(pos, crusher .. "_active")
    inv(pos):set_stack("src", 1, input)
    inv(pos):set_stack("dst", 1, output)
    meta(pos):set_string("work_recipe", input .. "|" .. recipes.get_crushing(input).energy .. "|" .. old_result)
    meta(pos):set_int("energy", fe)
    meta(pos):set_int("work_progress", work)
end

local function restart()
    local ore, cobble = "default:iron_lump", "default:cobble"
    local damaged = p(15)
    if saved:get_int("started") == 0 then
        local sieve = p(6)
        make_sieve(sieve, 0)
        load_input(sieve, crushed_iron .. " 3", 57)
        tick(sieve)
        machine.enable(sieve, false)
        legacy_state(p(20), ore, iron_dust .. " 5", iron_dust .. " 2", 180, 120)
        legacy_state(p(25), cobble, "", gravel, 0, 60)
        legacy_state(p(30), ore, "", iron_dust .. " 2", 0, 60)
        place(p(28), prefix .. "cache")
        path({p(29)}, p(30), 1)
        local ports = make_sieve(damaged, 0)
        load_input(damaged, dirt, 140)
        tick(damaged)
        core.remove_node(ports.gravel.pos)
        mb.notify_node_changed(ports.gravel.pos)
        saved:set_int("started", 1)
        done("saved pre-change Crusher signatures and current sieve state")
        return
    end
    mb.refresh(p(6))
    equal(mb.get_state(p(6)), "formed", "formed recovery")
    equal(meta(p(6)):get_int("work_progress"), 40, "compatible sieve work survives restart")
    equal(meta(p(6)):get_int("energy"), 17, "saved sieve FE")
    equal(mb.get_state(damaged), "invalid", "damaged sieve stays invalid")
    equal(meta(damaged):get_int("energy"), 100, "damage interval did no work")
    stack(p(20), "dst", iron_dust .. " 5")
    stack(p(20), "src", ore)
    equal(meta(p(20)):get_int("energy"), 180, "old stored FE")
    equal(meta(p(20)):get_int("work_progress"), 0, "obsolete work discarded before catch-up")
    equal(meta(p(25)):get_int("work_progress"), 60, "unaffected work preserved")
    equal(meta(p(30)):get_int("work_progress"), 0, "obsolete work discarded even without old output")
    assert(conveyor.node_to_line[core.hash_node_position(p(29))])
    inv(p(20)):set_stack("dst", 1, "")
    tick(p(20))
    equal(meta(p(20)):get_int("work_progress"), 60, "new Crusher work")
    for _, lbm in ipairs(core.registered_lbms) do
        if lbm.name == crusher .. "_catchup" then lbm.action(p(20), core.get_node(p(20)), 0) end
    end
    equal(meta(p(20)):get_int("work_progress"), 60, "idempotent new progress")
    tick(p(20))
    tick(p(20))
    stack(p(20), "dst", crushed_iron)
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
                    registry_and_progression()
                    lifecycle()
                    backpressure_and_rollback()
                    catch_up()
                working_effects()
                    done()
                elseif suite == "live" then live()
                elseif suite == "restart" then restart()
                else error("Unknown fixture suite") end
            end)
        end)
end)
