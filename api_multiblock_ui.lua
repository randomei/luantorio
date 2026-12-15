local S = core.get_translator("luantorio")
local mb = luantorio.multiblock
local escape = core.formspec_escape
local ui = {}
mb.ui = ui

local labels = {
    unformed = S("Unformed"), formed = S("Structure Formed"), invalid = S("Invalid Structure"),
    suspended = S("Suspended"), already_formed = S("Structure is formed and valid."),
    missing_node = S("Missing Block"), wrong_node = S("Incorrect Block"),
    wrong_orientation = S("Incorrect Orientation"), blocked_space = S("Required air is blocked."),
    already_claimed = S("Position is reserved by a multiblock."),
    protected = S("Position is protected."), unloaded = S("Position Unavailable"),
    invalid_controller = S("Controller is missing or invalid."),
    unsupported_version = S("Structure definition has changed. Unform before rebuilding."),
    binding_mismatch = S("Member binding does not match the controller."),
    visual_mismatch = S("Formed appearance could not be verified. Check the server log."),
    restoration_pending = S("Restoration Pending"),
    invalid_definition = S("Structure definition is unavailable."),
    callback_failed = S("Machine callback failed. Check the server log."), busy = S("Machine is busy."),
    controller = S("Controller"), casing = S("Casing"),
    item_input = S("Item Input Port"), item_output = S("Item Output Port"),
    energy_input = S("Energy input"), energy_output = S("Energy output"),
    fluid_input = S("Fluid Input Port"), fluid_output = S("Fluid Output Port"),
}
function mb.describe(code)
    return labels[code] or labels.invalid
end

local function label(x, y, value)
    return ("label[%.3f,%.3f;%s]"):format(x, y, escape(value))
end

local function item_name(name)
    local def = core.registered_items[name]
    return def and def.description and def.description:match("^[^\n]+") or name
end

local function direction_name(dir)
    if dir.x > 0 then return S("East") end
    if dir.x < 0 then return S("West") end
    if dir.z > 0 then return S("North") end
    return S("South")
end

local function arrow(direction)
    if direction == "front" then return "↓" end
    if direction == "back" then return "↑" end
    if direction == "left" then return "←" end
    return "→"
end

local function indicator(member)
    if member.error == "unloaded" then return "#4E5663", "?" end
    if member.error == "wrong_orientation" then return "#8B642D", "!" end
    if member.error then return "#753C39", "×" end
    if member.role == "air" then return "#39394A", "·" end
    return "#385A4D", "✓"
end

