local iron_plate = "luantorio:iron_plate"
local iron_rod = "luantorio:iron_rod"
local iron_screw = "luantorio:iron_screw"
local copper_wire = "luantorio:copper_wire"
local tin_plate = "luantorio:tin_plate"
local tin_gear = "luantorio:tin_gear"
local lead_plate = "luantorio:lead_plate"
local silver_wire = "luantorio:silver_wire"
local conveyor = "luantorio:conveyor"

local function shaped(output, recipe)
    core.register_craft({output = output, recipe = recipe})
end

shaped("luantorio:wrench", {
    {"", tin_gear, ""},
    {iron_rod, iron_rod, ""},
    {"", iron_rod, ""},
})
shaped("luantorio:cable_lv 6", {
    {"", copper_wire, ""},
    {copper_wire, tin_plate, copper_wire},
})
shaped("luantorio:conveyor 4", {
    {iron_plate, iron_plate, iron_plate},
    {iron_screw, tin_gear, iron_screw},
})
shaped("luantorio:conveyor_lift 2", {
    {iron_rod, conveyor, iron_rod},
    {iron_screw, tin_gear, iron_screw},
    {"", conveyor, ""},
})
shaped("luantorio:splitter", {
    {iron_plate, silver_wire, iron_plate},
    {tin_gear, conveyor, tin_gear},
    {"", silver_wire, ""},
})
shaped("luantorio:merger", {
    {tin_plate, silver_wire, tin_plate},
    {tin_gear, conveyor, tin_gear},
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
    {lead_plate, tin_gear, lead_plate},
    {copper_wire, "default:furnace", copper_wire},
    {lead_plate, iron_rod, lead_plate},
})
shaped("luantorio:electric_crusher", {
    {lead_plate, copper_wire, lead_plate},
    {tin_gear, iron_plate, tin_gear},
    {lead_plate, copper_wire, lead_plate},
})
shaped("luantorio:electric_smelter", {
    {iron_plate, copper_wire, iron_plate},
    {copper_wire, "default:furnace", copper_wire},
    {iron_plate, silver_wire, iron_plate},
})
shaped("luantorio:constructor", {
    {iron_plate, iron_screw, iron_plate},
    {tin_gear, copper_wire, tin_gear},
    {iron_plate, iron_screw, iron_plate},
})
