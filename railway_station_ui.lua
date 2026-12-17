return function(station)
    local S = core.get_translator("luantorio")
    local sessions = {}
    local prefix = "luantorio:railway_station:"
    local reasons = {
        access_denied = S("Station access denied"),
        protected = S("Station or track is protected"),
        protection_unverified = S("Offline protection could not be verified"),
        owner_denied = S("The station owner needs interact privilege"),
        out_of_reach = S("The station is out of reach"),
        station_missing = S("Station placement is unavailable"),
        missing_rail = S("No compatible rail in front"),
        missing_connected_rail = S("The rail needs a straight continuation"),
        missing_support = S("The rail needs solid support"),
        invalid_station_track = S("The rail must run straight across the station front"),
        ambiguous_junction = S("The station rail has a junction"),
        rail_in_use = S("The rail already serves another station"),
        unavailable_map = S("Waiting for map data"),
        waiting_for_map = S("Waiting for map data"),
        station_busy = S("The station is handling a resource transaction"),
        bunker_full = S("The coal bunker is full"),
        missing_coal = S("Put ordinary Coal Lumps in your inventory"),
        return_space = S("Make room in your inventory for Coal Lumps"),
        inventory_conflict = S("Railway inventory needs administrator reconciliation"),
        ambiguous_checkpoint = S("Railway storage needs administrator reconciliation"),
        checkpoint_failed = S("Railway storage could not save the change"),
        idle = S("Waiting for an arriving train"),
        refueling = S("Refueling"),
        refueling_disabled = S("Automatic refueling is disabled"),
        incompatible_fuel = S("This train does not use station coal"),
        coal_empty = S("The coal bunker is empty"),
        tank_full = S("No room for another Coal Lump in the locomotive"),
    }

    local function describe(code)
        return reasons[code] or S("Station operation unavailable")
    end

    local function valid_name(name)
        if type(name) ~= "string" or #name > 96 then return end
        name = name:match("^ *(.-) *$")
        if name == "" or name:find("[%z\1-\31\127]") then return end
        local i = 1
        while i <= #name do
            local first = name:byte(i)
            local length, low, high = 1, 128, 191
            if first >= 194 and first <= 223 then
                length = 2
            elseif first >= 224 and first <= 239 then
                length = 3
                if first == 224 then low = 160 elseif first == 237 then high = 159 end
            elseif first >= 240 and first <= 244 then
                length = 4
                if first == 240 then low = 144 elseif first == 244 then high = 143 end
            elseif first >= 128 then
                return
            end
            for j = 1, length - 1 do
                local byte = name:byte(i + j)
                if not byte or byte < low or byte > high then return end
                low, high = 128, 191
            end
            i = i + length
        end
        return name
    end

    local function show(player, s, token, message)
        local state = station.snapshot(s)
        local title = station.title
        local esc = core.formspec_escape
        local driver = state.consist and S("Train @1", state.consist:match("^train_(%d+)_") or state.consist)
        local text = {
            "formspec_version[6]size[10.5,10.65]",
            "label[0.4,0.4;" .. esc(title) .. "]",
            "field[0.4,1.02;7.1,0.7;station_name;" .. esc(S("Station name")) .. ";"
                .. esc(state.name == station.default_name and title or state.name) .. "]",
            "field_close_on_enter[station_name;false]",
            "button[7.7,1.02;2.4,0.7;rename;" .. esc(S("Rename")) .. "]",
            "label[0.4,2.01;" .. esc(state.connected and S("Connected") or describe(state.reason)) .. "]",
            "label[0.4,2.47;" .. esc(S("Rail position @1", core.pos_to_string(state.rail))) .. "]",
            "button[7.7,2.19;2.4,0.66;refresh;" .. esc(S("Refresh")) .. "]",
            "label[0.4,2.93;" .. esc(S("Coal @1 / @2", state.coal, state.capacity)) .. "]",
            "label[0.4,3.39;" .. esc(describe(state.service) .. (driver and "  ·  " .. driver or "")) .. "]",
            "button[0.4,3.85;2.4,0.7;deposit;" .. esc(S("Deposit coal")) .. "]",
            "button[2.95,3.85;2.4,0.7;recover;" .. esc(S("Recover coal")) .. "]",
            "button[5.5,3.85;4.6,0.7;toggle;" .. esc(state.enabled and S("Automatic refueling enabled")
                or S("Automatic refueling disabled")) .. "]",
            "label[0.4,4.93;" .. esc(message or "") .. "]",
            "list[current_player;main;0.4,5.53;8,1;]",
            "list[current_player;main;0.4,6.8;8,3;8]",
        }
        core.show_formspec(player:get_player_name(), prefix .. token, table.concat(text))
    end

    core.register_on_player_receive_fields(function(player, formname, fields)
        if formname:sub(1, #prefix) ~= prefix then return end
        local name = player:get_player_name()
        local session = sessions[name]
        if not session or formname ~= prefix .. session.token then return true end
        if fields.quit then sessions[name] = nil; return true end
        local s = station.at(session.pos)
        if not s or s.id ~= session.id or s.revision ~= session.revision or not station.access(s, player) then
            sessions[name] = nil
            core.close_formspec(name, formname)
            return true
        end
        local ok, reason, message
        if fields.rename or fields.key_enter_field == "station_name" then
            local label = valid_name(fields.station_name)
            if label then
                ok, reason = station.configure(s, player, label)
            else
                message = S("Enter a station name of up to 96 UTF-8 bytes")
            end
        elseif fields.toggle then
            ok, reason = station.configure(s, player, nil, true)
        elseif fields.deposit or fields.recover then
            ok, reason = station.exchange(s, player, fields.recover ~= nil)
        end
        show(player, s, session.token, message or (not ok and reason and describe(reason)))
        return true
    end)
    core.register_on_leaveplayer(function(player) sessions[player:get_player_name()] = nil end)

    local function open(pos, player)
        local s = station.at(pos)
        local node, reason = station.access(s, player)
        if not node then
            if core.is_player(player) then core.chat_send_player(player:get_player_name(), describe(reason)) end
            return
        end
        local token = core.sha1(SecureRandom():next_bytes(16)):sub(1, 24)
        sessions[player:get_player_name()] = {id = s.id, pos = vector.copy(pos), revision = s.revision, token = token}
        show(player, s, token)
    end

    return {open = open, describe = describe}
end
