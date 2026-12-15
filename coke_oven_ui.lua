local S = core.get_translator("luantorio")
local mb, fluid, machine = luantorio.multiblock, luantorio.fluids, luantorio.machine_ui
local escape = core.formspec_escape

local statuses = {
    processing = S("Coking"), no_input = S("No Coal"), item_output_full = S("Item Output Full"),
    fluid_output_full = S("Creosote Tank Full"), disabled = S("Oven Disabled"),
    invalid_recipe = S("Invalid Recipe"), recovery_required = fluid.ui.state("recovery_required"),
}
local ui = {}
luantorio.coke_oven_ui = ui

function ui.status(status)
    return statuses[status]
end

local function build(pos, view)
    local recipe, tank = view.recipe, view.tank
    local max_time = recipe and recipe.time or 0
    local percent = max_time > 0 and math.floor(math.min(1, view.progress / max_time) * 100) or 0
    local location = ("nodemeta:%d,%d,%d"):format(pos.x, pos.y, pos.z)
    local parts = {
        "formspec_version[8]size[12.15,12.05]",
        "box[0.35,0.96;7.1,2.4;#2D2822E8]",
        "box[0.35,3.54;7.1,1.98;#211E1BE8]",
        "box[7.65,0.96;4.15,4.56;#211E1BE8]",
        machine.label(0.48, 0.49, S("Coke Oven")),
        machine.label(4.0, 0.49, mb.describe(view.structure)),
        machine.label(8.0, 0.49, statuses[view.status]),
        machine.label(0.58, 1.3, S("Input")),
        machine.label(2.28, 1.3, S("Progress")),
        machine.label(6.08, 1.3, S("Output")),
        ("list[%s;src;0.58,1.59;1,1;]list[%s;dst;6.08,1.59;1,1;]"):format(location, location),
        machine.bar(2.27, 1.89, 3.21, percent),
        machine.label(2.27, 2.34, S("@1 / @2 s", math.floor(view.progress), max_time)),
        machine.label(0.58, 2.98, S("No Electricity Required")),
        machine.label(0.58, 3.86, S("Coking Recipe")),
        machine.label(7.92, 1.3, S("Creosote")),
        machine.label(0.78, 6.6, S("Player inventory")),
        "list[current_player;main;0.78,6.91;8,4;]",
        "listring[current_player;main]" .. ("listring[%s;src]listring[current_player;main]listring[%s;dst]"):format(
            location, location),
        "button[0.42,5.75;2.26,0.62;" .. (view.enabled and "disable;" .. escape(S("Disable"))
            or "enable;" .. escape(S("Enable"))) .. "]",
        "button[2.83,5.75;4.14,0.62;cancel;" .. escape(S("Cancel Current Batch")) .. "]",
        "button[8.0,5.75;3.5,0.62;maintenance;" .. escape(S("Maintenance")) .. "]",
    }
    local liquid = fluid.get_fluid("creosote")
    if recipe then
        local result = ItemStack(recipe.output)
        parts[#parts + 1] = machine.icon(0.58, 4.12, recipe.input, recipe.input_count)
        parts[#parts + 1] = machine.label(1.73, 4.56, "→")
        parts[#parts + 1] = machine.icon(2.27, 4.12, result:get_name(), result:get_count())
        parts[#parts + 1] = machine.label(3.43, 4.56, "+")
        parts[#parts + 1] = "image[3.91,4.20;0.68,0.68;" .. escape(liquid.icon) .. "]"
        parts[#parts + 1] = machine.label(4.67, 4.56, S("@1 L", recipe.fluid_output.amount))
        parts[#parts + 1] = machine.label(5.49, 4.56, S("@1 s", recipe.time))
        parts[#parts + 1] = "tooltip[5.40,4.27;1.52,0.64;" .. escape(S("Processing Time")) .. "]"
    end
    if tank then
        fluid.ui.gauge(parts, 7.98, 1.61, 1.19, 3.46, tank)
        parts[#parts + 1] = "image[9.66,1.62;0.84,0.84;" .. escape(liquid.icon) .. "]"
        parts[#parts + 1] = machine.label(9.54, 2.94, S("@1 / @2 L", tank.amount, tank.capacity))
        local description = S("@1 · @2 / @3 L", liquid.description, tank.amount, tank.capacity)
        parts[#parts + 1] = "tooltip[7.98,1.61;1.19,3.46;" .. escape(description) .. "]"
        if tank.amount == tank.capacity then
            parts[#parts + 1] = machine.label(9.54, 3.42, S("Full"))
        end
    end
    return table.concat(parts)
end

function ui.register(oven)
    return machine.register({
        form_prefix = "luantorio:coke_oven_",
        recipes = {},
        render = build,
        view = oven.view,
        identity = function(pos)
            local instance = mb.get_instance(pos)
            if not instance or instance.state ~= "formed" then return end
            return instance.id .. ":" .. instance.generation .. ":" .. core.get_meta(pos):get_string("mb_uid")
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
            if fields.cancel then
                oven.cancel(pos)
            elseif fields.enable or fields.disable then
                oven.set_enabled(pos, fields.enable ~= nil)
            end
        end,
    })
end
