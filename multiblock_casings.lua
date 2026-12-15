local S = core.get_translator("luantorio")
local mb = luantorio.multiblock

local casings = {
    refractory_bricks = S("Refractory Bricks"),
    refractory_casing = S("Refractory Casing"),
    industrial_casing = S("Industrial Casing"),
    reinforced_casing = S("Reinforced Casing"),
}

for name, description in pairs(casings) do
    core.register_node("luantorio:" .. name, {
        description = description,
        tiles = {"luantorio_" .. name .. ".png"},
        groups = {cracky = 2, luantorio_multiblock_member = 1},
        on_destruct = mb.node_removed,
        on_construct = mb.notify_node_changed,
    })
end
