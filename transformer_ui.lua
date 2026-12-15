local S = core.get_translator("luantorio")
local mb, machine = luantorio.multiblock, luantorio.machine_ui
local escape = core.formspec_escape
local ui = {}
luantorio.transformer_ui = ui

local statuses = {
    transferring = S("Transferring"), charging = S("Charging"), discharging = S("Discharging"),
    idle = S("Idle"), full = S("Buffer Full"), empty = S("Buffer Empty"), no_supply = S("No MV Supply"),
    no_demand = S("No LV Demand"), unavailable = S("Network Unavailable"),
    disabled = S("Transformer Disabled"), invalid = S("Structure Invalid"),
}
local connections = {
    connected = S("Connected"), incompatible_tier = S("Incompatible Energy Tier"),
    unavailable = S("Network Unavailable"),
}

local function panel(parts, x, data, heading, disconnected, rate, maximum)
    local label = machine.label
    parts[#parts + 1] = label(x, 1.7, heading)
    parts[#parts + 1] = label(x, 2.26, connections[data.connection] or disconnected)
    if data.grid then parts[#parts + 1] = label(x, 2.77, S("Grid @1 · Tier @2", data.grid.id, data.grid.tier)) end
    parts[#parts + 1] = label(x, 3.38, rate)
    parts[#parts + 1] = label(x, 3.89, S("@1 / @2 FE/s", data.rate, maximum))
end

local function render(_, view)
    local label = machine.label
    local percent = math.floor(math.max(0, math.min(100, 100 * view.stored / view.capacity)))
    local toggle = view.enabled and ("disable;" .. escape(S("Disable Transformer")))
        or ("enable;" .. escape(S("Enable Transformer")))
    local parts = {
        "formspec_version[8]size[13.8,8.0]",
        "box[0.35,1.30;6.43,3.04;#27231DE8]box[7.02,1.30;6.43,3.04;#27231DE8]",
        "box[0.35,4.59;13.10,1.64;#242D30E8]",
        label(0.38, 0.43, S("MV-LV Step-Down Transformer")),
        label(7.38, 0.43, mb.describe(view.state) .. " · " .. (view.enabled and S("Enabled") or S("Disabled"))),
        label(7.38, 0.91, statuses[view.status]),
        label(0.63, 4.93, S("Energy Buffer")),
        machine.bar(0.63, 5.29, 7.38, percent, "luantorio_generator_bar_energy.png"),
        label(0.63, 5.94, S("@1 / @2 FE", view.stored, view.capacity)),
        label(8.48, 5.13, S("Transfer Direction") .. "  MV → LV"),
        label(8.48, 5.78, S("Efficiency") .. "  100%"),
        "button[0.35,6.83;5.25,0.74;" .. toggle .. "]",
        "button[9.06,6.83;4.39,0.74;maintenance;" .. escape(S("Maintenance")) .. "]",
    }
    panel(parts, 0.63, view.input, S("MV Input"), S("MV Disconnected"), S("Input Rate"), view.max_rate)
    panel(parts, 7.30, view.output, S("LV Output"), S("LV Disconnected"), S("Output Rate"), view.max_rate)
    return table.concat(parts)
end

function ui.register(transformer)
    return machine.register({
        form_prefix = "luantorio:transformer_", recipes = {}, render = render, view = transformer.view,
        identity = function(pos)
            local instance = mb.get_instance(pos)
            if instance then return instance.id .. ":" .. instance.generation .. ":" .. core.get_meta(pos):get_string("mb_uid") end
        end,
        can_use = function(pos, player) return mb.get_state(pos) == "formed" and mb.can_access(pos, player) end,
        action = function(pos, player, fields)
            if not mb.is_operational(pos) then return true end
            if fields.maintenance then
                mb.ui.open(pos, player, true)
                return true
            end
            if fields.enable and not fields.disable then
                transformer.enable(pos, true)
                return "refresh"
            end
            if fields.disable and not fields.enable then
                transformer.enable(pos, false)
                return "refresh"
            end
        end,
    })
end
