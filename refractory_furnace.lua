local S = core.get_translator("luantorio")
local recipes = luantorio.recipes

luantorio.refractory_furnace = luantorio.register_mv_processor({
    id = "refractory_furnace", title = S("Refractory Furnace"), description = S("Refractory Furnace Controller"),
    initial_recipe = "molybdenum_reduction", processing = S("Processing"), sound = "luantorio_smelter_work",
    get_recipe = recipes.get_refractory, catalog = function() return recipes.refractory end,
    on_work = function(pos)
        local front = vector.multiply(core.facedir_to_dir(core.get_node(pos).param2), -0.5)
        core.add_particle({pos = vector.add(pos, front), velocity = {x=0,y=0.18,z=0},
            expirationtime = 0.35, size = 0.65, texture = "default_mese_crystal_fragment.png", glow = 4})
    end,
    layers = {{"RRR", "RRR", "RRR"}, {"ICO", "JBB", "BBE"}, {"BBB", "BBB", "BBB"}},
    symbols = {
        B = {node = "luantorio:refractory_casing", role = "casing"},
        R = {node = "luantorio:reinforced_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_a", inventory = "src_a", face = "left"},
        J = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_b", inventory = "src_b", face = "left"},
        O = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "output", inventory = "dst", face = "right"},
        E = {node = "luantorio:energy_port_mv", role = "energy_input", port_id = "power", tier = 2, face = "back"},
    },
})

core.register_craft({
    output = "luantorio:refractory_furnace_controller",
    recipe = {
        {"luantorio:reinforced_plate", "luantorio:induction_coil", "luantorio:reinforced_plate"},
        {"luantorio:stamped_refractory_casing", "luantorio:reinforced_casing", "luantorio:stamped_refractory_casing"},
        {"luantorio:electrum_wire", "luantorio:basic_control_circuit", "luantorio:electrum_wire"},
    },
})
