local S = core.get_translator("luantorio")
local fluid, network, transfer = luantorio.fluids, luantorio.fluid_network, luantorio.fluid_transfer
local energy = luantorio.energy
local prefix = "luantorio:"
local tank, water_pump, pump = prefix .. "fluid_tank", prefix .. "water_pump_lv", prefix .. "fluid_pump_lv"
local check, valve, closed = prefix .. "check_valve", prefix .. "fluid_valve", prefix .. "fluid_valve_closed"
local types = {[tank] = "tank", [water_pump] = "water_pump", [pump] = "pump",
    [check] = "check", [valve] = "valve", [closed] = "valve"}

function fluid.device_kind(name)
    return types[name]
end

local function face(node, which)
    return fluid.face(node, which)
end

local water_sources = fluid.get_fluid("water").world_sources
local function source_at(pos, node)
    local source = core.get_node_or_nil(vector.add(pos, face(node, "back")))
    if not source or source.name == "ignore" then return nil end
    local def = core.registered_nodes[source.name]
    return def and def.liquidtype == "source" and table.indexof(water_sources, source.name) ~= -1 or false
end

local function enabled(pos)
    return core.get_meta(pos):get_string("fluid_disabled") ~= "1"
end

local function faces(_, node)
    if node.name == water_pump then return {face(node, "front")} end
    return {face(node, "front"), face(node, "back")}
end

local function nearby(pos, node, side)
    return network.neighbor(pos, face(node, side))
end

local function requests(pos, node)
    local kind = types[node.name]
    if node.name == closed or not enabled(pos) then return {} end
    local out = nearby(pos, node, "front")
    local inward = kind ~= "water_pump" and nearby(pos, node, "back")
    if kind == "tank" then
        local ref = fluid.ref(pos, "main")
        return {{id = "in", source = inward, target = ref, limit = 1},
            {id = "out", source = ref, target = out, limit = 1}}
    end
    if kind == "water_pump" then
        local ref = fluid.ref(pos, "main")
        local offers = {{id = "out", source = ref, target = out, limit = 1}}
        if source_at(pos, node) then
            offers[#offers + 1] = {id = "produce", target = ref, limit = 1, production = true,
                fluid_id = "water", energy_cost = 10}
        end
        return offers
    end
    return {{id = "relay", source = inward, target = out, limit = kind == "pump" and 2 or 1,
        energy_cost = kind == "pump" and 5 or nil}}
end

local function validate(pos, node, production)
    return node.name ~= closed and enabled(pos) and (not production or source_at(pos, node))
end

local function operational(pos, node)
    local kind = types[node.name]
    if not kind then return end
    local stats = transfer.device_statistics(pos)
    local ahead, behind = vector.add(pos, face(node, "front")), vector.add(pos, face(node, "back"))
    local outgoing = network.can_connect(ahead, pos) and network.get_network(ahead) or nil
    local incoming = kind ~= "water_pump" and network.can_connect(behind, pos) and network.get_network(behind) or nil
    local tank_state = fluid.get_tank(pos, "main")
    local charge = core.get_meta(pos):get_int("energy")
    local operating = enabled(pos) and node.name ~= closed
    local intake
    if kind == "water_pump" then intake = source_at(pos, node) end
    local status = "idle"
    if not operating then status = "disabled"
    elseif stats.production > 0 or stats.throughput > 0 then status = "running"
    elseif kind == "water_pump" and intake == nil then status = "unavailable"
    elseif kind == "water_pump" and not intake then status = "no_water"
    elseif (outgoing and outgoing.state ~= "ready") or (incoming and incoming.state ~= "ready")
        or (tank_state and tank_state.state ~= "ready") then status = "unavailable"
    elseif incoming and outgoing and incoming.id == outgoing.id then status = "same_network"
    elseif not outgoing then status = "output_disconnected"
    elseif not incoming and kind ~= "water_pump" and kind ~= "tank" then status = "input_disconnected"
    elseif outgoing.amount >= outgoing.capacity then status = "output_full"
    elseif outgoing.amount > 0 and (kind == "water_pump" and outgoing.fluid_id ~= "water"
        or incoming and incoming.amount > 0 and incoming.fluid_id ~= outgoing.fluid_id
        or tank_state and tank_state.amount > 0 and tank_state.fluid_id ~= outgoing.fluid_id) then
        status = "incompatible"
    elseif kind == "water_pump" and tank_state.amount == tank_state.capacity then status = "buffer_full"
    elseif (kind == "pump" and charge < 5) or (kind == "water_pump" and charge < 10) then
        status = "insufficient_energy"
    end
    return {
        kind = kind, stats = stats, incoming = incoming, outgoing = outgoing, intake = intake, tank = tank_state,
        energy = charge, enabled = operating, status = status, direction = face(node, "front"),
    }
end

function fluid.device_info(pos)
    local node = core.get_node_or_nil(pos)
    if node then return operational(pos, node) end
end

