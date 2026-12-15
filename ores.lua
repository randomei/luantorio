local S = core.get_translator("luantorio")
local recipes = luantorio.recipes
local has_default_stone = core.registered_nodes["default:stone"] ~= nil
local stone_texture = has_default_stone and "default_stone.png" or "[fill:16x16:#68686c"

local minerals = {
    {
        name = "lead", ore = S("Lead Ore"), lump = S("Lead Lump"),
        ingot = S("Lead Ingot"), dust = S("Lead Dust"),
        scarcity = 10 ^ 3, cluster = 5, y_max = -16, y_min = -2048, crushing = 180, smelting = 120,
    },
    {
        name = "silver", ore = S("Silver Ore"), lump = S("Silver Lump"),
        ingot = S("Silver Ingot"), dust = S("Silver Dust"),
        scarcity = 14 ^ 3, cluster = 4, y_max = -64, y_min = -31000, crushing = 240, smelting = 160,
    },
    {
        name = "zinc", ore = S("Zinc Ore"), lump = S("Zinc Lump"),
        ingot = S("Zinc Ingot"), dust = S("Zinc Dust"),
        scarcity = 11 ^ 3, cluster = 5, y_max = -16, y_min = -4096, crushing = 180, smelting = 120,
    },
    {
        name = "saltpeter", ore = S("Saltpeter Ore"), lump = S("Saltpeter Lump"),
        dust = S("Saltpeter Dust"),
        scarcity = 10 ^ 3, cluster = 5, y_max = -8, y_min = -512, crushing = 120,
    },
    {
        name = "sulfur", ore = S("Sulfur Ore"), lump = S("Sulfur Lump"),
        dust = S("Sulfur Dust"),
        scarcity = 12 ^ 3, cluster = 5, y_max = -32, y_min = -2048, crushing = 120,
    },
}

local function register_material(name, description)
    core.register_craftitem("luantorio:" .. name, {
        description = description,
        inventory_image = "luantorio_" .. name .. ".png",
    })
end

local function register_smelting(input, output, energy)
    core.register_craft({type = "cooking", recipe = input, output = output, cooktime = energy / 40})
    recipes.register_smelting(input, {output = output, energy = energy})
end

for _, mineral in ipairs(minerals) do
    local ore = "luantorio:stone_with_" .. mineral.name
    local lump = "luantorio:" .. mineral.name .. "_lump"
    local dust = "luantorio:" .. mineral.name .. "_dust"

    core.register_node(ore, {
        description = mineral.ore,
        tiles = {stone_texture .. "^luantorio_mineral_" .. mineral.name .. ".png"},
        groups = {cracky = 2},
        drop = lump,
    })
    if has_default_stone then
        core.register_ore({
            ore_type = "scatter",
            ore = ore,
            wherein = "default:stone",
            clust_scarcity = mineral.scarcity,
            clust_num_ores = mineral.cluster,
            clust_size = 3,
            y_max = mineral.y_max,
            y_min = mineral.y_min,
        })
    end

    register_material(mineral.name .. "_lump", mineral.lump)
    register_material(mineral.name .. "_dust", mineral.dust)
    if mineral.ingot then
        local ingot = "luantorio:" .. mineral.name .. "_ingot"
        register_material(mineral.name .. "_ingot", mineral.ingot)
        register_smelting(lump, ingot, mineral.smelting)
        register_smelting(dust, ingot, mineral.smelting)
    end

    local crushed = mineral.ingot and "luantorio:crushed_" .. mineral.name .. "_ore" or dust .. " 2"
    for _, input in ipairs({ore, lump}) do
        recipes.register_crushing(input, {output = crushed, energy = mineral.crushing})
    end
end

register_material("brass_blend", S("Brass Blend"))
register_material("brass_ingot", S("Brass Ingot"))
core.register_craft({
    type = "shapeless",
    output = "luantorio:brass_blend 2",
    recipe = {"luantorio:zinc_dust", "luantorio:copper_dust"},
})
register_smelting("luantorio:brass_blend", "luantorio:brass_ingot", 160)

register_material("steel_ingot", S("Steel Ingot"))
register_material("electrum_ingot", S("Electrum Ingot"))
register_material("solder_ingot", S("Solder Ingot"))
register_material("coal_coke", S("Coal Coke"))
register_material("refractory_mix", S("Refractory Mix"))
register_material("refractory_brick", S("Refractory Brick"))
