local S = core.get_translator("luantorio")
local recipes = luantorio.recipes
local prefix = "luantorio:"

local materials = {
    molybdenum_concentrate = S("Molybdenum Concentrate"),
    cobalt_concentrate = S("Cobalt Concentrate"),
    tungsten_concentrate = S("Tungsten Concentrate"),
    molybdenum_ingot = S("Molybdenum Ingot"),
    cobalt_dust = S("Cobalt Dust"),
    cobalt_ingot = S("Cobalt Ingot"),
    tungsten_dust = S("Tungsten Dust"),
    tungsten_ingot = S("Tungsten Ingot"),
    tungsten_carbide_powder = S("Tungsten Carbide Powder"),
    cemented_carbide = S("Cemented Carbide"),
    molybdenum_steel_plate = S("Molybdenum Steel Plate"),
    molybdenum_steel_shaft = S("Molybdenum Steel Shaft"),
    molybdenum_steel_gear = S("Molybdenum Steel Gear"),
    tungsten_rod = S("Tungsten Rod"),
    tungsten_wire = S("Tungsten Wire"),
    carbide_cutting_insert = S("Carbide Cutting Insert"),
    heavy_duty_bearing = S("Heavy-Duty Bearing"),
    tungsten_heating_element = S("Tungsten Heating Element"),
    molybdenum_steel_ingot = S("Molybdenum Steel Ingot"),
    molybdenite_lump = S("Molybdenite Lump"),
    crushed_molybdenite = S("Crushed Molybdenite"),
    cobaltite_lump = S("Cobaltite Lump"),
    crushed_cobaltite = S("Crushed Cobaltite"),
    wolframite_lump = S("Wolframite Lump"),
    crushed_wolframite = S("Crushed Wolframite"),
}
for id, description in pairs(materials) do
    core.register_craftitem(prefix .. id, {description = description, inventory_image = "luantorio_" .. id .. ".png"})
end

local function deposit(mineral, metal, label, reference, scarcity, cluster, ceiling, energy)
    local ore, lump = prefix .. "stone_with_" .. mineral, prefix .. mineral .. "_lump"
    local crushed, concentrate = prefix .. "crushed_" .. mineral, metal .. "_concentrate"
    local rock = core.registered_nodes["default:stone_with_" .. reference]
    if rock then
        core.register_node(ore, {
            description = label, tiles = {"default_stone.png^luantorio_mineral_" .. mineral .. ".png"},
            groups = table.copy(rock.groups), sounds = rock.sounds, drop = lump,
        })
        core.register_ore({ore_type = "scatter", ore = ore, wherein = "default:stone",
            clust_scarcity = scarcity, clust_num_ores = cluster, clust_size = 3, y_min = -31000, y_max = ceiling})
        recipes.register_crushing(ore, {output = crushed, energy = energy})
    end
    recipes.register_crushing(lump, {output = crushed, energy = energy})
    if not core.registered_items["default:gravel"] then return end
    recipes.register_sieving({id = mineral .. "_sieving", label = materials[concentrate], input = crushed,
        input_count = 1, output = prefix .. concentrate .. " 2", byproduct = "default:gravel", energy = 120})
end
deposit("molybdenite", "molybdenum", S("Molybdenite Ore"), "gold", 2744, 6, -256, 360)
deposit("cobaltite", "cobalt", S("Cobaltite Ore"), "gold", 4096, 5, -384, 360)
deposit("wolframite", "tungsten", S("Wolframite Ore"), "diamond", 5832, 4, -512, 480)

local function ingredient(item, count)
    return {items = {prefix .. item}, count = count}
end

local function refractory(id, label, a, b, output, energy)
    recipes.register_refractory({id = id, label = label, input_a = a, input_b = b, output = prefix .. output, energy = energy})
end
refractory("molybdenum_reduction", S("Molybdenum Reduction"), ingredient("molybdenum_concentrate", 2),
    ingredient("coal_coke", 1), "molybdenum_ingot 2", 1600)
refractory("cobalt_reduction", S("Cobalt Reduction"), ingredient("cobalt_concentrate", 2),
    ingredient("coal_coke", 1), "cobalt_dust 2", 1280)
refractory("tungsten_reduction", S("Tungsten Reduction"), ingredient("tungsten_concentrate", 2),
    ingredient("coal_coke", 1), "tungsten_dust 2", 2400)
refractory("tungsten_sintering", S("Tungsten Sintering"), ingredient("tungsten_dust", 1), nil, "tungsten_ingot", 960)
refractory("tungsten_carbide", S("Tungsten Carbide"), ingredient("tungsten_dust", 2),
    ingredient("coal_dust", 1), "tungsten_carbide_powder 2", 1600)
refractory("cemented_carbide", materials.cemented_carbide, ingredient("tungsten_carbide_powder", 8),
    ingredient("cobalt_dust", 1), "cemented_carbide 8", 3200)

recipes.register_smelting(prefix .. "cobalt_dust", {output = prefix .. "cobalt_ingot", energy = 320})
recipes.register_alloying({id = "molybdenum_steel", label = materials.molybdenum_steel_ingot,
    input_a = ingredient("steel_ingot", 8), input_b = ingredient("molybdenum_ingot", 1),
    output = prefix .. "molybdenum_steel_ingot 9", energy = 2400})

local function construct(id, input, count, yield, energy)
    recipes.register_constructing({id = id, label = materials[id], input = prefix .. input, input_count = count,
        output = prefix .. id .. " " .. yield, energy = energy})
end
construct("molybdenum_steel_plate", "molybdenum_steel_ingot", 2, 1, 480)
construct("molybdenum_steel_shaft", "molybdenum_steel_ingot", 1, 2, 320)
construct("molybdenum_steel_gear", "molybdenum_steel_ingot", 2, 2, 480)
construct("tungsten_rod", "tungsten_ingot", 1, 2, 480)
construct("tungsten_wire", "tungsten_ingot", 1, 4, 640)
construct("carbide_cutting_insert", "cemented_carbide", 1, 2, 480)

local function assemble(id, a, b, yield, energy)
    recipes.register_assembling({id = id, label = core.registered_items[prefix .. id].description,
        input_a = a, input_b = b, output = prefix .. id .. " " .. yield, energy = energy})
end
assemble("heavy_duty_bearing", ingredient("molybdenum_steel_shaft", 1), ingredient("bronze_bushing", 1), 2, 960)
assemble("tungsten_heating_element", ingredient("tungsten_wire", 2), ingredient("insulating_substrate", 1), 1, 1280)
assemble("carbide_drill_head", ingredient("steel_drill_head", 1), ingredient("carbide_cutting_insert", 3), 1, 960)
