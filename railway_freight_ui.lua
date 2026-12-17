return function(env)
    local S = core.get_translator("luantorio")
    local esc = core.formspec_escape
    local sessions, serial = {}, 0
    local modes = {"any", "selected", "disabled"}
    local labels = {S("Any Item"), S("Selected Item"), S("Disabled")}

    local function open(d, player)
        if not env.access(d, player) then return end
        local name = player:get_player_name()
        serial = serial + 1
        local session = {device = d, form = "luantorio:freight_" .. serial, slots = d.slots}
        sessions[name] = session
        local selected = table.indexof(modes, d.mode)
        local form = {
            "formspec_version[4]size[10.5,9.3]",
            "label[.45,.42;" .. esc(ItemStack(d.node):get_description()) .. "]",
            "dropdown[.45,.78;3,.55;mode;" .. table.concat({esc(labels[1]), esc(labels[2]), esc(labels[3])}, ",")
                .. ";" .. selected .. ";true]",
            "field[3.65,.78;3.92,.55;filter;;" .. esc(d.filter) .. "]",
            "field_close_on_enter[filter;false]",
            "tooltip[filter;" .. esc(S("Enter an item ID, such as default:iron_lump")) .. "]",
            "button[7.8,.78;2.25,.55;apply;" .. esc(S("Apply filter")) .. "]",
            "label[.45,1.7;" .. esc(S("Buffer")) .. "]",
            "button[5.7,1.93;4.35,.58;deposit;" .. esc(S("Deposit held stack")) .. "]",
            "button[5.7,2.61;4.35,.58;use_held;" .. esc(S("Filter by held item")) .. "]",
            "button[5.7,3.29;4.35,.58;refresh;" .. esc(S("Refresh")) .. "]",
            "label[.45,3.6;" .. esc(S("Click a buffer slot to withdraw it")) .. "]",
            "list[current_player;main;.45,4.35;8,1;]",
            "list[current_player;main;.45,5.6;8,3;8]",
        }
        for i, stack in ipairs(env.codec.decode(d.slots, env.size)) do
            local x = .45 + (i - 1) * 1.25
            local field = "take_" .. i
            if stack:is_empty() then
                form[#form + 1] = ("box[%g,2.05;1,1;#303030]"):format(x)
            else
                form[#form + 1] = ("item_image_button[%g,2.05;1,1;%s;%s;%d]"):format(x,
                    esc(stack:get_name()), field, stack:get_count())
            end
        end
        core.show_formspec(name, session.form, table.concat(form))
    end

    core.register_on_player_receive_fields(function(player, formname, fields)
        local name = player:get_player_name()
        local session = sessions[name]
        if not session or session.form ~= formname then return end
        local d = session.device
        if fields.quit or not env.access(d, player) then
            sessions[name] = nil
            return true
        end
        local ok
        if fields.apply or fields.key_enter_field == "filter" then
            local filter = (fields.filter or ""):match("^%s*(.-)%s*$")
            ok = env.configure(d, player, modes[tonumber(fields.mode)] or d.mode, filter)
            if not ok then core.chat_send_player(name, S("Select a registered item ID for Selected Item mode")) end
        elseif fields.use_held then
            local item = player:get_wielded_item():get_name()
            ok = item ~= "" and env.configure(d, player, "selected", item)
        elseif fields.deposit then
            ok = env.exchange(d, player)
        elseif fields.refresh then
            ok = true
        else
            for i = 1, env.size do
                if fields["take_" .. i] then ok = env.exchange(d, player, i, false, session.slots[i]); break end
            end
        end
        if ok == false and not (fields.apply or fields.key_enter_field == "filter") then
            core.chat_send_player(name, S("Buffer exchange unavailable. Check your inventory and refresh"))
        end
        if ok ~= nil then open(d, player) end
        return true
    end)

    core.register_on_leaveplayer(function(player) sessions[player:get_player_name()] = nil end)

    core.register_chatcommand("recover_minecart_buffer", {
        params = "[device ID]",
        description = S("Recover cargo from a removed freight device near you"),
        privs = {interact = true},
        func = function(name, id)
            local player = core.get_player_by_name(name)
            if not player then return false end
            if id == "" then
                local nearby = {}
                for key, d in pairs(env.records) do
                    if env.access(d, player, true) and not env.codec.is_empty(d.slots) then
                        nearby[#nearby + 1] = key
                    end
                end
                table.sort(nearby)
                if #nearby == 0 then return false, S("No removed freight buffers nearby") end
                return true, S("Use /recover_minecart_buffer with a device ID: @1", table.concat(nearby, ", "))
            end
            local d = env.records[id]
            if not env.access(d, player, true) then return false, S("Freight buffer unavailable") end
            local moved = false
            for i = 1, env.size do
                if env.exchange(d, player, i, true) then moved = true end
            end
            return moved, moved and S("Recovered cargo into your inventory")
                or S("Could not recover cargo. Make room in your inventory")
        end,
    })
    return {open = open}
end
