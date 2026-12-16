local S = core.get_translator("luantorio")
local fluid, network, transfer = luantorio.fluids, luantorio.fluid_network, luantorio.fluid_transfer
local ui = {}
fluid.ui = ui

local escape = core.formspec_escape
local sessions, serial = {}, 0
local states = {
    ready = S("Ready"), dirty = S("Topology changed"), unavailable = S("Network Unavailable"),
    conflict = S("Incompatible Fluid"), oversized = S("Pipe network exceeds 1024 pipes"),
    recovery_required = S("Recovery required"),
    idle = S("Idle"), running = S("Running"), disabled = S("Disabled"), no_water = S("No Water Source"),
    insufficient_energy = S("Insufficient Energy"), buffer_full = S("Internal Buffer Full"),
    output_disconnected = S("Output Disconnected"), input_disconnected = S("Input Disconnected"),
    output_full = S("Output Full"), incompatible = S("Incompatible Fluid"),
    same_network = S("Input and output share the same network"),
}

function ui.state(state)
    return states[state] or S("Unavailable")
end

local function label(parts, x, y, text)
    parts[#parts + 1] = ("label[%g,%g;%s]"):format(x, y, escape(text))
end

local function button(parts, x, y, w, field, title)
    parts[#parts + 1] = ("button[%g,%g;%g,0.65;%s;%s]"):format(x, y, w, field, escape(title))
end

function ui.fill_gauge(parts, x, y, width, height, amount, capacity, color)
    local ratio = capacity > 0 and math.max(0, math.min(1, amount / capacity)) or 0
    parts[#parts + 1] = ("box[%.3f,%.3f;%.3f,%.3f;#3F3430]"):format(x, y, width, height)
    x, y, width, height = x + 0.12, y + 0.12, width - 0.24, height - 0.24
    parts[#parts + 1] = ("box[%.3f,%.3f;%.3f,%.3f;#161A1F]"):format(x, y, width, height)
    if color and ratio > 0 then
        parts[#parts + 1] = ("box[%.3f,%.3f;%.3f,%.3f;%s]"):format(
            x, y + height * (1 - ratio), width, height * ratio, color)
    end
    for i = 0, 4 do
        parts[#parts + 1] = ("box[%.3f,%.3f;%.3f,0.019;#D4C0A2]"):format(
            x + width * 0.6, y + (height - 0.02) * i * 0.25, width * 0.4)
    end
    return math.floor(ratio * 100 + 0.5)
end

function ui.gauge(parts, x, y, width, height, tank)
    local def = fluid.get_fluid(tank.fluid_id)
    return ui.fill_gauge(parts, x, y, width, height, tank.amount or 0, tank.capacity or 0, def and def.color)
end

local function liquid(parts, tank)
    local def = fluid.get_fluid(tank.fluid_id)
    local amount = tank.amount or 0
    local max = tank.capacity or 0
    local percent = ui.gauge(parts, 0.53, 1.51, 1.22, 4.52, tank)
    if def and amount > 0 then
        parts[#parts + 1] = "image[2.12,1.45;0.75,0.75;" .. escape(def.icon) .. "]"
    end
    label(parts, 3.05, 1.75, def and def.description or (amount == 0 and S("Empty") or S("Unknown Fluid")))
    label(parts, 2.15, 2.42, S("@1 / @2 L · @3% full", amount, max, percent))
    label(parts, 2.15, 2.9, S("Free capacity @1 L", math.max(0, max - amount)))
end

local function device_name(net)
    if not net then return S("Disconnected") end
    if net.state ~= "ready" then return ui.state(net.state) end
    return net.id
end

local function network_form(parts, session)
    local net = network.get_network(session.pos)
    local stats = net and network.get_statistics(net.id)
    label(parts, 0.53, 0.52, S("Brass Pipe Network"))
    label(parts, 0.53, 1.07, net and S("@1 · @2", net.id or S("Unassigned"), ui.state(net.state)) or S("Unassigned"))
    if not net then return end
    liquid(parts, net)
    label(parts, 2.15, 3.52, S("Pipes @1 · Connected endpoints @2", net.pipe_count, stats and stats.endpoints or 0))
    label(parts, 2.15, 4.07, S("Input @1 / @2 L/s", stats and stats.input or 0, net.max_input))
    label(parts, 2.15, 4.59, S("Output @1 / @2 L/s", stats and stats.output or 0, net.max_output))
    label(parts, 2.15, 5.12, S("Net change @1 L/s", stats and stats.net or 0))
    if net.diagnostic then label(parts, 2.15, 5.64, ui.state(net.diagnostic)) end
end

function ui.bucket_supported()
    return core.registered_items["bucket:bucket_empty"] and core.registered_items["bucket:bucket_water"]
end

local function manual_buttons(parts, session, tank)
    if tank.state ~= "ready" then
        label(parts, 0.53, 7.12, ui.state(tank.state))
        return
    end
    if session.confirm then
        local def = fluid.get_fluid(session.confirm.fluid_id)
        label(parts, 0.53, 6.42, S("Discard @1 L of @2?", session.confirm.amount, def and def.description or S("Unknown Fluid")))
        button(parts, 0.53, 6.72, 3.3, "confirm", S("Confirm disposal"))
        button(parts, 4.0, 6.72, 2.4, "cancel", S("Cancel"))
    else
        local x = 0.53
        if session.kind ~= "water_pump" then
            button(parts, x, 6.68, 3.15, "deposit", S("Empty held container"))
            x = 3.79
        end
        if tank.amount > 0 then button(parts, x, 6.68, 3.1, "withdraw", S("Fill held container")) end
        if tank.amount > 0 then button(parts, 7.04, 6.68, 3.4, "dispose", S("Discard fluid")) end
    end
end

local function direction_name(dir)
    if dir.x > 0 then return S("East") end
    if dir.x < 0 then return S("West") end
    if dir.z > 0 then return S("North") end
    return S("South")
end

local function device_form(parts, session)
    local info = fluid.device_info(session.pos)
    local node = core.get_node(session.pos)
    local def = core.registered_nodes[node.name]
    if not info or not def then return end
    label(parts, 0.53, 0.52, def.description)
    local kind = info.kind
    local status = ui.state(info.status)
    if kind == "valve" then status = info.enabled and S("Open") or S("Closed") end
    label(parts, 0.53, 1.07, status)
    local box = info.tank
    if box then liquid(parts, box) end
    local x = box and 2.15 or 0.53
    local y = box and 3.48 or 1.7
    if kind == "water_pump" then
        label(parts, x, y, S("Intake @1", info.intake and S("Water") or ui.state(info.intake == nil and "unavailable" or "no_water")))
    else
        label(parts, x, y, S("Input network @1", device_name(info.incoming)))
    end
    label(parts, x, y + 0.45, S("Output network @1", device_name(info.outgoing)))
    if kind == "tank" and box then
        local stats = transfer.statistics(box.key)
        label(parts, x, y + 1.0, S("Input @1 / @2 L/s", stats.input, box.max_input))
        label(parts, x, y + 1.44, S("Output @1 / @2 L/s", stats.output, box.max_output))
    else
        label(parts, x, y + 0.9, S("Output @1 / @2 L/s", info.stats.throughput, kind == "pump" and 4 or 2))
    end
    if kind == "pump" or kind == "water_pump" then
        label(parts, 7.40, 0.52, S("@1 / @2 FE", info.energy, 1000))
        label(parts, x, y + 1.35, S("Energy use @1 FE/s", info.stats.energy))
        if kind == "water_pump" then
            label(parts, x, y + 1.8, S("Water production @1 / @2 L/s", info.stats.production, 2))
        elseif info.stats.fluid_id then
            local def_fluid = fluid.get_fluid(info.stats.fluid_id)
            if def_fluid then label(parts, x, y + 1.8, def_fluid.description) end
        end
        button(parts, 7.65, 0.86, 2.75, "enable", info.enabled and S("Disable") or S("Enable"))
    elseif kind == "valve" or kind == "check" then
        label(parts, x, y + 1.35, S("Output faces @1", direction_name(info.direction)))
        if kind == "valve" then label(parts, x, y + 1.80, ui.state(info.status)) end
    end
    if box then manual_buttons(parts, session, box) end
end

local function controller_form(parts, session)
    local details = luantorio.multiblock.controller_details(session.pos)
    if not details then return end
    label(parts, 0.53, 0.52, details.description)
    local names = {}
    local tanks = fluid.get_tanks(session.pos)
    for name in pairs(tanks) do names[#names + 1] = name end
    table.sort(names)
    session.tanks = names
    session.index = math.min(session.index or 1, #names)
    session.tank_id = names[session.index]
    local tank = tanks[session.tank_id]
    if tank then
        local options = {}
        for i, name in ipairs(names) do options[i] = escape(name) end
        parts[#parts + 1] = "dropdown[0.53,0.89;5.5,0.5;tank;"
            .. table.concat(options, ",") .. ";" .. session.index .. ";true]"
        liquid(parts, tank)
        manual_buttons(parts, session, tank)
    end
    button(parts, 7.65, 0.86, 2.75, "back", S("Maintenance"))
end

local function render(session)
    serial = serial + 1
    session.formname = "luantorio:fluid_ui_" .. serial
    local parts = {"formspec_version[8]size[11,8.35]"}
    if session.kind == "pipe" then network_form(parts, session)
    elseif session.kind == "controller" then controller_form(parts, session)
    elseif session.kind == "standalone" then
        local tank = fluid.get_tank(session.pos, session.tank_id)
        label(parts, 0.53, 0.52, core.registered_nodes[core.get_node(session.pos).name].description)
        if tank then
            liquid(parts, tank)
            manual_buttons(parts, session, tank)
        end
    else device_form(parts, session) end
    button(parts, 8.15, 7.51, 2.25, "refresh", S("Refresh"))
    if session.message then label(parts, 0.53, 7.85, session.message) end
    core.show_formspec(session.name, session.formname, table.concat(parts))
end

local function controller_identity(pos)
    local details = luantorio.multiblock.controller_details(pos)
    if details then
        if not details.strict_sessions then return details.uid end
        return table.concat({details.uid, details.instance_id or "", details.generation or 0, details.state}, ":")
    end
end

function ui.open(pos, player, controller)
    if not fluid.can_access(pos, player) then return end
    local node = core.get_node_or_nil(pos)
    if not node then return end
    local kind = controller and next(fluid.get_tanks(pos)) and "controller"
        or network.is_pipe(node.name) and "pipe" or fluid.device_kind(node.name)
        or fluid.has_tank(node.name, "main") and "standalone"
    if not kind then return end
    local name = player:get_player_name()
    local session = {name = name, pos = vector.copy(pos), uid = fluid.identity(pos), kind = kind, tank_id = "main"}
    if kind == "controller" then
        session.structure = controller_identity(pos)
        if not session.structure then return end
    end
    sessions[name] = session
    render(session)
end

function ui.exchange(pos, tank_id, player, deposit)
    return luantorio.fluid_containers.exchange(pos, tank_id, player, deposit)
end

core.register_on_leaveplayer(function(player) sessions[player:get_player_name()] = nil end)
core.register_on_player_receive_fields(function(player, formname, fields)
    local name = player:get_player_name()
    local session = sessions[name]
    if not session or session.formname ~= formname then return end
    local pos = session.pos
    local node = core.get_node_or_nil(pos)
    if fields.quit or not node or node.name == "ignore" or not fluid.can_access(pos, player)
            or fluid.identity(pos) ~= session.uid
            or (session.kind == "controller" and controller_identity(pos) ~= session.structure) then
        sessions[name] = nil
        if not fields.quit then core.close_formspec(name, formname) end
        return true
    end
    session.message = nil
    if fields.back and session.kind == "controller" then
        sessions[name] = nil
        luantorio.multiblock.ui.open(pos, player, true)
        return true
    elseif fields.enable and (session.kind == "pump" or session.kind == "water_pump") then
        fluid.toggle(pos, player)
    elseif session.kind == "tank" or session.kind == "water_pump"
            or session.kind == "controller" or session.kind == "standalone" then
        local tank = fluid.get_tank(pos, session.tank_id)
        local confirmed = session.confirm
        session.confirm = nil
        if fields.confirm and confirmed and tank and tank.state == "ready" and tank.fluid_id == confirmed.fluid_id
                and tank.amount == confirmed.amount and tank.id == confirmed.id then
            local count, id = fluid.extract(pos, tank.id, tank.fluid_id, tank.amount, {kind = "manual", player = player})
            if count > 0 then
                core.log("action", "[Luantorio] " .. name .. " discarded " .. count .. " L of "
                    .. id .. " at " .. core.pos_to_string(pos))
                session.message = S("Discarded @1 L.", count)
            end
        elseif fields.dispose and tank and tank.state == "ready" and tank.amount > 0 then
            session.confirm = tank
        elseif not confirmed and ((fields.deposit and session.kind ~= "water_pump") or fields.withdraw) then
            local ok = ui.exchange(pos, session.tank_id, player, fields.deposit ~= nil)
            session.message = ok and S("Container exchanged.") or S("Container exchange unavailable.")
        elseif fields.tank and session.kind == "controller" then
            local index = tonumber(fields.tank)
            if fluid.integer(index, 1, #session.tanks) then session.index = index end
        end
    end
    render(session)
    return true
end)
