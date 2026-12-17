local S = core.get_translator("luantorio")
local railway = luantorio.railway
local sessions = {}
local prefix = "luantorio:railway_timetables:"
local esc = core.formspec_escape

local modes = {"single", "repeat_trip", "shuttle"}
local mode_labels = {single = S("Single Journey"), repeat_trip = S("Repeat Timetable"), shuttle = S("Shuttle")}
local kinds = {"time", "full_cargo", "empty_cargo", "refuel", "manual"}
local condition_labels = {
    time = S("Wait for time"), full_cargo = S("Full Cargo"), empty_cargo = S("Empty Cargo"),
    refuel = S("Fuel target"), manual = S("Manual departure"),
}
local reasons = {
    invalid_timetable_name = S("Enter a timetable name of up to 96 UTF-8 bytes"),
    timetable_stop_count = S("A timetable needs 2 to 16 stops"),
    duplicate_timetable_stop = S("Adjacent timetable stops must use different stations"),
    invalid_timetable_stop = S("Select an owned station and a departure condition"),
    invalid_timetable_mode = S("Select an operating mode"),
    invalid_timetable_wait = S("Enter a whole number from 0 to 3600 seconds"),
    invalid_timetable_fuel = S("Enter a whole fuel percentage from 1 to 100"),
    timetable_limit = S("The timetable registry is full"),
    stale_timetable = S("The timetable changed. Review the current revision"),
    stale_timetable_assignment = S("The timetable changed. Reset or reassign it before starting"),
    timetable_uncompiled = S("Compile the saved timetable before assigning it"),
    timetable_compiling = S("Compilation is already in progress"),
    timetable_spacing = S("The stations are too close for this consist or its approach"),
    timetable_no_freight = S("This timetable requires a freight minecart"),
    timetable_completed = S("Reset the completed timetable before starting again"),
    timetable_unassigned = S("Select a timetable for this train"),
    timetable_interrupted = S("The scheduled leg was interrupted"),
    timetable_service_required = S("Depart requires an active stop with station service"),
    timetable_manual_mode = S("Select Local Travel or Manual Route to use manual movement controls"),
    pause_timetable_first = S("Stop and pause automatic operation first"),
    timetable_time = S("Waiting for the timer"),
    timetable_cargo_full = S("Waiting for full cargo slots"),
    timetable_cargo_empty = S("Waiting for empty cargo slots"),
    timetable_manual = S("Waiting for the owner to depart"),
    timetable_fuel = S("Waiting for the fuel target"),
    station_contended = S("Another train has station service"),
    station_pending = S("Waiting for station service"),
    station_off_route = S("A required station marker is outside the compiled path"),
    station_revision_changed = S("A station was rotated. Compile the timetable again"),
    stale_arrival = S("The train needs a new verified arrival at this stop"),
    station_missing = S("A required station placement is missing"),
    endpoint_unreachable = S("The selected stations are on disconnected tracks"),
    route_loop = S("Closed-loop tracks are unsupported"),
    route_too_long = S("Track discovery exceeded the railway length limit"),
    route_budget = S("The railway path or compilation limit has been reached"),
    route_timeout = S("Path compilation timed out while checking the track"),
    timetable_map_timeout = S("Map data stayed unavailable. Resume to retry"),
    track_changed = S("The recorded track has changed"),
    missing_support = S("The rail needs solid support"),
    ambiguous_junction = S("The track has an ambiguous junction"),
    rail_in_use = S("The rail already serves another station"),
    stale_route = S("The recorded route is unavailable or has changed"),
    route_unavailable = S("The recorded route is unavailable or has changed"),
    reservation_rebuilding = S("Railway reservations are being restored"),
    out_of_fuel = S("The locomotive needs fuel"),
    route_alignment = S("Move the train onto the compiled path before assigning it"),
    route_extent = S("The whole train must fit on the compiled path"),
    no_propulsion = S("A locomotive is required"),
    owner_denied = S("The owner needs interact privilege"),
    access_denied = S("Timetable access denied"),
    protection_unverified = S("Offline protection could not be verified"),
    protected = S("The station or track is protected"),
    stop_required = S("Stop the train first"),
    invalid_resources = S("Railway resources need reconciliation"),
    ambiguous_transaction = S("Railway resources need reconciliation"),
    identity_exhausted = S("The railway identity limit has been reached"),
    stale_generation = S("The consist has changed"),
}
railway.describe_timetable_error = function(reason) return reasons[reason] end

