local S = core.get_translator("luantorio")
local railway, containers = luantorio.railway, luantorio.fluid_containers
local storage = core.get_mod_storage()
local wrench_id = "luantorio:wrench"
local reach, selection_time = 5, 1800 * 1000000
local viewers, commissions, busy, conflicts = {}, {}, {}, {}
local profiles = {}
local nonce = core.sha1(SecureRandom():next_bytes(32)):sub(1, 16)
local serial = 0

local states = {
    preparing = S("Preparing"), moving = S("Moving"), braking = S("Braking"),
    stopped = S("Stopped"), at_station = S("At endpoint"), blocked = S("Blocked"),
    recovery = S("Recovery required"), pending = S("Pending"), discovering = S("Discovering track"),
    validating = S("Validating route"), waiting_for_map = S("Waiting for mapblocks"),
    completed = S("Completed"), rejected = S("Rejected"), cancelled = S("Cancelled"),
}
local reasons = {
    access_denied = S("Only the railway owner can do this"),
    invalid_stack = S("The held locomotive changed"),
    too_far = S("Move closer to the rail or locomotive"),
    stale_generation = S("The consist changed. Open the locomotive again"),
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
    route_extent = S("The route is too short for the locomotive"),
    route_conflict = S("The route overlaps or is too close to another reservation"),
    track_changed = S("The recorded track has changed"),
    route_occupied = S("Another vehicle occupies the placement area"),
    not_endpoint = S("Use an endpoint of the route"),
    invalid_destination = S("No destination in this direction. Reverse to leave the endpoint"),
    external_object = S("Keep the track clear of players and other vehicles"),
    obstructed = S("Track clearance is obstructed"),
    waiting_for_map = S("Waiting for mapblocks"),
    unavailable_map = S("Waiting for mapblocks"),
    validation_budget = S("Railway validation budget reached"),
    geometry_budget = S("Railway validation budget reached"),
    ambiguous_junction = S("The track branches or the selected rail is not an endpoint"),
    endpoint_unreachable = S("The track does not reach the other selected endpoint"),
    return_space = S("No room for the returned item"),
    inventory_changed = S("The inventory changed"),
    session_expired = S("Railway selection expired. Select the endpoints again"),
    reservation_rebuilding = S("Railway reservations are being restored"),
}

local function reason_text(reason, profile)
    if profile and profile.reasons[reason] then return profile.reasons[reason] end
    return reasons[reason] or S("Railway operation rejected (@1)", reason or S("Unavailable"))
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

local function show_commission(player, commission, message)
    local parts = {"formspec_version[8]size[12,5.6]"}
    local job = commission.job and railway.get_route_job(commission.job)
    local route_id = commission.route or (job and job.route_id)
    local route = route_id and railway.get_route(route_id, true)
    label(parts, .55, .55, S("Railway route commissioning"))
    if route then
        label(parts, .55, 1.15, S("Route @1", route.id))
        label(parts, .55, 1.67, S("Endpoint A @1", core.pos_to_string(route.start)))
        label(parts, .55, 2.19, S("Endpoint B @1", core.pos_to_string(route.finish)))
        label(parts, .55, 2.71, S("Length @1 nodes", ("%.2f"):format(route.length)))
        label(parts, .55, 3.25, S("Place the locomotive on either endpoint. Sneak to turn it around."))
        if route.reason then label(parts, .55, 3.77, reason_text(route.reason)) end
        button(parts, .55, 4.65, 2.45, "refresh", S("Refresh"))
        if commission.job then button(parts, 3.15, 4.65, 2.45, "reset", S("Reset selection")) end
    elseif commission.job then
        local state = job and states[job.state] or S("Unavailable")
        label(parts, .55, 1.25, S("@1 · @2 rails inspected", state, job and job.count or 0))
        if job and job.reason then label(parts, .55, 1.92, reason_text(job.reason)) end
        button(parts, .55, 4.65, 2.45, "refresh", S("Refresh"))
        if job and (job.state == "pending" or job.state == "discovering" or job.state == "validating"
                or job.state == "waiting_for_map") then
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

