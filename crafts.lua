local iron_plate = "luantorio:iron_plate"
local iron_rod = "luantorio:iron_rod"
local iron_screw = "luantorio:iron_screw"
local iron_gear = "luantorio:iron_gear"
local copper_wire = "luantorio:copper_wire"
local tin_plate = "luantorio:tin_plate"
local tin_gear = "luantorio:tin_gear"
local lead_plate = "luantorio:lead_plate"
local silver_wire = "luantorio:silver_wire"
local conveyor = "luantorio:conveyor"
local iron_ingot = "default:steel_ingot"
local steel_ingot = "luantorio:steel_ingot"
local refractory_brick = "luantorio:refractory_brick"
local industrial_casing = "luantorio:industrial_casing"
local reinforced_plate = "luantorio:reinforced_plate"

local function shaped(output, recipe)
    core.register_craft({output = output, recipe = recipe})
end

shaped("luantorio:sieve_controller", {
    {iron_plate, "luantorio:iron_mesh", iron_plate},
    {"luantorio:induction_coil", industrial_casing, iron_gear},
    {"luantorio:bronze_bushing", "luantorio:cable_lv", "luantorio:bronze_bushing"},
})

shaped("luantorio:sawmill_controller", {
    {iron_plate, "luantorio:circular_saw_blade", iron_plate},
    {iron_gear, industrial_casing, "luantorio:induction_coil"},
    {"luantorio:bronze_bushing", "luantorio:cable_lv", "luantorio:bronze_bushing"},
})

shaped("luantorio:forge", {
    {"default:steel_ingot", "default:steel_ingot", "default:steel_ingot"},
    {"default:cobble", "default:furnace", "default:cobble"},
    {"default:cobble", "default:cobble", "default:cobble"},
})
shaped("luantorio:wrench", {
    {"", iron_gear, ""},
    {iron_rod, iron_rod, ""},
    {"", iron_rod, ""},
})
shaped("luantorio:coal_locomotive", {
    {iron_plate, iron_rod, iron_plate},
    {industrial_casing, "default:furnace", industrial_casing},
    {"luantorio:bronze_bushing", iron_gear, "luantorio:bronze_bushing"},
})
shaped("luantorio:railway_station_t1", {
    {iron_plate, iron_gear, iron_plate},
    {industrial_casing, "default:chest", industrial_casing},
    {iron_plate, "luantorio:bronze_bushing", iron_plate},
})
shaped("luantorio:minecart_loader", {{conveyor, "default:chest", "luantorio:item_input_port"}})
shaped("luantorio:minecart_unloader", {{"luantorio:item_output_port", "default:chest", conveyor}})
shaped("luantorio:minecart_t1", {
    {"luantorio:iron_plate", "group:wood", "luantorio:iron_plate"},
    {"luantorio:iron_plate", "luantorio:industrial_casing", "luantorio:iron_plate"},
    {"luantorio:bronze_bushing", "luantorio:iron_rod", "luantorio:bronze_bushing"},
})
shaped("luantorio:passenger_minecart", {
    {iron_plate, "group:wool", iron_plate},
    {"group:wood", industrial_casing, "group:wood"},
    {"luantorio:bronze_bushing", iron_rod, "luantorio:bronze_bushing"},
})
shaped("luantorio:minecart_t2", {
    {"luantorio:reinforced_plate", "", "luantorio:reinforced_plate"},
    {"luantorio:bearing", "luantorio:minecart_t1", "luantorio:bearing"},
    {"", "luantorio:steel_shaft", ""},
})

core.register_craft_predict(function(output, _, grid)
    if output:get_name() ~= "luantorio:minecart_t2" then return end
    for _, stack in ipairs(grid) do
        if stack:get_name() == "luantorio:minecart_t1" and not luantorio.storage.is_plain_stack(stack) then
            return ItemStack("")
        end
    end
end)