local states = {
    approach = S("Ready to start"), traveling = S("Traveling"), arrived = S("Verifying arrival"),
    docked = S("At scheduled stop"), completed = S("Journey completed"),
}
local job_states = {
    pending = S("Compilation queued"), discovering = S("Discovering track"), assembling = S("Assembling path"),
    validating = S("Checking track"), publishing = S("Validating station placements"),
    waiting_for_map = S("Waiting for map data"), completed = S("Path compiled"),
    cancelled = S("Compilation cancelled"), rejected = S("Compilation failed"),
}

local function describe(reason)
    return reasons[reason] or railway.describe_station_error(reason)
end

local cargo_reasons = {
    no_device = S("Place an eligible freight device"),
    filter_mismatch = S("Check the freight device filter"),
    special_stack = S("Remove worn or marked cargo manually"),
    no_input = S("Supply compatible cargo to the loader"),
    output_full = S("Make room in the unloader buffer"),
}

function railway.timetable_status_lines(status)
    if not status then return {} end
    local state = states[status.phase]
    if not status.enabled and status.phase ~= "completed" then
        state = status.reason and S("Automatic operation blocked") or S("Automatic operation paused")
    end
    if status.seconds and status.phase == "docked" then
        state = S("@1 · @2 s remaining", state, math.ceil(status.seconds))
    end
    local stops = S("Current @1 · Next @2", status.current_station or "—", status.next_station or "—")
    local detail = status.cargo_wait
    local reason = detail and S("Cart @1 (@2): @3", detail.index, ItemStack(detail.type):get_description(),
        cargo_reasons[detail.reason]) or status.reason and describe(status.reason)
    return {S("@1 · @2", status.name, state), stops, reason}
end

