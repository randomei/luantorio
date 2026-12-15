local S = core.get_translator("luantorio")
local mb, machine = luantorio.multiblock, luantorio.machine_ui
local escape = core.formspec_escape
local ui = {}
luantorio.alloy_furnace_ui = ui

local statuses = {
    processing = S("Processing"), no_recipe = S("No recipe selected"),
    missing_input_a = S("Waiting for Input A"), missing_input_b = S("Waiting for Input B"),
    invalid_input = S("Incompatible ingredients"), no_energy = S("No Power"),
    output_full = S("Output Full"), disabled = S("Furnace Disabled"),
    invalid_recipe = S("Invalid Recipe"), recovery_required = S("Recovery required"),
}

local function percent(value, total)
    return math.floor(math.max(0, math.min(100, 100 * value / total)))
end

local function ingredient(parts, x, y, definition, stack)
    local actual = stack:get_name()
    local name = table.indexof(definition.items, actual) ~= -1 and actual or definition.items[1]
    local alternatives = {}
    for _, item in ipairs(definition.items) do alternatives[#alternatives + 1] = machine.item_name(item) end
    local help = S("Any one of: @1", table.concat(alternatives, "\n"))
    parts[#parts + 1] = machine.icon(x, y, name, definition.count)
    parts[#parts + 1] = ("tooltip[%.2f,%.2f;1,1;%s]"):format(x, y, escape(help))
end

local function render(pos, view, scroll, viewer, options)
    local location = ("nodemeta:%d,%d,%d"):format(pos.x, pos.y, pos.z)
    local unused_b = view.recipe and not view.recipe.input_b
    local target = not unused_b and viewer.input_target or "src_a"
    local status = view.status
    if options.show_recent_work and status == "processing" and view.recent == 0 then status = "idle" end
    local parts = {
        "formspec_version[8]size[13.55,12.25]",
        "box[0.35,0.94;3.78,4.90;#211E1BE8]",
        "box[4.30,0.94;8.89,2.38;#2D2822E8]",
        "box[4.30,3.47;8.89,3.25;#211E1BE8]",
        machine.label(0.38, 0.49, options.title),
        machine.label(8.27, 0.49, mb.describe(view.structure)),
        machine.label(0.58, 1.28, S("Recipes")),
        machine.label(0.58, options.show_recent_work and 6.05 or 5.34, options.statuses[status]),
        machine.label(4.58, 3.78, S("Input A")),
        machine.label(6.10, 3.78, unused_b and S("Unused") or S("Input B")),
        machine.label(7.65, 3.78, S("Output")),
        machine.label(9.26, 3.78, S("Progress")),
        machine.label(9.26, 5.13, S("Energy")),
        ("list[%s;src_a;4.58,4.05;1,1;]list[%s;src_b;6.10,4.05;1,1;]list[%s;dst;7.65,4.05;1,1;]"):format(
            location, location, location),
        machine.bar(9.26, 5.49, 3.55, percent(view.energy, view.capacity), "luantorio_generator_bar_energy.png"),
        machine.label(9.26, 5.96, S("@1 / @2 FE", view.energy, view.capacity)),
        "tooltip[9.26,5.20;3.55,1.02;" .. escape(S("Maximum working rate: @1 FE/s", options.rate)
            .. "\n" .. S("Maximum intake: @1 FE/s", options.intake)) .. "]",
        machine.label(4.58, 5.41, S("Shift-click target")),
        "button[4.58,5.70;1.43,0.65;shift_a;" .. escape((target == "src_a" and "✓ " or "") .. S("Input A")) .. "]",
        "button[0.46,6.53;2.72,0.63;" .. (view.enabled and "disable;" .. escape(S("Disable"))
            or "enable;" .. escape(S("Enable"))) .. "]",
        "button[0.46,7.36;2.72,0.67;cancel;" .. escape(S("Cancel Batch")) .. "]",
        "button[0.46,8.19;2.72,0.63;maintenance;" .. escape(S("Maintenance")) .. "]",
        machine.label(3.43, 6.98, S("Player inventory")),
        "list[current_player;main;3.43,7.25;8,4;]",
        ("listring[current_player;main]listring[%s;%s]listring[current_player;main]"):format(location, target),
    }
    if not unused_b then
        parts[#parts + 1] = "button[6.10,5.70;1.43,0.65;shift_b;"
            .. escape((target == "src_b" and "✓ " or "") .. S("Input B")) .. "]"
    end
    for _, list in ipairs({"src_a", "src_b", "dst"}) do
        if list ~= target then
            parts[#parts + 1] = ("listring[%s;%s]listring[current_player;main]"):format(location, list)
        end
    end
    machine.catalog(parts, options, view.selected_id, scroll)
    if options.show_recent_work then
        parts[#parts + 1] = machine.label(9.26, 6.42, S("Recent work: @1 FE/s", view.recent))
    end

    local recipe = view.recipe
    if recipe then
        local output = ItemStack(recipe.output)
        parts[#parts + 1] = machine.label(4.58, 1.30, S("Selected recipe"))
        parts[#parts + 1] = machine.label(4.58, 1.81, recipe.label)
        ingredient(parts, 4.65, 2.03, recipe.input_a, view.a)
        if recipe.input_b then
            parts[#parts + 1] = machine.label(5.77, 2.48, "+")
            ingredient(parts, 6.14, 2.03, recipe.input_b, view.b)
        end
        parts[#parts + 1] = machine.label(7.28, 2.48, "→")
        parts[#parts + 1] = machine.icon(7.85, 2.03, output:get_name(), output:get_count())
        parts[#parts + 1] = machine.label(9.26, 2.24, S("@1 FE per batch", recipe.energy))
        parts[#parts + 1] = machine.label(9.26, 2.74, S("@1 s at full power", recipe.energy / options.rate))
        parts[#parts + 1] = machine.bar(9.26, 4.16, 3.55, percent(view.work, recipe.energy))
        parts[#parts + 1] = machine.label(9.26, 4.57, S("@1 / @2 FE", view.work, recipe.energy))
    else
        parts[#parts + 1] = machine.label(4.58, 1.48, S("No recipe selected"))
    end
    return table.concat(parts)
end

function ui.register(furnace, options)
    options = options or {
        title = S("Advanced Alloy Furnace"), form_prefix = "luantorio:alloy_furnace_",
        recipes = luantorio.recipes.alloying, rate = 80, intake = 160, statuses = statuses,
    }
    return machine.register({
        form_prefix = options.form_prefix, recipes = options.recipes, get_recipes = options.get_recipes,
        render = function(pos, view, scroll, viewer) return render(pos, view, scroll, viewer, options) end,
        view = furnace.view,
        identity = function(pos)
            local instance = mb.get_instance(pos)
            if instance and instance.state == "formed" then
                return instance.id .. ":" .. instance.generation .. ":" .. core.get_meta(pos):get_string("mb_uid")
            end
        end,
        can_use = function(pos, player)
            return mb.get_state(pos) == "formed" and mb.can_access(pos, player)
        end,
        select = function(pos, id)
            if mb.is_operational(pos) then return furnace.select(pos, id) end
        end,
        action = function(pos, player, fields, viewer)
            if not mb.is_operational(pos) then return true end
            if fields.maintenance then
                mb.ui.open(pos, player, true)
                return true
            elseif fields.shift_a or fields.shift_b then
                viewer.input_target = fields.shift_a and "src_a" or "src_b"
                return "refresh"
            elseif fields.cancel then
                furnace.cancel(pos)
            elseif fields.enable or fields.disable then
                furnace.enable(pos, fields.enable ~= nil)
            end
        end,
    })
end
