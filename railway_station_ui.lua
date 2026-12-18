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
        ethanol_empty = S("The station Ethanol tank is empty"),
        ethanol_tank_full = S("The locomotive Ethanol tank is full"),
        station_intake_pending = S("Station Ethanol transfer needs reconciliation"),
        select_ethanol_train = S("Select a nearby stopped Biofuel Locomotive"),
        not_enough_ethanol = S("The station needs at least 5 L of Ethanol to fill a canister"),
        missing_ethanol_canister = S("Put an ordinary Empty Fuel Canister in your inventory"),
        ethanol_return_space = S("Make room in your inventory for an Ethanol Canister"),
        recover_ethanol_first = S("Recover the full canisters first"),
        fuel_changed = S("The fuel balance changed"),
    }

    local function describe(code)
        return reasons[code] or (luantorio.railway.describe_timetable_error
            and luantorio.railway.describe_timetable_error(code)) or S("Station operation unavailable")
    end

    local valid_name = dofile(core.get_modpath("luantorio") .. "/railway_names.lua")

    local function show(player, s, session, message)
        local state = station.snapshot(s)
        local title = state.title
        local esc = core.formspec_escape
        local driver = state.consist and S("Train @1", state.consist:match("^train_(%d+)_") or state.consist)
        if session.discard then
            core.show_formspec(player:get_player_name(), prefix .. session.token, table.concat({
                "formspec_version[6]size[10.5,3]",
                "label[0.4,0.65;" .. esc(S("Discard @1 L of Ethanol?", ("%.15g"):format(session.discard.liters))) .. "]",
                "button[0.4,1.5;3.1,0.7;confirm_discard;" .. esc(S("Confirm disposal")) .. "]",
                "button[3.75,1.5;2.4,0.7;cancel_discard;" .. esc(S("Cancel")) .. "]",
            }))
            return
        end
        local ethanol = state.tier == 2
        local shift = ethanol and 2.45 or 0
        local stage = state.execution and luantorio.railway.service_stage(state.execution)
        local problem = state.problem or (state.execution and state.execution.reason)
        local detail = problem and describe(problem)
            or (stage and state.service ~= "idle" and describe(state.service))
        local text = {
            "formspec_version[6]size[10.5," .. (10.65 + shift) .. "]",
            "label[0.4,0.4;" .. esc(title) .. "]",
            "field[0.4,1.02;7.1,0.7;station_name;" .. esc(S("Station name")) .. ";"
                .. esc(state.name == state.default_name and title or state.name) .. "]",
            "field_close_on_enter[station_name;false]",
            "button[7.7,1.02;2.4,0.7;rename;" .. esc(S("Rename")) .. "]",
            "label[0.4,2.01;" .. esc(state.connected and S("Connected") or describe(state.reason)) .. "]",
            "label[0.4,2.47;" .. esc(S("Rail position @1", core.pos_to_string(state.rail))) .. "]",
            "button[7.7,2.19;2.4,0.66;refresh;" .. esc(S("Refresh")) .. "]",
            "button[7.7,2.95;2.4,0.66;timetables;" .. esc(S("Timetables")) .. "]",
            "label[0.4,2.93;" .. esc(S("Coal @1 / @2", state.coal, state.capacity) .. "  ·  " .. S("Waiting trains @1", state.waiting)) .. "]",
            "label[0.4,3.39;" .. esc((driver and driver .. "  ·  " or "") .. (stage or describe(state.service))) .. "]",
            "button[0.4,3.85;2.4,0.7;deposit;" .. esc(S("Deposit coal")) .. "]",
            "button[2.95,3.85;2.4,0.7;recover;" .. esc(S("Recover coal")) .. "]",
            "button[5.5,3.85;4.6,0.7;toggle;" .. esc(state.enabled and S("Automatic refueling enabled")
                or S("Automatic refueling disabled")) .. "]",
            "label[0.4," .. (4.93 + shift) .. ";" .. esc(message or detail or "") .. "]",
            "list[current_player;main;0.4," .. (5.53 + shift) .. ";8,1;]",
            "list[current_player;main;0.4," .. (6.8 + shift) .. ";8,3;8]",
        }
        if ethanol then
            local rows, selected = {}, 0
            session.trains = station.nearby(s, player)
            for i, target in ipairs(session.trains) do
                rows[i] = esc(S("Train @1", target.train:match("^train_(%d+)_") or target.train))
                if target.id == session.selected then selected = i end
            end
            text[#text + 1] = "label[0.4,4.9;" .. esc(S("Ethanol @1 / @2 L",
                ("%.15g"):format(state.ethanol), state.ethanol_capacity)) .. "]"
            if state.ethanol_pending then
                text[#text + 1] = "label[4.4,4.9;" .. esc(describe("station_intake_pending")) .. "]"
            else
                text[#text + 1] = "button[7.25,4.65;2.85,0.65;fill_canister;" .. esc(S("Fill canister")) .. "]"
                if state.discardable then
                    text[#text + 1] = "button[7.25,5.48;2.85,0.65;discard_ethanol;" .. esc(S("Discard fuel")) .. "]"
                end
                text[#text + 1] = "label[0.4,5.45;" .. esc(S("Nearby stopped locomotives")) .. "]"
                text[#text + 1] = "textlist[0.4,5.75;3.9,1.35;ethanol_train;" .. table.concat(rows, ",")
                    .. ";" .. selected .. ";false]"
                text[#text + 1] = "button[4.5,5.75;2.5,0.65;ethanol_transfer;" .. esc(S("Transfer fuel")) .. "]"
            end
        end
        core.show_formspec(player:get_player_name(), prefix .. session.token, table.concat(text))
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
        if session.discard then
            if fields.confirm_discard then ok, reason = station.discard(s, player, session.discard)
            elseif not fields.cancel_discard then return true end
            session.discard = nil
        elseif fields.ethanol_train then
            local event = core.explode_textlist_event(fields.ethanol_train)
            local target = session.trains and session.trains[event.index or 0]
            if target then session.selected = target.id end
        elseif fields.fill_canister then
            ok, reason = station.fill_canister(s, player)
        elseif fields.ethanol_transfer then
            local target
            for _, candidate in ipairs(session.trains or {}) do
                if candidate.id == session.selected then target = candidate; break end
            end
            ok, reason = station.handoff(s, player, target)
        elseif fields.discard_ethanol then
            ok, reason = station.discard(s, player)
            session.discard = ok
        elseif fields.timetables then
            sessions[name] = nil
            luantorio.railway.open_timetable_editor(player)
            return true
        elseif fields.rename or fields.key_enter_field == "station_name" then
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
        show(player, s, session, message or (not ok and reason and describe(reason)))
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
        show(player, s, sessions[player:get_player_name()])
    end

    return {open = open, describe = describe}
end