local function wrench_track(player, pointed)
    if not core.is_player(player) or not pointed or pointed.type ~= "node" then return false end
    if not railway.get_track(pointed.under) then return false end
    local name = online(player)
    if not name then return true end
    local wielded = player:get_wielded_item()
    if wielded:get_name() ~= wrench_id then return false end
    local target, reason = rail_target(player, pointed.under)
    if not target then tell(player, reason_text(reason)); return true end
    local commission = commissions[name]
    if commission and commission.job then
        local job = railway.get_route_job(commission.job)
        if job and (job.state == "pending" or job.state == "discovering" or job.state == "validating"
                or job.state == "waiting_for_map") then
            show_commission(player, commission)
            return true
        end
    end
    local route_id, route_reason = railway.get_route_at(target.position, {player = player})
    if route_id then
        show_commission(player, {route = route_id})
    elseif route_reason ~= "unknown_route" then
        tell(player, reason_text(route_reason))
    elseif commission and not commission.job and alive_selection(commission)
            and not vector.equals(commission.first.position, target.position) then
        commission.second = target
        show_commission(player, commission)
    elseif commission and commission.job then
        show_commission(player, commission)
    else
        commissions[name] = {first = target, deadline = core.get_us_time() + selection_time,
            wrench = wielded}
        tell(player, S("Endpoint A selected at @1. Use the Factory Wrench on the other endpoint.",
            core.pos_to_string(target.position)))
    end
    return true
end
luantorio.locomotive = {use_wrench = wrench_track}
luantorio.biofuel_locomotive = luantorio.locomotive

local function handle_commission(player, viewer, fields)
    local name = player:get_player_name()
    local commission = viewer.commission
    if commission.route then
        if fields.refresh then show_commission(player, commission) end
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

local function player_conflict(name)
    return conflicts[name] or storage:get_string("railway_inventory_conflict:" .. name) ~= ""
end

local function quarantine(name, context, operation, changes, detail)
    conflicts[name] = true
    local record = {operation = operation, vehicle = context.vehicle, generation = context.generation,
        route = context.route, placement = context.placement, fuel_before = context.fuel_before,
        fuel_after = context.fuel_after, detail = tostring(detail), slots = {}}
    for _, change in ipairs(changes) do
        record.slots[#record.slots + 1] = {list = change.list, index = change.index,
            before = change.before:to_string(), after = change.after:to_string()}
    end
    local encoded, json = pcall(core.write_json, record)
    if not encoded then json = nil end
    local saved = false
    if json then
        local ok, result = pcall(storage.set_string, storage, "railway_inventory_conflict:" .. name, json)
        saved = ok and result ~= false
    end
    core.log("error", "[Luantorio] Railway inventory conflict for " .. name .. ": " ..
        (json or operation) .. (saved and "" or " (conflict record write failed)"))
    if context.vehicle then
        local ok, held, reason = pcall(railway.hold_inventory_conflict, context.vehicle, context)
        if not ok or not held then
            core.log("error", "[Luantorio] Railway consist hold failed: " .. tostring(reason or held))
        end
    end
end

local function matching_slots(inv, changes, side)
    for _, change in ipairs(changes) do
        if not inv:get_stack(change.list, change.index):equals(change[side]) then return false end
    end
    return true
end

-- Lua callbacks are synchronous. Writes are verified separately for the two
-- owners because the engine can persist their state at different times.
local function commit_inventory(player, inv, changes, context, operation, mutate)
    local name = player:get_player_name()
    if busy[name] or player_conflict(name) then return nil, "inventory_conflict" end
    if not matching_slots(inv, changes, "before") then return nil, "inventory_changed" end
    busy[name] = true
    local function run()
        if not luantorio.drills.commit_slots(inv, changes) then
            if matching_slots(inv, changes, "before") then return nil, "inventory_changed" end
            error("inventory update rollback incomplete")
        end
        local result, reason = mutate()
        if result then return result end
        if reason == "ambiguous_checkpoint" then error(reason) end
        local restore = {}
        for _, change in ipairs(changes) do
            restore[#restore + 1] = {list = change.list, index = change.index,
                before = change.after, after = change.before}
        end
        if not luantorio.drills.commit_slots(inv, restore) then
            error("inventory rollback after rejected railway operation: " .. tostring(reason))
        end
        return nil, reason
    end
    local ok, result, reason = pcall(run)
    if not ok then
        quarantine(name, context, operation, changes, result)
        result, reason = nil, "inventory_conflict"
    end
    busy[name] = nil
    return result, reason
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

