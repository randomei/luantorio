local S = core.get_translator("luantorio_warfare")
local casing = "luantorio_warfare:bullet_casing"
local tip = "luantorio_warfare:bullet_tip"
local ammo = "luantorio_warfare:turret_ammo"

local parts = {
    {
        name = casing, description = S("Bullet Casing"),
        image = "luantorio_warfare_bullet_casing.png", input = "luantorio:brass_ingot", energy = 120,
    },
    {
        name = tip, description = S("Bullet Tip"),
        image = "luantorio_warfare_bullet_tip.png", input = "luantorio:lead_ingot", energy = 100,
    },
}

for _, part in ipairs(parts) do
    core.register_craftitem(part.name, {
        description = part.description,
        inventory_image = part.image,
    })
    local count = 4
    luantorio.recipes.register_constructing({
        id = part.name,
        label = S("@1 (@2 @3 -> @4)", part.description, 1, core.registered_items[part.input].description, count),
        input = part.input,
        input_count = 1,
        output = part.name .. " " .. count,
        energy = part.energy,
    })
end

core.register_craftitem(ammo, {
    description = S("Turret Ammo"),
    inventory_image = "luantorio_warfare_turret_ammo.png",
})
core.register_craft({
    type = "shapeless",
    recipe = {casing, tip, "tnt:gunpowder"},
    output = ammo,
})

local modpath = core.get_modpath(core.get_current_modname())
dofile(modpath .. "/turret.lua")
dofile(modpath .. "/mob_health.lua")
