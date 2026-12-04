local S = core.get_translator("luantorio")
local recipes = luantorio.recipes
local has_default_stone = core.registered_nodes["default:stone"] ~= nil
local stone_texture = has_default_stone and "default_stone.png" or "[fill:16x16:#68686c"

local metals = {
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
}

for _, metal in ipairs(metals) do
    local ore = "luantorio:stone_with_" .. metal.name
    local lump = "luantorio:" .. metal.name .. "_lump"
    local ingot = "luantorio:" .. metal.name .. "_ingot"
    local dust = "luantorio:" .. metal.name .. "_dust"

    core.register_node(ore, {
        description = metal.ore,
        tiles = {stone_texture .. "^luantorio_mineral_" .. metal.name .. ".png"},
        groups = {cracky = 2},
        drop = lump,
    })
    if has_default_stone then
        core.register_ore({
            ore_type = "scatter",
            ore = ore,
            wherein = "default:stone",
            clust_scarcity = metal.scarcity,
            clust_num_ores = metal.cluster,
            clust_size = 3,
            y_max = metal.y_max,
            y_min = metal.y_min,
        })
    end

    for _, kind in ipairs({"lump", "ingot", "dust"}) do
        core.register_craftitem("luantorio:" .. metal.name .. "_" .. kind, {
            description = metal[kind],
            inventory_image = "luantorio_" .. metal.name .. "_" .. kind .. ".png",
        })
    end

    for _, input in ipairs({lump, dust}) do
        core.register_craft({type = "cooking", recipe = input, output = ingot, cooktime = metal.smelting / 40})
        recipes.register_smelting(input, {output = ingot, energy = metal.smelting})
    end
    for _, input in ipairs({ore, lump}) do
        recipes.register_crushing(input, {output = dust .. " 2", energy = metal.crushing})
    end
end
