local S = core.get_translator("luantorio")
local empty_metadata = ItemStack():get_meta()

luantorio.machines.register({
    name = "luantorio:electric_crusher",
    description = S("Electric Crusher"),
    recipe = luantorio.recipes.get_crushing,
    batch_recovery_field = "crusher_recovery_required",
    input_allowed = function(stack, recipe, automated)
        return stack:get_meta():equals(empty_metadata)
            and (stack:get_wear() == 0 or (not automated and recipe.allow_worn_input))
    end,
    rate = 60,
    capacity = 2000,
    max_input = 120,
    front = "luantorio_crusher_front.png",
    front_active = "luantorio_crusher_front_animated.png",
    work_sound = "luantorio_crusher_work",
})
