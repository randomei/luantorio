local S = core.get_translator("luantorio")

luantorio.industrial_sawmill = luantorio.register_single_input_multiblock({
    id = "industrial_sawmill", metadata_prefix = "sawmill",
    description = S("Industrial Sawmill"), controller = "luantorio:sawmill_controller",
    controller_label = S("Industrial Sawmill Controller"), front = "luantorio_industrial_sawmill_front.png",
    rate = 60, capacity = 4000, intake = 120,
    layers = {{"SSS", "SSS", "SSS"}, {"ICP", "SSD", "SEB"}},
    symbols = {
        S = {node = "luantorio:industrial_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input", inventory = "src", face = "left"},
        P = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "product", inventory = "dst_product", face = "right"},
        D = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "sawdust", inventory = "dst_sawdust", face = "right"},
        B = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "bark", inventory = "dst_bark", face = "right"},
        E = {node = "luantorio:energy_port_lv", role = "energy_input", port_id = "power", tier = 1, face = "back"},
    },
    outputs = {
        {role = "product", list = "dst_product"},
        {role = "sawdust", list = "dst_sawdust"},
        {role = "bark", list = "dst_bark"},
    },
    recipe = luantorio.recipes.get_sawing_by_input,
    work_sound = "luantorio_sawmill_work", dust_texture = "luantorio_sawmill_dust.png",
    dust_offset = vector.new(.64, .29, .41),
    register_ui = dofile(core.get_modpath("luantorio") .. "/industrial_sawmill_ui.lua"),
})
