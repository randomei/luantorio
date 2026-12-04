local S = core.get_translator("luantorio")
local recipes = {crushing = {}, smelting = {}, constructing = {}, constructing_by_id = {}}
luantorio.recipes = recipes

local function register(registry, input, def, default_energy)
    local energy = def.energy or default_energy
    assert(type(energy) == "number" and energy > 0 and energy % 1 == 0,
        "Machine recipe energy must be a positive integer")
    registry[input] = {output = def.output, energy = energy}
end

function recipes.register_crushing(input, def)
    register(recipes.crushing, input, def, 180)
end

function recipes.register_smelting(input, def)
    register(recipes.smelting, input, def, 120)
end

function recipes.get_crushing(name)
    return recipes.crushing[name]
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
}

for metal, description in pairs(dusts) do
    local suffix = metal .. "_dust"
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

local metals = {
    {name = "iron", ingot = "steel", crushing = 180, smelting = 120},
    {name = "copper", ingot = "copper", crushing = 180, smelting = 120},
    {name = "gold", ingot = "gold", crushing = 240, smelting = 160},
    {name = "tin", ingot = "tin", crushing = 180, smelting = 120},
}
for _, metal in ipairs(metals) do
    local dust = "luantorio:" .. metal.name .. "_dust"
    add_crushing("default:stone_with_" .. metal.name, dust .. " 2", metal.crushing)
    add_crushing("default:" .. metal.name .. "_lump", dust .. " 2", metal.crushing)

    local ingot = "default:" .. metal.ingot .. "_ingot"
    if core.registered_items[ingot] then
        recipes.register_smelting(dust, {output = ingot, energy = metal.smelting})
        core.register_craft({type = "cooking", recipe = dust, output = ingot, cooktime = metal.smelting / 40})
    end
end