function fluid.toggle(pos, player)
    if not fluid.can_access(pos, player) then return false end
    local node = core.get_node_or_nil(pos)
    local kind = node and types[node.name]
    if kind == "pump" or kind == "water_pump" then
        core.get_meta(pos):set_string("fluid_disabled", enabled(pos) and "1" or "")
    elseif kind == "valve" then
        node.name = node.name == closed and valve or closed
        core.swap_node(pos, node)
    else
        return false
    end
    return true
end

function fluid.rotate_device(pos, player, reverse)
    if not fluid.can_access(pos, player) then return false end
    local node = core.get_node_or_nil(pos)
    local kind = node and types[node.name]
    if not kind then return false end
    node.param2 = (node.param2 + (reverse and kind ~= "tank" and 2 or 1)) % 4
    core.swap_node(pos, node)
    transfer.touch(pos)
    if kind == "pump" or kind == "water_pump" then energy.refresh_endpoint(pos) end
    return true
end

fluid.register_storage(tank, {
    tanks = {main = {capacity = 200, max_input = 2, max_output = 2}},
    update_visual = fluid.tank_gauge.refresh,
})
fluid.register_storage(water_pump, {tanks = {main = {filter = "water", capacity = 10, max_input = 0, max_output = 2}}})

local labels = {
    [tank] = S("Fluid Tank"), [water_pump] = S("LV Water Pump"), [pump] = S("LV Fluid Pump"),
    [check] = S("Check Valve"), [valve] = S("Fluid Valve"), [closed] = S("Fluid Valve"),
}
local function is_pump(kind)
    return kind == "water_pump" or kind == "pump"
end

for name, kind in pairs(types) do
    local texture = name:gsub(":", "_")
    local sides = {texture .. ".png"}
    if kind == "tank" or is_pump(kind) then
        local top = is_pump(kind) and "luantorio_fluid_power_top.png" or texture .. ".png"
        sides = {top, texture .. ".png", texture .. ".png", texture .. ".png",
            texture .. ".png^luantorio_fluid_connector_input.png", texture .. ".png^luantorio_fluid_connector_output.png"}
    end
    local groups = {cracky = 2, luantorio_fluid_endpoint = 1, not_in_creative_inventory = name == closed and 1 or 0}
    if is_pump(kind) then groups.luantorio_energy_lv = 1 end
    local def = {
        description = labels[name], tiles = sides, groups = groups, paramtype2 = "facedir",
        drop = name == closed and valve or name,
        on_construct = function(pos)
            fluid.identity(pos)
            transfer.touch(pos)
            if is_pump(kind) then energy.on_node_placed(pos) end
        end,
        on_destruct = function(pos)
            transfer.forget(pos)
            if kind == "tank" then fluid.tank_gauge.remove(pos) end
            if is_pump(kind) then
                local id = core.get_meta(pos):get_string("energy_grid_id")
                core.after(0, function()
                    local node = core.get_node_or_nil(pos)
                    if node and not is_pump(types[node.name]) then energy.on_node_removed(pos, {energy_grid_id = id}) end
                end)
            end
        end,
        can_dig = function(pos, player)
            if not fluid.can_access(pos, player) or fluid.has_contents(pos) then return false end
            return player:get_wielded_item():get_tool_capabilities().groupcaps.cracky ~= nil
        end,
        on_rotate = function() return false end,
        on_rightclick = function(pos, _, player, stack)
            if kind == "valve" and fluid.toggle(pos, player) then
                local current = core.get_node(pos)
                core.chat_send_player(player:get_player_name(), current.name == closed and S("Fluid Valve closed.")
                    or S("Fluid Valve opened."))
            end
            fluid.ui.open(pos, player)
            return stack
        end,
    }
    if kind == "check" or kind == "valve" then
        def.drawtype, def.paramtype = "nodebox", "light"
        local pieces = {{-0.19,-0.19,-0.5,0.19,0.19,0.5}, {-0.33,-0.26,-0.24,0.33,0.26,0.24}}
        if kind == "valve" then
            pieces[#pieces + 1] = {-0.10,0.24,-0.10,0.10,0.42,0.10}
            pieces[#pieces + 1] = name == closed and {-0.07,0.41,-0.38,0.07,0.49,0.38}
                or {-0.38,0.41,-0.07,0.38,0.49,0.07}
        end
        def.node_box = {type = "fixed", fixed = pieces}
    end
    if is_pump(kind) then def.connect_sides = {"top"} end
    core.register_node(name, def)
    local max_transfer
    if kind == "pump" then max_transfer = 4 elseif kind == "check" or kind == "valve" then max_transfer = 2 end
    fluid.register_endpoint(name, {faces = faces, requests = requests, validate = validate, max_transfer = max_transfer})
    if is_pump(kind) then
        energy.register_endpoint(name, function(_, node)
            return {tier = 1, role = "consumer", capacity = 1000, max_input = 40, max_output = 0,
                face = vector.new(0, 1, 0)}
        end)
    end
end
