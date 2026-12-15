local S = core.get_translator("luantorio")
local mb, machine = luantorio.multiblock, luantorio.machine_ui
local escape = core.formspec_escape

local statuses = {
    waiting = S("Waiting for input"), invalid_input = S("Unsupported wood"),
    no_energy = S("Insufficient energy"), product_full = S("Primary output full"),
    sawdust_full = S("Sawdust output full"), bark_full = S("Bark output full"),
    incompatible_output = S("Incompatible output"), disabled = S("Disabled"),
    incompatible_work = S("Incompatible work"), recovery_required = S("Recovery required"),
}
local outputs = {
    {role = "product", label = S("Primary output"), x = 5.87},
    {role = "sawdust", label = S("Sawdust output"), x = 8.29},
    {role = "bark", label = S("Bark output"), x = 10.71},
}

local function percent(value, total)
    return math.floor(math.max(0, math.min(100, 100 * value / total)))
end

local function preview(parts, x, name, count)
    parts[#parts + 1] = machine.icon(x, 4.64, name, 1)
    parts[#parts + 1] = machine.label(x + 1.10, 5.13, "×" .. count)
end

local function render(pos, view)
    local location = ("nodemeta:%d,%d,%d"):format(pos.x, pos.y, pos.z)
    local recipe = view.recipe
    local status = view.status == "ready" and (view.recent > 0 and S("Sawing") or S("Idle"))
        or statuses[view.status]
    local parts = {
        "formspec_version[8]size[13.45,12.35]",
        "box[0.35,0.93;12.75,1.18;#2D2822E8]",
        "box[0.35,2.25;12.75,3.54;#211E1BE8]",
        machine.label(0.38, 0.48, S("Industrial Sawmill")),
        machine.label(5.87, 0.48, mb.describe(view.structure)),
        machine.label(0.60, 1.24, S("Energy buffer")),
        machine.label(3.08, 1.24, S("@1 / @2 FE", view.energy, view.capacity)),
        machine.bar(0.60, 1.56, 4.78, percent(view.energy, view.capacity), "luantorio_generator_bar_energy.png"),
        machine.label(5.87, 1.24, S("Recent work: @1 FE/s", view.recent)),
        machine.label(5.87, 1.57, S("Maximum working rate: @1 FE/s", view.rate)),
        machine.label(5.87, 1.90, S("Maximum intake: @1 FE/s", view.intake)),
        machine.label(0.60, 2.58, status),
        machine.label(0.60, 3.19, S("Input")),
        machine.label(2.40, 3.37, S("Progress")),
        ("list[%s;src;0.60,3.43;1,1;]"):format(location),
        machine.bar(2.40, 3.67, 2.95, recipe and percent(view.work, recipe.energy) or 0),
        machine.label(2.40, 4.12, S("@1 / @2 FE", view.work, recipe and recipe.energy or 0)),
        "button[0.35,6.03;2.42,0.65;enable;" .. escape(view.enabled and S("Disable") or S("Enable")) .. "]",
        "button[2.97,6.03;2.72,0.65;cancel;" .. escape(S("Cancel work")) .. "]",
        "button[10.21,6.03;2.89,0.65;maintenance;" .. escape(S("Maintenance")) .. "]",
        machine.label(0.60, 7.00, S("Player inventory")),
        "list[current_player;main;0.60,7.23;8,4;]",
        ("listring[current_player;main]listring[%s;src]listring[current_player;main]"):format(location),
    }
    if recipe then
        parts[#parts + 1] = machine.label(5.87, 2.58, recipe.label)
        preview(parts, 0.60, recipe.input, recipe.input_count)
        parts[#parts + 1] = machine.label(2.40, 5.13, S("@1 s at full power", recipe.energy / view.rate))
    end
    for _, column in ipairs(outputs) do
        local list = "dst_" .. column.role
        parts[#parts + 1] = machine.label(column.x, 3.19, column.label)
        parts[#parts + 1] = ("list[%s;%s;%.2f,3.43;1,1;]listring[%s;%s]listring[current_player;main]"):format(
            location, list, column.x, location, list)
        if recipe then
            local output = recipe.outputs[column.role]
            if output then
                local stack = ItemStack(output)
                preview(parts, column.x, stack:get_name(), stack:get_count())
            else
                parts[#parts + 1] = machine.label(column.x, 5.13, S("Not produced"))
            end
        end
    end
    return table.concat(parts)
end

return function(sawmill)
    return machine.register_automatic_multiblock(sawmill, "industrial_sawmill", "luantorio:sawmill_", render)
end
