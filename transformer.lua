local S = core.get_translator("luantorio")
local mb, energy = luantorio.multiblock, luantorio.energy
local controller = "luantorio:transformer_mv_lv_controller"
local active = controller .. "_active"
local capacity, rate = 8000, 320
local transformer = {}
luantorio.transformer = transformer

local effects, transferring = {}, {}
local hash = core.hash_node_position

local function enabled(pos)
    return core.get_meta(pos):get_int("transformer_disabled") == 0
end

local function stop(pos)
    local key = hash(pos)
    effects[key], transferring[key] = nil, nil
    if core.get_node(pos).name == active then mb.set_active(pos, false) end
end

local function activity(pos)
    transferring[hash(pos)] = pos
end

function transformer.enable(pos, value)
    if type(value) ~= "boolean" or not mb.is_operational(pos) then return false end
    local node = core.get_node(pos)
    if node.name ~= controller and node.name ~= active then return false end
    core.get_meta(pos):set_int("transformer_disabled", value and 0 or 1)
    if not value then stop(pos) end
    transformer.ui.refresh(pos)
    return true
end

local function side(port)
    local view = {rate = 0}
    local grid = energy.get_grid(port.pos)
    if not grid or grid.blocked then view.connection = "unavailable"; return view end
    local neighbor, reason = energy.get_neighbor(port.pos, port.direction)
    if not neighbor then view.connection = reason; return view end
    if energy.get_grid(neighbor) ~= grid then view.connection = "unavailable"; return view end
    view.connection, view.grid = "connected", grid
    view.rate = math.abs(energy.get_transfer_rate(port.pos))
    return view
end

local function status(view)
    if view.state == "suspended" then return "unavailable" end
    if view.state ~= "formed" then return "invalid" end
    if not view.enabled then return "disabled" end
    local input, output = view.input, view.output
    if input.rate > 0 and output.rate > 0 then return "transferring" end
    if input.rate > 0 then return "charging" end
    if output.rate > 0 then return "discharging" end
    if input.connection == "unavailable" or output.connection == "unavailable" then return "unavailable" end
    if view.stored == capacity then return "full" end
    if input.grid and input.grid.last_supply + (input.grid.last_storage_supply or 0) == 0 then return "no_supply" end
    if output.grid and output.grid.last_demand == 0 then return "no_demand" end
    if view.stored == 0 then return "empty" end
    return "idle"
end

function transformer.view(pos)
    local view = {
        state = mb.get_state(pos), enabled = enabled(pos), stored = core.get_meta(pos):get_int("energy"),
        capacity = capacity, max_rate = rate, input = {rate = 0}, output = {rate = 0},
    }
    if view.state == "formed" then
        for _, port in ipairs(mb.get_ports(pos)) do
            view[port.role == "energy_input" and "input" or "output"] = side(port)
        end
    end
    if not view.enabled then view.input.rate, view.output.rate = 0, 0 end
    view.status = status(view)
    return view
end

local function recover(pos, player, confirmed)
    local meta = core.get_meta(pos)
    local stored = meta:get_int("energy")
    if type(confirmed) ~= "number" or confirmed <= 0 or stored ~= confirmed then
        return S("Energy or structure changed. Confirm the current amount.")
    end
    meta:set_int("energy", 0)
    stop(pos)
    core.log("action", ("[Luantorio] %s disposed of %d FE at %s"):format(
        player:get_player_name(), stored, core.pos_to_string(pos)))
    return S("Disposed of @1 FE.", stored)
end

local front, panel = "luantorio_transformer_front.png", "luantorio_transformer_panel.png"
local definition = {
    description = S("MV-LV Transformer Controller"), paramtype2 = "facedir", groups = {cracky = 2},
    tiles = {panel, panel, panel, panel, panel, front},
    on_rotate = function() return false end,
    on_destruct = function(pos) stop(pos); transformer.ui.close(pos) end,
}
local lit = table.copy(definition)
lit.tiles[6] = "luantorio_transformer_front_active.png"
lit.light_source = 3
lit.drop = controller
lit.groups.not_in_creative_inventory = 1
core.register_node(controller, definition)
core.register_node(active, lit)

transformer.ui = luantorio.transformer_ui.register(transformer)
mb.register_structure({
    id = "transformer_mv_lv", version = 1, description = S("MV-LV Step-Down Transformer"),
    controller = controller, active_controller = active, layers = {{"MCL"}},
    symbols = {
        M = {node = "luantorio:energy_port_mv", role = "energy_input", port_id = "mv_input", tier = 2, face = "left"},
        L = {node = "luantorio:energy_port_lv", role = "energy_output", port_id = "lv_output", tier = 1, face = "right"},
    },
    energy = {capacity = capacity, max_input = rate, max_output = rate, kind = "transformer"},
    recover_formed = true,
    callbacks = {
        on_invalidate = stop, on_suspend = stop, on_unform = stop, on_resume = stop,
        energy_enabled = enabled, recovery_state = enabled,
        on_energy_received = activity, on_energy_drawn = activity,
        open_ui = function(pos, player)
            local name = player:get_player_name()
            local uid = core.get_meta(pos):get_string("mb_uid")
            core.after(0, function()
                local viewer = core.get_player_by_name(name)
                if viewer and mb.can_access(pos, viewer) and core.get_meta(pos):get_string("mb_uid") == uid then
                    if mb.is_operational(pos) then transformer.ui.open(pos, viewer) else mb.ui.open(pos, viewer) end
                end
            end)
        end,
        describe_resources = function(pos)
            return enabled(pos) and S("Transformer Enabled") or S("Transformer Disabled")
        end,
        recover_resources = recover,
        can_dismantle = function(pos) return not mb.get_instance(pos) end,
    },
})

energy.register_after_cycle(function()
    for key, pos in pairs(effects) do
        if not transferring[key] then stop(pos) end
    end
    for key, pos in pairs(transferring) do
        if not effects[key] then mb.set_active(pos, true) end
    end
    effects, transferring = transferring, {}
    transformer.ui.refresh()
end)

core.register_lbm({
    name = "luantorio:reset_transformer_indicator", nodenames = {active}, run_at_every_load = true,
    action = stop,
})
