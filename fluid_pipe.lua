local S = core.get_translator("luantorio")
local fluid, network = luantorio.fluids, luantorio.fluid_network
local name = "luantorio:brass_pipe"

local function variant(mask)
    return mask == 0 and name or name .. "_" .. mask
end

local function update_visual(pos, node)
    local mask = 0
    for i, dir in ipairs(fluid.directions) do
        local neighbor = vector.add(pos, dir)
        if network.can_connect(pos, neighbor) or network.known_connection(pos, neighbor) then mask = mask + 2 ^ (i - 1) end
    end
    if node.name ~= variant(mask) then core.swap_node(pos, {name = variant(mask), param2 = 0}) end
end

local function place_segment(stack, player, pointed, def)
    local pos = def and def.buildable_to and pointed.under or pointed.above
    if core.is_protected(pos, player:get_player_name()) then
        core.record_protection_violation(pos, player:get_player_name())
        return stack
    end
    local ok, reason = network.preflight(pos, {name = name, param2 = 0})
    if not ok then
        core.chat_send_player(player:get_player_name(), S("Cannot connect Brass Pipe: @1", fluid.ui.state(reason)))
        return stack
    end
    local result, placed = core.item_place_node(stack, player, pointed, 0)
    if placed then network.rebuild(placed) end
    return result
end

local function placement(stack, player, pointed)
    if not player or not player:is_player() or not pointed or pointed.type ~= "node" then return stack end
    local under = core.get_node_or_nil(pointed.under)
    if not under then return stack end
    local def = core.registered_nodes[under.name]
    if def and def.on_rightclick and not player:get_player_control().sneak then
        return def.on_rightclick(pointed.under, under, player, stack, pointed) or stack
    end
    return place_segment(stack, player, pointed, def)
end

local function arm(dir, inside, outside, radius)
    local x, y, z = dir.x, dir.y, dir.z
    local a, b = vector.multiply(dir, inside), vector.multiply(dir, outside)
    return {
        x == 0 and -radius or math.min(a.x, b.x),
        y == 0 and -radius or math.min(a.y, b.y),
        z == 0 and -radius or math.min(a.z, b.z),
        x == 0 and radius or math.max(a.x, b.x),
        y == 0 and radius or math.max(a.y, b.y),
        z == 0 and radius or math.max(a.z, b.z),
    }
end

for mask = 0, 63 do
    local geometry = {{-0.18, -0.18, -0.18, 0.18, 0.18, 0.18}}
    for i, dir in ipairs(fluid.directions) do
        if math.floor(mask / 2 ^ (i - 1)) % 2 == 1 then
            geometry[#geometry + 1] = arm(dir, 0.14, 0.5, 0.12)
            geometry[#geometry + 1] = arm(dir, 0.35, 0.44, 0.17)
        else
            geometry[#geometry + 1] = arm(dir, 0.17, 0.21, 0.105)
        end
    end
    local id = variant(mask)
    core.register_node(id, {
        description = S("Brass Pipe"), tiles = {"luantorio_brass_pipe.png"},
        drawtype = "nodebox", paramtype = "light", sunlight_propagates = true,
        node_box = {type = "fixed", fixed = geometry},
        selection_box = {type = "fixed", fixed = geometry},
        groups = {cracky = 2, luantorio_fluid_pipe = 1, not_in_creative_inventory = mask == 0 and 0 or 1},
        drop = name, on_place = placement, on_rotate = function() return false end,
        on_construct = network.notify_node_changed,
        on_destruct = network.notify_node_changed,
        after_dig_node = function(pos, _, _, digger)
            local _, _, loss = network.rebuild(pos)
            if loss and loss > 0 and digger and digger:is_player() then
                core.chat_send_player(digger:get_player_name(), S("Pipe removal released @1 L.", loss))
            end
        end,
        on_rightclick = function(pos, node, player, stack, pointed)
            if player and player:is_player() and stack:get_name() == name and pointed and pointed.type == "node" then
                return place_segment(stack, player, pointed, core.registered_nodes[node.name])
            end
            fluid.ui.open(pos, player)
            return stack
        end,
    })
    network.register_pipe(id, {family = name, capacity = 2, max_input = 4, max_output = 4, update_visual = update_visual})
end

core.register_lbm({
    name = "luantorio:recover_fluid_pipes",
    nodenames = {"group:luantorio_fluid_pipe"},
    run_at_every_load = true,
    action = network.activate,
})
