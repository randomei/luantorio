local S = core.get_translator("luantorio")
local mb, machine = luantorio.multiblock, luantorio.machine_ui
local escape = core.formspec_escape

local statuses = {
    waiting = S("Waiting for input"), invalid_input = S("Invalid ingredient"),
    no_energy = S("Insufficient energy"), product_full = S("Primary output full"),
    gravel_full = S("Gravel output full"), secondary_full = S("Secondary output full"),
    incompatible_output = S("Incompatible output"), disabled = S("Disabled"),
    incompatible_work = S("Incompatible work"), recovery_required = S("Recovery required"),
}

local function percent(value, total)
    return math.floor(math.max(0, math.min(100, 100 * value / total)))
end

local function render(pos, view)
    local location = ("nodemeta:%d,%d,%d"):format(pos.x, pos.y, pos.z)
    local recipe = view.recipe
    local secondary = recipe and ItemStack(recipe.byproduct)
    local gravel = secondary and secondary:get_name() == "default:gravel"
    local status = view.status == "ready" and (view.recent > 0 and S("Sieving") or S("Idle"))
        or statuses[view.status]
    local parts = {
        "formspec_version[8]size[12.15,12.35]",
        "box[0.35,0.93;11.45,1.18;#2D2822E8]",
        "box[0.35,2.25;11.45,3.54;#211E1BE8]",
        machine.label(0.38, 0.48, S("Industrial Sieve")),
        machine.label(6.10, 0.48, mb.describe(view.structure)),
        machine.label(0.60, 1.24, S("Energy buffer")),
        machine.label(3.08, 1.24, S("@1 / @2 FE", view.energy, view.capacity)),
        machine.bar(0.60, 1.56, 4.78, percent(view.energy, view.capacity), "luantorio_generator_bar_energy.png"),
        machine.label(6.10, 1.24, S("Recent work: @1 FE/s", view.recent)),
        machine.label(6.10, 1.57, S("Maximum working rate: @1 FE/s", view.rate)),
        machine.label(6.10, 1.90, S("Maximum intake: @1 FE/s", view.intake)),
        machine.label(0.60, 2.58, status),
        machine.label(0.60, 3.19, S("Input")),
        machine.label(2.52, 3.37, S("Progress")),
        machine.label(6.10, 3.19, S("Primary output")),
        machine.label(8.93, 3.19, gravel and S("Gravel output") or S("Secondary output")),
        ("list[%s;src;0.60,3.43;1,1;]list[%s;dst_product;6.10,3.43;1,1;]" ..
            "list[%s;dst_gravel;8.93,3.43;1,1;]"):format(location, location, location),
        machine.bar(2.52, 3.67, 2.89, recipe and percent(view.work, recipe.energy) or 0),
        machine.label(2.52, 4.12, S("@1 / @2 FE", view.work, recipe and recipe.energy or 0)),
        "button[0.35,6.03;2.42,0.65;enable;" .. escape(view.enabled and S("Disable") or S("Enable")) .. "]",
        "button[2.97,6.03;2.72,0.65;cancel;" .. escape(S("Cancel work")) .. "]",
        "button[8.91,6.03;2.89,0.65;maintenance;" .. escape(S("Maintenance")) .. "]",
        machine.label(0.60, 7.00, S("Player inventory")),
        "list[current_player;main;0.60,7.23;8,4;]",
        ("listring[current_player;main]listring[%s;src]listring[current_player;main]" ..
            "listring[%s;dst_product]listring[current_player;main]" ..
            "listring[%s;dst_gravel]listring[current_player;main]"):format(location, location, location),
    }
    if recipe then
        local output = ItemStack(recipe.output)
        parts[#parts + 1] = machine.label(6.10, 2.58, recipe.label)
        parts[#parts + 1] = machine.icon(0.60, 4.64, recipe.input, 1)
        parts[#parts + 1] = machine.label(1.70, 5.13, "×" .. recipe.input_count)
        parts[#parts + 1] = machine.icon(6.10, 4.64, output:get_name(), 1)
        parts[#parts + 1] = machine.label(7.20, 5.13, "×" .. output:get_count())
        parts[#parts + 1] = machine.icon(8.93, 4.64, secondary:get_name(), 1)
        parts[#parts + 1] = machine.label(10.03, 5.13, "×" .. secondary:get_count())
        parts[#parts + 1] = machine.label(2.52, 5.13, S("@1 s at full power", recipe.energy / view.rate))
    end
    return table.concat(parts)
end

luantorio.sieve_ui = {
    register = function(sieve)
        return machine.register_automatic_multiblock(sieve, "industrial_sieve", "luantorio:sieve_", render)
    end,
}