local function label(parts, x, y, value)
    parts[#parts + 1] = ("label[%g,%g;%s]"):format(x, y, esc(value))
end

local function button(parts, x, y, w, field, title)
    parts[#parts + 1] = ("button[%g,%g;%g,.68;%s;%s]"):format(x, y, w, field, esc(title))
end

local function list(parts, x, y, w, h, field, rows, selected)
    local values = {}
    for i, row in ipairs(rows) do
        if row:sub(1, 1) == "#" then row = "#" .. row end
        values[i] = esc(row)
    end
    parts[#parts + 1] = ("textlist[%g,%g;%g,%g;%s;%s;%d;false]"):format(x, y, w, h,
        field, table.concat(values, ","), selected or 0)
end

local function dropdown(parts, x, y, w, field, values, names, selected)
    local rows, index = {}, 1
    for i, key in ipairs(values) do
        rows[i] = esc(names[key])
        if key == selected then index = i end
    end
    parts[#parts + 1] = ("dropdown[%g,%g;%g,.68;%s;%s;%d;true]"):format(x, y, w, field, table.concat(rows, ","), index)
end

local function field(parts, x, y, w, key, title, value)
    parts[#parts + 1] = ("field[%g,%g;%g,.68;%s;%s;%s]field_close_on_enter[%s;false]"):format(
        x, y, w, key, esc(title), esc(value), key)
end

local function ordinal(id)
    return id:match("_(%d+)_") or id
end

local function station_label(station)
    local state = station.connected and S("Connected") or describe(station.reason)
    return S("@1 · @2 · @3", station.name, core.pos_to_string(station.pos), state)
end

local function render(player, session, message)
    local context = {player = player}
    local records = railway.list_timetables(context)
    local record = session.id and railway.get_timetable(session.id, context)
    local stations = railway.list_stations(context)
    session.records, session.stations = records, stations
    local parts = {"formspec_version[8]size[14,10.6]"}
    label(parts, .4, .45, S("Railway Timetables"))
    local names, ids = {[false] = S("New timetable")}, {false}
    for _, item in ipairs(records) do
        ids[#ids + 1], names[item.id] = item.id, S("@1 (#@2)", item.name, ordinal(item.id))
    end
    session.ids = ids
    dropdown(parts, .4, .86, 7.3, "timetable_pick", ids, names, session.id or false)
    field(parts, .4, 1.86, 9.5, "timetable_name", S("Timetable name"), session.name or "")
    button(parts, 10.1, 1.86, 3.5, record and "save" or "create", record and S("Save") or S("Create timetable"))
    if record then
        local job = record.job
        local summary = record.executable and S("Compiled timetable") or S("Timetable draft")
        if job then
            summary = S("@1 · @2 · @3 rails checked", summary, job_states[job.state], job.count)
            if job.reason then summary = S("@1 · @2", summary, describe(job.reason)) end
        elseif record.reason then
            summary = S("@1 · @2", summary, describe(record.reason))
        end
        label(parts, .4, 2.92, summary)
        label(parts, 8, .75, S("Operating mode"))
        dropdown(parts, 8, .86, 5.6, "timetable_mode", modes, mode_labels, session.mode)

        local stations_by_id, station_rows, stop_rows, position = {}, {}, {}, 0
        for i, s in ipairs(stations) do
            stations_by_id[s.id], station_rows[i] = s, station_label(s)
            if s.id == session.station then position = i end
        end
        for i, stop in ipairs(session.stops) do
            local s = stations_by_id[stop.station]
            local condition = stop.condition
            local text = condition_labels[condition.kind]
            if condition.kind == "time" then
                text = S("Wait @1 s", condition.seconds)
            elseif condition.kind == "refuel" then
                text = S("Fuel @1%", condition.target)
            end
            local station_text
            if s then
                station_text = station_label(s)
            else
                local _, reason = railway.get_station(stop.station, context)
                station_text = S("@1 · @2", S("Station #@1", ordinal(stop.station)), describe(reason))
            end
            stop_rows[i] = S("@1 · @2", station_text, text)
        end
        label(parts, .4, 3.48, S("Scheduled stops"))
        label(parts, 7.1, 3.48, S("Owned stations"))
        list(parts, .4, 3.75, 6.5, 2.65, "stop_pick", stop_rows, session.selected)
        list(parts, 7.1, 3.75, 6.5, 2.65, "station_pick", station_rows, position)
        button(parts, .4, 6.57, 2.05, "up", S("Move up"))
        button(parts, 2.63, 6.57, 2.05, "down", S("Move down"))
        button(parts, 4.86, 6.57, 2.04, "remove", S("Remove stop"))
        button(parts, 7.1, 6.57, 2.45, "add", S("Add station"))

        local stop = session.stops[session.selected]
        if stop then
            local condition = stop.condition
            label(parts, .4, 7.58, S("Departure condition"))
            dropdown(parts, .4, 7.86, 4.1, "timetable_condition", kinds, condition_labels, condition.kind)
            if condition.kind == "time" or condition.kind == "refuel" then
                field(parts, 4.72, 7.86, 3.2, "condition_value",
                    condition.kind == "time" and S("Seconds (0–3600)") or S("Fuel percent (1–100)"),
                    tostring(condition.seconds or condition.target))
            end
            button(parts, 8.13, 7.86, 2.6, "set_condition", S("Set condition"))
        end
        local active = job and job.state ~= "cancelled" and job.state ~= "rejected" and job.state ~= "completed"
        button(parts, .4, 8.95, 3.1, active and "cancel" or "compile",
            active and S("Cancel compilation") or S("Compile saved path"))
        button(parts, 3.7, 8.95, 2.15, "refresh", S("Refresh"))
        button(parts, 11.1, 8.95, 2.5, "delete", session.confirm and S("Confirm deletion") or S("Delete"))
    end
    if message then label(parts, .4, 10.05, message) end
    session.token = core.sha1(SecureRandom():next_bytes(16)):sub(1, 24)
    sessions[player:get_player_name()] = session
    core.show_formspec(player:get_player_name(), prefix .. session.token, table.concat(parts))
end

local function select_record(session, record)
    session.id, session.revision = record and record.id, record and record.revision
    session.name, session.mode = record and record.name or "", record and record.mode or "single"
    session.stops, session.selected = record and table.copy(record.stops) or {}, 1
    session.confirm = false
end

function railway.open_timetable_editor(player, id)
    if not core.is_player(player) or core.get_player_by_name(player:get_player_name()) ~= player
            or not core.check_player_privs(player:get_player_name(), "interact") then return end
    local session = {}
    select_record(session, id and railway.get_timetable(id, {player = player}))
    render(player, session)
end

local function change_condition(session, fields)
    local stop = session.stops[session.selected]
    if not stop then return true end
    local condition = stop.condition
    local kind = kinds[tonumber(fields.timetable_condition) or 0] or condition.kind
    if kind ~= condition.kind then
        stop.condition = {kind = kind, seconds = kind == "time" and 10 or nil,
            target = kind == "refuel" and 100 or nil}
    elseif fields.condition_value and (kind == "time" or kind == "refuel") then
        local value = tonumber(fields.condition_value)
        if kind == "time" then
            if not value or value % 1 ~= 0 or value < 0 or value > 3600 then return nil, "invalid_timetable_wait" end
            condition.seconds = value
        else
            if not value or value % 1 ~= 0 or value < 1 or value > 100 then return nil, "invalid_timetable_fuel" end
            condition.target = value
        end
    end
    return true
end

core.register_on_player_receive_fields(function(player, formname, fields)
    if formname:sub(1, #prefix) ~= prefix then return end
    local name = player:get_player_name()
    local session = sessions[name]
    if not session or formname ~= prefix .. session.token then return true end
    if fields.quit or core.get_player_by_name(name) ~= player or not core.check_player_privs(name, "interact") then
        sessions[name] = nil
        return true
    end
    local context = {player = player}
    local record = session.id and railway.get_timetable(session.id, context)
    if session.id and (not record or record.revision ~= session.revision) then
        select_record(session, record)
        render(player, session, describe("stale_timetable"))
        return true
    end

    local chosen = session.ids[tonumber(fields.timetable_pick) or 0]
    if chosen ~= nil and chosen ~= (session.id or false) then
        select_record(session, chosen and railway.get_timetable(chosen, context))
        render(player, session)
        return true
    end
    if fields.timetable_name then session.name = fields.timetable_name:sub(1, 97) end
    session.mode = modes[tonumber(fields.timetable_mode) or 0] or session.mode
    local stop_event = core.explode_textlist_event(fields.stop_pick or "")
    local station_event = core.explode_textlist_event(fields.station_pick or "")
    local station = session.stations[station_event.index or 0]
    if station then session.station = station.id end
    local ok, reason, message
    local confirm = session.confirm
    session.confirm = false
    if not record then
        if fields.create then
            ok, reason = railway.create_timetable(session.name, context)
            if ok then select_record(session, railway.get_timetable(ok, context)) end
        end
    elseif fields.delete then
        if confirm then
            ok, reason = railway.delete_timetable(record.id, record.revision, context)
            if ok then select_record(session) end
        else
            session.confirm = true
        end
    elseif fields.compile then
        ok, reason = railway.compile_timetable(record.id, record.revision, context)
        if ok then message = S("Compiling the saved timetable") end
    elseif fields.cancel then
        ok, reason = railway.cancel_timetable_compile(record.id, record.revision, context)
    elseif fields.add then
        if session.station and #session.stops < 16 then
            session.stops[#session.stops + 1] = {station = session.station, condition = {kind = "time", seconds = 10}}
            session.selected = #session.stops
        elseif #session.stops >= 16 then
            reason = "timetable_stop_count"
        end
    elseif fields.remove and session.stops[session.selected] then
        table.remove(session.stops, session.selected)
        session.selected = math.max(1, math.min(session.selected, #session.stops))
    elseif fields.up or fields.down then
        local i = session.selected
        local j = i + (fields.up and -1 or 1)
        if session.stops[i] and session.stops[j] then
            session.stops[i], session.stops[j], session.selected = session.stops[j], session.stops[i], j
        end
    elseif fields.save or fields.set_condition or fields.timetable_condition then
        ok, reason = change_condition(session, fields)
        if ok and fields.save then
            ok, reason = railway.update_timetable(record.id, record.revision, {
                name = session.name, mode = session.mode, stops = session.stops,
            }, context)
            if ok then
                session.revision = railway.get_timetable(record.id, context).revision
                message = S("Timetable saved")
            end
        end
    elseif session.stops[stop_event.index] then
        session.selected = stop_event.index
    end
    render(player, session, message or (reason and describe(reason)))
    return true
end)

core.register_on_leaveplayer(function(player) sessions[player:get_player_name()] = nil end)
