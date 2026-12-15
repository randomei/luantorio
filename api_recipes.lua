local S = core.get_translator("luantorio")
local grouped = dofile(core.get_modpath("luantorio") .. "/api_group_recipes.lua")
local recipes = {smelting = {}, constructing = {}, constructing_by_id = {},
    forging = {}, forging_by_id = {}, coking = {}, alloying = {}}
local coking_by_id, coking_by_input = {}, {}
local alloying_by_id = {}
luantorio.recipes = recipes

local function register(registry, input, def, default_energy)
    local energy = def.energy or default_energy
    assert(type(energy) == "number" and energy > 0 and energy % 1 == 0,
        "Machine recipe energy must be a positive integer")
    registry[input] = {output = def.output, energy = energy}
end

function recipes.register_smelting(input, def)
    register(recipes.smelting, input, def, 120)
end

function recipes.register_constructing(def)
    assert(type(def.id) == "string" and def.id ~= "" and not recipes.constructing_by_id[def.id],
        "Constructor recipes need a unique ID")
    assert(type(def.input_count) == "number" and def.input_count > 0 and def.input_count % 1 == 0,
        "Constructor recipe input count must be a positive integer")
    assert(type(def.energy) == "number" and def.energy > 0 and def.energy % 1 == 0,
        "Machine recipe energy must be a positive integer")
    table.insert(recipes.constructing, def)
    recipes.constructing_by_id[def.id] = def
end

function recipes.get_constructing(id)
    return recipes.constructing_by_id[id]
end

function recipes.register_forging(def)
    assert(type(def) == "table", "Forge recipe must be a table")
    assert(type(def.id) == "string" and def.id:match("^[%w_:%-%.]+$") and not recipes.forging_by_id[def.id],
        "Forge recipes need a valid, unique ID")
    assert(type(def.label) == "string" and def.label ~= "", "Forge recipes need a display label")
    assert(type(def.input) == "string" and core.registered_items[def.input],
        "Forge recipes need a registered input item")
    assert(type(def.input_count) == "number" and def.input_count % 1 == 0 and def.input_count >= 1
        and def.input_count <= ItemStack(def.input):get_stack_max(), "Forge input must fit in one slot")
    assert(type(def.output) == "string", "Forge output must be an item string")
    local output = ItemStack(def.output)
    assert(not output:is_empty() and core.registered_items[output:get_name()]
        and output:get_count() <= output:get_stack_max(), "Forge output must be registered and fit in one slot")
    assert(type(def.time) == "number" and def.time > 0 and def.time < math.huge,
        "Forge recipes need a finite positive duration")

    table.insert(recipes.forging, def)
    recipes.forging_by_id[def.id] = def
end

function recipes.get_forging(id)
    return recipes.forging_by_id[id]
end