local function add_layer(parts, report, details, layer, grid_top)
    local size = details.size
    local grid_height = 7.45 - grid_top
    local step = math.min(1.65, 7.5 / size.x, (grid_height - 0.35) / size.z)
    local left = 0.35 + (7.85 - size.x * step) * 0.5
    local top = grid_top + (grid_height - size.z * step) * 0.5
    parts[#parts + 1] = ("box[0.35,%.2f;7.85,%.2f;#231F1CF2]"):format(grid_top, grid_height)
    for _, member in ipairs(report.members) do
        if member.offset.y == layer - 1 then
            local x = left + member.offset.x * step
            local y = top + (size.z - 1 - member.offset.z) * step
            local width = step * 0.94
            local color, marker = indicator(member)
            parts[#parts + 1] = ("box[%.3f,%.3f;%.3f,%.3f;%s]"):format(x, y, width, width, color)
            if member.role ~= "air" then
                local shown = member.actual and table.indexof(member.nodes, member.actual) ~= -1 and member.actual
                    or member.nodes[1]
                parts[#parts + 1] = ("item_image[%.3f,%.3f;%.3f,%.3f;%s]"):format(
                    x + step * 0.08, y + step * 0.06, step * 0.78, step * 0.78, escape(shown))
            end
            parts[#parts + 1] = label(x + 0.03, y + step * 0.80, member.face and arrow(member.face) .. marker or marker)
            local title = member.role == "air" and S("Required air") or item_name(member.nodes[1])
            local status = member.error and mb.describe(member.error) or S("Correct")
            local tip = S("@1 · @2", title, status) .. "\n" .. core.pos_to_string(member.pos)
            if member.direction then
                tip = tip .. "\n" .. S("@1 faces @2", mb.describe(member.role), direction_name(member.direction))
            end
            parts[#parts + 1] = ("tooltip[%.3f,%.3f;%.3f,%.3f;%s]"):format(x, y, width, width, escape(tip))
        end
    end
end

local function materials(report)
    local counts, names = {}, {}
    local air, correct_air = 0, 0
    for _, member in ipairs(report.members) do
        if member.role == "air" then
            air = air + 1
            if not member.error then correct_air = correct_air + 1 end
        else
            local name = member.nodes[1]
            local entry = counts[name]
            if not entry then
                entry = {total = 0, matched = 0, names = member.nodes}
                counts[name] = entry
                names[#names + 1] = name
            end
            entry.total = entry.total + 1
            if not member.error then entry.matched = entry.matched + 1 end
        end
    end
    table.sort(names)
    local lines = {}
    for _, name in ipairs(names) do
        local entry = counts[name]
        local description = item_name(name)
        local labels = {[description] = true}
        for i = 2, #entry.names do
            local label = item_name(entry.names[i])
            if not labels[label] then
                description = S("@1 or @2", description, label)
                labels[label] = true
            end
        end
        lines[#lines + 1] = S("@1  @2 / @3", description, entry.matched, entry.total)
    end
    return table.concat(lines, "\n"), S("Required air  @1 / @2", correct_air, air)
end

local function construction(parts, session, details)
    local report = mb.validate(session.pos, {player = session.name})
    local size = details.size
    local columns, row_height = 8, 0.65
    parts[#parts + 1] = label(0.55, 1.60, S("Layer @1", session.layer))
    parts[#parts + 1] = ("style[layer_%d;bgcolor=#C1975F;font=bold]"):format(session.layer)
    for layer = 1, size.y do
        local column, row = (layer - 1) % columns, math.floor((layer - 1) / columns)
        parts[#parts + 1] = ("button[%.2f,%.2f;0.64,0.6;layer_%d;%d]"):format(
            2.15 + column * 0.70, 1.30 + row * row_height, layer, layer)
    end
    add_layer(parts, report, details, session.layer, 2.0 + (math.ceil(size.y / columns) - 1) * row_height)
    parts[#parts + 1] = "button[0.55,7.60;1.65,0.6;refresh;" .. escape(S("Refresh")) .. "]"
    if details.state == "unformed" and not details.restoration_pending then
        parts[#parts + 1] = "button[2.40,7.60;3.00,0.6;rotate;" .. escape(S("Rotate controller")) .. "]"
    end
    parts[#parts + 1] = label(0.55, 8.35, S("✓ Correct    × Invalid    ! Orientation    ? Unavailable    · Required air"))
    parts[#parts + 1] = label(8.48, 1.55, S("Required Blocks"))
    parts[#parts + 1] = label(8.48, 2.1, S("Installed @1 / @2", report.matched_nodes, report.required_nodes))
    local bill, air = materials(report)
    parts[#parts + 1] = "textarea[8.47,2.4;5.55,3.55;;;" .. escape(bill .. "\n" .. air) .. "]"
    local status = report.errors[1]
    if details.restoration_pending or report.restoration_pending then
        parts[#parts + 1] = label(8.48, 6.25, mb.describe("restoration_pending"))
    elseif status then
        local message = S("@1 at @2", mb.describe(status.code), core.pos_to_string(status.pos))
        parts[#parts + 1] = "textarea[8.47,6.0;5.55,0.9;;;" .. escape(message) .. "]"
    end
    local info = S("Size @1 × @2 × @3", size.x, size.y, size.z)
    if details.tier then info = S("@1 · Energy tier @2", info, details.tier) end
    if details.input_tier and details.output_tier and not details.tier then
        info = S("@1 · Tier @2 → @3", info, details.input_tier, details.output_tier)
    end
    parts[#parts + 1] = label(8.48, 7.18, info)
    parts[#parts + 1] = label(8.48, 7.58, S("Controller @1", core.pos_to_string(session.pos)))
    if details.rotation >= 0 and details.rotation <= 3 then
        parts[#parts + 1] = label(8.48, 7.98, S("Controller front @1",
            direction_name(mb.rotate_face("front", details.rotation))))
    end
    parts[#parts + 1] = label(0.55, 8.78, S("Right-click with the Factory Wrench to form or repair the structure."))
    if details.construction_hint then
        parts[#parts + 1] = "textarea[0.55,9.05;13.4,0.93;;;"
            .. escape(details.construction_hint) .. "]"
    end
end

local function can_recover(details)
    return details.can_recover and (details.state ~= "formed" or details.recover_formed)
end

local function recovery_identity(details)
    return table.concat({details.uid, details.instance_id or "", details.generation or 0,
        details.state, tostring(details.recovery_state)}, ":")
end

local inventory_labels = {fuel = S("Fuel"), src_a = S("Input A"), src_b = S("Input B"), dst = S("Output")}

local function maintenance(parts, session, details, player)
    local location = ("nodemeta:%d,%d,%d"):format(session.pos.x, session.pos.y, session.pos.z)
    local inv = core.get_meta(session.pos):get_inventory()
    local names = {}
    for name in pairs(inv:get_lists()) do names[#names + 1] = name end
    table.sort(names)
    parts[#parts + 1] = label(0.55, 1.61, S("Stored resources"))
    if details.capacity then
        parts[#parts + 1] = label(4.4, 1.61, S("@1 / @2 FE", details.energy, details.capacity))
    end
    if next(luantorio.fluids.get_tanks(session.pos)) then
        parts[#parts + 1] = "button[10.68,9.45;2.65,0.65;fluids;" .. escape(S("Stored Fluids")) .. "]"
    end
    if details.views_resources then
        local description = mb.maintenance(session.pos, player, "describe_resources")
        if type(description) == "string" then
            parts[#parts + 1] = label(7, 1.61, description)
        elseif type(description) == "table" then
            for i, line in ipairs(description) do
                parts[#parts + 1] = label(8.7, 2.45 + (i - 1) * 0.51, line)
            end
        end
    end
    local total = 0.25
    local width = 8
    for _, name in ipairs(names) do
        total = total + 0.65 + 1.25 * math.ceil(inv:get_size(name) / width)
    end
    local limit = math.max(0, math.ceil((total - 5.2) * 100))
    if limit > 0 then
        parts[#parts + 1] = ("scrollbaroptions[min=0;max=%d;smallstep=100;largestep=500;thumbsize=520]" ..
            "scrollbar[12.0,2.14;0.25,5.2;vertical;stored_scroll;%d]" ..
            "scroll_container[0.55,2.14;11.25,5.2;stored_scroll;vertical;0.01]"):format(
            limit, math.min(session.scroll, limit))
    else
        parts[#parts + 1] = "container[0.55,2.14]"
    end
    local y = 0.05
    for _, name in ipairs(names) do
        local rows = math.ceil(inv:get_size(name) / width)
        parts[#parts + 1] = label(0, y + 0.2, inventory_labels[name] or name)
        parts[#parts + 1] = ("list[%s;%s;0,%.2f;%d,%d;]"):format(location, escape(name), y + 0.47, width, rows)
        parts[#parts + 1] = ("listring[%s;%s]listring[current_player;main]"):format(location, escape(name))
        y = y + 0.65 + 1.25 * rows
    end
    parts[#parts + 1] = limit > 0 and "scroll_container_end[]" or "container_end[]"
    if #names > 0 then parts[#parts + 1] = "list[current_player;main;0.55,7.53;8,4;]" end
    if details.state ~= "formed" and details.can_cancel then
        if session.cancel_amount then
            parts[#parts + 1] = label(9.4, 7.67, S("Discard @1 s of loaded fuel?", session.cancel_amount))
            parts[#parts + 1] = "button[9.4,8.05;2.65,0.65;confirm_cancel;" .. escape(S("Confirm disposal")) .. "]"
            parts[#parts + 1] = "button[12.15,8.05;1.95,0.65;abort_cancel;" .. escape(S("Cancel")) .. "]"
        elseif details.cancel_amount == nil then
            parts[#parts + 1] = "button[10.68,7.55;1.95,0.75;cancel;" .. escape(S("Cancel work")) .. "]"
        elseif details.cancel_amount > 0 then
            parts[#parts + 1] = "button[9.4,7.55;4.7,0.75;cancel;" .. escape(S("Discard Remaining Fuel")) .. "]"
        end
    end
    if can_recover(details) and (details.energy > 0 or session.recover_energy ~= nil) then
        if session.recover_energy ~= nil then
            parts[#parts + 1] = label(9.2, 9.20, S("Discharge @1 FE?", session.recover_energy))
            parts[#parts + 1] = "button[8.75,9.52;5.25,0.75;confirm_recover;" .. escape(S("Confirm discharge")) .. "]"
            parts[#parts + 1] = "button[8.75,10.45;5.25,0.75;abort_recover;" .. escape(S("Cancel")) .. "]"
        else
            local label_text = details.recover_formed and S("Dispose Stored Energy") or S("Discharge energy")
            parts[#parts + 1] = "button[8.75,9.52;5.25,0.75;recover;" .. escape(label_text) .. "]"
        end
    end
end

local sessions, sequence = {}, 0
local remembered_layers = {}

local function session_identity(details)
    if not details then return end
    if not details.strict_sessions then return details.uid end
    return table.concat({details.uid, details.instance_id or "", details.generation or 0, details.state}, ":")
end

function ui.can_take(pos, player)
    local session = sessions[player:get_player_name()]
    return session and session.maintenance and vector.equals(session.pos, pos)
        and mb.can_access(pos, player) and session.identity == session_identity(mb.controller_details(pos))
end

local function render(session, details, player)
    local parts = {
        "formspec_version[8]size[14.5," .. (session.maintenance and "12.5"
            or details.construction_hint and "10.40" or "9.65") .. "]",
        label(0.5, 0.51, details.description),
        label(8.48, 0.51, mb.describe(details.state)),
        "button[11.60,0.89;2.40,0.6;toggle;" .. escape(session.maintenance and S("Structure") or S("Maintenance")) .. "]",
    }
    if session.maintenance then maintenance(parts, session, details, player) else construction(parts, session, details) end
    if type(session.message) == "string" then
        parts[#parts + 1] = label(0.55, session.maintenance and 12.22 or details.construction_hint and 10.12 or 9.15, session.message)
    end
    core.show_formspec(session.name, session.formname, table.concat(parts))
end

function ui.open(pos, player, maintenance_mode)
    if not mb.can_access(pos, player) then return end
    local details = mb.controller_details(pos)
    if not details or details.uid == "" then return end
    sequence = sequence + 1
    local instance = mb.get_instance(pos)
    local name = player:get_player_name()
    local layers = remembered_layers[name]
    local layer = math.min(layers and layers[details.uid] or 1, details.size.y)
    local session = {
        name = name, pos = vector.copy(pos), uid = details.uid,
        identity = session_identity(details), formname = "luantorio:multiblock_" .. sequence, layer = layer, scroll = 0,
        maintenance = maintenance_mode == true,
        message = instance and instance.reason and mb.describe(instance.reason),
    }
    sessions[session.name] = session
    render(session, details, player)
end

function ui.close(pos)
    for name, session in pairs(sessions) do
        if vector.equals(session.pos, pos) then
            sessions[name] = nil
            core.close_formspec(name, session.formname)
        end
    end
end

core.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    sessions[name] = nil
    remembered_layers[name] = nil
end)
core.register_on_player_receive_fields(function(player, formname, fields)
    local name = player:get_player_name()
    local session = sessions[name]
    if not session or session.formname ~= formname then return end
    local details = mb.controller_details(session.pos)
    if fields.quit or not details or session_identity(details) ~= session.identity or not mb.can_access(session.pos, player) then
        sessions[name] = nil
        if not fields.quit then core.close_formspec(name, formname) end
        return true
    end
    if fields.stored_scroll and fields.stored_scroll:match("^%u%u%u:%d+$") and #fields.stored_scroll < 15 then
        local event = core.explode_scrollbar_event(fields.stored_scroll)
        if event.type == "CHG" or event.type == "VAL" then session.scroll = math.max(0, event.value) end
    end
    session.message = nil
    if fields.toggle then
        session.maintenance = not session.maintenance
        session.recover_energy, session.recover_identity = nil, nil
        session.cancel_amount = nil
    elseif session.maintenance then
        if fields.fluids and next(luantorio.fluids.get_tanks(session.pos)) then
            sessions[name] = nil
            luantorio.fluids.ui.open(session.pos, player, true)
            return true
        end
        if fields.cancel then
            if details.cancel_amount == nil then
                session.message = mb.maintenance(session.pos, player, "cancel_work")
            elseif details.cancel_amount > 0 then
                session.cancel_amount = details.cancel_amount
            end
        elseif fields.confirm_cancel then
            if session.cancel_amount and details.cancel_amount == session.cancel_amount then
                session.message = mb.maintenance(session.pos, player, "cancel_work", session.cancel_amount)
            end
            session.cancel_amount = nil
        elseif fields.abort_cancel then
            session.cancel_amount = nil
        end
        if fields.confirm_recover then
            local confirmed, identity = session.recover_energy, session.recover_identity
            session.recover_energy, session.recover_identity = nil, nil
            if can_recover(details) and confirmed then
                if confirmed == details.energy and identity == recovery_identity(details) then
                    session.message = mb.maintenance(session.pos, player, "recover_resources", confirmed)
                elseif details.energy > 0 then
                    session.recover_energy, session.recover_identity = details.energy, recovery_identity(details)
                    session.message = S("Energy or structure changed. Confirm the current amount.")
                end
            end
        elseif fields.recover and can_recover(details) and details.energy > 0 then
            session.recover_energy, session.recover_identity = details.energy, recovery_identity(details)
        elseif fields.abort_recover then
            session.recover_energy, session.recover_identity = nil, nil
        elseif not (fields.cancel or fields.confirm_cancel or fields.abort_cancel) then
            return true
        end
    elseif fields.rotate then
        local ok, code = mb.rotate(session.pos, player)
        if not ok then session.message = mb.describe(code) end
    else
        for layer = 1, details.size.y do
            if fields["layer_" .. layer] then
                session.layer = layer
                local layers = remembered_layers[name] or {}
                layers[session.uid] = layer
                remembered_layers[name] = layers
                break
            end
        end
        if fields.refresh then mb.refresh(session.pos) end
    end
    details = mb.controller_details(session.pos)
    if session_identity(details) == session.identity then
        render(session, details, player)
    else
        local maintenance_mode = session.maintenance
        sessions[name] = nil
        if details and details.uid == session.uid then ui.open(session.pos, player, maintenance_mode) end
    end
    return true
end)
