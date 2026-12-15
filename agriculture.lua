local modpath = core.get_modpath("luantorio")
local S = core.get_translator("luantorio")
local agriculture = dofile(modpath .. "/api_agriculture.lua")
local standard = dofile(modpath .. "/agriculture_standard.lua")
local redo = dofile(modpath .. "/agriculture_redo.lua")
local standard_abm = standard.detect()
local redo_abm, redo_path = redo.detect()
local abm = standard_abm or redo_abm

if standard_abm then
    agriculture.set_provider("standard_farming", true)
elseif redo_abm then
    agriculture.set_provider("farming_redo", true)
else
    core.log("warning", "[Luantorio] No verified Farming provider for fertile soil")
end

local feedback = {
    insufficient_material = S("You need more fertilizer of this type."),
    weaker_material = S("This fertilizer is weaker than the soil's current level."),
    already_full = S("This soil is already fully fertile."),
    protected = S("This soil is protected."),
    unsupported_soil = S("This block cannot be fertilized."),
    unavailable = S("This soil is unavailable."),
    unsupported_provider = S("Fertilization is unavailable with this Farming provider."),
}
local function apply(stack, player, pointed)
    if not pointed or pointed.type ~= "node" or not core.is_player(player) then return stack end
    local pos = pointed.under
    local node = core.get_node_or_nil(pos)
    local def = node and core.registered_nodes[node.name]
    if def and def.on_rightclick and not player:get_player_control().sneak then
        return core.item_place(stack, player, pointed)
    end
    local ok, result = luantorio.agriculture.fertilize(pos, {player = player, stack = stack})
    if ok then return result end
    if feedback[result] then core.chat_send_player(player:get_player_name(), feedback[result]) end
    -- A provider's protection callback could also have changed the wielded slot.
    return player:get_wielded_item()
end

local function fertilizer(id, description, details)
    core.register_craftitem("luantorio:" .. id, {
        description = description .. "\n" .. details, inventory_image = "luantorio_" .. id .. ".png",
        stack_max = 99, on_place = apply,
    })
end

fertilizer("organic_fertilizer", S("Organic Fertilizer"), S("Apply 2 to restore 32 fertility."))
fertilizer("enriched_fertilizer", S("Enriched Fertilizer"), S("Apply 4 to restore 64 fertility."))
local mulch = core.registered_items["luantorio:mulch"]
core.override_item("luantorio:mulch", {
    description = mulch.description .. "\n" .. S("Apply 4 to restore 16 fertility."), on_place = apply,
})

luantorio.recipes.register_constructing({
    id = "organic_fertilizer", label = S("Organic Fertilizer"), input = "luantorio:mulch",
    input_count = 4, output = "luantorio:organic_fertilizer", energy = 120,
})
core.register_craft({
    type = "shapeless", recipe = {"luantorio:organic_fertilizer", "luantorio:organic_fertilizer",
        "luantorio:saltpeter_dust"}, output = "luantorio:enriched_fertilizer 2",
})

local tiers = {
    {id = "mulched", capacity = 16, multiplier = 1.5, material = "luantorio:mulch", cost = 4,
        names = {base = S("Mulched Dirt"), dry = S("Mulched Soil"), wet = S("Wet Mulched Soil")}},
    {id = "fertilized", capacity = 32, multiplier = 2, material = "luantorio:organic_fertilizer", cost = 2,
        names = {base = S("Fertilized Dirt"), dry = S("Fertilized Soil"), wet = S("Wet Fertilized Soil")}},
    {id = "enriched", capacity = 64, multiplier = 3, material = "luantorio:enriched_fertilizer", cost = 4,
        names = {base = S("Enriched Dirt"), dry = S("Enriched Soil"), wet = S("Wet Enriched Soil")}},
}
local states = {base = "dirt", dry = "soil", wet = "soil_wet"}
local new_nodes = {}
for level, tier in ipairs(tiers) do
    tier.level, tier.nodes = level, {}
    for state, suffix in pairs(states) do tier.nodes[state] = "luantorio:" .. tier.id .. "_" .. suffix end
    for state, suffix in pairs(states) do
        local name = tier.nodes[state]
        local texture = "luantorio_" .. tier.id .. "_" .. suffix
        local groups = {crumbly = 3, not_in_creative_inventory = 1}
        -- Use only the verified provider's exact vanilla soil group definitions.
        if abm then
            local ordinary = ({base = "default:dirt", dry = "farming:soil", wet = "farming:soil_wet"})[state]
            groups = table.copy(core.registered_nodes[ordinary].groups)
        end
        core.register_node(name, {
            description = tier.names[state], tiles = state == "base" and {texture .. ".png"}
                or {texture .. ".png", "luantorio_" .. tier.id .. "_dirt.png", texture .. "_side.png"},
            groups = groups, soil = abm and table.copy(tier.nodes) or nil, is_ground_content = false,
            drop = "default:dirt", stack_max = 99, sounds = default and default.node_sound_dirt_defaults(),
            after_place_node = state == "base" and function(pos, player)
                if abm then agriculture.placement(pos, player, name) end
            end or nil,
        })
        new_nodes[#new_nodes + 1] = name
    end
    luantorio.agriculture.register_soil(tier)
    if abm then
        local ingredients = {"default:dirt"}
        for _ = 1, tier.cost do ingredients[#ingredients + 1] = tier.material end
        core.register_craft({type = "shapeless", recipe = ingredients, output = tier.nodes.base})
    end
end

core.register_lbm({
    name = "luantorio:normalize_fertility", label = "Normalize saved fertility",
    nodenames = new_nodes, run_at_every_load = true,
    action = function(pos) agriculture.normalize(pos) end,
})

if standard_abm then
    standard.install(agriculture,standard_abm)
elseif redo_abm then
    redo.install(agriculture,standard,redo_abm,redo_path)
end
