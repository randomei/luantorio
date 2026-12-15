local S = core.get_translator("luantorio")

local iron_door = S("Iron Door")
local iron_trapdoor = S("Iron Trapdoor")
local iron_bars = S("Iron Bars")
local iron_bar_door = S("Iron Bar Door")
local iron_bar_trapdoor = S("Iron Bar Trapdoor")

local descriptions = {
    ["default:axe_steel"] = S("Iron Axe"),
    ["default:ladder_steel"] = S("Iron Ladder"),
    ["default:pick_steel"] = S("Iron Pickaxe"),
    ["default:shovel_steel"] = S("Iron Shovel"),
    ["default:sign_wall_steel"] = S("Iron Sign"),
    ["default:steel_ingot"] = S("Iron Ingot"),
    ["default:steelblock"] = S("Iron Block"),
    ["default:sword_steel"] = S("Iron Sword"),
    ["doors:door_steel"] = iron_door,
    ["doors:door_steel_a"] = iron_door,
    ["doors:door_steel_b"] = iron_door,
    ["doors:door_steel_c"] = iron_door,
    ["doors:door_steel_d"] = iron_door,
    ["doors:trapdoor_steel"] = iron_trapdoor,
    ["doors:trapdoor_steel_open"] = iron_trapdoor,
    ["farming:hoe_steel"] = S("Iron Hoe"),
    ["fire:flint_and_steel"] = S("Flint and Iron"),
    ["stairs:slab_steelblock"] = S("Iron Block Slab"),
    ["stairs:stair_inner_steelblock"] = S("Inner Iron Block Stair"),
    ["stairs:stair_outer_steelblock"] = S("Outer Iron Block Stair"),
    ["stairs:stair_steelblock"] = S("Iron Block Stair"),
    ["vessels:steel_bottle"] = S("Empty Heavy Iron Bottle"),
    ["xpanes:bar"] = iron_bars,
    ["xpanes:bar_flat"] = iron_bars,
    ["xpanes:door_steel_bar"] = iron_bar_door,
    ["xpanes:door_steel_bar_a"] = iron_bar_door,
    ["xpanes:door_steel_bar_b"] = iron_bar_door,
    ["xpanes:door_steel_bar_c"] = iron_bar_door,
    ["xpanes:door_steel_bar_d"] = iron_bar_door,
    ["xpanes:trapdoor_steel_bar"] = iron_bar_trapdoor,
    ["xpanes:trapdoor_steel_bar_open"] = iron_bar_trapdoor,
}

for name, description in pairs(descriptions) do
    local original = core.registered_items[name]
    if original then
        local details = (original.description or ""):match("\n.*") or ""
        core.override_item(name, {description = description .. details})
    end
end
