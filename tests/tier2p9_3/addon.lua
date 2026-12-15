local recipes = luantorio.recipes
local prefix = "saw_woods:"
local storage = core.get_mod_storage()
local function item(id, groups)
    core.register_craftitem(prefix .. id, {
        description = id, groups = groups, inventory_image = "default_wood.png",
    })
    return prefix .. id
end
local cedar = item("cedar", {tree = 2})
local cedarwood = item("cedarwood", {wood = 1})
local no_craft = item("no_craft", {tree = 1})
item("orphan_log", {tree = 1})
local nonwood = item("nonwood", {tree = 1})
local atypical = item("atypical", {tree = 1})
local bowl = item("bowl_log", {tree = 1})
local invalid = item("unknown_result", {tree = 1})
local limited = item("limited_log", {tree = 1})
local tiny = item("tiny_planks", {wood = 1})
core.override_item(tiny, {stack_max = 4})
local changed = item("changed_log", {tree = 1})
item("no_groups", {wood = 0, tree = -1})
item("tie", {wood = 1, leaves = 1, saw_tie = 1})
local leafy_planks = item("leafy_planks", {wood = 1, leaves = 1})
item("priority", {wood = 1, saw_priority = 1})
for _, entry in ipairs({
    {cedar, cedarwood .. " 4"}, {nonwood, "default:stone 4"}, {atypical, cedarwood .. " 5"},
    {bowl, cedarwood .. " 4", {{bowl, "default:stick"}}}, {invalid, "saw_woods:missing 4"},
    {limited, tiny .. " 4"},
    {changed, storage:get_int("changed") == 0 and cedarwood .. " 4" or "default:acacia_wood 4"},
}) do
    core.register_craft({output = entry[2], recipe = {{entry[1]}}, replacements = entry[3]})
end

recipes.register_sawing({
    id = "exact_fixture", label = "Exact addon fixture", input = no_craft, input_count = 1,
    outputs = {product = "default:junglewood 2"}, energy = 110,
})
local function group_recipe(id, input, priority_value)
    recipes.register_sawing({
        id = id, label = id, input = input, input_count = 1, priority = priority_value,
        outputs = {product = "default:stick 2"}, energy = 17,
    })
end
group_recipe("equal_group", "group:saw_tie", 0)
group_recipe("higher_group", "group:saw_priority", 2)
for _, bad_output in ipairs({
    {resolver = "unsupported", required_group = "wood", count = 6},
    {resolver = "craft_result", required_group = "bad:wood", count = 6},
    "saw_woods:missing", "luantorio:bark 100",
}) do
    local bad = {id = "invalid_output", label = "Invalid fixture", input = "group:saw_invalid",
        input_count = 1, outputs = {product = bad_output}, energy = 120}
    assert(not pcall(recipes.register_sawing, bad))
end
recipes.register_crushing(leafy_planks, {output = "luantorio:mulch 3", energy = 73})
recipes.register_crushing("group:saw_priority", {output = "luantorio:sawdust 3", energy = 17, priority = 2})
recipes.register_crushing("group:fixture_unused", {output = "default:stick", energy = 90})
core.register_on_shutdown(function()
    if core.settings:get("sawmill_test_suite") == "restart" then storage:set_int("changed", 1) end
end)
