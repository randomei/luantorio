local drills = luantorio.drills
local machine = luantorio.machine_ui
local biofuel = luantorio.tool_fuel
local S = core.get_translator("luantorio")
local escape = core.formspec_escape
local viewers, hud, previews = {}, {}, {}
local generation = 0

local function head_details(head)
    return S("@1 durability · @2× Iron lifetime", head.maximum, head.lifetime)
end

local function charge_line(state, tool)
    if tool.tier == 1 then
        return S("Coal reserve: @1/@2", state.fuel_remaining, drills.fuel_per_coal)
    end
    if tool.tier == 2 then return biofuel.line(state) end
    return S("Battery: @1/@2 FE", state.energy, tool.capacity)
end

local function display_modes(parts, viewer, state, tool)
    if tool.tier >= 2 then
        local field = viewer.tunnels and "ordinary_modes" or "tunnel_modes"
        local caption = viewer.tunnels and S("Mining modes") or S("Tunnel modes")
        parts[#parts + 1] = ("button[7.15,.88;2.87,.55;%s;%s]"):format(field, escape(caption))
    end
    for i, id in ipairs(viewer.tunnels and drills.tunnel_order or drills.mode_order) do
        local x = 0.58 + (i - 1) * (viewer.tunnels and 3.19 or 1.90)
        local field = "mode_" .. id
        local mode = drills.modes[id]
        local texture = "luantorio_drill_mode_" .. id .. (mode.tunnel and "_t" .. tool.tier or "") .. ".png"
        local w = mode.tunnel and 2.98 or 1.63
        if id == state.mode then
            parts[#parts + 1] = ("box[%.2f,1.44;%.2f,1.18;#DFA753FF]"):format(x, w + 0.08)
        end
        if drills.mode_allowed(tool, id) then
            local tooltip = mode.tunnel and S("@1 (@2×3)", mode.label, tool.tier) or mode.label
            parts[#parts + 1] = ("image_button[%.2f,1.48;%.2f,1.10;%s;%s;]tooltip[%s;%s]"):format(
                x + 0.04, w, texture, field, field, escape(tooltip))
        else
            parts[#parts + 1] = ("image[%.2f,1.48;%.2f,1.10;%s^[opacity:95]"):format(x + 0.04, w, texture)
            parts[#parts + 1] = ("tooltip[%.2f,1.48;%.2f,1.10;%s]"):format(
                x + 0.04, w, escape(S("Requires Drill T@1", mode.tier)))
        end
        parts[#parts + 1] = machine.label(x + (mode.tunnel and 0.18 or 0.57), 2.85, mode.short or mode.label)
    end
end

local function render(player, viewer, state, tool)
    local label = machine.label
    local head = drills.heads[state.head_type]
    local selected = drills.heads[viewer.head]
    local parts = {
        "formspec_version[8]size[10.55,12.37]",
        "box[0.35,0.84;9.85,2.77;#211E1BE8]",
        "box[0.35,3.83;4.15,2.20;#27231DE8]box[4.69,3.83;5.51,2.20;#27231DE8]",
        label(0.35, 0.41, tool.label),
        label(2.4, 0.41, viewer.message or drills.status(player, state, tool)),
        label(0.59, 1.15, viewer.tunnels and S("Tunnel modes") or S("Mining mode")),
        label(0.59, 3.26, charge_line(state, tool)),
        label(0.59, 4.12, S("Installed head")),
        "item_image[0.61,4.52;0.95,0.95;" .. head.item .. "]",
        label(1.70, 5.41, S("@1/@2 durability", state.head_remaining, head.maximum)),
        ("tooltip[0.61,4.52;0.95,0.95;%s]"):format(escape(head.label)),
        label(4.91, 4.12, S("Replacement head")),
        label(0.52, 6.34, selected.label),
        label(0.52, 6.72, head_details(selected)),
        label(0.52, 7.08, S("Player inventory")),
        "list[current_player;main;0.52,7.36;8,4;]",
    }
    if tool.tier == 2 then
        parts[#parts+1] = "button[5.25,2.95;1.85,.62;refuel;" .. escape(S("Refuel")) .. "]"
        parts[#parts+1] = "button[7.20,2.95;2.97,.62;auto_refuel;" .. escape(biofuel.auto_line(state)) .. "]"
        parts[#parts+1] = label(.65,5.83,S("Ethanol Canisters: @1",biofuel.stock(player:get_inventory())))
    end
    display_modes(parts, viewer, state, tool)
    local inventory, selected_stock = player:get_inventory(), 0
    for i, id in ipairs(drills.head_order) do
        local choice = drills.heads[id]
        local _, count = drills.find_plain(inventory, choice.item)
        local x = 4.78 + (i - 1) * 1.34
        local field = "head_" .. id
        local color = id == viewer.head and "#DFA753FF" or (count == 0 and "#5B5151FF" or "#847767FF")
        if id == viewer.head then selected_stock = count end
        parts[#parts + 1] = ("box[%.2f,4.42;1.29,1.08;%s]"):format(x, color)
        parts[#parts + 1] = ("item_image_button[%.2f,4.46;1.21,1;%s;%s;]tooltip[%s;%s]"):format(
            x + 0.04, choice.item, field, field,
            escape(choice.label .. "\n" .. head_details(choice) .. "\n" .. S("Available: @1", count)))
        local quantity = S("×@1", count)
        if count == 0 then quantity = core.colorize("#E1A3A3", quantity) end
        parts[#parts + 1] = label(x + 0.40, 5.75, quantity)
    end
    if selected_stock == 0 then
        parts[#parts + 1] = label(6.75, 6.51, S("Missing replacement head"))
    else
        parts[#parts + 1] = "button[7.23,6.18;2.65,0.74;replace;" .. escape(S("Replace Head")) .. "]"
    end
    return table.concat(parts)
end

local function issue(player, viewer, state, tool, fresh)
    if fresh then
        generation = generation + 1
        viewer.formname = "luantorio:drill_maintenance_" .. generation
    end
    local form = render(player, viewer, state, tool)
    if fresh or viewer.form ~= form then
        viewer.form = form
        core.show_formspec(player:get_player_name(), viewer.formname, form)
    end
end

function drills.show_maintenance(player)
    local name = player:get_player_name()
    if not core.check_player_privs(name, "interact") then return end
    local list, index = player:get_wield_list(), player:get_wield_index()
    local expected = player:get_wielded_item()
    local initialized = drills.prepare_maintenance(expected)
    if initialized and drills.commit_slots(player:get_inventory(), {
        {list = list, index = index, before = expected, after = initialized},
    }) then
        expected = initialized
    end
    local state, tool = drills.read(expected)
    if not state then
        core.chat_send_player(name, S("Invalid maintenance session"))
        return
    end
    local viewer = {
        list = list, index = index, expected = expected,
        head = state.head_type, tunnels = drills.modes[state.mode].tunnel == true,
    }
    viewers[name] = viewer
    issue(player, viewer, state, tool, true)
end

local function close(name, viewer)
    viewers[name] = nil
    core.close_formspec(name, viewer.formname)
end

local function validated(player, viewer)
    if player:get_wield_list() ~= viewer.list or player:get_wield_index() ~= viewer.index
        or not core.check_player_privs(player:get_player_name(), "interact") then return nil end
    local stack = player:get_inventory():get_stack(viewer.list, viewer.index)
    if stack:equals(viewer.expected) then return drills.read(stack) end
end

core.register_on_player_receive_fields(function(player, formname, fields)
    local name = player:get_player_name()
    local viewer = viewers[name]
    if not viewer or formname ~= viewer.formname then return end
    if fields.quit then viewers[name] = nil; return true end
    local state, tool = validated(player, viewer)
    if not state then
        close(name, viewer)
        core.chat_send_player(name, S("Invalid maintenance session"))
        return true
    end
    local action, value
    for key, submitted in pairs(fields) do
        local mode, head, candidate
        if (key == "replace" or key == "refuel" or key == "auto_refuel"
                or key == "tunnel_modes" or key == "ordinary_modes")
            and type(submitted) == "string" and #submitted <= 128 then
            candidate = key
        elseif submitted == "true" or submitted == "" then
            mode, head = key:match("^mode_([%w_]+)$"), key:match("^head_(%a+)$")
            candidate = (mode and "mode") or (head and "head")
        end
        if candidate then
            if action then return true end
            action, value = candidate, mode or head
        end
    end
    viewer.message = nil
    local inv, updated = player:get_inventory()
    if (action == "tunnel_modes" or action == "ordinary_modes") and tool.tier >= 2 then
        viewer.tunnels = action == "tunnel_modes"
    elseif action == "mode" and drills.mode_allowed(tool, value)
        and (drills.modes[value].tunnel == true) == viewer.tunnels then
        state.mode = value
        local changed = drills.write(viewer.expected, state)
        if drills.commit_slots(inv, {
            {list = viewer.list, index = viewer.index, before = viewer.expected, after = changed},
        }) then updated = changed end
    elseif action == "head" and drills.heads[value] then
        viewer.head = value
    elseif action == "refuel" and tool.tier == 2 then
        updated,viewer.message = biofuel.refill(player,viewer.expected,drills.read,drills.write)
    elseif action == "auto_refuel" and tool.tier == 2 then
        state.auto_refuel = not state.auto_refuel
        local changed = drills.write(viewer.expected,state)
        if drills.commit_slots(inv,{{list=viewer.list,index=viewer.index,before=viewer.expected,after=changed}}) then
            updated = changed
        end
    elseif action == "replace" then
        updated = drills.replace_head(inv, viewer.list, viewer.index, viewer.expected, viewer.head)
        if not updated then viewer.message = S("Missing replacement head") end
    end
    if updated then
        drills.clear_notice(player)
        viewer.expected = updated
    end
    state, tool = validated(player, viewer)
    if not state then close(name, viewer); return true end
    if action then issue(player, viewer, state, tool, true) end
    return true
end)

core.register_on_player_inventory_action(function(player, action, _, info)
    local name = player:get_player_name()
    local viewer = viewers[name]
    if not viewer then return end
    if drills.touches_slot(viewer, action, info) then
        close(name, viewer)
    else
        local state, tool = validated(player, viewer)
        if state then issue(player, viewer, state, tool, false) else close(name, viewer) end
    end
end)

core.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    viewers[name], hud[name], previews[name] = nil, nil, nil
end)

local function preview_image(plan, width, mode)
    local parts = {("[combine:%dx54"):format(width * 18)}
    local top = mode.v[#mode.v]
    local left = 2 - width
    local index = 2
    for v = mode.v[1], top do
        for u = left, 1 do
            local main = u == 0 and v == 0
            local cell = plan.cells[main and 1 or index]
            if not main then index = index + 1 end
            local color = "blocked"
            if cell.status == "empty" then
                color = "empty"
            elseif cell.status == "eligible" then
                color = (plan.reason == "head" or plan.reason == "ethanol" or plan.reason == "power")
                    and "short" or "clear"
            end
            local x, y = (u - left) * 18, (top - v) * 18
            parts[#parts + 1] = (":%d,%d=luantorio_drill_preview_%s.png"):format(x, y, color)
            if main then
                parts[#parts + 1] = (":%d,%d=luantorio_drill_preview_target.png"):format(x, y)
            end
        end
    end
    return table.concat(parts)
end

local function display_preview(player, image)
    local name = player:get_player_name()
    local previous = previews[name]
    if not image then
        if previous then
            player:hud_remove(previous.id)
            previews[name] = nil
        end
    elseif not previous then
        local id = player:hud_add({
            type = "image", name = "Luantorio tunnel preview", position = {x = 0.5, y = 0.5},
            offset = {x = -86, y = -24}, alignment = {x = 0, y = 0},
            scale = {x = 1, y = 1}, text = image, z_index = 25,
        })
        if id then previews[name] = {id = id, image = image} end
    elseif image ~= previous.image then
        player:hud_change(previous.id, "text", image)
        previous.image = image
    end
end

local function update_status(player, stack, tool)
    local name = player:get_player_name()
    local viewer = viewers[name]
    if viewer and not validated(player, viewer) then close(name, viewer) end
    local text, image
    if tool then
        local state = drills.read(stack)
        text = tool.label
        if state then
            local head = drills.heads[state.head_type]
            local mode = drills.modes[state.mode]
            local title = mode.tunnel and S("@1 (@2×3)", mode.label, tool.tier) or mode.label
            text = text .. "  ·  " .. title .. "\n"
                .. charge_line(state, tool) .. "  ·  " .. S("Head: @1/@2", state.head_remaining, head.maximum)
            if mode.tunnel then
                local plan, reason = drills.tunnel_preview(player, stack, state, tool)
                if plan then
                    image = preview_image(plan, tool.tier, mode)
                    local supply = tool.tier == 2 and S("@1 Ethanol units", plan.power) or S("@1 FE", plan.power)
                    text = text .. "\n" .. S("@1 eligible · @2 · @3 head durability", plan.count, supply, plan.head)
                    reason = plan.reason
                end
                local status = drills.status(player, state, tool)
                local feedback = status ~= "" and status or drills.tunnel_messages[reason]
                if feedback then text = text .. "\n" .. feedback end
                return text, image
            end
        end
        local status = drills.status(player, state, tool)
        if status ~= "" then text = text .. "\n" .. status end
    end
    return text, image
end

local function display_status(player, text)
    local name = player:get_player_name()
    local previous = hud[name]
    if text then
        if not previous then
            local id = player:hud_add({
                type = "text", position = {x = 0.5, y = 1}, offset = {x = 0, y = -104},
                alignment = {x = 0, y = -1}, scale = {x = 100, y = 100},
                number = 0xFFE2B8, text = text, z_index = 25,
            })
            hud[name] = {id = id, text = text}
        elseif previous.text ~= text then
            player:hud_change(previous.id, "text", text)
            previous.text = text
        end
    elseif previous then
        player:hud_remove(previous.id)
        hud[name] = nil
    end
end

local view_elapsed, status_elapsed = 0, 0
core.register_globalstep(function(dtime)
    view_elapsed = view_elapsed + dtime
    status_elapsed = status_elapsed + dtime
    if view_elapsed < drills.view.interval then return end
    view_elapsed = view_elapsed % drills.view.interval
    local show_status = status_elapsed >= 0.25
    if show_status then status_elapsed = status_elapsed % 0.25 end
    for _, player in ipairs(core.get_connected_players()) do
        local stack = player:get_wielded_item()
        local tool = drills.tools[stack:get_name()]
        drills.view.update(player, stack, tool)
        if show_status then
            local text, image = update_status(player, stack, tool)
            local saw = luantorio.chainsaws
            if saw then text = saw.hud_text(player, stack) or text end
            display_status(player, text)
            display_preview(player, image)
        end
    end
end)