function recipes.register_coking(def)
    assert(type(def) == "table" and type(def.id) == "string" and def.id:match("^[%w_:%-.]+$")
        and not coking_by_id[def.id], "Coking recipes need a valid, unique ID")
    assert(type(def.label) == "string" and def.label ~= "", "Coking recipes need a display label")
    assert(type(def.input) == "string" and core.registered_items[def.input] and not coking_by_input[def.input],
        "Coking recipes need a unique registered ingredient")
    local fluids = luantorio.fluids
    assert(fluids.integer(def.input_count, 1, ItemStack(def.input):get_stack_max()),
        "Coking ingredients must fit in one slot")
    assert(type(def.output) == "string", "Coking output must be an item string")
    local output = ItemStack(def.output)
    assert(not output:is_empty() and core.registered_items[output:get_name()]
        and output:get_count() <= output:get_stack_max(), "Coking output must be registered and fit in one slot")
    local liquid = def.fluid_output
    assert(type(liquid) == "table" and liquid.fluid_id == "creosote" and fluids.get_fluid(liquid.fluid_id)
        and fluids.integer(liquid.amount, 1, 50), "Coking fluid must fit the Creosote tank")
    assert(type(def.time) == "number" and def.time > 0 and def.time < math.huge,
        "Coking recipes need a finite positive duration")
    assert(def.allow_custom_input == nil or type(def.allow_custom_input) == "boolean",
        "Coking custom ingredient support must be explicit")

    local recipe = table.copy(def)
    recipe.output = output:to_string()
    recipe.signature = core.write_json({
        recipe.input, recipe.input_count, recipe.output, liquid.fluid_id, liquid.amount, recipe.time,
        recipe.allow_custom_input == true,
    })
    coking_by_id[recipe.id], coking_by_input[recipe.input] = recipe, recipe
    recipes.coking[#recipes.coking + 1] = table.copy(recipe)
end

function recipes.get_coking(id)
    return coking_by_id[id] and table.copy(coking_by_id[id])
end

function recipes.get_coking_for_input(name)
    return coking_by_input[name] and table.copy(coking_by_input[name])
end

local function two_input_ingredient(ingredient, role)
    assert(type(ingredient) == "table" and type(ingredient.items) == "table" and #ingredient.items > 0,
        role .. " needs registered alternatives")
    local seen, items, ordered = {}, {}, {}
    for i, name in ipairs(ingredient.items) do
        assert(type(name) == "string" and core.registered_items[name] and not seen[name],
            role .. " alternatives must be registered and unique")
        assert(luantorio.fluids.integer(ingredient.count, 1, ItemStack(name):get_stack_max()),
            role .. " count must fit in one slot")
        seen[name], items[i], ordered[i] = true, name, name
    end
    for index in pairs(ingredient.items) do
        assert(luantorio.fluids.integer(index, 1, #items), role .. " alternatives must be a dense array")
    end
    table.sort(ordered)
    return {items = items, count = ingredient.count}, ordered
end

local function two_input_recipe(def, index, kind, max_energy, optional_b)
    assert(type(def) == "table" and type(def.id) == "string" and def.id:match("^[%w_:%-.]+$")
        and not index[def.id], kind .. " recipes need a valid, unique ID")
    assert(type(def.label) == "string" and def.label ~= "", kind .. " recipes need a display label")
    assert(type(def.output) == "string" or type(def.output) == "table"
        or type(def.output) == "userdata", kind .. " recipes need an ItemStack output")
    local output = ItemStack(def.output)
    assert(not output:is_empty() and core.registered_items[output:get_name()]
        and output:get_count() <= output:get_stack_max(), kind .. " output must be registered and fit in one slot")
    assert(luantorio.fluids.integer(def.energy, 1, max_energy), kind .. " recipe energy must be a positive integer")
    local a, ordered_a = two_input_ingredient(def.input_a, kind .. " Input A")
    local b, ordered_b
    if not optional_b or def.input_b ~= nil then
        b, ordered_b = two_input_ingredient(def.input_b, kind .. " Input B")
    end
    local recipe = {
        id = def.id, label = def.label, input_a = a, input_b = b, energy = def.energy, output = output:to_string(),
    }
    recipe.signature = core.write_json({recipe.id, ordered_a, a.count, ordered_b or false, b and b.count or 0, recipe.output, recipe.energy})
    return recipe
end

function recipes.register_alloying(def)
    local recipe = two_input_recipe(def, alloying_by_id, "Alloy")
    alloying_by_id[recipe.id] = recipe
    recipes.alloying[#recipes.alloying + 1] = table.copy(recipe)
end

function recipes.get_alloying(id)
    return alloying_by_id[id] and table.copy(alloying_by_id[id])
end

local assembling, assembling_by_id = {}, {}
local sieving, sieving_by_id, sieving_by_input = {}, {}, {}

-- ItemStack serialization can order metadata keys arbitrarily.
local function stack_signature(stack)
    local fields = stack:get_meta():to_table().fields
    local ordered = {}
    for key in pairs(fields) do ordered[#ordered + 1] = key end
    table.sort(ordered)
    for i, key in ipairs(ordered) do ordered[i] = {key, fields[key]} end
    return {stack:get_name(), stack:get_count(), stack:get_wear(), ordered}
end

local function validate_output_count(value, stack, kind)
    local count
    if type(value) == "string" then
        local token = value:match("^%s*%S+%s+(%S+)")
        if token then count = tonumber(token) or false end
    elseif type(value) == "table" then
        count = value.count
    end
    assert(count == nil or count == stack:get_count(), "Invalid " .. kind .. " output count")
end

local function recipe_output(value, kind)
    assert(type(value) == "string" or type(value) == "table" or type(value) == "userdata",
        kind .. " requires an ItemStack output")
    local stack = ItemStack(value)
    assert(not stack:is_empty() and core.registered_items[stack:get_name()]
        and stack:get_count() <= stack:get_stack_max(), kind .. " output must be registered and fit in one slot")
    validate_output_count(value, stack, kind)
    return stack
end

local function group_recipe(input, input_count, energy, priority)
    local group = grouped.validate_selector(input)
    assert(grouped.integer(input_count, 1, 65535), "Recipe input count must be a positive stack quantity")
    assert(grouped.integer(energy, 1, 2147483647), "Recipe energy must be a positive integer")
    assert(grouped.integer(priority, -2147483648, 2147483647), "Recipe priority must be an integer")
    return {input = input, input_count = input_count, energy = energy, priority = priority}, group
end

local crushing = {}
local crusher_index = grouped.new("Crusher", function(def, input)
    if def.input_count > ItemStack(input):get_stack_max() then
        return nil, "required input quantity exceeds one slot"
    end
    if def.allow_worn_input and core.registered_items[input].type ~= "tool" then
        return nil, "worn-input policy requires an exact tool"
    end
    local output = ItemStack(def.output)
    if output:is_empty() or not core.registered_items[output:get_name()] or output:get_count() > output:get_stack_max() then
        return nil, "output no longer fits one slot or is unavailable"
    end
    local recipe = table.copy(def)
    recipe.input, recipe.output = input, output:to_string()
    -- Keep the historical plain, single-input key for saved Crushers.
    if recipe.input_count == 1 and not recipe.allow_worn_input and luantorio.storage.is_plain_stack(output) then
        recipe.signature = input .. "|" .. recipe.energy .. "|" .. recipe.output
    else
        recipe.signature = core.write_json({input, recipe.input_count, recipe.energy, stack_signature(output),
            recipe.allow_worn_input})
    end
    return recipe
end)

function recipes.register_crushing(input, def)
    assert(type(def) == "table", "Expected a Crusher recipe")
    local recipe, group = group_recipe(input, def.input_count == nil and 1 or def.input_count,
        def.energy == nil and 180 or def.energy, def.priority == nil and 0 or def.priority)
    assert(def.allow_worn_input == nil or type(def.allow_worn_input) == "boolean",
        "Crusher worn-input policy must be a boolean")
    assert(not def.allow_worn_input or not group, "Crusher worn-input policy requires an exact tool")
    recipe.allow_worn_input = def.allow_worn_input == true
    recipe.output = recipe_output(def.output, "Crusher recipe"):to_string()
    crusher_index.add(recipe, true)
    crushing[input] = recipe
end

function recipes.get_crushing(name)
    return crusher_index.lookup(name)
end

local sawing, sawing_by_id = {}, {}
local saw_outputs = {"product", "sawdust", "bark"}

local function resolve_craft_output(spec, input)
    if core.get_item_group(input, "tree") <= 0 then return nil, "craft_result requires a tree input" end
    local result, remaining = core.get_craft_result({method = "normal", width = 1, items = {ItemStack(input)}})
    local stack = result.item
    if stack:is_empty() then return nil, "no ordinary one-log craft; register an exact Sawing recipe to opt in" end
    for _, residual in pairs(remaining.items) do
        if not residual:is_empty() then return nil, "ordinary craft returns an input or a replacement" end
    end
    if next(result.replacements) then return nil, "ordinary craft returns replacements" end
    if not core.registered_items[stack:get_name()] or not luantorio.storage.is_plain_stack(stack)
            or core.get_item_group(stack:get_name(), spec.required_group) <= 0 then
        return nil, "ordinary craft must return an unmodified item in group:" .. spec.required_group
    end
    if stack:get_count() ~= 4 then return nil, "ordinary craft must yield four items; register an exact recipe" end
    if spec.count > stack:get_stack_max() then return nil, "resolved output quantity exceeds one slot" end
    stack:set_count(spec.count)
    return stack
end

local saw_index = grouped.new("Sawing", function(def, input)
    if def.input_count > ItemStack(input):get_stack_max() then
        return nil, "required input quantity exceeds one slot"
    end
    local outputs, signature = {}, {}
    for _, role in ipairs(saw_outputs) do
        local spec = def.outputs[role]
        if spec then
            local stack, reason
            if type(spec) == "table" then
                stack, reason = resolve_craft_output(spec, input)
                if not stack then return nil, role .. ": " .. reason end
            else
                stack = ItemStack(spec)
                if stack:is_empty() or not core.registered_items[stack:get_name()]
                        or stack:get_count() > stack:get_stack_max() then
                    return nil, role .. " output no longer fits one slot or is unavailable"
                end
            end
            outputs[role] = stack:to_string()
            signature[#signature + 1] = {role, stack_signature(stack)}
        end
    end
    local recipe = table.copy(def)
    recipe.input, recipe.outputs = input, outputs
    recipe.signature = core.write_json({def.id, input, def.input_count, def.energy, signature})
    return recipe
end)

function recipes.register_sawing(def)
    assert(type(def) == "table" and type(def.id) == "string" and def.id:match("^[%w_:%-.]+$")
        and not sawing_by_id[def.id], "Sawing recipes need a valid, unique ID")
    assert(type(def.label) == "string" and def.label:match("%S"), "Sawing recipes need a display label")
    local recipe = group_recipe(def.input, def.input_count, def.energy, def.priority == nil and 0 or def.priority)
    assert(type(def.outputs) == "table" and def.outputs.product, "Sawing recipes require a product")
    recipe.id, recipe.label, recipe.outputs = def.id, def.label, {}
    for role, value in pairs(def.outputs) do
        assert(table.indexof(saw_outputs, role) ~= -1, "Unsupported Sawing output role: " .. tostring(role))
        if type(value) == "table" and value.resolver ~= nil then
            assert(value.resolver == "craft_result" and grouped.group_name(value.required_group)
                and grouped.integer(value.count, 1, 65535), "Invalid Sawing craft-result output")
            for key in pairs(value) do
                assert(key == "resolver" or key == "required_group" or key == "count",
                    "Unsupported craft-result field: " .. tostring(key))
            end
            recipe.outputs[role] = table.copy(value)
        else
            recipe.outputs[role] = recipe_output(value, "Sawing recipe"):to_string()
        end
    end
    saw_index.add(recipe)
    sawing_by_id[recipe.id] = recipe
    sawing[#sawing + 1] = recipe
end

function recipes.get_sawing(id)
    local recipe = sawing_by_id[id]
    return recipe and table.copy(recipe)
end

function recipes.get_sawing_by_input(name)
    return saw_index.lookup(name)
end

core.register_on_mods_loaded(function()
    local names = {}
    for name in pairs(core.registered_items) do names[#names + 1] = name end
    table.sort(names)
    crusher_index.finalize(names)
    saw_index.finalize(names)
end)

local refractory, refractory_by_id = {}, {}
local function register_processor_recipe(def, index, catalog, kind, optional_b)
    assert(type(def) == "table", kind .. " recipe must be a table")
    assert(type(def.label) == "string" and def.label:match("%S"), kind .. " recipes need a display label")
    local allowed = {id = true, label = true, input_a = true, input_b = true, output = true, energy = true}
    for key in pairs(def) do
        assert(allowed[key], "Unsupported " .. kind .. " recipe field: " .. tostring(key))
    end
    -- Work is stored in signed integer node metadata, independently of buffer size.
    local recipe = two_input_recipe(def, index, kind, 2147483647, optional_b)
    local output = ItemStack(recipe.output)
    validate_output_count(def.output, output, kind)
    local a, b = table.copy(recipe.input_a.items), recipe.input_b and table.copy(recipe.input_b.items) or {}
    table.sort(a)
    table.sort(b)
    local signature = stack_signature(output)
    recipe.signature = core.write_json({
        recipe.id, a, recipe.input_a.count, b, recipe.input_b and recipe.input_b.count or 0, recipe.energy,
        signature[1], signature[2], signature[3], signature[4],
    })
    index[recipe.id] = recipe
    catalog[#catalog + 1] = recipe
end

function recipes.register_assembling(def)
    register_processor_recipe(def, assembling_by_id, assembling, "Assembly", false)
end

function recipes.register_refractory(def)
    register_processor_recipe(def, refractory_by_id, refractory, "Refractory", true)
end

function recipes.get_refractory(id)
    return refractory_by_id[id] and table.copy(refractory_by_id[id])
end

function recipes.get_assembling(id)
    return assembling_by_id[id] and table.copy(assembling_by_id[id])
end

function recipes.register_sieving(def)
    assert(type(def) == "table" and type(def.id) == "string" and def.id:match("^[%w_:%-.]+$")
        and not sieving_by_id[def.id], "Sieving recipes need a valid, unique ID")
    assert(type(def.label) == "string" and def.label:match("%S"), "Sieving recipes need a display label")
    assert(type(def.input) == "string" and core.registered_items[def.input] and not sieving_by_input[def.input],
        "Sieving recipes need a unique registered input item")
    local integer = luantorio.fluids.integer
    assert(integer(def.input_count, 1, ItemStack(def.input):get_stack_max()), "Sieving input must fit in one slot")
    -- The work field is signed integer metadata and independent of buffer size.
    assert(integer(def.energy, 1, 2147483647), "Sieving recipe energy must be a positive integer")
    local output = recipe_output(def.output, "Sieving recipe")
    local byproduct = recipe_output(def.byproduct, "Sieving recipe")
    local recipe = {
        id = def.id, label = def.label, input = def.input, input_count = def.input_count,
        output = output:to_string(), byproduct = byproduct:to_string(), energy = def.energy,
    }
    recipe.signature = core.write_json({
        recipe.id, recipe.input, recipe.input_count, stack_signature(output), stack_signature(byproduct), recipe.energy,
    })
    sieving_by_id[recipe.id], sieving_by_input[recipe.input] = recipe, recipe
    sieving[#sieving + 1] = recipe
end

function recipes.get_sieving(id)
    return sieving_by_id[id] and table.copy(sieving_by_id[id])
end

function recipes.get_sieving_by_input(name)
    return sieving_by_input[name] and table.copy(sieving_by_input[name])
end

-- Keep normal array iteration while preventing catalog edits from reaching the registry.
setmetatable(recipes, {
    __index = function(_, key)
        if key == "refractory" then return table.copy(refractory) end
        if key == "assembling" then return table.copy(assembling) end
        if key == "sieving" then return table.copy(sieving) end
        if key == "crushing" then return table.copy(crushing) end
        if key == "sawing" then return table.copy(sawing) end
    end,
    __newindex = function(self, key, value)
        assert(key ~= "refractory" and key ~= "assembling" and key ~= "sieving" and key ~= "crushing" and key ~= "sawing",
            "The recipe catalog is read-only")
        rawset(self, key, value)
    end,
})

function recipes.get_smelting(name)
    local recipe = recipes.smelting[name]
    if recipe then return recipe end

    local result = core.get_craft_result({method = "cooking", width = 1, items = {ItemStack(name)}})
    if result and not result.item:is_empty() then
        local seconds = result.time > 0 and result.time or 3
        return {output = result.item:to_string(), energy = math.max(80, math.floor(seconds * 40))}
    end
end

local dusts = {
    iron = S("Iron Dust"),
    copper = S("Copper Dust"),
    gold = S("Gold Dust"),
    tin = S("Tin Dust"),
    coal = S("Coal Dust"),
    diamond = S("Diamond Dust"),
}

for metal, description in pairs(dusts) do
    local suffix = metal .. "_dust"
    core.register_craftitem("luantorio:" .. suffix, {
        description = description,
        inventory_image = "luantorio_" .. suffix .. ".png",
    })
end

local crushed_ores = {
    iron = S("Crushed Iron Ore"),
    copper = S("Crushed Copper Ore"),
    tin = S("Crushed Tin Ore"),
    gold = S("Crushed Gold Ore"),
    silver = S("Crushed Silver Ore"),
    lead = S("Crushed Lead Ore"),
    zinc = S("Crushed Zinc Ore"),
}
for metal, description in pairs(crushed_ores) do
    local suffix = "crushed_" .. metal .. "_ore"
    core.register_craftitem("luantorio:" .. suffix, {
        description = description,
        inventory_image = "luantorio_" .. suffix .. ".png",
    })
end

local function add_crushing(input, output, energy)
    local stack = ItemStack(output)
    if core.registered_items[input] and core.registered_items[stack:get_name()] then
        recipes.register_crushing(input, {output = output, energy = energy})
    end
end

add_crushing("default:stone", "default:cobble", 120)
add_crushing("default:cobble", "default:gravel", 120)
add_crushing("default:gravel", "default:sand", 120)
add_crushing("default:coal_lump", "luantorio:coal_dust", 120)
add_crushing("default:diamond", "luantorio:diamond_dust", 240)

local metals = {
    {name = "iron", ingot = "steel", crushing = 180, smelting = 120},
    {name = "copper", ingot = "copper", crushing = 180, smelting = 120},
    {name = "gold", ingot = "gold", crushing = 240, smelting = 160},
    {name = "tin", ingot = "tin", crushing = 180, smelting = 120},
}
for _, metal in ipairs(metals) do
    local dust = "luantorio:" .. metal.name .. "_dust"
    local crushed = "luantorio:crushed_" .. metal.name .. "_ore"
    add_crushing("default:stone_with_" .. metal.name, crushed, metal.crushing)
    add_crushing("default:" .. metal.name .. "_lump", crushed, metal.crushing)

    local ingot = "default:" .. metal.ingot .. "_ingot"
    if core.registered_items[ingot] then
        recipes.register_smelting(dust, {output = ingot, energy = metal.smelting})
        core.register_craft({type = "cooking", recipe = dust, output = ingot, cooktime = metal.smelting / 40})
    end
end