shaped("luantorio:cable_lv 6", {
    {"", copper_wire, ""},
    {copper_wire, tin_plate, copper_wire},
})
shaped("luantorio:conveyor 4", {
    {iron_plate, iron_plate, iron_plate},
    {iron_screw, iron_gear, iron_screw},
})
shaped("luantorio:conveyor_lift 2", {
    {iron_rod, conveyor, iron_rod},
    {iron_screw, iron_gear, iron_screw},
    {"", conveyor, ""},
})
shaped("luantorio:splitter", {
    {iron_plate, silver_wire, iron_plate},
    {iron_gear, conveyor, tin_gear},
    {"", silver_wire, ""},
})
shaped("luantorio:merger", {
    {tin_plate, silver_wire, tin_plate},
    {iron_gear, conveyor, tin_gear},
    {"", silver_wire, ""},
})
shaped("luantorio:strongbox", {
    {tin_plate, iron_screw, tin_plate},
    {iron_screw, "default:chest", iron_screw},
    {tin_plate, iron_screw, tin_plate},
})
shaped("luantorio:cache", {
    {iron_plate, silver_wire, iron_plate},
    {tin_plate, "luantorio:strongbox", tin_plate},
    {iron_plate, silver_wire, iron_plate},
})
shaped("luantorio:solid_generator", {
    {lead_plate, iron_gear, lead_plate},
    {copper_wire, "default:furnace", copper_wire},
    {lead_plate, iron_rod, lead_plate},
})
shaped("luantorio:electric_crusher", {
    {lead_plate, copper_wire, lead_plate},
    {iron_gear, iron_plate, iron_gear},
    {lead_plate, copper_wire, lead_plate},
})
shaped("luantorio:electric_smelter", {
    {iron_plate, copper_wire, iron_plate},
    {copper_wire, "default:furnace", copper_wire},
    {iron_plate, silver_wire, iron_plate},
})
shaped("luantorio:constructor", {
    {iron_plate, iron_screw, iron_plate},
    {iron_gear, copper_wire, iron_gear},
    {iron_plate, iron_screw, iron_plate},
})

shaped("luantorio:refractory_bricks", {
    {refractory_brick, refractory_brick},
    {refractory_brick, refractory_brick},
})
shaped("luantorio:refractory_casing", {
    {iron_ingot, "luantorio:stamped_refractory_casing", iron_ingot},
})
shaped(industrial_casing .. " 2", {
    {"", iron_ingot, ""},
    {iron_ingot, iron_gear, iron_ingot},
    {"", iron_ingot, ""},
})
shaped("luantorio:reinforced_casing 2", {
    {reinforced_plate, reinforced_plate},
    {steel_ingot, steel_ingot},
})
shaped("luantorio:item_input_port", {{iron_gear, industrial_casing}})
shaped("luantorio:item_output_port", {{industrial_casing, iron_gear}})
shaped("luantorio:energy_port_lv", {{industrial_casing, "luantorio:cable_lv"}})

core.register_craft({
    type = "shapeless",
    output = "luantorio:refractory_mix 3",
    recipe = {"default:clay_lump", "default:clay_lump", "default:sand"},
})
core.register_craft({
    type = "cooking",
    output = "luantorio:refractory_brick",
    recipe = "luantorio:refractory_mix",
    cooktime = 4,
})

if core.registered_items["tnt:gunpowder"] then
    core.clear_craft({
        type = "shapeless",
        recipe = {"default:coal_lump", "default:gravel"},
    })
    core.register_craft({
        type = "shapeless",
        output = "tnt:gunpowder 5",
        recipe = {"luantorio:coal_dust", "luantorio:saltpeter_dust", "luantorio:sulfur_dust"},
    })
end

local tube = "luantorio:brass_tube"
local bushing = "luantorio:brass_bushing"
local impeller = "luantorio:steel_impeller"
shaped("luantorio:railway_station_t2", {
    {reinforced_plate, tube, reinforced_plate},
    {"luantorio:bearing", "luantorio:railway_station_t1", impeller},
    {reinforced_plate, "luantorio:fluid_tank", reinforced_plate},
})
local shaft = "luantorio:steel_shaft"
local coil = "luantorio:induction_coil"
local lv_cable = "luantorio:cable_lv"
local electrum_wire = "luantorio:electrum_wire"
local insulation = "luantorio:insulating_substrate"
local reinforced_casing = "luantorio:reinforced_casing"
local bearing = "luantorio:bearing"
local steel_gear = "luantorio:steel_gear"

