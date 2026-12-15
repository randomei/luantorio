local S = core.get_translator("luantorio")
local recipes = luantorio.recipes
local prefix = "luantorio:"
local sawdust, bark, mulch = prefix .. "sawdust", prefix .. "bark", prefix .. "mulch"

for id, description in pairs({sawdust = S("Sawdust"), bark = S("Bark"), mulch = S("Mulch")}) do
    core.register_craftitem(prefix .. id, {
        description = description, inventory_image = "luantorio_" .. id .. ".png", stack_max = 99,
    })
end

recipes.register_sawing({
    id = "log_sawing", label = S("Log Sawing"), input = "group:tree", input_count = 1,
    outputs = {
        product = {resolver = "craft_result", required_group = "wood", count = 6},
        sawdust = sawdust, bark = bark,
    },
    energy = 180,
})
if core.registered_items["default:stick"] then
    recipes.register_sawing({
        id = "plank_sawing", label = S("Plank Sawing"), input = "group:wood", input_count = 1,
        outputs = {product = "default:stick 6", sawdust = sawdust}, energy = 120,
    })
end

local function crush(input, output, energy, worn)
    recipes.register_crushing(input, {output = output, energy = energy, allow_worn_input = worn})
end

crush("group:tree", sawdust .. " 90", 720)
crush("group:wood", sawdust .. " 14", 180)
crush("group:stick", sawdust .. " 2", 60)
crush(sawdust, mulch, 60)
crush(bark, mulch .. " 2", 60)
crush("group:leaves", mulch, 60)
if core.registered_items["default:pine_needles"] and core.get_item_group("default:pine_needles", "leaves") <= 0 then
    crush("default:pine_needles", mulch, 60)
end

local function recycle(input, amount, energy, worn)
    local def = core.registered_items[input]
    if def and core.get_item_group(input, "not_in_creative_inventory") <= 0
            and (not worn or def.type == "tool") then
        crush(input, sawdust .. " " .. amount, energy, worn)
    end
end

-- These yields are audited against the installed Minetest Game craft quantities.
-- See tests/tier2p9_3/README.md for the reversible stairs, slabs and product bounds.
for _, tool in ipairs({
    {"default:pick_wood", 40, 360}, {"default:axe_wood", 40, 360},
    {"default:shovel_wood", 16, 180}, {"default:sword_wood", 26, 240}, {"farming:hoe_wood", 28, 240},
}) do
    recycle(tool[1], tool[2], tool[3], true)
end

for _, product in ipairs({
    {"default:ladder_wood", 2, 60}, {"default:sign_wall_wood", 4, 60},
    {"doors:door_wood", 60, 600}, {"doors:trapdoor", 24, 240}, {"default:chest", 90, 720},
}) do
    recycle(unpack(product))
end

for _, species in ipairs({"wood", "junglewood", "pine_wood", "acacia_wood", "aspen_wood"}) do
    recycle("default:fence_" .. species, 6, 120)
    recycle("default:fence_rail_" .. species, 2, 60)
    recycle("doors:gate_" .. species .. "_closed", 24, 240)
    recycle("stairs:slab_" .. species, 6, 120)
    for _, shape in ipairs({"stair_", "stair_inner_", "stair_outer_"}) do
        recycle("stairs:" .. shape .. species, 8, 120)
    end
end
