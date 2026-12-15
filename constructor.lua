local S = core.get_translator("luantorio")
local recipes = luantorio.recipes

luantorio.machines.register({
    name = "luantorio:constructor",
    description = S("Electric Constructor"),
    recipe_choices = recipes.constructing,
    get_recipe = recipes.get_constructing,
    recipe = function(item_name, meta)
        local recipe = recipes.get_constructing(meta:get_string("recipe_id"))
        if recipe and recipe.input == item_name then return recipe end
    end,
    rate = 50,
    capacity = 2000,
    max_input = 100,
    front = "luantorio_constructor_front.png",
    front_active = "luantorio_constructor_front_animated.png",
    work_sound = "luantorio_constructor_work",
})
