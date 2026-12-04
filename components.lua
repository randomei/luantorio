local S = core.get_translator("luantorio")
local steel = "default:steel_ingot"
local copper = "default:copper_ingot"
local tin = "default:tin_ingot"
local lead = "luantorio:lead_ingot"
local silver = "luantorio:silver_ingot"
local rod = "luantorio:iron_rod"

local components = {
    {id = "iron_plate", description = S("Iron Plate"), material = steel, input_count = 1, output_count = 1,
        energy = 120, manual_count = 1, manual = {{steel, steel}}},
    {id = "iron_rod", description = S("Iron Rod"), material = steel, input_count = 1, output_count = 2,
        energy = 120, manual_count = 2, manual = {{steel}, {steel}}},
    {id = "iron_screw", description = S("Iron Screw"), material = rod, input_count = 1, output_count = 6,
        energy = 100, manual_count = 4},
    {id = "copper_wire", description = S("Copper Wire"), material = copper, input_count = 1, output_count = 3,
        energy = 100, manual_count = 2},
    {id = "tin_plate", description = S("Tin Plate"), material = tin, input_count = 1, output_count = 1,
        energy = 120, manual_count = 1, manual = {{tin, tin}}},
    {id = "tin_gear", description = S("Tin Gear"), material = tin, input_count = 2, output_count = 1,
        energy = 160, manual_count = 1, manual = {{"", tin, ""}, {tin, "", tin}, {"", tin, ""}}},
    {id = "lead_plate", description = S("Lead Plate"), material = lead, input_count = 1, output_count = 1,
        energy = 140, manual_count = 1, manual = {{lead, lead}}},
    {id = "silver_wire", description = S("Silver Wire"), material = silver, input_count = 1, output_count = 3,
        energy = 120, manual_count = 2},
}

for _, component in ipairs(components) do
    local name = "luantorio:" .. component.id
    core.register_craftitem(name, {
        description = component.description,
        inventory_image = "luantorio_" .. component.id .. ".png",
    })
    local material = core.registered_items[component.material]
    core.register_craft({
        type = component.manual and "shaped" or "shapeless",
        recipe = component.manual or {component.material},
        output = name .. " " .. component.manual_count,
    })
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
