local S = core.get_translator("luantorio")
local railway, containers = luantorio.railway, luantorio.fluid_containers
local inventory_exchange = luantorio.railway_player_inventory
local commit_inventory = inventory_exchange.commit
local wrench_id = "luantorio:wrench"
local reach, selection_time = 5, 1800 * 1000000
local viewers, commissions = {}, {}
local profiles = {}
local nonce = core.sha1(SecureRandom():next_bytes(32)):sub(1, 16)
local serial = 0

local states = {
    preparing = S("Preparing"), moving = S("Moving"), braking = S("Braking"),
    stopped = S("Stopped"), at_station = S("At endpoint"), blocked = S("Blocked"),
    restoring_passenger = S("Restoring passenger"),
    recovery = S("Recovery required"), pending = S("Pending"), discovering = S("Discovering track"),
    validating = S("Validating route"), waiting_for_map = S("Waiting for mapblocks"),
    completed = S("Completed"), rejected = S("Rejected"), cancelled = S("Cancelled"),
}
local reasons = {
    access_denied = S("Only the railway owner can do this"),
    invalid_stack = S("The held locomotive changed"),
    too_far = S("Move closer to the rail or locomotive"),
    stale_generation = S("The consist changed. Open the vehicle again"),
    stop_required = S("Stop the locomotive first"),
    inventory_conflict = S("Railway inventory needs administrator reconciliation"),
    ambiguous_transaction = S("Recovery required"),
    ambiguous_checkpoint = S("Recovery required"),
    protected = S("Protected position"),
    fuel_changed = S("The fuel amount changed. Review it before disposing"),
    consist_limit = S("This consist exceeds the locomotive or railway limit"),
    no_tracks = S("No compatible rails are registered"),
    missing_rail = S("Point at a compatible rail"),
    unknown_route = S("Commission an owned route with the Factory Wrench first"),
    route_required = S("Select a route for this operation"),
    route_alignment = S("The route does not fit the train's current position"),
    route_in_use = S("Stop the train and resolve any passenger or cargo claims first"),
    missing_connected_rail = S("Connect more track before moving this vehicle"),
    route_extent = S("The route is too short for the locomotive"),
    tail_track_short = S("The track behind the train is too short"),
    route_conflict = S("The route overlaps or is too close to another reservation"),
    track_changed = S("The recorded track has changed"),
    route_occupied = S("Another vehicle occupies the placement area"),
    not_endpoint = S("Use an endpoint of the route"),
    invalid_destination = S("No destination in this direction. Reverse to leave the endpoint"),
    external_object = S("Keep the track clear of players and other vehicles"),
    placer_on_track = S("Step beside the rail before placing the vehicle"),
    obstructed = S("Track clearance is obstructed"),
    waiting_for_map = S("Waiting for mapblocks"),
    unavailable_map = S("Waiting for mapblocks"),
    validation_budget = S("Railway validation budget reached"),
    geometry_budget = S("Railway validation budget reached"),
    ambiguous_junction = S("The track branches or the selected rail is not an endpoint"),
    endpoint_unreachable = S("The track does not reach the other selected endpoint"),
    return_space = S("No room for the returned item"),
    inventory_changed = S("The inventory changed"),
    incompatible_ends = S("Select a free end of the consist"),
    coupler_alignment = S("The couplers are too far apart or misaligned"),
    coupling_denied = S("These consists cannot be coupled"),
    uncoupling_denied = S("This consist cannot be uncoupled"),
    session_expired = S("Railway selection expired. Select the endpoints again"),
    reservation_rebuilding = S("Railway reservations are being restored"),
    no_passenger_claim = S("No railway seat is available to you"),
    no_safe_exit = S("No clear railway exit nearby"),
    seat_claimed = S("This seat is reserved or you already have a railway seat"),
    vehicle_in_use = S("Retrieve only an isolated vehicle with no resources or seat reservation"),
    boarding_range = S("Move closer to the seat and check protection"),
    passenger_recovery = S("An attached passenger must exit first"),
    station_loading = S("The wagon projection is loading"),
    external_attachment = S("Leave your current attachment first"),
    passenger_present = S("Only an offline reserved seat can be released"),
    invalid_player = S("Enter a valid player name"),
    access_limit = S("The passenger access list is full"),
}

local function reason_text(reason, profile)
    if profile and profile.reasons[reason] then return profile.reasons[reason] end
    return reasons[reason] or railway.describe_timetable_error(reason)
        or S("Railway operation rejected (@1)", reason or S("Unavailable"))
end

local function tell(player, message)
    core.chat_send_player(player:get_player_name(), message)
end

local function online(player)
    if not core.is_player(player) or player:get_hp() <= 0 then return end
    local name = player:get_player_name()
    if core.get_player_by_name(name) == player and core.check_player_privs(name, "interact") then
        return name
    end
end

local function rail_target(player, pos)
    local name = online(player)
    if not name then return nil, "access_denied" end
    if not luantorio.maploading.valid_position(pos) then return nil, "missing_rail" end
    local player_pos = player:get_pos()
    if not player_pos or vector.distance(player_pos, pos) > reach then return nil, "too_far" end
    if core.is_protected(pos, name) then
        core.record_protection_violation(pos, name)
        return nil, "protected"
    end
    return railway.get_track(pos)
end

