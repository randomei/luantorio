local S = core.get_translator("luantorio")

luantorio.machines.register({
    name = "luantorio:electric_crusher",
    description = S("Electric Crusher"),
    recipe = luantorio.recipes.get_crushing,
    rate = 60,
    capacity = 2000,
    max_input = 120,
    front = "luantorio_crusher_front.png",
    front_active = "luantorio_crusher_front_animated.png",
    work_sound = "luantorio_crusher_work",
})
