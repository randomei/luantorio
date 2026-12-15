local S = core.get_translator("luantorio")
local recipes = luantorio.recipes

if core.registered_items["default:gravel"] then
    local metals = {
        {"iron", S("Iron Ore Sieving")}, {"copper", S("Copper Ore Sieving")},
        {"tin", S("Tin Ore Sieving")}, {"gold", S("Gold Ore Sieving")},
        {"silver", S("Silver Ore Sieving")}, {"lead", S("Lead Ore Sieving")},
        {"zinc", S("Zinc Ore Sieving")},
    }
    for _, metal in ipairs(metals) do
        recipes.register_sieving({
            id = metal[1] .. "_ore_sieving", label = metal[2],
            input = "luantorio:crushed_" .. metal[1] .. "_ore", input_count = 1,
            output = "luantorio:" .. metal[1] .. "_dust 2", byproduct = "default:gravel", energy = 120,
        })
    end
    if core.registered_items["default:dirt"] and core.registered_items["default:clay_lump"] then
        recipes.register_sieving({
            id = "dirt_sieving", label = S("Dirt Sieving"), input = "default:dirt", input_count = 1,
            output = "default:clay_lump", byproduct = "default:gravel", energy = 120,
        })
    end
end

luantorio.industrial_sieve = luantorio.register_single_input_multiblock({
    id = "industrial_sieve", metadata_prefix = "sieve",
    description = S("Industrial Sieve"), controller = "luantorio:sieve_controller",
    controller_label = S("Industrial Sieve Controller"), front = "luantorio_industrial_sieve_front.png",
    rate = 40, capacity = 2000, intake = 80,
    layers = {{"SSS", "SSS"}, {"ICD", "SEW"}},
    symbols = {
        S = {node = "luantorio:industrial_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input", inventory = "src", face = "left"},
        D = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "product", inventory = "dst_product", face = "right"},
        W = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "gravel", inventory = "dst_gravel", face = "right"},
        E = {node = "luantorio:energy_port_lv", role = "energy_input", port_id = "power", tier = 1, face = "back"},
    },
    outputs = {
        {role = "product", list = "dst_product"},
        {role = "gravel", list = "dst_gravel", blocked_status = function(stack)
            return stack:get_name() == "default:gravel" and "gravel_full" or "secondary_full"
        end},
    },
    recipe = function(input)
        local recipe = recipes.get_sieving_by_input(input)
        if recipe then recipe.outputs = {product = recipe.output, gravel = recipe.byproduct} end
        return recipe
    end,
    work_sound = "luantorio_sieve_work", dust_texture = "luantorio_sieve_dust.png",
    dust_offset = vector.new(.72, .39, 0),
    register_ui = luantorio.sieve_ui.register,
})