local function open(player, viewer, parts)
    serial = serial + 1
    viewer.form = (viewer.stock_id or "luantorio:biofuel_locomotive") .. "_" .. nonce .. "_" .. serial
    viewers[player:get_player_name()] = viewer
    core.show_formspec(player:get_player_name(), viewer.form, table.concat(parts))
end

local function close(player, viewer)
    viewers[player:get_player_name()] = nil
    core.close_formspec(player:get_player_name(), viewer.form)
end

local function label(parts, x, y, value)
    parts[#parts + 1] = ("label[%g,%g;%s]"):format(x, y, core.formspec_escape(value))
end

local function button(parts, x, y, width, field, title)
    parts[#parts + 1] = ("button[%g,%g;%g,.68;%s;%s]"):format(x, y, width, field, core.formspec_escape(title))
end

local function alive_selection(commission)
    return core.get_us_time() < commission.deadline
end

local function route_label(route)
    return S("@1 to @2", core.pos_to_string(route.start), core.pos_to_string(route.finish))
end

local function route_picker(parts, routes, selected, x, y)
    local labels, index = {}, 1
    for i, route in ipairs(routes) do
        labels[i] = core.formspec_escape(route_label(route))
        if route.id == selected then index = i end
    end
    parts[#parts + 1] = ("dropdown[%g,%g;10.9,.7;selected_route;%s;%d;true]"):format(x, y,
        table.concat(labels, ","), index)
    return index
end

local function show_commission(player, commission, message)
    local parts = {"formspec_version[8]size[12,5.6]"}
    local job = commission.job and railway.get_route_job(commission.job)
    local route_id = commission.route or (job and job.route_id)
    local route = route_id and railway.get_route(route_id, true)
    label(parts, .55, .55, S("Railway route commissioning"))
    if commission.position then
        local found = railway.get_routes_at(commission.position, {player = player}, true) or {}
        local options = {}
        for _, entry in ipairs(found) do options[#options + 1] = railway.get_route(entry.id, true) end
        commission.options = options
        if #options == 0 then
            label(parts, .55, 1.25, S("No owned routes use this rail"))
        else
            commission.selected = options[route_picker(parts, options, commission.selected, .55, 1.55)].id
            button(parts, .55, 4.65, 2.45, "release", S("Remove route"))
        end
        if commission.select_rail then
            button(parts, 3.2, 4.65, 4, "select_rail", S("Select rail for route"))
        end
    elseif route then
        label(parts, .55, 1.15, S("Route @1", route.id))
        label(parts, .55, 1.67, S("Endpoint A @1", core.pos_to_string(route.start)))
        label(parts, .55, 2.19, S("Endpoint B @1", core.pos_to_string(route.finish)))
        label(parts, .55, 2.71, S("Length @1 nodes", ("%.2f"):format(route.length)))
        label(parts, .55, 3.25, S("Choose this route from the locomotive's Route menu."))
        if route.reason then label(parts, .55, 3.77, reason_text(route.reason)) end
        button(parts, .55, 4.65, 2.45, "refresh", S("Refresh"))
        if commission.job then button(parts, 3.15, 4.65, 2.45, "reset", S("Reset selection")) end
    elseif commission.job then
        local state = job and (states[job.state] or (job.state == "publishing" and S("Checking track")))
            or S("Unavailable")
        label(parts, .55, 1.25, S("@1 · @2 rails inspected", state, job and job.count or 0))
        if job and job.reason then label(parts, .55, 1.92, reason_text(job.reason)) end
        button(parts, .55, 4.65, 2.45, "refresh", S("Refresh"))
        if job and (job.state == "pending" or job.state == "discovering" or job.state == "validating"
                or job.state == "publishing" or job.state == "waiting_for_map") then
            button(parts, 3.15, 4.65, 2.45, "cancel", S("Cancel"))
        else
            button(parts, 3.15, 4.65, 2.45, "reset", S("Reset selection"))
        end
    else
        label(parts, .55, 1.25, S("Endpoint A @1", core.pos_to_string(commission.first.position)))
        label(parts, .55, 1.88, S("Endpoint B @1", core.pos_to_string(commission.second.position)))
        button(parts, .55, 4.65, 2.45, "compile", S("Compile route"))
        button(parts, 3.15, 4.65, 2.45, "reset", S("Reset selection"))
    end
    if message then label(parts, .55, 4.17, message) end
    open(player, {commission = commission}, parts)
end

local function select_rail(player, target, wielded)
    local name = player:get_player_name()
    local commission = commissions[name]
    if commission and commission.job then
        local job = railway.get_route_job(commission.job)
        if job and (job.state == "pending" or job.state == "discovering" or job.state == "validating"
                or job.state == "waiting_for_map") then
            show_commission(player, commission)
            return
        end
    end
    if commission and not commission.job and alive_selection(commission)
            and not vector.equals(commission.first.position, target.position) then
        commission.second = target
        show_commission(player, commission)
    else
        commissions[name] = {first = target, deadline = core.get_us_time() + selection_time,
            wrench = wielded}
        tell(player, S("Endpoint A selected at @1. Use the Factory Wrench on the other endpoint.",
            core.pos_to_string(target.position)))
    end
end

local function wrench_track(player, pointed)
    if not core.is_player(player) or not pointed or pointed.type ~= "node" then return false end
    if not railway.get_track(pointed.under) then return false end
    if not online(player) then return true end
    local wielded = player:get_wielded_item()
    if wielded:get_name() ~= wrench_id then return false end
    local target, reason = rail_target(player, pointed.under)
    if not target then tell(player, reason_text(reason)); return true end
    local sneaking = player:get_player_control().sneak
    local found = railway.get_routes_at(target.position, {player = player}, true)
    if sneaking or (found and #found > 0) then
        show_commission(player, {position = target.position, select_rail = not sneaking, wrench = wielded})
    else
        select_rail(player, target, wielded)
    end
    return true
end
luantorio.locomotive = {use_wrench = wrench_track}
luantorio.biofuel_locomotive = luantorio.locomotive

local function handle_commission(player, viewer, fields)
    local name = player:get_player_name()
    local commission = viewer.commission
    if commission.position then
        local option = commission.options[tonumber(fields.selected_route) or 0]
        if option then commission.selected = option.id end
        local wielded = player:get_wielded_item()
        if not wielded:equals(commission.wrench) then return end
        if fields.release and commission.selected then
            local tile, reason = rail_target(player, commission.position)
            local ok
            if tile then
                local found
                found, reason = railway.get_routes_at(tile.position, {player = player}, true)
                for _, entry in ipairs(found or {}) do
                    if entry.id == commission.selected then
                        ok, reason = railway.release_route(entry.id, {player = player})
                        break
                    end
                end
            end
            show_commission(player, commission, ok and S("Route removed") or reason_text(reason or "unknown_route"))
        elseif fields.select_rail and commission.select_rail then
            local tile, reason = rail_target(player, commission.position)
            if not tile then show_commission(player, commission, reason_text(reason)); return end
            close(player, viewer)
            select_rail(player, tile, wielded)
        end
        return
    end
    if commissions[name] ~= commission then close(player, viewer); return end
    if commission.job then
        if fields.cancel then
            local ok, reason = railway.cancel_route_job(commission.job, {player = player})
            show_commission(player, commission, not ok and reason_text(reason) or nil)
        elseif fields.reset then
            local job = railway.get_route_job(commission.job)
            if job and (job.state == "pending" or job.state == "discovering" or job.state == "validating"
                    or job.state == "waiting_for_map") then return end
            commissions[name] = nil
            close(player, viewer)
        elseif fields.refresh then
            show_commission(player, commission)
        end
        return
    end
    if fields.reset or not alive_selection(commission) then
        commissions[name] = nil
        close(player, viewer)
        if not fields.reset then tell(player, reason_text("session_expired")) end
        return
    end
    if not fields.compile then return end
    local wielded = player:get_wielded_item()
    if wielded:get_name() ~= wrench_id or not wielded:equals(commission.wrench) then
        show_commission(player, commission, S("Hold the same Factory Wrench to compile the route"))
        return
    end
    local second, reason = rail_target(player, commission.second.position)
    if not second then show_commission(player, commission, reason_text(reason)); return end
    if second.name ~= commission.second.name or second.version ~= commission.second.version
            or second.param2 ~= commission.second.param2 then
        show_commission(player, commission, reason_text("track_changed"))
        return
    end
    local job
    job, reason = railway.request_route(commission.first.position, second.position, {
        player = player, endpoint_signatures = {start = commission.first, finish = commission.second},
    })
    commission.job = job
    show_commission(player, commission, not job and reason_text(reason) or nil)
end

local function plan_container(profile, inv, recover)
    local canister = profile.canister
    local source, def
    for index = 1, math.min(256, inv:get_size("main")) do
        local stack = inv:get_stack("main", index)
        local found
        if recover then
            found = containers.filling_result(stack, canister.fluid)
        else
            found = containers.inspect(stack)
        end
        if found and found.id == canister.id and (not source or stack:get_count() < source.before:get_count()) then
            source, def = {list = "main", index = index, before = stack, after = ItemStack(stack)}, found
            if stack:get_count() == 1 then break end
        end
    end
    if not source then return nil, recover and "missing_empty" or "missing_canister" end
    source.after:take_item(1)
    local changes = {source}
    if not containers.plan_return(inv, changes, ItemStack(recover and def.filled or def.empty), source) then
        return nil, "return_space"
    end
    return changes
end

local function plan_solid_item(profile, inv, recover)
    local item = profile.fuel_supply.item
    if not core.registered_items[item] then return nil, "missing_coal" end
    if recover then
        local changes = {}
        if not containers.plan_return(inv, changes, ItemStack(item)) then return nil, "return_space" end
        return changes
    end
    local index = luantorio.drills.find_plain(inv, item)
    if not index then return nil, "missing_coal" end
    local stack = inv:get_stack("main", index)
    local after = ItemStack(stack)
    after:take_item(1)
    return {{list = "main", index = index, before = stack, after = after}}
end

local function fuel_total(vehicle)
    return vehicle.fuel + vehicle.fuel_credit
end

local function exchange(profile, player, context, vehicle, recover)
    local units = profile.exchange_units
    if recover and vehicle.fuel < units then return nil, "insufficient_fuel" end
    if not recover and profile.propulsion.capacity - vehicle.fuel - math.ceil(vehicle.fuel_credit) < units then
        return nil, "tank_full"
    end
    local inv = player:get_inventory()
    local changes, reason = profile.plan_exchange(profile, inv, recover)
    if not changes then return nil, reason end
    local delta = recover and -units or units
    context.fuel_before = {units = vehicle.fuel, credit = vehicle.fuel_credit}
    context.fuel_after = {units = vehicle.fuel + delta, credit = vehicle.fuel_credit}
    return commit_inventory(player, inv, changes, context, recover and "recover_fuel" or "refuel", function()
        local current, denied = railway.check_vehicle_access(vehicle.id, context, reach, true)
        if not current then return nil, denied end
        if current.fuel ~= vehicle.fuel or current.fuel_credit ~= vehicle.fuel_credit then
            return nil, "fuel_changed"
        end
        local moved, failure = railway.change_fuel(vehicle.id, delta, context, true)
        if moved == delta then return true end
        if moved ~= 0 then error("partial locomotive fuel exchange") end
        return nil, failure
    end)
end

local function pickup(player, context, vehicle, group)
    if #group.vehicles ~= 1 or fuel_total(vehicle) > 0 then return nil, "vehicle_in_use" end
    local inv, changes = player:get_inventory(), {}
    if not containers.plan_return(inv, changes, ItemStack(vehicle.type)) then return nil, "return_space" end
    return commit_inventory(player, inv, changes, context, "pickup", function()
        local current, reason = railway.check_vehicle_access(vehicle.id, context, reach, true)
        if not current then return nil, reason end
        return railway.remove_vehicle(vehicle.id, context)
    end)
end

luantorio.locomotive.retrieve = pickup
luantorio.locomotive.reason_text = reason_text

function luantorio.locomotive.is_locomotive(id)
    return profiles[id] ~= nil
end

function luantorio.locomotive.track_placement(player, pos)
    local target, reason = rail_target(player, pos)
    if not target then return nil, reason end
    local look = player:get_look_dir()
    local step = math.abs(look.x) > math.abs(look.z) and vector.new(look.x < 0 and -1 or 1, 0, 0)
        or vector.new(0, 0, look.z < 0 and -1 or 1)
    return {position = pos, toward = vector.add(pos, step), reverse = player:get_player_control().sneak}, target
end

local function place(stock_id, stack, player, pointed)
    local name = online(player)
    if not name then return end
    if inventory_exchange.is_busy(name) then tell(player, reason_text("inventory_conflict")); return end
    local has_tracks, track_failure = railway.has_registered_tracks()
    if not has_tracks then tell(player, reason_text(track_failure or "no_tracks")); return end
    if stack:get_name() ~= stock_id or stack:get_count() ~= 1 or not luantorio.storage.is_plain_stack(stack)
            or not player:get_wielded_item():equals(stack) then
        tell(player, reason_text("invalid_stack"))
        return
    end
    local pos = pointed and pointed.type == "node" and pointed.under
    local placement, target = luantorio.locomotive.track_placement(player, pos)
    if not placement then tell(player, reason_text(target)); return end
    local context = {player = player, placement = placement}
    local reason
    local inv = player:get_inventory()
    local list, slot = player:get_wield_list(), player:get_wield_index()
    local changes = {{list = list, index = slot, before = ItemStack(stack), after = ItemStack("")}}
    local vehicle
    vehicle, reason = commit_inventory(player, inv, changes, context, "placement", function()
        local current, denied = rail_target(player, pos)
        if not current then return nil, denied end
        if current.name ~= target.name or current.version ~= target.version or current.param2 ~= target.param2 then
            return nil, "track_changed"
        end
        return railway.create_vehicle(stock_id, placement, context)
    end)
    if not vehicle then tell(player, reason_text(reason)) end
    -- The exact wielded slot was already updated by the guarded inventory write.
end

local function next_endpoint(group)
    return group.direction == 1 and "end" or "start"
end

local function endpoint_name(endpoint)
    return endpoint == "end" and S("Endpoint B") or S("Endpoint A")
end

local function handle_context(player, viewer)
    return {player = player, generation = viewer.generation, vehicle = viewer.vehicle,
        passenger_vehicle = viewer.passenger_vehicle}
end

local function dispatch(group, context, fields, previous)
    if fields.stop then return railway.request_stop(group.id, context) end
    if fields.start then
        local current = group.timetable
        if (previous and not current) or (current and (not previous or previous.id ~= current.id
                or previous.revision ~= current.revision or previous.serial ~= current.serial)) then
            return nil, "stale_timetable"
        end
        if current then return railway.start_timetable(group.id, context) end
        return railway.request_departure(group.id, group.route and next_endpoint(group), context)
    end
    if fields.reverse then return railway.request_reverse(group.id, context) end
end

local function show_fuel(parts, profile, fuel, rate)
    local capacity = profile.propulsion.capacity
    local denom = profile.display_units
    local level_use = ("%.3f"):format(1000 * rate / denom)
    if profile.canister then
        local percent = luantorio.fluids.ui.gauge(parts, .55, 1.05, 1.12, 4.27,
            {fluid_id = profile.canister.fluid, amount = fuel, capacity = capacity})
        label(parts, 1.99, 1.32, S("Ethanol @1 / @2 L (@3%)", ("%.3f"):format(fuel / denom),
            capacity / denom, percent))
        label(parts, 1.99, 4.07, S("Level consumption @1 L per 1,000 nodes", level_use))
    else
        local percent = luantorio.fluids.ui.fill_gauge(parts, .55, 1.05, 1.12, 4.27, fuel, capacity, "#AA8A5E")
        label(parts, 1.99, 1.32, S("Coal equivalent @1 / @2 lumps (@3%)", ("%.3f"):format(fuel / denom),
            capacity / denom, percent))
        label(parts, 1.99, 4.07, S("Level consumption @1 coal per 1,000 nodes", level_use))
    end
end

local function show_access(player, viewer, group, message)
    local names = {}
    for name in pairs(group.rider_access or {}) do names[#names + 1] = name end
    table.sort(names)
    local parts = {"formspec_version[8]size[9.5,4.7]"}
    label(parts, .55, .55, S("Passenger Access"))
    parts[#parts + 1] = ("textarea[.55,.88;8.4,.95;;%s;%s]"):format(
        core.formspec_escape(S("Players allowed to board")), core.formspec_escape(table.concat(names, ", ")))
    parts[#parts + 1] = ("field[.55,2.25;4,.68;rider_name;%s;]"):format(core.formspec_escape(S("Player name")))
    parts[#parts + 1] = "field_close_on_enter[rider_name;false]"
    button(parts, 4.65, 2.25, 2.05, "grant", S("Grant access"))
    button(parts, 6.85, 2.25, 2.05, "revoke", S("Revoke access"))
    button(parts, 4.65, 3.13, 4.25, "abandon", S("Release offline reservation"))
    button(parts, .55, 3.13, 2.1, "back", S("Back"))
    if message then label(parts, .55, 4.25, message) end
    open(player, viewer, parts)
end

function luantorio.locomotive.open_passenger_access(player, vehicle_id, generation)
    local viewer = {vehicle = vehicle_id, generation = generation, page = "access"}
    local vehicle, group = railway.check_vehicle_access(vehicle_id, handle_context(player, viewer), reach)
    if not vehicle then return nil, group end
    show_access(player, viewer, group)
    return true
end

local function consist_locomotive(group)
    for _, vehicle in ipairs(group.vehicles) do
        if profiles[vehicle.type] then return vehicle, profiles[vehicle.type] end
    end
end

local function passenger_view(player, viewer, message)
    local wagon, group = railway.get_passenger_seat(player)
    if not wagon then return nil, group end
    viewer.dispatch_timetable = group.timetable
    local status = railway.get_status(group.id)
    local automatic = railway.get_timetable_status(group.id, {player = player, passenger_vehicle = wagon})
    local parts = {automatic and "formspec_version[8]size[9.5,7.2]" or "formspec_version[8]size[9.5,5.4]"}
    label(parts, .55, .53, S("Passenger Minecart"))
    local route = group.route and railway.get_route(group.route, true)
    label(parts, .55, 1.10, route and S("Selected route @1", route_label(route)) or S("No route selected"))
    local destination = status.destination
    if type(destination) == "number" then
        destination = S("Route distance @1 nodes", ("%.2f"):format(destination))
    elseif destination then
        destination = endpoint_name(destination)
    end
    label(parts, .55, 1.65, S("Destination @1", destination or (route and S("Unavailable") or S("Local track"))))
    label(parts, .55, 2.20, S("@1 · @2", states[status.state] or S("Unavailable"),
        S("Speed @1 nodes/s", ("%.2f"):format(status.speed))))
    local vehicle, profile = consist_locomotive(group)
    if vehicle then
        local fuel = ("%.3f"):format(fuel_total(vehicle) / profile.display_units)
        label(parts, .55, 2.75, S("@1 · @2", profile.description,
            profile.canister and S("Ethanol @1 L", fuel) or S("Coal equivalent @1 lumps", fuel)))
    end
    local exit_x = .55
    if online(player) == group.owner then
        exit_x = 5.9
        button(parts, .55, 3.32, 1.55, "start", S("Start"))
        button(parts, 2.2, 3.32, 1.55, "stop", S("Stop"))
        button(parts, 3.85, 3.32, 1.72, "reverse", S("Reverse"))
        if vehicle then button(parts, 6.35, 4.05, 2.6, "locomotive", S("Locomotive")) end
    end
    button(parts, exit_x, 3.32, 1.5, "exit", S("Exit"))
    button(parts, exit_x + 1.6, 3.32, 1.45, "refresh", S("Refresh"))
    label(parts, .55, 4.36, S("Hold Aux1 + Jump for 0.5 seconds to exit"))
    if message then label(parts, .55, 4.92, message) end
    for i, line in ipairs(railway.timetable_status_lines(automatic)) do label(parts, .55, 5 + i * .53, line) end
    open(player, viewer, parts)
    return true
end

function luantorio.locomotive.open_passenger(player)
    return passenger_view(player, {passenger = true, stock_id = "luantorio:passenger_minecart"})
end

function luantorio.locomotive.close_passenger(name)
    local viewer = viewers[name]
    if viewer and (viewer.passenger or viewer.passenger_vehicle) then
        viewers[name] = nil
        core.close_formspec(name, viewer.form)
    end
end

local function show_locomotive(player, viewer, message)
    local profile = profiles[viewer.stock_id]
    local model = profile.propulsion.fuel_model
    local context = handle_context(player, viewer)
    local vehicle, group = railway.check_vehicle_access(viewer.vehicle, context, reach)
    if not vehicle then
        if viewer.form then close(player, viewer) end
        tell(player, reason_text(group, profile))
        return
    end
    viewer.dispatch_timetable = group.timetable
    local parts = {"formspec_version[8]size[12,8.35]"}
    local route = group.route and railway.get_route(group.route, true)
    label(parts, .55, .52, profile.description)
    if viewer.page == "access" then show_access(player, viewer, group, message); return end
    if viewer.page == "route" then
        parts[1] = "formspec_version[8]size[12,10.75]"
        local mode = group.timetable and S("Automatic Timetable") or route and S("Manual Route") or S("Local Travel")
        label(parts, .55, 1.23, route and S("@1 · @2", mode, route_label(route)) or mode)
        viewer.routes = railway.get_compatible_routes(group.id, context) or {}
        if #viewer.routes > 0 then
            local index = route_picker(parts, viewer.routes, viewer.selected or group.route, .55, 2.05)
            viewer.selected = viewer.routes[index].id
            if viewer.passenger_vehicle then
                label(parts, .55, 3.44, S("Exit the passenger cart before changing routes"))
            else
                button(parts, .55, 3.1, 2.45, "assign", S("Select route"))
            end
        else
            label(parts, .55, 2.3, S("No owned route fits this train"))
        end
        if route and not viewer.passenger_vehicle then
            button(parts, 3.2, 3.1, 2.5, "local_travel", S("Local Travel"))
        end
        local timetable_status = railway.get_timetable_status(group.id, context)
        viewer.timetable_status = timetable_status
        viewer.timetables = railway.list_timetables(context)
        local labels = {}
        local selected = 1
        for i, timetable in ipairs(viewer.timetables) do
            labels[i] = core.formspec_escape(S("@1 (#@2) · @3", timetable.name,
                timetable.id:match("_(%d+)_") or timetable.id,
                timetable.executable and S("Compiled") or S("Draft")))
            if timetable.id == (viewer.timetable_choice or (timetable_status and timetable_status.id)) then
                selected = i
            end
        end
        if #labels > 0 then
            parts[#parts + 1] = ("dropdown[.55,4;7,.68;timetable_route;%s;%d;true]"):format(
                table.concat(labels, ","), selected)
            viewer.timetable_choice = viewer.timetables[selected].id
            if not viewer.passenger_vehicle then
                button(parts, 7.8, 4, 3.65, "assign_timetable", S("Assign timetable"))
            end
        end
        button(parts, .55, 4.83, 3, "edit_timetables", S("Timetables"))
        if timetable_status then
            for i, line in ipairs(railway.timetable_status_lines(timetable_status)) do
                label(parts, .55, 5.34 + i * .51, line)
            end
            button(parts, .55, 7.22, 2.8, "start", S("Start / Resume"))
            button(parts, 3.55, 7.22, 1.85, "stop", S("Stop"))
            if not viewer.passenger_vehicle then
                button(parts, 5.6, 7.22, 2.95, "reset_timetable", S("Reset Timetable"))
            end
            if timetable_status.enabled and timetable_status.phase == "docked" then
                button(parts, .55, 8.08, 2.3, "depart_timetable", S("Depart"))
                label(parts, 3.03, 8.41, S("Depart ends service early"))
            elseif not viewer.passenger_vehicle and timetable_status.phase == "docked" and group.station_arrival then
                button(parts, .55, 8.08, 4.2, "release_service", S("Release station service"))
            end
        end
        button(parts, .55, 9.84, 2.3, "back", S("Back"))
        button(parts, 3.05, 9.84, 2.3, "refresh", S("Refresh"))
    elseif viewer.page == "consist" then
        label(parts, .55, 1.2, S("Consist in route order"))
        for index, member in ipairs(group.vehicles) do
            local item = core.registered_items[member.type]
            label(parts, .55, 1.35 + index * .56, S("@1. @2", index, item and item.description or member.type))
        end
        button(parts, .55, 7.47, 2.3, "back", S("Back"))
    elseif viewer.page == "dispose" then
        if profile.canister then
            label(parts, .55, 1.25, S("Discard @1 L of Ethanol?", ("%.12g"):format(
                (viewer.confirm.fuel + viewer.confirm.credit) / profile.display_units)))
        else
            label(parts, .55, 1.25, S("Discard @1 units + @2 fractional credit of coal fuel?",
                viewer.confirm.fuel, ("%.17g"):format(viewer.confirm.credit)))
        end
        label(parts, .55, 1.9, S("The displayed amount includes fractional fuel credit."))
        button(parts, .55, 2.5, 2.95, "confirm", S("Confirm disposal"))
        button(parts, 3.65, 2.5, 2.35, "back", S("Cancel"))
    else
        local wagons = #group.vehicles - 1
        local rate = (model.base_units_per_node + wagons * model.wagon_units_per_node) * model.level_multiplier
        local fuel = fuel_total(vehicle)
        show_fuel(parts, profile, fuel, rate)
        local status = railway.get_status(group.id)
        label(parts, 1.99, 1.87, S("Speed @1 nodes/s", ("%.2f"):format(status.speed)))
        local state = states[status.state] or S("Unavailable")
        label(parts, 1.99, 2.42, status.reason and S("@1 · @2", state, reason_text(status.reason, profile)) or state)
        label(parts, 1.99, 2.97, route and S("Selected route @1", route_label(route)) or S("No route selected"))
        local timetable_status = railway.get_timetable_status(group.id, context)
        local endpoint = timetable_status and (timetable_status.next_station or S("Parked"))
            or route and endpoint_name(next_endpoint(group)) or S("Local track")
        label(parts, 1.99, 3.52, profile.canister and S("Destination @1 · Wagons @2", endpoint, wagons)
            or S("Destination @1 · Wagons @2 / @3", endpoint, wagons, profile.max_wagons))
        label(parts, 1.99, 4.62, S("Estimated level range @1 nodes", ("%.0f"):format(fuel / rate)))
        button(parts, .55, 5.57, 2.05, "start", S("Start"))
        button(parts, 2.75, 5.57, 2.05, "stop", S("Stop"))
        button(parts, 4.95, 5.57, 2.05, "reverse", S("Reverse"))
        button(parts, 7.15, 5.57, 2.05, "route", S("Route"))
        button(parts, 9.35, 5.57, 2.05, "consist", S("Consist"))
        button(parts, .55, 6.43, 2.05, "refuel", S("Refuel"))
        button(parts, 2.75, 6.43, 2.45, "recover", S("Recover Fuel"))
        if fuel > 0 and vehicle.fuel < profile.exchange_units then
            button(parts, 5.35, 6.43, 2.45, "dispose", S("Discard fuel"))
        elseif fuel == 0 and wagons == 0 then
            button(parts, 5.35, 6.43, 2.45, "pickup", S("Retrieve"))
        end
        button(parts, 9.35, 6.43, 2.05, "refresh", S("Refresh"))
        button(parts, .55, 7.32, 2.95, "passenger_access", S("Passenger Access"))
        if viewer.passenger_vehicle then
            button(parts, 8.45, .25, 2.95, "back", S("Passenger menu"))
        end
    end
    if message then
        label(parts, viewer.page and .55 or 3.75,
            viewer.page == "route" and 9.36 or viewer.page and 7 or 7.67, message)
    end
    open(player, viewer, parts)
end

local function handle_passenger(player, viewer, fields)
    local wagon, group = railway.get_passenger_seat(player)
    if not wagon then close(player, viewer); return end
    local context = {player = player, generation = group.generation, vehicle = wagon}
    local owner = online(player) == group.owner
    local ok, reason
    if fields.exit then
        ok, reason = railway.request_exit(player, context)
        if ok then return end
    elseif fields.refresh then
        ok = true
    elseif fields.locomotive and owner then
        local engine = consist_locomotive(group)
        if engine then
            show_locomotive(player, {stock_id = engine.type, vehicle = engine.id,
                generation = group.generation, passenger_vehicle = wagon})
        end
        return
    elseif owner and (fields.start or fields.stop or fields.reverse) then
        if inventory_exchange.is_busy(player:get_player_name()) then
            reason = "inventory_conflict"
        else
            ok, reason = dispatch(group, context, fields, viewer.dispatch_timetable)
        end
    else
        return
    end
    passenger_view(player, viewer, not ok and reason_text(reason) or nil)
end

local function handle_locomotive(player, viewer, fields)
    local profile = profiles[viewer.stock_id]
    local context = handle_context(player, viewer)
    local vehicle, group = railway.check_vehicle_access(viewer.vehicle, context, reach)
    if not vehicle then close(player, viewer); tell(player, reason_text(group, profile)); return end
    if viewer.page then
        if fields.back then
            viewer.page, viewer.confirm = nil, nil
        elseif viewer.page == "route" then
            local choice = viewer.routes[tonumber(fields.selected_route) or 0]
            if choice then viewer.selected = choice.id end
            local timetable_choice = viewer.timetables[tonumber(fields.timetable_route) or 0]
            if timetable_choice then viewer.timetable_choice = timetable_choice.id end
            local ok, reason
            if fields.edit_timetables then
                close(player, viewer)
                railway.open_timetable_editor(player, viewer.timetable_choice)
                return
            elseif fields.assign and viewer.selected and not viewer.passenger_vehicle then
                ok, reason = railway.assign_route(group.id, viewer.selected, context)
            elseif not viewer.passenger_vehicle and fields.local_travel then
                ok, reason = railway.use_local_travel(group.id, context)
            elseif not viewer.passenger_vehicle and fields.assign_timetable then
                for _, option in ipairs(viewer.timetables) do
                    if option.id == viewer.timetable_choice then
                        ok, reason = railway.assign_timetable(group.id, option.id, option.revision, context)
                        break
                    end
                end
            elseif fields.start or fields.stop then
                if group.timetable or fields.stop then
                    ok, reason = dispatch(group, context, fields, viewer.dispatch_timetable)
                end
            elseif fields.depart_timetable or fields.reset_timetable or fields.release_service then
                local previous, current = viewer.timetable_status, group.timetable
                if not previous or not current or previous.serial ~= current.serial
                        or previous.revision ~= current.revision or previous.leg ~= current.leg
                        or previous.phase ~= current.phase then
                    reason = "stale_timetable"
                elseif fields.release_service and not viewer.passenger_vehicle then
                    ok, reason = railway.release_station_service(group.id, context)
                elseif fields.depart_timetable then
                    ok, reason = railway.depart_timetable_stop(group.id, context)
                elseif not viewer.passenger_vehicle then
                    ok, reason = railway.reset_timetable(group.id, context)
                end
            end
            if ok then viewer.generation = railway.get_vehicle(vehicle.id).generation end
            show_locomotive(player, viewer, reason and reason_text(reason, profile) or nil)
            return
        elseif viewer.page == "dispose" and fields.confirm then
            if inventory_exchange.is_busy(player:get_player_name()) then
                show_locomotive(player, viewer, reason_text("inventory_conflict"))
                return
            end
            vehicle, group = railway.check_vehicle_access(viewer.vehicle, context, reach, true)
            if not vehicle then
                show_locomotive(player, viewer, reason_text(group, profile))
                return
            end
            local ok, reason = railway.discard_residual_fuel(vehicle.id, profile.exchange_units, viewer.confirm.fuel,
                viewer.confirm.credit, context)
            viewer.page, viewer.confirm = nil, nil
            show_locomotive(player, viewer, not ok and reason_text(reason, profile) or nil)
            return
        else
            return
        end
    elseif fields.back and viewer.passenger_vehicle then
        luantorio.locomotive.open_passenger(player)
        return
    elseif fields.confirm or fields.back then
        return
    elseif fields.route then
        viewer.page, viewer.selected = "route", group.route
    elseif fields.consist then
        viewer.page = "consist"
    elseif fields.passenger_access then
        viewer.page = "access"
    elseif fields.refresh then
        -- Repaint from authoritative state.
    else
        if inventory_exchange.is_busy(player:get_player_name()) then
            show_locomotive(player, viewer, reason_text("inventory_conflict"))
            return
        end
        local ok, reason
        if fields.stop or fields.start or fields.reverse then
            ok, reason = dispatch(group, context, fields, viewer.dispatch_timetable)
        elseif fields.refuel or fields.recover or fields.dispose or fields.pickup then
            vehicle, group = railway.check_vehicle_access(viewer.vehicle, context, reach, true)
            if not vehicle then
                show_locomotive(player, viewer, reason_text(group, profile))
                return
            end
            if fields.refuel or fields.recover then
                ok, reason = exchange(profile, player, context, vehicle, fields.recover ~= nil)
            elseif fields.pickup then
                ok, reason = pickup(player, context, vehicle, group)
                if ok then close(player, viewer); return end
            elseif fuel_total(vehicle) > 0 and vehicle.fuel < profile.exchange_units then
                viewer.page, viewer.confirm = "dispose", {fuel = vehicle.fuel, credit = vehicle.fuel_credit}
                ok = true
            else
                reason = "recover_fuel_first"
            end
        else
            return
        end
        show_locomotive(player, viewer, not ok and reason_text(reason, profile) or nil)
        return
    end
    show_locomotive(player, viewer)
end

local function handle_access(player, viewer, fields)
    local context = handle_context(player, viewer)
    local vehicle, group = railway.check_vehicle_access(viewer.vehicle, context, reach)
    if not vehicle then close(player, viewer); tell(player, reason_text(group)); return end
    if fields.back then
        viewer.page = nil
        if viewer.stock_id then show_locomotive(player, viewer) else close(player, viewer) end
        return
    end
    local ok, reason
    if fields.grant or fields.revoke then
        ok, reason = railway.set_rider_access(group.id, fields.rider_name, fields.grant ~= nil, context)
    elseif fields.abandon then
        ok, reason = railway.abandon_passenger(group.id, fields.rider_name, context)
    else
        return
    end
    group = railway.get_consist(group.id)
    if group then show_access(player, viewer, group, not ok and reason_text(reason) or nil) end
end

local function register(profile)
    local stock_id = profile.id
    local supply = profile.fuel_supply
    if supply.kind == "fluid_container" then
        local canister = assert(containers.get(supply.container))
        profile.canister = canister
        profile.display_units = supply.units_per_liter
        profile.exchange_units = canister.capacity * supply.units_per_liter
        profile.plan_exchange = plan_container
        profile.reasons = {
            out_of_fuel = S("Insufficient Ethanol"),
            tank_full = S("A full canister needs 5 L of free space"),
            insufficient_fuel = S("The tank has less than one full canister"),
            recover_fuel_first = S("Recover the full canisters first"),
            missing_canister = S("No Ethanol Canister available"),
            missing_empty = S("No empty fuel canister available"),
            vehicle_in_use = S("Retrieve only an isolated locomotive with an empty tank"),
        }
    else
        assert(supply.kind == "solid_item")
        profile.display_units = supply.units_per_item
        profile.exchange_units = supply.units_per_item
        profile.plan_exchange = plan_solid_item
        profile.reasons = {
            out_of_fuel = S("Insufficient coal fuel"),
            tank_full = S("The bunker has no room for a full Coal Lump"),
            insufficient_fuel = S("The bunker has less than one Coal Lump of fuel"),
            recover_fuel_first = S("Recover the full Coal Lumps first"),
            missing_coal = S("No ordinary Coal Lump available"),
            vehicle_in_use = S("Retrieve only an isolated locomotive with an empty bunker"),
        }
    end
    profiles[stock_id] = profile
    local function on_place(stack, player, pointed)
        return place(stock_id, stack, player, pointed)
    end
    core.register_craftitem(stock_id, {
        description = profile.description, inventory_image = profile.inventory_image,
        stack_max = 1, on_place = on_place, on_secondary_use = on_place,
    })
    assert(railway.register_vehicle_interaction(stock_id, function(player, id, generation)
        show_locomotive(player, {stock_id = stock_id, vehicle = id, generation = generation})
    end))
end

register(table.copy(luantorio.biofuel_rolling_stock))
register(table.copy(luantorio.coal_rolling_stock))

core.register_on_player_receive_fields(function(player, formname, fields)
    if not core.is_player(player) then return end
    local viewer = viewers[player:get_player_name()]
    if not viewer or formname ~= viewer.form then return end
    if fields.quit then
        close(player, viewer)
    elseif viewer.passenger then
        handle_passenger(player, viewer, fields)
    elseif not online(player) then
        close(player, viewer)
    elseif viewer.commission then
        handle_commission(player, viewer, fields)
    elseif viewer.page == "access" then
        handle_access(player, viewer, fields)
    else
        handle_locomotive(player, viewer, fields)
    end
    return true
end)

core.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    viewers[name], commissions[name] = nil, nil
end)
