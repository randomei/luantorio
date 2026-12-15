local S = core.get_translator("luantorio")
local escape = core.formspec_escape
local columns, visible_rows = 3, 4
local row_height = 1.0
local scroll_units = 100
local scroll_field = "recipe_scroll"
local recipe_field = "recipe_"
local viewers = {}

local function display_name(item)
    local def = core.registered_items[item]
    return def and def.description and def.description:match("^[^\n]+") or item
end

local function catalog_limit(recipes)
    return math.max(0, math.ceil(#recipes / columns) - visible_rows) * scroll_units
end

local function catalog_scroll(recipes, selected)
    for i, recipe in ipairs(recipes) do
        if recipe.id == selected then
            local row = math.floor((i - 1) / columns)
            return math.min(catalog_limit(recipes), math.max(0, row - visible_rows + 1) * scroll_units)
        end
    end
    return 0
end

local function label(x, y, value)
    return ("label[%s,%s;%s]"):format(x, y, escape(value))
end

local function icon(x, y, name, count)
    return ("item_image[%s,%s;1,1;%s]tooltip[%s,%s;1,1;%s]"):format(
        x, y, escape(name .. " " .. count), x, y, escape(display_name(name)))
end

local function show_catalog(parts, definition, selection, scroll)
    local recipes = definition.get_recipes and definition.get_recipes() or definition.recipes
    local maximum = catalog_limit(recipes)
    if maximum > 0 then
        parts[#parts + 1] = ("scrollbaroptions[min=0;max=%d;smallstep=%d;largestep=%d;thumbsize=%d]" ..
            "scrollbar[3.77,1.58;0.25,4;vertical;%s;%d]" ..
            "scroll_container[0.55,1.58;3.15,4;%s;vertical;0.01]"):format(
            maximum, scroll_units, visible_rows * scroll_units, visible_rows * scroll_units,
            scroll_field, math.min(scroll, maximum), scroll_field)
    else
        parts[#parts + 1] = "container[0.55,1.58]"
    end
    for i, recipe in ipairs(recipes) do
        local x = ((i - 1) % columns) * 1.05 + 0.05
        local y = math.floor((i - 1) / columns) * row_height + 0.05
        local output = ItemStack(recipe.output)
        local field = recipe_field .. i
        if recipe.id == selection then
            parts[#parts + 1] = ("box[%.2f,%.2f;0.99,0.96;#DFA753FF]"):format(x - 0.04, y - 0.04)
        end
        parts[#parts + 1] = ("item_image_button[%.2f,%.2f;0.91,0.88;%s;%s;]tooltip[%s;%s]"):format(
            x, y, escape(output:get_name()), field, field, escape(recipe.label or display_name(output:get_name())))
    end
    parts[#parts + 1] = maximum > 0 and "scroll_container_end[]" or "container_end[]"
end

local function show_preview(parts, recipe)
    parts[#parts + 1] = label(4.55, 1.30, S("Selected recipe"))
    if not recipe then
        parts[#parts + 1] = label(4.55, 1.84, S("No recipe selected"))
        return
    end
    local output = ItemStack(recipe.output)
    parts[#parts + 1] = label(4.55, 1.84, recipe.label or display_name(output:get_name()))
    for i, ingredient in ipairs(recipe.ingredients) do
        parts[#parts + 1] = icon(4.55 + (i - 1) * 1.1, 2.15, ingredient.name, ingredient.count)
    end
    parts[#parts + 1] = label(7.75, 2.51, "→")
    parts[#parts + 1] = label(7.50, 2.97, recipe.cost or recipe.duration)
    parts[#parts + 1] = icon(9.15, 2.15, output:get_name(), output:get_count())
end

local function bar(x, y, width, percent, fill)
    return ("image[%s,%s;%s,0.23;luantorio_generator_bar_empty.png^[lowpart:%d:" ..
        "%s^[transformR270]"):format(x, y, width, percent, fill or "luantorio_generator_bar_heat.png")
end

local function formspec(pos, definition, view, scroll)
    local location = ("nodemeta:%d,%d,%d"):format(pos.x, pos.y, pos.z)
    local lists, energy = view.lists, view.energy
    local parts = {
        "formspec_version[8]size[11.55,12.02]",
        "box[0.35,0.94;3.78,4.90;#211E1BE8]",
        "box[4.30,0.94;6.90,2.38;#2D2822E8]",
        "box[4.30,3.47;6.90,3.44;#211E1BE8]",
        label(0.38, 0.49, definition.title),
        label(0.58, 1.28, S("Recipes")),
        label(4.55, 3.78, S("Input")),
        label(6.18, 3.78, S("Progress")),
        label(9.15, 3.78, S("Output")),
        label(4.55, 5.13, energy.label),
        label(6.18, 5.13, energy.detail),
        label(4.55, 6.62, view.status),
        label(0.78, 6.62, S("Player inventory")),
        "list[current_player;main;0.78,6.95;8,4;]",
        ("list[%s;%s;4.55,3.99;1,1;]"):format(location, lists.input),
        ("list[%s;%s;9.15,3.99;1,1;]"):format(location, lists.output),
        "listring[current_player;main]",
        ("listring[%s;%s]listring[current_player;main]"):format(location, lists.input),
        ("listring[%s;%s]listring[current_player;main]"):format(location, lists.output),
        bar(6.18, 4.12, 2.48, view.progress),
        label(6.19, 4.62, ("%d%%"):format(view.progress)),
        bar(6.18, 5.59, 2.48, energy.percent, energy.fill),
        label(8.86, 5.70, energy.amount),
    }
    if energy.list then
        parts[#parts + 1] = ("list[%s;%s;4.55,5.32;1,1;]"):format(location, energy.list)
        parts[#parts + 1] = ("listring[%s;%s]listring[current_player;main]"):format(location, energy.list)
    elseif energy.icon then
        parts[#parts + 1] = "image[4.64,5.40;0.72,0.72;" .. escape(energy.icon) .. "]"
    end
    show_catalog(parts, definition, view.selected_id, scroll)
    show_preview(parts, view.preview)
    return table.concat(parts)
end

luantorio.machine_ui = {label = label, icon = icon, bar = bar, catalog = show_catalog, item_name = display_name}

core.register_on_leaveplayer(function(player)
    viewers[player:get_player_name()] = nil
end)

-- Each open form has a unique name. Updates keep that name so the client retains
-- focus and the inventory interaction. Scroll positions are per viewer.
function luantorio.machine_ui.register(definition)
    local sequence = 0
    local interface = {}
    local function catalog()
        return definition.get_recipes and definition.get_recipes() or definition.recipes
    end

    local function present(name, viewer, view)
        local form = definition.render and definition.render(viewer.pos, view, viewer.scroll, viewer)
            or formspec(viewer.pos, definition, view, viewer.scroll)
        if form == viewer.form then return end
        viewer.form = form
        core.show_formspec(name, viewer.formname, form)
    end

    local function close(name, viewer)
        viewers[name] = nil
        core.close_formspec(name, viewer.formname)
    end

    local function valid(viewer, player)
        return (not definition.identity or definition.identity(viewer.pos) == viewer.identity)
            and definition.can_use(viewer.pos, player)
    end

    function interface.open(pos, player)
        local name = player:get_player_name()
        local view = definition.view(pos)
        sequence = sequence + 1
        local viewer = {
            definition = definition,
            pos = vector.copy(pos),
            formname = definition.form_prefix .. sequence,
            scroll = catalog_scroll(catalog(), view.selected_id),
            identity = definition.identity and definition.identity(pos),
        }
        viewers[name] = viewer
        present(name, viewer, view)
    end

    function interface.refresh(pos)
        local views = {}
        for name, viewer in pairs(viewers) do
            if viewer.definition == definition and (not pos or vector.equals(pos, viewer.pos)) then
                local player = core.get_player_by_name(name)
                if valid(viewer, player) then
                    local key = core.hash_node_position(viewer.pos)
                    views[key] = views[key] or definition.view(viewer.pos)
                    present(name, viewer, views[key])
                else
                    close(name, viewer)
                end
            end
        end
    end

    function interface.close(pos)
        for name, viewer in pairs(viewers) do
            if viewer.definition == definition and vector.equals(pos, viewer.pos) then close(name, viewer) end
        end
    end

    function interface.can_use(pos, player)
        if not player then return false end
        local viewer = viewers[player:get_player_name()]
        return viewer and viewer.definition == definition and vector.equals(pos, viewer.pos) and valid(viewer, player)
    end

    core.register_on_player_receive_fields(function(player, formname, fields)
        local name = player:get_player_name()
        local viewer = viewers[name]
        if not viewer or viewer.definition ~= definition or formname ~= viewer.formname then return end
        if fields.quit == "true" then
            viewers[name] = nil
            return true
        end
        if not valid(viewer, player) then
            close(name, viewer)
            return true
        end
        if type(fields[scroll_field]) == "string" and fields[scroll_field]:match("^%u%u%u:%d+$")
                and #fields[scroll_field] <= 14 then
            local event = core.explode_scrollbar_event(fields[scroll_field])
            if event.type == "CHG" or event.type == "VAL" then
                viewer.scroll = math.max(0, math.min(catalog_limit(catalog()), event.value))
            end
        end
        if definition.action then
            local result = definition.action(viewer.pos, player, fields, viewer)
            if result == true then close(name, viewer); return true end
            if result == "refresh" then present(name, viewer, definition.view(viewer.pos)); return true end
        end
        local selected
        for i, recipe in ipairs(catalog()) do
            if fields[recipe_field .. i] == "" or fields[recipe_field .. i] == "true" then
                if selected then return true end
                selected = recipe.id
            end
        end
        if selected then
            local message = definition.select and definition.select(viewer.pos, selected, player)
            if message then core.chat_send_player(name, message) end
        end
        return true
    end)

    return interface
end

function luantorio.machine_ui.register_automatic_multiblock(machine, id, form_prefix, render)
    local mb = luantorio.multiblock
    return luantorio.machine_ui.register({
        form_prefix = form_prefix, recipes = {}, render = render, view = machine.view,
        identity = function(pos)
            local instance = mb.get_instance(pos)
            if instance and instance.definition == id and instance.state == "formed" then
                return instance.id .. ":" .. instance.generation .. ":" .. core.get_meta(pos):get_string("mb_uid")
            end
        end,
        can_use = function(pos, player)
            return mb.get_state(pos) == "formed" and mb.can_access(pos, player)
        end,
        action = function(pos, player, fields)
            if not mb.is_operational(pos) then return true end
            if fields.maintenance then
                mb.ui.open(pos, player, true)
                return true
            elseif fields.cancel then
                machine.cancel(pos)
            elseif fields.enable then
                machine.enable(pos, not machine.view(pos).enabled)
            end
        end,
    })
end
