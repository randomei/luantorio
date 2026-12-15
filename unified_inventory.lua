local ui = unified_inventory
if not ui or not ui.register_craft_type or not ui.register_craft then return end

local S = core.get_translator("luantorio")
local recipes, fluids = luantorio.recipes, luantorio.fluids
local containers = luantorio.fluid_containers
local multiple_outputs = (ui.version or 1) >= 6
local machines = {
    forging = {S("Forge"), "forge", "forge"},
    constructing = {S("Electric Constructor"), "constructor_front", "constructor"},
    crushing = {S("Electric Crusher"), "crusher_front", "electric_crusher"},
    smelting = {S("Electric Smelter"), "smelter_front", "electric_smelter"},
    sieving = {S("Industrial Sieve"), "industrial_sieve_front", "sieve_controller"},
    sawing = {S("Industrial Sawmill"), "industrial_sawmill_front", "sawmill_controller"},
    coking = {S("Coke Oven"), "coke_oven_front", "coke_oven_controller"},
    alloying = {S("Advanced Alloy Furnace"), "alloy_furnace_front", "alloy_furnace_controller", 2},
    assembling = {S("MV Assembler"), "assembler_front", "assembler_controller", 2},
    refractory = {S("Refractory Furnace"), "refractory_furnace_front", "refractory_furnace_controller", 2},
    fermenting = {S("Fermenter"), "fermenter_front", "fermenter_controller"},
    filling = {S("Fluid Fill"), "fluid_filler_front", "fluid_filler"},
    draining = {S("Fluid Drain"), "fluid_filler_front", "fluid_filler"},
}
local types = {}

local function quantity(name, count)
    return count == 1 and name or name .. " " .. count
end

local function registered(items)
    for _, item in ipairs(items) do
        if not core.registered_items[ItemStack(item):get_name()] then return false end
    end
    return true
end

local function add(family, items, outputs, variant, details)
    if not registered(items) or not registered(outputs) then return end
    if #outputs == 0 and not multiple_outputs then return end
    local machine = machines[family]
    local craft_type = "luantorio_" .. family .. (variant and "_" .. variant or "")
    local width = machine[4] or 1
    if not types[craft_type] then
        ui.register_craft_type(craft_type, {
            description = details and machine[1] .. "\n" .. details or machine[1],
            icon = "luantorio_" .. machine[2] .. ".png",
            width = width, height = 1, uses_crafting_grid = false,
        })
        if ui.register_crafting_tool then ui.register_crafting_tool(craft_type, "luantorio:" .. machine[3]) end
        types[craft_type] = true
    end
    if multiple_outputs then
        ui.register_craft({type = craft_type, items = items, output = outputs, width = width})
    else
        -- Earlier versions accept a single output string per guide entry.
        for _, output in ipairs(outputs) do
            ui.register_craft({type = craft_type, items = table.copy(items), output = output, width = width})
        end
    end
end

local function add_two_inputs(family, row)
    for _, a in ipairs(row.input_a.items) do
        local first = quantity(a, row.input_a.count)
        if row.input_b then
            for _, b in ipairs(row.input_b.items) do
                add(family, {first, quantity(b, row.input_b.count)}, {row.output})
            end
        else
            add(family, {first}, {row.output})
        end
    end
end

local function add_liquid_recipes()
    for _, row in ipairs(recipes.coking) do
        local product = row.fluid_output
        add("coking", {quantity(row.input, row.input_count)}, {row.output},
            product.fluid_id .. "_" .. product.amount,
            S("+@1 L @2", product.amount, fluids.get_fluid(product.fluid_id).description))
    end
    for _, row in ipairs(recipes.fermenting) do
        local input, product = row.fluid_input, row.fluid_output
        add("fermenting", {quantity(row.input, row.input_count)}, {row.byproduct},
            input.fluid_id .. "_" .. input.amount .. "_" .. product.fluid_id .. "_" .. product.amount,
            S("@1L H₂O → @2L EtOH", input.amount, product.amount))
    end
end

-- This runs after Luantorio resolves group recipes and before Unified Inventory indexes usages.
core.register_on_mods_loaded(function()
    for _, family in ipairs({"forging", "constructing", "sieving"}) do
        for _, row in ipairs(recipes[family]) do
            add(family, {quantity(row.input, row.input_count)}, {row.output, row.byproduct})
        end
    end
    for _, family in ipairs({"alloying", "assembling", "refractory"}) do
        for _, row in ipairs(recipes[family]) do add_two_inputs(family, row) end
    end
    add_liquid_recipes()

    local names = {}
    for name in pairs(core.registered_items) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local crushing = recipes.get_crushing(name)
        if crushing then add("crushing", {quantity(name, crushing.input_count)}, {crushing.output}) end
        local smelting = recipes.smelting[name]
        if smelting then add("smelting", {name}, {smelting.output}) end
        local sawing = recipes.get_sawing_by_input(name)
        if sawing then
            local outputs = {sawing.outputs.product}
            for _, role in ipairs({"sawdust", "bark"}) do
                if sawing.outputs[role] then outputs[#outputs + 1] = sawing.outputs[role] end
            end
            add("sawing", {quantity(name, sawing.input_count)}, outputs)
        end

        local container = containers.inspect(ItemStack(name))
        if container and container.capacity <= 50 then
            local variant = container.fluid .. "_" .. container.capacity
            local fluid = fluids.get_fluid(container.fluid).description
            add("draining", {name}, {container.empty}, variant, S("+@1 L @2", container.capacity, fluid))
            if not container.drain_only then
                add("filling", {container.empty}, {name}, variant, S("−@1 L @2", container.capacity, fluid))
            end
        end
    end
end)
