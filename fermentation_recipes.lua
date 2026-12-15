local S = core.get_translator("luantorio")
local r, fluid = luantorio.recipes, luantorio.fluids
local catalog, ids, inputs = {}, {}, {}

function r.register_fermenting(def)
    assert(type(def) == "table" and type(def.id) == "string" and def.id:match("^[%w_:%-.]+$")
        and not ids[def.id] and type(def.label) == "string" and def.label:match("%S"), "Invalid fermentation recipe ID")
    assert(core.registered_items[def.input] and not inputs[def.input]
        and fluid.integer(def.input_count, 1, ItemStack(def.input):get_stack_max()), "Invalid fermentation ingredient")
    assert(fluid.integer(def.energy, 1, 2147483647), "Invalid fermentation work")
    for field, id in pairs({fluid_input = "water", fluid_output = "ethanol"}) do
        local value = def[field]
        assert(type(value) == "table" and value.fluid_id == id and fluid.get_fluid(id)
            and fluid.integer(value.amount, 1, 50), "Invalid Fermenter fluid requirement")
    end
    local output = def.byproduct and ItemStack(def.byproduct)
    assert(not output or (not output:is_empty() and core.registered_items[output:get_name()]
        and luantorio.storage.is_plain_stack(output) and output:get_count() <= output:get_stack_max()),
        "Invalid fermentation byproduct")
    local recipe = table.copy(def)
    recipe.byproduct = output and output:to_string()
    recipe.outputs = {residue = recipe.byproduct}
    recipe.signature = core.write_json({recipe.id,recipe.input,recipe.input_count,
        recipe.fluid_input.fluid_id,recipe.fluid_input.amount,recipe.fluid_output.fluid_id,
        recipe.fluid_output.amount,recipe.byproduct or false,recipe.energy})
    ids[recipe.id], inputs[recipe.input] = recipe, recipe
    catalog[#catalog + 1] = recipe
end

function r.get_fermenting(id)
    return ids[id] and table.copy(ids[id])
end

function r.get_fermenting_for_input(name)
    return inputs[name] and table.copy(inputs[name])
end

-- Extend the read-only recipe catalogs without exposing mutable definitions.
local mt = getmetatable(r)
local previous_index, previous_write = mt.__index, mt.__newindex
mt.__index = function(t, key)
    if key == "fermenting" then return table.copy(catalog) end
    return previous_index(t, key)
end
mt.__newindex = function(t, key, value)
    assert(key ~= "fermenting", "The recipe catalog is read-only")
    return previous_write(t, key, value)
end

local rows = {
    {"wheat", "farming:wheat", 4, S("Wheat Fermentation")},
    {"apple", "default:apple", 6, S("Apple Fermentation")},
    {"corn", "farming:corn", 3, S("Corn Fermentation")},
    {"potato", "farming:potato", 5, S("Potato Fermentation")},
    {"beetroot", "farming:beetroot", 4, S("Beetroot Fermentation")},
    {"grapes", "farming:grapes", 5, S("Grape Fermentation")},
    {"barley", "farming:barley", 4, S("Barley Fermentation")},
    {"oats", "farming:oat", 4, S("Oat Fermentation")},
    {"rye", "farming:rye", 4, S("Rye Fermentation")},
    {"rice", "farming:rice", 4, S("Rice Fermentation")},
    {"sugar", "farming:sugar", 3, S("Sugar Fermentation")},
}
local missing = {}
for _, row in ipairs(rows) do
    local id, item, count, label = unpack(row)
    if core.registered_craftitems[item] or (item == "default:apple" and core.registered_items[item]) then
        local sugar = id == "sugar"
        r.register_fermenting({
            id=id .. "_fermentation", label=label, input=item, input_count=count,
            fluid_input={fluid_id="water", amount=4}, fluid_output={fluid_id="ethanol", amount=2},
            byproduct=not sugar and "luantorio:mulch" or nil, energy=sugar and 320 or 400,
        })
    else
        missing[#missing + 1] = item
    end
end
if #missing > 0 then core.log("action", "[Luantorio] Fermentation feedstocks unavailable: " .. table.concat(missing,", ")) end