shaped("luantorio:ethanol_engine", {
    {reinforced_plate, tube, reinforced_plate},
    {bearing, shaft, bearing},
    {steel_gear, "luantorio:basic_control_circuit", steel_gear},
})

shaped("luantorio:biofuel_locomotive", {
    {reinforced_plate, tube, reinforced_plate},
    {industrial_casing, "luantorio:ethanol_engine", industrial_casing},
    {bearing, steel_gear, bearing},
})

shaped("luantorio:cable_mv 4", {{electrum_wire, insulation, electrum_wire}})
shaped("luantorio:energy_port_mv", {{electrum_wire, reinforced_casing, electrum_wire}})
shaped("luantorio:transformer_mv_lv_controller", {
    {electrum_wire, reinforced_casing, electrum_wire},
    {coil, steel_ingot, coil},
    {insulation, "", insulation},
})

shaped("luantorio:brass_pipe 4", {{tube, iron_ingot, tube}})
shaped("luantorio:fluid_tank", {
    {iron_ingot, tube, iron_ingot},
    {"default:glass", industrial_casing, ""},
    {iron_ingot, tube, iron_ingot},
})
shaped("luantorio:water_pump_lv", {
    {tube, impeller, tube},
    {shaft, industrial_casing, bushing},
    {"", coil, lv_cable},
})
shaped("luantorio:fluid_pump_lv", {
    {tube, shaft, tube},
    {impeller, industrial_casing, bushing},
    {lv_cable, coil, tube},
})
shaped("luantorio:check_valve", {{tube, bushing, iron_gear}})
shaped("luantorio:fluid_valve", {{iron_ingot, "luantorio:check_valve", bushing}})
shaped("luantorio:fluid_input_port", {{tube, industrial_casing}})
shaped("luantorio:fluid_output_port", {{industrial_casing, tube}})

shaped("luantorio:coke_oven_controller", {
    {refractory_brick, iron_ingot, refractory_brick},
    {iron_gear, "luantorio:refractory_casing", iron_plate},
    {"", iron_ingot, ""},
})

shaped("luantorio:alloy_furnace_controller", {
    {refractory_brick, lv_cable, refractory_brick},
    {iron_plate, "luantorio:refractory_casing", iron_plate},
    {coil, iron_gear, coil},
})

core.register_craft({
    output = "luantorio:coal_power_plant_controller",
    recipe = {
        {"luantorio:reinforced_plate", "luantorio:induction_coil", "luantorio:reinforced_plate"},
        {"luantorio:brass_bushing", "luantorio:steel_shaft", "luantorio:steel_impeller"},
        {"luantorio:brass_tube", "luantorio:stamped_refractory_casing", "luantorio:brass_tube"},
    },
})

core.register_craft({
    output = "luantorio:assembler_controller",
    recipe = {
        {"luantorio:reinforced_plate", "luantorio:electrum_wire", "luantorio:reinforced_plate"},
        {"luantorio:steel_gear", "luantorio:reinforced_casing", "luantorio:steel_shaft"},
        {"luantorio:induction_coil", "luantorio:insulating_substrate", "luantorio:induction_coil"},
    },
})

core.register_craft({
    output = "luantorio:conveyor_t2 4",
    recipe = {
        {"luantorio:conveyor", "luantorio:gearbox", "luantorio:conveyor"},
        {"luantorio:conveyor", "luantorio:bearing", "luantorio:conveyor"},
    },
})

core.register_craft({
    output = "luantorio:conveyor_lift_t2 2",
    recipe = {
        {"luantorio:conveyor_lift", "luantorio:electric_motor", "luantorio:conveyor_lift"},
        {"", "luantorio:gearbox", ""},
    },
})

shaped("luantorio:fermenter_controller", {
    {reinforced_plate, impeller, reinforced_plate},
    {tube, "luantorio:reinforced_casing", tube},
    {"luantorio:electric_motor", "luantorio:basic_control_circuit", "luantorio:bronze_bushing"},
})
shaped("luantorio:fluid_filler", {
    {iron_plate, tube, iron_plate},
    {bushing, industrial_casing, impeller},
    {coil, "luantorio:basic_control_circuit", lv_cable},
})
