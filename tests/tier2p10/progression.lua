return function()
    local l, P = luantorio, "luantorio:"
    local recipes = l.recipes
    local supplied = {
        "default:cobble", "default:dirt", "default:sand", "default:desert_sand", "default:gravel",
        "default:clay_lump", "default:coal_lump", "default:iron_lump", "default:copper_lump",
        "default:tin_lump", "default:gold_lump", "default:mese_crystal", "default:diamond",
        "default:tree", "default:leaves", "default:jungletree", "default:jungleleaves",
        "default:pine_tree", "default:pine_needles", "default:acacia_tree", "default:acacia_leaves",
        "default:aspen_tree", "default:aspen_leaves", "default:papyrus", "default:cactus",
        "default:obsidian", "farming:cotton", "farming:wheat",
    }
    -- Vanilla crops are ordinary hand harvests. Water is separately gated on
    -- an obtainable empty bucket or the actual pump and pipes.
    local seed, graph = {[""] = true}, {}
    for _, name in ipairs(supplied) do assert(core.registered_items[name], name); seed[name] = true end
    for name in pairs(core.registered_nodes) do
        if name:match("^luantorio:stone_with_") then
            for _, drop in ipairs(core.get_node_drops(name)) do seed[ItemStack(drop):get_name()] = true end
        end
    end

    local function edge(kind, inputs, output, machines, work)
        if not output then return end
        local stack = ItemStack(output)
        if stack:is_empty() then return end
        graph[#graph + 1] = {
            kind = kind, inputs = inputs, output = stack:get_name(), count = stack:get_count(),
            infrastructure = machines, work = work,
        }
    end
    local registered = {}
    for name in pairs(core.registered_items) do registered[#registered+1]=name end
    table.sort(registered)
    for _, name in ipairs(registered) do
        for _, row in ipairs(core.get_all_craft_recipes(name) or {}) do
            if row.method == "normal" or row.method == "cooking" then
                local gate = row.method == "cooking" and {"default:furnace", "default:coal_lump"} or nil
                edge(row.method, row.items, row.output, gate)
            end
        end
        local crushing = recipes.get_crushing(name)
        if crushing then edge("crusher", {name}, crushing.output, {P .. "electric_crusher", "@LV"},
            {energy = crushing.energy, input_count = crushing.input_count or 1}) end
        local sawing = recipes.get_sawing_by_input(name)
        if sawing then
            for _, role in ipairs({"product","sawdust","bark"}) do
                edge("sawmill", {name}, sawing.outputs[role], {"@industrial_sawmill", "@LV"},
                    {energy = sawing.energy, input_count = sawing.input_count})
            end
        end
        if recipes.smelting[name] then
            edge("smelter", {name}, recipes.smelting[name].output, {P .. "electric_smelter", "@LV"},
                {energy = recipes.smelting[name].energy, input_count = 1})
        end
    end

    local function catalog(kind, rows, gate)
        for _, row in ipairs(rows) do
            local ingredients = {row.input, row.input_a and row.input_a.items, row.input_b and row.input_b.items}
            local work = {energy=row.energy, time=row.time, input_count=row.input_count,
                input_a_count=row.input_a and row.input_a.count, input_b_count=row.input_b and row.input_b.count,
                byproduct=row.byproduct or row.fluid_output}
            edge(kind, ingredients, row.output, gate, work)
            if kind == "sieve" then edge(kind, ingredients, row.byproduct, gate, work) end
        end
    end
    catalog("forge", recipes.forging, {P .. "forge", "default:coal_lump"})
    catalog("constructor", recipes.constructing, {P .. "constructor", "@LV"})
    catalog("coke", recipes.coking, {"@coke_oven"})
    catalog("alloy", recipes.alloying, {"@alloy_furnace", "@LV"})
    catalog("assembler", recipes.assembling, {"@assembler", "@MV"})
    catalog("refractory", recipes.refractory, {"@refractory_furnace", "@MV"})
    catalog("sieve", recipes.sieving, {"@industrial_sieve", "@LV"})
    local ids = {"industrial_sieve", "industrial_sawmill", "coke_oven", "alloy_furnace",
        "coal_power_plant", "transformer_mv_lv", "assembler", "refractory_furnace", "mv_quarry", "fermenter"}
    for _, id in ipairs(ids) do
        local definition = assert(l.multiblock.get_definition(id), id)
        local inputs = {definition.controller, P .. "wrench"}
        for _, cell in ipairs(definition.cells) do
            if cell.symbol.role ~= "air" then inputs[#inputs+1] = cell.symbol.nodes end
        end
        graph[#graph+1] = {kind="formation", inputs=inputs, output="@" .. id, count=1}
    end
    for _, row in ipairs({
        {"@LV", {P .. "solid_generator", P .. "cable_lv", "default:coal_lump"}},
        {"@LV", {"@transformer_mv_lv", "@MV", P .. "cable_lv"}},
        {"@MV", {"@coal_power_plant", P .. "cable_mv", "default:coal_lump", "@water"}},
        {"@water", {"bucket:bucket_empty"}},
        {"@water", {P .. "brass_pipe", P .. "water_pump_lv", "@LV"}},
    }) do graph[#graph+1] = {kind="infrastructure", output=row[1], inputs=row[2], count=1} end
    for _, row in ipairs(recipes.fermenting) do
        graph[#graph+1] = {kind="fermenter", inputs={row.input,"@water"}, output="@ethanol",
            count=row.fluid_output.amount, infrastructure={"@fermenter","@LV"}, work={energy=row.energy}}
    end
    edge("filler",{P .. "empty_fuel_canister","@ethanol"},P .. "ethanol_canister",{P .. "fluid_filler","@LV"})
    graph[#graph+1] = {kind="refuel",output="@biofuel_tools",
        inputs={P .. "drill_t2",P .. "chainsaw_t2",P .. "ethanol_canister"},count=1}

    local function closure(excluded, excluded_outputs)
        local have, proof = table.copy(seed), {}
        local updated
        local function available(input)
            if type(input) == "table" then
                for _, option in ipairs(input) do if available(option) then return true end end
                return false
            end
            if have[input] then return true end
            if input:sub(1,6) ~= "group:" then return false end
            for name in pairs(have) do
                local ok = true
                for group in input:sub(7):gmatch("[^,]+") do
                    if core.get_item_group(name, group) == 0 then ok = false; break end
                end
                if ok then return true end
            end
            return false
        end
        local function ready(inputs)
            for _, input in pairs(inputs or {}) do if not available(input) then return false end end
            return true
        end
        repeat
            updated = false
            for i, recipe in ipairs(graph) do
                if not excluded[recipe.kind] and not (excluded_outputs and excluded_outputs[recipe.output])
                    and not have[recipe.output]
                    and ready(recipe.inputs) and ready(recipe.infrastructure) then
                    have[recipe.output], proof[recipe.output], updated = true, i, true
                end
            end
        until not updated
        return have, proof
    end
    local have, proof = closure({})
    local checkpoints = {
        {P .. "forge", P .. "iron_gear", P .. "silver_wire"},
        {"@LV"}, {P .. "constructor", P .. "coal_locomotive", P .. "railway_station_t1",
            P .. "minecart_loader", P .. "minecart_unloader"},
        {"@industrial_sieve"}, {"@industrial_sawmill"},
        {"@coke_oven"}, {"@alloy_furnace"}, {P .. "steel_ingot", P .. "electrum_ingot"},
        {"@coal_power_plant", "@water"}, {P .. "cable_mv", "@transformer_mv_lv"}, {"@assembler"},
        {P .. "rotor", P .. "stator", P .. "basic_control_circuit"},
        {P .. "conveyor_t2", P .. "conveyor_lift_t2"},
        {P .. "drill_t1", P .. "drill_t2", P .. "chainsaw_t1", P .. "chainsaw_t2", "@biofuel_tools"},
        {P .. "ethanol_engine", P .. "biofuel_locomotive", P .. "railway_station_t2"},
        {"@refractory_furnace"}, {P .. "molybdenum_steel_ingot", P .. "cemented_carbide"},
        {P .. "carbide_drill_head"}, {"@mv_quarry", P .. "industrial_drill_bit"},
        {P .. "filter_splitter"}, {P .. "mulched_dirt", P .. "fertilized_dirt", P .. "enriched_dirt"},
    }
    for i, ids_at_step in ipairs(checkpoints) do
        for _, name in ipairs(ids_at_step) do assert(have[name], ("checkpoint %d unreachable: %s"):format(i,name)) end
    end
    local without_assembly = closure({assembler=true})
    assert(without_assembly["@coal_power_plant"] and without_assembly["@assembler"])
    assert(not without_assembly["@fermenter"] and not without_assembly[P .. "fluid_filler"])
    for _, legacy in ipairs({"drill_t3","chainsaw_t3","charging_station"}) do
        assert(not have[P .. legacy] and not core.get_all_craft_recipes(P .. legacy))
    end
    for _, id in ipairs({"drill_t2","chainsaw_t2"}) do
        assert(not l.chargeable.inspect(ItemStack(P .. id)))
    end
    local without_refractory = closure({refractory=true})
    assert(without_refractory["@refractory_furnace"])
    for _, id in ipairs({"molybdenum_ingot","cobalt_dust","tungsten_dust","cemented_carbide"}) do
        assert(not without_refractory[P .. id], "Refractory bypass " .. id)
    end
    local no_constructor = closure({constructor=true})
    assert(not no_constructor[P .. "organic_fertilizer"])
    assert(not no_constructor[P .. "bronze_bushing"] and not no_constructor[P .. "coal_locomotive"])
    assert(not no_constructor[P .. "railway_station_t1"])
    assert(not no_constructor[P .. "railway_station_t2"])
    local tier_two = {[P .. "steel_ingot"] = true, [P .. "coal_coke"] = true, ["@coke_oven"] = true,
        ["@alloy_furnace"] = true, ["@MV"] = true, ["@assembler"] = true,
        ["@ethanol"] = true, [P .. "ethanol_engine"] = true}
    local tier_one = closure({coke = true, alloy = true, assembler = true, refractory = true,
        fermenter = true, filler = true}, tier_two)
    assert(tier_one[P .. "coal_locomotive"] and tier_one[P .. "bronze_bushing"] and tier_one["@LV"])
    assert(tier_one[P .. "railway_station_t1"])
    assert(tier_one[P .. "minecart_loader"] and tier_one[P .. "minecart_unloader"])
    for unavailable in pairs(tier_two) do
        assert(not tier_one[unavailable], unavailable)
    end
    assert(not tier_one[P .. "biofuel_locomotive"])
    assert(not tier_one[P .. "railway_station_t2"])
    local coal_recipe = {P .. "iron_plate", P .. "iron_rod", P .. "iron_plate",
        P .. "industrial_casing", "default:furnace", P .. "industrial_casing",
        P .. "bronze_bushing", P .. "iron_gear", P .. "bronze_bushing"}
    local coal_crafts = core.get_all_craft_recipes(P .. "coal_locomotive")
    assert(#coal_crafts == 1 and coal_crafts[1].method == "normal" and coal_crafts[1].width == 3)
    assert(coal_crafts[1].output == P .. "coal_locomotive")
    for i, name in ipairs(coal_recipe) do assert(coal_crafts[1].items[i] == name, name) end
    local station = P .. "railway_station_t1"
    local station_recipe = {P .. "iron_plate", P .. "iron_gear", P .. "iron_plate",
        P .. "industrial_casing", "default:chest", P .. "industrial_casing",
        P .. "iron_plate", P .. "bronze_bushing", P .. "iron_plate"}
    local station_crafts = core.get_all_craft_recipes(station)
    assert(#station_crafts == 1 and station_crafts[1].method == "normal" and station_crafts[1].width == 3)
    assert(station_crafts[1].output == station)
    for i, name in ipairs(station_recipe) do assert(station_crafts[1].items[i] == name, name) end
    local station_t2 = P .. "railway_station_t2"
    local station_t2_recipe = {P .. "reinforced_plate", P .. "brass_tube", P .. "reinforced_plate",
        P .. "bearing", station, P .. "steel_impeller",
        P .. "reinforced_plate", P .. "fluid_tank", P .. "reinforced_plate"}
    local station_t2_crafts = core.get_all_craft_recipes(station_t2)
    assert(#station_t2_crafts == 1 and station_t2_crafts[1].method == "normal" and station_t2_crafts[1].width == 3)
    assert(station_t2_crafts[1].output == station_t2)
    for i, name in ipairs(station_t2_recipe) do assert(station_t2_crafts[1].items[i] == name, name) end
    local basic_components = {}
    for _, row in ipairs(recipes.forging) do basic_components[ItemStack(row.output):get_name()] = true end
    for _, row in ipairs(recipes.constructing) do
        local product = ItemStack(row.output):get_name()
        if not basic_components[product] then
            assert(not no_constructor[product], "Constructor-exclusive bypass " .. product)
            assert(not core.get_all_craft_recipes(product), "ordinary Constructor-exclusive bypass " .. product)
        end
    end
    for _, row in ipairs(recipes.assembling) do
        assert(not without_assembly[ItemStack(row.output):get_name()], "Assembler bypass " .. row.id)
    end
    local carbide = recipes.get_refractory("cemented_carbide")
    assert(carbide.input_b.items[1] == P .. "cobalt_dust")
    assert(core.safe_file_write(core.get_worldpath() .. "/progression.json",
        core.write_json({natural=seed, edges=graph, proof=proof}, true)))
    core.log("action", ("AGRICULTURE TEST progression 20 checkpoints, %d recipe/infrastructure edges"):format(#graph))
end
