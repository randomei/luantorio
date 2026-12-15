local S = core.get_translator("luantorio")
local mb = luantorio.multiblock
local conveyor = luantorio.conveyor
local energy = luantorio.energy

local function item_port(pos, neighbor, role)
    if not neighbor then return end
    local port = mb.get_port(pos)
    if port and port.role == role and vector.equals(neighbor, vector.add(pos, port.direction)) then return port end
end

function mb.insert_stack(pos, stack, source)
    local port = item_port(pos, source, "item_input")
    if not port or stack:is_empty() or not mb.accept_item(port, stack) then return stack end
    local current = item_port(pos, source, "item_input")
    if not current or current.instance_id ~= port.instance_id or current.generation ~= port.generation then
        return stack
    end
    local inv = core.get_meta(port.controller):get_inventory()
    if inv:get_size(port.inventory) == 0 then return stack end
    -- Bulk storage can offer more than one normal stack. InvRef:add_item
    -- can copy an oversized offer into an empty slot, so bound each offer.
    local leftover = ItemStack(stack)
    local maximum = stack:get_stack_max()
    while not leftover:is_empty() do
        local offered = leftover:peek_item(maximum)
        local rejected = inv:add_item(port.inventory, offered)
        leftover:take_item(offered:get_count() - rejected:get_count())
        if not rejected:is_empty() then break end
    end
    if leftover:get_count() < stack:get_count() then
        mb.resource_changed(port.controller, "on_inventory_changed", port.inventory)
    end
    return leftover
end

function mb.extract_stack(pos, count, target, name, plain_only)
    local port = item_port(pos, target, "item_output")
    if not port or count < 1 then return ItemStack("") end
    local inv = core.get_meta(port.controller):get_inventory()
    local result = ItemStack("")
    for index = 1, inv:get_size(port.inventory) do
        local stack = inv:get_stack(port.inventory, index)
        if not stack:is_empty() and (not name or name == stack:get_name())
                and (not plain_only or luantorio.storage.is_plain_stack(stack)) then
            local taken = ItemStack(stack)
            taken:set_count(math.min(count - result:get_count(), stack:get_count()))
            local accepted = taken:get_count() - result:add_item(taken):get_count()
            if accepted > 0 then
                stack:take_item(accepted)
                inv:set_stack(port.inventory, index, stack)
            end
            if result:get_count() >= count or result:get_free_space() == 0 then break end
        end
    end
    if not result:is_empty() then mb.resource_changed(port.controller, "on_inventory_changed", port.inventory) end
    return result
end

local function update_item(pos)
    conveyor.update_adjacent(pos)
end

mb.register_endpoint_adapter("luantorio:item_input_port", {roles = {item_input = true}, refresh = update_item})
mb.register_endpoint_adapter("luantorio:item_output_port", {roles = {item_output = true}, refresh = update_item})
local function received(where, count) mb.resource_changed(where, "on_energy_received", count) end
local function drawn(where, count) mb.resource_changed(where, "on_energy_drawn", count) end
local function register_energy_port(id, tier)
    local name = "luantorio:" .. id
    mb.register_endpoint_adapter(name, {
        roles = {energy_input = true, energy_output = true}, tier = tier, refresh = energy.refresh_endpoint,
    })
    energy.register_endpoint(name, function(pos, verification)
        local port = mb.get_energy_port(pos, verification)
        if not port or port.tier ~= tier then return end
        local input = port.role == "energy_input"
        return {
            tier = tier, role = input and "consumer" or "generator",
            capacity = port.energy.capacity,
            max_input = input and port.enabled and port.energy.max_input or 0,
            max_output = not input and port.enabled and port.energy.max_output or 0,
            storage_pos = port.controller, face = port.direction, owner_id = port.owner_id,
            binding_id = port.instance_id .. ":" .. port.generation .. ":" .. port.port_id,
            transformer = port.energy.kind == "transformer",
            on_energy_received = received, on_energy_drawn = drawn,
        }
    end)
end
register_energy_port("energy_port_lv", 1)
register_energy_port("energy_port_mv", 2)

local fluid = luantorio.fluids
local network = luantorio.fluid_network
local transfer = luantorio.fluid_transfer
for _, role in ipairs({"fluid_input", "fluid_output"}) do
    local name = "luantorio:" .. role .. "_port"
    mb.register_endpoint_adapter(name, {roles = {[role] = true}, refresh = transfer.touch})
    fluid.register_endpoint(name, {
        max_transfer = 4,
        faces = function(pos)
            local port = mb.get_port(pos)
            return port and {port.direction} or {}
        end,
        requests = function(pos)
            local port = mb.get_port(pos)
            if not port or port.role ~= role then return {} end
            local pipe = network.neighbor(pos, port.direction)
            local tank = fluid.ref(port.controller, port.tank_id)
            if not pipe or not tank then return {} end
            tank.port, tank.instance_id = pos, port.instance_id
            tank.generation, tank.role, tank.direction = port.generation, role, port.direction
            local amount = transfer.budget(port.max_transfer or 4)
            if role == "fluid_input" then return {{source = pipe, target = tank, limit = amount}} end
            return {{source = tank, target = pipe, limit = amount}}
        end,
    })
end

local labels = {
    item_input_port = S("Item Input Port"),
    item_output_port = S("Item Output Port"),
    energy_port_lv = S("LV Energy Port"),
    energy_port_mv = S("MV Energy Port"),
    fluid_input_port = S("Fluid Input Port"),
    fluid_output_port = S("Fluid Output Port"),
}

for id, description in pairs(labels) do
    local casing = id == "energy_port_mv" and "luantorio_reinforced_casing.png" or "luantorio_industrial_casing.png"
    local groups = {cracky = 2, luantorio_multiblock_member = 1}
    if id == "energy_port_lv" then groups.luantorio_energy_lv = 1 end
    if id == "energy_port_mv" then groups.luantorio_energy_mv = 1 end
    if id == "fluid_input_port" or id == "fluid_output_port" then groups.luantorio_fluid_endpoint = 1 end
    core.register_node("luantorio:" .. id, {
        description = description,
        tiles = {casing, casing, casing, casing, casing, "luantorio_" .. id .. ".png"},
        groups = groups,
        connect_sides = {"front"},
        paramtype2 = "facedir",
        on_rotate = function() return false end,
        on_construct = mb.notify_node_changed,
        on_destruct = mb.node_removed,
    })
end
