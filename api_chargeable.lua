local chargeable = {}
local definitions = {}
luantorio.chargeable = chargeable

local function positive_integer(value)
    return type(value) == "number" and value > 0 and value <= 2147483647 and value % 1 == 0
end

function chargeable.register_item(def)
    assert(core.registered_items[def.name] and not definitions[def.name], "Chargeable item must have a unique registered ID")
    assert(positive_integer(def.capacity) and positive_integer(def.max_input), "Invalid chargeable item limits")
    assert(type(def.read) == "function" and type(def.write) == "function", "Chargeable item needs state adapters")
    definitions[def.name] = table.copy(def)
end

function chargeable.inspect(stack)
    local def = definitions[stack:get_name()]
    if not def or stack:get_count() ~= 1 then return nil end
    local energy = def.read(ItemStack(stack))
    if type(energy) ~= "number" or energy < 0 or energy > def.capacity or energy % 1 ~= 0 then return nil end
    return {energy = energy, capacity = def.capacity, free = def.capacity - energy, max_input = def.max_input}
end

-- Limits are in FE for one nominal second. The caller owns both balances.
function chargeable.insert(stack, offered)
    local updated = ItemStack(stack)
    local state = chargeable.inspect(updated)
    if not state or not positive_integer(offered) then return 0, updated end
    local amount = math.min(offered, state.free, state.max_input)
    if amount == 0 then return 0, updated end
    local result = definitions[updated:get_name()].write(updated, state.energy + amount)
    if not result or result:get_name() ~= stack:get_name() then return 0, ItemStack(stack) end
    local confirmed = chargeable.inspect(result)
    if not confirmed or confirmed.energy ~= state.energy + amount then return 0, ItemStack(stack) end
    return amount, result
end