local function place(stock_id, stack, player, pointed)
    local name = online(player)
    if not name then return end
    if busy[name] or player_conflict(name) then tell(player, reason_text("inventory_conflict")); return end
    local has_tracks, track_failure = railway.has_registered_tracks()
    if not has_tracks then tell(player, reason_text(track_failure or "no_tracks")); return end
    if stack:get_name() ~= stock_id or stack:get_count() ~= 1 or not luantorio.storage.is_plain_stack(stack)
            or not player:get_wielded_item():equals(stack) then
        tell(player, reason_text("invalid_stack"))
        return
    end
    local pos = pointed and pointed.type == "node" and pointed.under
    local target, reason = rail_target(player, pos)
    if not target then tell(player, reason_text(reason)); return end
    local context = {player = player}
    local route_id, index, endpoint = railway.get_route_at(pos, context)
    if not route_id then tell(player, reason_text(index)); return end
    if not endpoint then tell(player, reason_text("not_endpoint")); return end
    local distance
    distance, reason = railway.get_placement_distance(stock_id, route_id, endpoint)
    if not distance then tell(player, reason_text(reason)); return end
    local direction = endpoint == "start" and 1 or -1
    local placement = {route_id = route_id, distance = distance, direction = direction,
        orientation = player:get_player_control().sneak and -direction or direction}
    local inv = player:get_inventory()
    local list, slot = player:get_wield_list(), player:get_wield_index()
    local changes = {{list = list, index = slot, before = ItemStack(stack), after = ItemStack("")}}
    context.route = route_id
    context.placement = placement
    local vehicle
    vehicle, reason = commit_inventory(player, inv, changes, context, "placement", function()
        local current, denied = rail_target(player, pos)
        if not current then return nil, denied end
        local current_route, current_index = railway.get_route_at(pos, context)
        if current_route ~= route_id or current_index ~= index then return nil, "track_changed" end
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
    return {player = player, generation = viewer.generation, vehicle = viewer.vehicle}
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
    local parts = {"formspec_version[8]size[12,8.35]"}
    local route = railway.get_route(group.route, true)
    label(parts, .55, .52, profile.description)
    if viewer.page == "route" then
        label(parts, .55, 1.23, S("Route @1", group.route))
        if route then
            label(parts, .55, 1.87, S("Endpoint A @1", core.pos_to_string(route.start)))
            label(parts, .55, 2.43, S("Endpoint B @1", core.pos_to_string(route.finish)))
            label(parts, .55, 3.01, S("Length @1 nodes", ("%.2f"):format(route.length)))
        end
        label(parts, .55, 3.6, S("Destination @1", endpoint_name(next_endpoint(group))))
        button(parts, .55, 7.47, 2.3, "back", S("Back"))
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
        label(parts, 1.99, 1.87, S("Speed @1 nodes/s", ("%.2f"):format(group.speed)))
        local state = states[group.state] or S("Unavailable")
        label(parts, 1.99, 2.42, group.reason and S("@1 · @2", state, reason_text(group.reason, profile)) or state)
        label(parts, 1.99, 2.97, S("Route @1", group.route))
        local endpoint = endpoint_name(next_endpoint(group))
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
    end
    if message then label(parts, .55, viewer.page and 7 or 7.63, message) end
    open(player, viewer, parts)
end

local function handle_locomotive(player, viewer, fields)
    local profile = profiles[viewer.stock_id]
    local context = handle_context(player, viewer)
    local vehicle, group = railway.check_vehicle_access(viewer.vehicle, context, reach)
    if not vehicle then close(player, viewer); tell(player, reason_text(group, profile)); return end
    if viewer.page then
        if fields.back then
            viewer.page, viewer.confirm = nil, nil
        elseif viewer.page == "dispose" and fields.confirm then
            if busy[player:get_player_name()] or player_conflict(player:get_player_name()) then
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
    elseif fields.confirm or fields.back then
        return
    elseif fields.route then
        viewer.page = "route"
    elseif fields.consist then
        viewer.page = "consist"
    elseif fields.refresh then
        -- Repaint from authoritative state.
    else
        if busy[player:get_player_name()] or player_conflict(player:get_player_name()) then
            show_locomotive(player, viewer, reason_text("inventory_conflict"))
            return
        end
        local ok, reason
        if fields.stop then
            ok, reason = railway.request_stop(group.id, context)
        elseif fields.start then
            ok, reason = railway.request_departure(group.id, next_endpoint(group), context)
        elseif fields.reverse then
            ok, reason = railway.request_reverse(group.id, context)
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
    if fields.quit or not online(player) then
        close(player, viewer)
    elseif viewer.commission then
        handle_commission(player, viewer, fields)
    else
        handle_locomotive(player, viewer, fields)
    end
    return true
end)

core.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    viewers[name], commissions[name] = nil, nil
end)
