local S = core.get_translator("luantorio")
local mb, machine, fluid = luantorio.multiblock, luantorio.machine_ui, luantorio.fluids
local escape = core.formspec_escape
local ui = {}
luantorio.coal_plant_ui = ui

local statuses = {
    generating = S("Generating"), no_coal = S("No Coal"), no_water = S("No Water"),
    disabled = S("Disabled"), buffer_full = S("Energy Buffer Full"), idle = S("Idle"),
    recovery_required = fluid.ui.state("recovery_required"),
}

local function button(x, y, width, key, text)
    return ("button[%.2f,%.2f;%.2f,0.65;%s;%s]"):format(x, y, width, key, escape(text))
end

local function render(pos, view)
    local label = machine.label
    local loc = ("nodemeta:%d,%d,%d"):format(pos.x, pos.y, pos.z)
    local connection = view.grid and (view.grid.blocked and S("Network Unavailable")
        or S("Grid @1 · Tier @2", view.grid.id, view.grid.tier)) or S("MV Disconnected")
    if view.output > 0 and view.generation_rate == 0 then connection = connection .. " · " .. S("Discharging") end
    local parts = {
        "formspec_version[8]size[14,12.65]",
        "box[0.35,1.25;4.15,4.52;#362D25E8]box[4.73,1.25;4.00,4.52;#26343CE8]",
        "box[8.96,1.25;4.69,4.52;#3B3426E8]",
        label(0.47, 0.43, S("Coal Power Plant")),
        label(7.10, 0.36, mb.describe(view.structure) .. " · " .. (view.enabled and S("Generation Enabled") or S("Generation Disabled"))),
        label(7.10, 0.88, statuses[view.status]),
        label(0.58, 1.65, S("Coal Input")),
        ("list[%s;fuel;0.59,2.1;1,1;]listring[%s;fuel]listring[current_player;main]"):format(loc, loc),
        label(0.58, 3.40, S("Remaining Fuel Time")),
        machine.bar(0.58, 3.76, 3.52, math.floor(100 * view.remaining / view.fuel_time)),
        label(0.58, 4.44, S("@1 / @2 s", view.remaining, view.fuel_time)),
        label(0.58, 4.99, S("Energy per Coal")),
        label(0.58, 5.41, S("@1 FE", 3200)),
        label(4.96, 1.65, S("Water")),
        label(6.11, 2.19, S("@1 / @2 L", view.tank and view.tank.amount or 0, 100)),
        label(6.11, 3.08, S("Water Intake")),
        label(6.11, 3.59, S("@1 / @2 L/s", view.intake, 4)),
        label(6.11, 4.40, S("Water Use")),
        label(6.11, 4.93, S("@1 / @2 L/s", view.water_use, 1)),
        label(9.20, 1.65, S("MV Output")),
        label(9.20, 2.17, connection),
        label(9.20, 2.67, S("@1 / @2 FE/s", view.output, view.max_rate)),
        label(9.20, 3.13, S("Generation Rate")),
        label(9.20, 3.62, S("@1 / @2 FE/s", view.generation_rate, view.max_rate)),
        label(9.20, 4.18, S("Energy Buffer")),
        machine.bar(9.20, 4.54, 4.10, math.floor(100 * math.max(0, math.min(view.stored, view.capacity)) / view.capacity),
            "luantorio_generator_bar_energy.png"),
        label(9.20, 5.31, S("@1 / @2 FE", view.stored, view.capacity)),
        button(0.35, 6.03, 3.65, view.enabled and "disable" or "enable",
            view.enabled and S("Disable Generation") or S("Enable Generation")),
        button(10.65, 6.03, 3.00, "maintenance", S("Maintenance")),
        label(0.72, 7.19, S("Player inventory")),
        "list[current_player;main;0.72,7.53;8,4;]",
    }
    if view.tank then fluid.ui.gauge(parts, 4.96, 2.0, 0.88, 3.36, view.tank) end
    if fluid.ui.bucket_supported() then
        parts[#parts + 1] = button(4.22, 6.03, 3.03, "deposit", S("Empty held bucket"))
        parts[#parts + 1] = button(7.42, 6.03, 3.03, "withdraw", S("Fill held bucket"))
    end
    return table.concat(parts)
end

function ui.register(plant)
    return machine.register({
        form_prefix = "luantorio:coal_power_plant_", recipes = {}, render = render, view = plant.view,
        identity = function(pos)
            local details = mb.controller_details(pos)
            if not details or details.state ~= "formed" then return end
            return table.concat({details.uid, details.instance_id, details.generation}, ":")
        end,
        can_use = function(pos, player)
            return mb.get_state(pos) == "formed" and mb.can_access(pos, player)
        end,
        action = function(pos, player, fields)
            if not mb.is_operational(pos) then return true end
            if fields.maintenance then
                mb.ui.open(pos, player, true)
                return true
            end
            if fields.enable and not fields.disable then
                plant.enable(pos, true)
                return "refresh"
            elseif fields.disable and not fields.enable then
                plant.enable(pos, false)
                return "refresh"
            elseif (fields.deposit or fields.withdraw) and not (fields.deposit and fields.withdraw) then
                local ok = fluid.ui.exchange(pos, "water", player, fields.deposit ~= nil)
                core.chat_send_player(player:get_player_name(),
                    ok and S("Bucket exchanged.") or S("Bucket exchange unavailable."))
                return "refresh"
            end
        end,
    })
end
