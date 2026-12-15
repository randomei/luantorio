local saw = luantorio.chainsaws
if not saw then return end
local drills = luantorio.drills
local biofuel = luantorio.tool_fuel
local S = core.get_translator("luantorio")
local label, escape = luantorio.machine_ui.label, core.formspec_escape
local viewers, serial = {}, 0

local function close(name, viewer)
    viewers[name] = nil
    core.close_formspec(name, viewer.form)
end

local function show(player, stack, state, tool, message)
    local name = player:get_player_name()
    serial = serial + 1
    local viewer = {
        form = "luantorio:chainsaw_" .. serial,
        list = player:get_wield_list(), index = player:get_wield_index(), stack = stack,
    }
    viewers[name] = viewer
    local cost, remaining = saw.cost_lines(state, tool, player:get_inventory())
    local parts = {
        tool.tier == 2 and "formspec_version[8]size[9.5,6.95]" or "formspec_version[8]size[9.5,6.12]",
        "box[0.35,0.84;8.8,2.77;#211E1BE8]box[0.35,3.8;8.8,1.66;#27231DE8]",
        "item_image[0.45,0.19;0.55,0.55;" .. stack:get_name() .. "]",
        label(1.16, 0.46, tool.label), label(6.09, 0.46, S("Cutting speed: @1×", tool.speed)),
        label(0.61, 1.15, S("Cutting mode")),
        label(0.61, 4.12, saw.resource_line(state, tool)), label(0.61, 4.61, cost), label(0.61, 5.13, remaining),
        label(0.47, tool.tier == 2 and 6.63 or 5.79, message or saw.status(player,state,tool)),
    }
    if tool.tier == 2 then
        parts[#parts+1] = "button[.53,5.57;2,.64;refuel;" .. escape(S("Refuel")) .. "]"
        parts[#parts+1] = "button[2.72,5.57;2.95,.64;auto_refuel;" .. escape(biofuel.auto_line(state)) .. "]"
    end
    for i, id in ipairs({"single", "whole_tree"}) do
        local x = 0.61 + (i - 1) * 4.31
        local color = state.mode == id and "#DFA753FF" or "#695B4CFF"
        local button = "mode_" .. id
        parts[#parts + 1] = ("box[%.2f,1.50;3.96,1.72;%s]"):format(x, color)
        parts[#parts + 1] = ("image_button[%.2f,1.55;3.86,1.62;luantorio_chainsaw_mode_%s.png;%s;]tooltip[%s;%s]"):format(
            x + 0.05, id, button, button, escape(saw.modes[id]))
        parts[#parts + 1] = label(x + 1.22, 3.40, saw.modes[id])
    end
    core.show_formspec(name, viewer.form, table.concat(parts))
end

function saw.open(player)
    if not core.check_player_privs(player:get_player_name(), "interact") then return end
    saw.cancel(player)
    local stack = saw.ensure_wield(player, player:get_wielded_item())
    local state, tool = saw.read(stack)
    if state then show(player, stack, state, tool) end
end

local function current(player, viewer, stack)
    return player:get_wield_list() == viewer.list and player:get_wield_index() == viewer.index
        and stack:equals(viewer.stack)
end

core.register_on_player_receive_fields(function(player, form, fields)
    local name = player:get_player_name()
    local viewer = viewers[name]
    if not viewer or form ~= viewer.form then return end
    if fields.quit then viewers[name] = nil; return true end
    local stack = player:get_wielded_item()
    local state, tool = saw.read(stack)
    if not state or not current(player, viewer, stack) or not core.check_player_privs(name, "interact") then
        close(name, viewer)
        return true
    end
    if tool.tier == 2 and fields.refuel and not fields.auto_refuel
        and not fields.mode_single and not fields.mode_whole_tree then
        saw.cancel(player)
        local updated, message = biofuel.refill(player,stack,saw.read,saw.write)
        if updated then state = saw.read(updated) end
        show(player,updated or stack,state,tool,message)
        return true
    elseif tool.tier == 2 and fields.auto_refuel and not fields.refuel
        and not fields.mode_single and not fields.mode_whole_tree then
        state.auto_refuel = not state.auto_refuel
        local updated = assert(saw.write(stack,state))
        if drills.commit_slots(player:get_inventory(),{{
            list=viewer.list,index=viewer.index,before=stack,after=updated,
        }}) then
            saw.cancel(player)
            show(player,updated,state,tool)
        end
        return true
    end
    local single, whole = fields.mode_single, fields.mode_whole_tree
    local mode
    if not whole and (single == "" or single == "true") then mode = "single" end
    if not single and (whole == "" or whole == "true") then mode = "whole_tree" end
    if mode and mode ~= state.mode then
        state.mode = mode
        local updated = assert(saw.write(stack, state))
        if drills.commit_slots(player:get_inventory(), {{
            list = viewer.list, index = viewer.index, before = stack, after = updated,
        }}) then
            saw.cancel(player)
            show(player, updated, state, tool)
        end
    end
    return true
end)

core.register_on_player_inventory_action(function(player, action, _, info)
    local name = player:get_player_name()
    local viewer = viewers[name]
    if viewer and drills.touches_slot(viewer, action, info) then close(name, viewer) end
end)
core.register_on_leaveplayer(function(player) viewers[player:get_player_name()] = nil end)

function saw.hud_text(player, stack)
    local name = player:get_player_name()
    local viewer = viewers[name]
    if viewer and not current(player, viewer, stack) then close(name, viewer) end
    local tool = saw.tools[stack:get_name()]
    if not tool then return end
    local state = saw.read(stack)
    local text = tool.label
    if state then text = text .. "  ·  " .. saw.modes[state.mode] .. "\n" .. saw.resource_line(state, tool) end
    local status = saw.status(player, state, tool)
    if status ~= "" then text = text .. "\n" .. status end
    return text
end
