local S = core.get_translator("luantorio")
local recipes = luantorio.recipes

local function register(id, a, count_a, b, count_b, yield, energy)
    local output = "luantorio:" .. id
    recipes.register_assembling({
        id = id, label = core.registered_items[output].description,
        input_a = {items = {"luantorio:" .. a}, count = count_a},
        input_b = {items = {"luantorio:" .. b}, count = count_b},
        output = ItemStack({name = output, count = yield}),
        energy = energy,
    })
end

register("rotor", "steel_shaft", 1, "reinforced_plate", 1, 1, 480)
register("stator", "reinforced_plate", 1, "induction_coil", 2, 1, 640)
register("electric_motor", "rotor", 1, "stator", 1, 1, 1200)
register("bearing", "steel_shaft", 1, "brass_bushing", 1, 2, 480)
register("gearbox", "electric_motor", 1, "steel_gear", 2, 1, 1000)
register("printed_circuit_board", "insulating_substrate", 1, "electrum_wire", 2, 1, 600)
register("contact_module", "electrum_wire", 1, "solder_wire", 1, 1, 480)
register("basic_control_circuit", "printed_circuit_board", 1, "contact_module", 2, 1, 960)
register("servo_motor", "electric_motor", 1, "basic_control_circuit", 1, 1, 1600)

luantorio.assembler = luantorio.register_mv_processor({
    id = "assembler", title = S("MV Assembler"), description = S("Assembler Controller"),
    initial_recipe = "rotor", processing = S("Assembling"), sound = "luantorio_assembler_work",
    get_recipe = recipes.get_assembling, catalog = function() return recipes.assembling end,
    layers = {{"SSS", "SSS"}, {"ICO", "JRE"}, {"RR.", "RR."}},
    symbols = {
        S = {node = "luantorio:industrial_casing", role = "casing"},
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
