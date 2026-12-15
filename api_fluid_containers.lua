local S = core.get_translator("luantorio")
local fluid = luantorio.fluids
local api = {}
luantorio.fluid_containers = api

local definitions, filled, empty = {}, {}, {}
local main_limit = 256

function api.register(def)
    assert(type(def) == "table" and type(def.id) == "string" and def.id ~= "" and not definitions[def.id],
        "Invalid fluid container ID")
    assert(core.registered_items[def.empty] and core.registered_items[def.filled]
        and def.empty ~= def.filled and not filled[def.filled] and not empty[def.filled] and not filled[def.empty],
        "Invalid or ambiguous fluid container items")
    assert(fluid.get_fluid(def.fluid) and fluid.integer(def.capacity, 1, 2147483647), "Invalid container volume or fluid")
    assert(def.drain_only == nil or type(def.drain_only) == "boolean", "Invalid container direction")
    local forms = empty[def.empty] or {}
    assert(not forms[def.fluid] or def.drain_only == true, "Ambiguous container filling result")
    def = table.copy(def)
    definitions[def.id] = def
    filled[def.filled] = def
    empty[def.empty] = forms
    if not def.drain_only then forms[def.fluid] = def end
end

function api.get(id)
    return definitions[id] and table.copy(definitions[id])
end

function api.inspect(stack)
    if stack:is_empty() or not luantorio.storage.is_plain_stack(stack) then return end
    local def = filled[stack:get_name()]
    return def and table.copy(def)
end

function api.is_empty(stack)
    return not stack:is_empty() and luantorio.storage.is_plain_stack(stack) and empty[stack:get_name()] ~= nil
end

function api.filling_result(stack, fluid_id)
    if not api.is_empty(stack) then return end
    local def = empty[stack:get_name()][fluid_id]
    return def and table.copy(def)
end

-- Returns a deterministic exact-slot plan. An emptied source slot is usable
-- for the returned container, even when every other main slot is full.
function api.plan_return(inv, changes, stack, preferred)
    if preferred then
        local left = preferred.after:add_item(stack)
        if left:is_empty() then return true end
        stack = left
    end
    local limit = math.min(inv:get_size("main"), main_limit)
    local reserved = {}
    for _, change in ipairs(changes) do
        if change.list == "main" then reserved[change.index] = change end
    end
    for phase = 1, 2 do
        for index = 1, limit do
            local change = reserved[index]
            local old = change and change.after or inv:get_stack("main", index)
            if (phase == 2) == old:is_empty() then
                local updated = ItemStack(old)
                local left = updated:add_item(stack)
                if left:get_count() ~= stack:get_count() then
                    if change then
                        change.after = updated
                    else
                        change = {list = "main", index = index, before = old, after = updated}
                        changes[#changes + 1] = change
                        reserved[index] = change
                    end
                    stack = left
                    if stack:is_empty() then return true end
                end
            end
        end
    end
    return false
end

local exchanging = {}
local function exchange(pos, tank_id, player, deposit)
    local ref = fluid.ref(pos, tank_id)
    local tank = fluid.resolve(ref)
    if not tank or tank.state ~= "ready" then return false end
    local input = player:get_wielded_item()
    local def = deposit and api.inspect(input) or (not deposit and api.filling_result(input, tank.fluid_id))
    if not def then return false end
    local room = deposit and fluid.space(tank, def.fluid) or fluid.available(tank, def.fluid)
    if room < def.capacity then return false end

    local inv, list, index = player:get_inventory(), player:get_wield_list(), player:get_wield_index()
    local source = {list = list, index = index, before = input, after = ItemStack(input)}
    source.after:take_item(1)
    local output = ItemStack(deposit and def.empty or def.filled)
    local changes = {source}
    if not api.plan_return(inv, changes, output, source) then return false end
    local amount = tank.amount + (deposit and def.capacity or -def.capacity)
    local function write(id, volume)
        tank.write(id, volume)
        local current = fluid.resolve(ref)
        assert(current and current.amount == volume and current.fluid_id == (volume > 0 and id or nil))
    end
    local updated = pcall(write, def.fluid, amount)
    if not updated or not luantorio.drills.commit_slots(inv, changes) then
        local restored = pcall(write, tank.fluid_id, tank.amount)
        if not restored then core.log("error", "[Luantorio] Manual container tank rollback failed") end
        return false
    end
    return true
end

function api.exchange(pos, tank_id, player, deposit)
    if not core.is_player(player) or not fluid.can_access(pos, player)
        or not core.check_player_privs(player:get_player_name(), "interact") then return false end
    local key = core.hash_node_position(pos)
    if exchanging[key] then return false end
    exchanging[key] = true
    local ok, result = pcall(exchange, pos, tank_id, player, deposit)
    exchanging[key] = nil
    if not ok then error(result, 0) end
    return result
end

fluid.register_fluid({
    id = "ethanol", description = S("Ethanol"), color = "#C4DFDF", icon = "luantorio_ethanol.png",
})

local function item(name, description, stack_max)
    core.register_craftitem("luantorio:" .. name, {
        description = description, inventory_image = "luantorio_" .. name .. ".png", stack_max = stack_max,
    })
end

item("empty_fuel_canister", S("Empty Fuel Canister"), 99)
item("ethanol_canister", S("Ethanol Canister"), 99)
item("bucket_ethanol", S("Ethanol Bucket"), 1)
luantorio.recipes.register_constructing({
    id = "empty_fuel_canister", label = S("Empty Fuel Canister"), input = "luantorio:iron_plate",
    input_count = 2, output = "luantorio:empty_fuel_canister", energy = 160,
})

local function register(id, base, full, kind, capacity, drain_only)
    if core.registered_items[base] and core.registered_items[full] then
        api.register({id=id, empty=base, filled=full, fluid=kind, capacity=capacity, drain_only=drain_only})
    end
end

register("water_bucket", "bucket:bucket_empty", "bucket:bucket_water", "water", 10)
register("river_water_bucket", "bucket:bucket_empty", "bucket:bucket_river_water", "water", 10, true)
register("ethanol_bucket", "bucket:bucket_empty", "luantorio:bucket_ethanol", "ethanol", 10)
register("ethanol_canister", "luantorio:empty_fuel_canister", "luantorio:ethanol_canister", "ethanol", 5)
