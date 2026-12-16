local S = core.get_translator("luantorio")
local iron = "default:steel_ingot"
local steel = "luantorio:steel_ingot"
local copper = "default:copper_ingot"
local tin = "default:tin_ingot"
local lead = "luantorio:lead_ingot"
local silver = "luantorio:silver_ingot"
local rod = "luantorio:iron_rod"
local brass = "luantorio:brass_ingot"

local components = {
    {id = "iron_plate", description = S("Iron Plate"), material = iron, input_count = 1, output_count = 1,
        energy = 120, forge_input = 1, forge_output = 1, forge_time = 3},
    {id = "iron_rod", description = S("Iron Rod"), material = iron, input_count = 1, output_count = 2,
        energy = 120, forge_input = 1, forge_output = 2, forge_time = 3},
    {id = "iron_screw", description = S("Iron Screw"), material = rod, input_count = 1, output_count = 6,
        energy = 100, forge_input = 1, forge_output = 4, forge_time = 2},
    {id = "iron_gear", description = S("Iron Gear"), material = iron, input_count = 2, output_count = 2,
        energy = 160, forge_input = 4, forge_output = 2, forge_time = 4},
    {id = "copper_wire", description = S("Copper Wire"), material = copper, input_count = 1, output_count = 3,
        energy = 100, forge_input = 1, forge_output = 2, forge_time = 2},
    {id = "tin_plate", description = S("Tin Plate"), material = tin, input_count = 1, output_count = 1,
        energy = 120, forge_input = 2, forge_output = 1, forge_time = 3},
    {id = "tin_gear", description = S("Tin Gear"), material = tin, input_count = 2, output_count = 1,
        energy = 160, forge_input = 4, forge_output = 2, forge_time = 4},
    {id = "lead_plate", description = S("Lead Plate"), material = lead, input_count = 1, output_count = 1,
        energy = 140, forge_input = 2, forge_output = 1, forge_time = 3},
    {id = "silver_wire", description = S("Silver Wire"), material = silver, input_count = 1, output_count = 3,
        energy = 120, forge_input = 1, forge_output = 2, forge_time = 2},
    {id = "stamped_refractory_casing", description = S("Stamped Refractory Casing"),
        material = "luantorio:refractory_mix", input_count = 2, output_count = 1, energy = 200},
    {id = "induction_coil", description = S("Induction Coil"),
        material = copper, input_count = 2, output_count = 1, energy = 240},
    {id = "iron_mesh", description = S("Iron Mesh"),
        material = iron, input_count = 2, output_count = 1, energy = 200},
    {id = "circular_saw_blade", description = S("Circular Saw Blade"),
        material = iron, input_count = 2, output_count = 1, energy = 320},
    {id = "saw_chain", description = S("Saw Chain"),
        material = iron, input_count = 2, output_count = 1, energy = 320},
    {id = "bronze_bushing", description = S("Bronze Bushing"),
        material = "default:bronze_ingot", input_count = 1, output_count = 2, energy = 160},
    {id = "reinforced_plate", description = S("Reinforced Plate"),
        material = steel, input_count = 2, output_count = 1, energy = 320},
    {id = "steel_shaft", description = S("Steel Shaft"),
        material = steel, input_count = 1, output_count = 2, energy = 200},
    {id = "steel_gear", description = S("Steel Gear"),
        material = steel, input_count = 2, output_count = 2, energy = 320},
    {id = "brass_bushing", description = S("Brass Bushing"),
        material = brass, input_count = 1, output_count = 2, energy = 160},
    {id = "brass_tube", description = S("Brass Tube"),
        material = brass, input_count = 1, output_count = 2, energy = 160},
    {id = "electrum_wire", description = S("Electrum Wire"),
        material = "luantorio:electrum_ingot", input_count = 1, output_count = 4, energy = 240},
    {id = "solder_wire", description = S("Solder Wire"),
        material = "luantorio:solder_ingot", input_count = 1, output_count = 4, energy = 120},
    {id = "insulating_substrate", description = S("Insulating Substrate"),
        material = "luantorio:refractory_brick", input_count = 1, output_count = 2, energy = 160},
    {id = "steel_impeller", description = S("Steel Impeller"),
        material = steel, input_count = 1, output_count = 1, energy = 240},
}

for _, component in ipairs(components) do
    local name = "luantorio:" .. component.id
    core.register_craftitem(name, {
        description = component.description,
        inventory_image = "luantorio_" .. component.id .. ".png",
    })
    local material = core.registered_items[component.material]
    if component.forge_time and material then
        luantorio.recipes.register_forging({
            id = component.id,
            label = component.description,
            input = component.material,
            input_count = component.forge_input,
            output = name .. " " .. component.forge_output,
            time = component.forge_time,
        })
    end
    luantorio.recipes.register_constructing({
        id = component.id,
        label = S("@1 (@2 @3 -> @4)", component.description, component.input_count,
            material and material.description or component.material, component.output_count),
        input = component.material,
        input_count = component.input_count,
        output = name .. " " .. component.output_count,
        energy = component.energy,
    })
end

-- Assembly-only components. Their recipes are registered by the MV Assembler.
local assembly_components = {
    rotor = S("Rotor"),
    stator = S("Stator"),
    electric_motor = S("Electric Motor"),
    bearing = S("Bearing"),
    gearbox = S("Gearbox"),
    printed_circuit_board = S("Printed Circuit Board"),
    contact_module = S("Contact Module"),
    basic_control_circuit = S("Basic Control Circuit"),
    servo_motor = S("Servo Motor"),
}
for id, description in pairs(assembly_components) do
    core.register_craftitem("luantorio:" .. id, {
        description = description,
        inventory_image = "luantorio_" .. id .. ".png",
    })
end

core.register_craftitem("luantorio:ethanol_engine", {
    description = S("Ethanol Engine"),
    inventory_image = "luantorio_ethanol_engine.png",
    stack_max = 99,
})
