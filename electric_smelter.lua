local S = core.get_translator("luantorio")

luantorio.machines.register({
    name = "luantorio:electric_smelter",
    description = S("Electric Smelter"),
    recipe = luantorio.recipes.get_smelting,
    rate = 50,
    capacity = 2000,
    max_input = 100,
    front = "luantorio_smelter_front.png",
    front_active = "luantorio_smelter_front_animated.png",
    work_sound = "luantorio_smelter_work",
})
