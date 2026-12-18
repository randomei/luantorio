-- Registry and per-consist cursors share the railway checkpoint. Movement
-- targets and resource balances remain in the railway core.
return function(api, env)
    local store, routes, stations = env.store, env.routes, env.stations
    local records = store.timetables
    local loading = luantorio.maploading
    local valid_name = dofile(core.get_modpath("luantorio") .. "/railway_names.lua")
    local modes = {single = true, repeat_trip = true, shuttle = true}
    local policies = {automatic = true, minimum = true, timeout = true}
    local stages = {unload = true, load = true, fuel = true, complete = true, expired = true, override = true}
    local function closed(x)
        return x.stage == "complete" or x.stage == "expired" or x.stage == "override"
    end
    local phases = {approach = true, traveling = true, arrived = true, docked = true, completed = true}
    local max_records, max_owner, max_stops = 128, 16, 16
    local epsilon = 1e-8
    local jobs, retired, running = {}, {}, {}
    local timetable = {}
    local statistics = {visits = 0, arrivals = 0, departures = 0, callback_us = 0, worst_callback_us = 0}

    local function integer(value, low, high)
        return type(value) == "number" and value >= low and value <= high and value % 1 == 0
    end

    local function station_id(id)
        return type(id) == "string" and #id <= 64 and id:match("^station_%d+_%x+$")
    end

    local function transient(reason)
        return reason == "unavailable_map" or reason == "waiting_for_map" or reason == "pending"
            or reason == "reservation_rebuilding" or reason == "station_contended" or reason == "station_pending"
            or reason == "stop_required" or reason == "station_busy" or reason == "station_intake_pending"
    end

    local function waiting_for_map(reason)
        return reason == "unavailable_map" or reason == "waiting_for_map" or reason == "pending"
    end

    local function retry_map(runtime, now, reason)
        if not waiting_for_map(reason) then
            runtime.map_wait = nil
        else
            runtime.map_wait = runtime.map_wait or now
            if now - runtime.map_wait >= 30 then return "timetable_map_timeout" end
        end
        return reason
    end

    local function parse_stops(input, allow_empty)
        if type(input) ~= "table" or #input > max_stops or (#input < 2 and not (allow_empty and #input == 0)) then
            return nil, "timetable_stop_count"
        end
        local stops = {}
        for i in pairs(input) do
            if not integer(i, 1, #input) then return nil, "invalid_timetable_stop" end
        end
        for i = 1, #input do
            local stop = input[i]
            if type(stop) ~= "table" or not station_id(stop.station) then return nil, "invalid_timetable_stop" end
            for key in pairs(stop) do
                if key ~= "station" and key ~= "service" then return nil, "invalid_timetable_stop" end
            end
            local policy = stop.service
            if policy == nil then policy = {mode = "automatic"} end
            if type(policy) ~= "table" or not policies[policy.mode] then return nil, "invalid_timetable_stop" end
            for key in pairs(policy) do
                if key ~= "mode" and key ~= "seconds" then return nil, "invalid_timetable_stop" end
            end
            if stops[i - 1] and stops[i - 1].station == stop.station then return nil, "duplicate_timetable_stop" end
            local seconds = policy.seconds
            if policy.mode == "automatic" then
                if seconds ~= nil then return nil, "invalid_timetable_wait" end
            else
                if seconds == nil then seconds = 10 end
                if not integer(seconds, 0, 3600) then return nil, "invalid_timetable_wait" end
            end
            stops[i] = {station = stop.station, service = {mode = policy.mode, seconds = seconds}}
        end
        return stops
    end

    local function owned(id, context, revision)
        if env.failure() then return nil, env.failure() end
        local record = records[id]
        if not record or not env.actor(context, record.owner) then return nil, "access_denied" end
        if revision ~= nil and record.revision ~= revision then return nil, "stale_timetable" end
        return record
    end

    local function editable(id)
        for _, g in pairs(store.groups) do
            local x = g.timetable
            if x and x.id == id and (x.enabled or not env.stationary(g)) then
                return nil, "pause_timetable_first"
            end
        end
        return true
    end

    local function invalidate_arrivals(id)
        for group_id, g in pairs(store.groups) do
            if g.timetable and g.timetable.id == id and g.station_arrival then
                stations.leave(group_id)
                g.station_arrival = nil
                env.changed()
            end
        end
    end

    local function job_status(id)
        local job = jobs[id]
        return job and routes.get_route_job(job)
    end

    local function compiling(id)
        local job = job_status(id)
        return job and job.state ~= "completed" and job.state ~= "rejected" and job.state ~= "cancelled"
    end

    local function snapshot(record)
        local copy = table.copy(record)
        local plan = record.compiled
        copy.executable = plan ~= nil and plan.revision == record.plan_revision
        if copy.executable then
            local route = store.routes[plan.route]
            copy.executable = route ~= nil and route.revision == plan.route_revision
            for _, ref in ipairs(plan.stations) do
                local station, reason = stations.reference(ref.id, record.owner, ref.revision)
                if not station then
                    copy.executable, copy.reason = false, reason
                    break
                end
            end
        end
        copy.job = job_status(record.id)
        return copy
    end

    function api.get_timetable(id, context)
        local record, reason = owned(id, context)
        if not record then return nil, reason end
        return snapshot(record)
    end

    function api.list_timetables(context)
        local owner = env.actor(context)
        local result = {}
        if owner and not env.failure() then
            for _, record in pairs(records) do
                if record.owner == owner then result[#result + 1] = snapshot(record) end
            end
            table.sort(result, function(a, b)
                if a.name == b.name then return a.id < b.id end
                return a.name < b.name
            end)
        end
        return result
    end

    function api.create_timetable(name, context)
        if env.failure() then return nil, env.failure() end
        local owner = env.actor(context)
        if not owner then return nil, "access_denied" end
        name = valid_name(name)
        if not name then return nil, "invalid_timetable_name" end
        local total, personal = 0, 0
        for _, record in pairs(records) do
            total = total + 1
            if record.owner == owner then personal = personal + 1 end
        end
        if total >= max_records or personal >= max_owner then return nil, "timetable_limit" end
        local id = env.allocate("timetable")
        if not id then return nil, "identity_exhausted" end
        records[id] = {id = id, owner = owner, name = name, revision = 1, plan_revision = 1,
            mode = "single", stops = {}}
        local ok, reason = env.commit()
        if not ok then records[id] = nil; return nil, reason end
        return id
    end

    local function same_stops(a, b)
        if #a ~= #b then return false end
        for i, stop in ipairs(a) do
            local c, d = stop.service, b[i].service
            if stop.station ~= b[i].station or c.mode ~= d.mode or c.seconds ~= d.seconds then
                return false
            end
        end
        return true
    end

    function api.update_timetable(id, revision, changes, context)
        local original, reason = owned(id, context, revision)
        if not original then return nil, reason end
        if revision == nil or type(changes) ~= "table" then return nil, "stale_timetable" end
        local name, mode = original.name, original.mode
        if changes.name ~= nil then name = valid_name(changes.name) end
        if changes.mode ~= nil then mode = changes.mode end
        if not name then return nil, "invalid_timetable_name" end
        if not modes[mode] then return nil, "invalid_timetable_mode" end
        local stops = original.stops
        if changes.stops ~= nil then
            stops, reason = parse_stops(changes.stops, #original.stops == 0)
            if not stops then return nil, reason end
        end
        if mode == "repeat_trip" and #stops > 0 and stops[1].station == stops[#stops].station then
            return nil, "duplicate_timetable_stop"
        end
        local structural = mode ~= original.mode or not same_stops(stops, original.stops)
        if not structural and name == original.name then return true end
        local record = table.copy(original)
        if structural then
            if compiling(id) then return nil, "timetable_compiling" end
            local ok
            ok, reason = editable(id)
            if not ok then return nil, reason end
            for _, stop in ipairs(stops) do
                local s
                s, reason = stations.reference(stop.station, record.owner)
                if not s then return nil, reason end
                ok, reason = env.authorized(s.pos, record.owner, false)
                if not ok then return nil, reason end
            end
            record.plan_revision = record.plan_revision + 1
        end
        record.name, record.mode, record.stops, record.revision = name, mode, stops, record.revision + 1
        records[id] = record
        local ok
        ok, reason = env.commit()
        if not ok then records[id] = original; return nil, reason end
        if structural then invalidate_arrivals(id) end
        return true
    end

    function api.compile_timetable(id, revision, context)
        local record, reason = owned(id, context, revision)
        if not record then return nil, reason end
        if revision == nil then return nil, "stale_timetable" end
        if #record.stops < 2 then return nil, "timetable_stop_count" end
        if compiling(id) then return nil, "timetable_compiling" end
        local ok
        ok, reason = editable(id)
        if not ok then return nil, reason end
        local refs, markers = {}, {}
        for i, stop in ipairs(record.stops) do
            local s, marker = stations.reference(stop.station, record.owner)
            if not s then return nil, marker end
            ok, reason = env.authorized(s.pos, record.owner, false)
            if not ok then return nil, reason end
            refs[i] = {id = s.id, revision = s.revision, marker = marker}
        end

        local function validate_stations(read)
            local current = records[id]
            if not current or current.plan_revision ~= record.plan_revision then return nil, "stale_timetable" end
            local seen = {}
            for _, ref in ipairs(refs) do
                local s, marker = stations.reference(ref.id, current.owner, ref.revision, read)
                if not s then return nil, marker end
                if not vector.equals(marker, ref.marker) then return nil, "station_revision_changed" end
                local key = core.hash_node_position(marker)
                if seen[key] and seen[key] ~= s.id then return nil, "rail_in_use" end
                seen[key] = s.id
            end
            return current
        end

        local function prepare(read)
            local current, denied = validate_stations(read)
            if not current then return nil, denied end
            for _, ref in ipairs(refs) do markers[core.hash_node_position(ref.marker)] = true end
            return markers
        end

        local function publish(route, read, indices)
            local current, denied = validate_stations(read)
            if not current then return nil, denied end
            local allowed
            allowed, denied = editable(id)
            if not allowed then return nil, denied end
            local next_record = table.copy(current)
            local compiled_refs = {}
            for i, ref in ipairs(refs) do
                local index = indices[core.hash_node_position(ref.marker)]
                if not index or not vector.equals(route.positions[index], ref.marker) then
                    return nil, "station_off_route"
                end
                compiled_refs[i] = {id = ref.id, revision = ref.revision, index = index}
            end
            next_record.revision, next_record.plan_revision = current.revision + 1, current.plan_revision + 1
            next_record.compiled = {revision = next_record.plan_revision, route = route.id,
                route_revision = route.revision, stations = compiled_refs}
            route.timetable = id
            records[id] = next_record
            local saved
            saved, denied = env.commit()
            if not saved then records[id] = current; return nil, denied end
            invalidate_arrivals(id)
            if current.compiled then retired[current.compiled.route] = true end
            return true
        end

        local job
        job, reason = routes.request_station_path(refs[1].marker, context, prepare, publish)
        if not job then return nil, reason end
        jobs[id] = job
        return job
    end

    function api.cancel_timetable_compile(id, revision, context)
        local record, reason = owned(id, context, revision)
        if not record then return nil, reason end
        if revision == nil then return nil, "stale_timetable" end
        return routes.cancel_route_job(jobs[id], context)
    end

    function api.delete_timetable(id, revision, context)
        local record, reason = owned(id, context, revision)
        if not record then return nil, reason end
        if revision == nil then return nil, "stale_timetable" end
        if compiling(id) then return nil, "timetable_compiling" end
        local ok
        ok, reason = editable(id)
        if not ok then return nil, reason end
        records[id] = nil
        local affected = {}
        for group_id, g in pairs(store.groups) do
            if g.timetable and g.timetable.id == id then
                affected[group_id] = {execution = g.timetable, arrival = g.station_arrival}
                g.timetable, g.station_arrival = nil, nil
            end
        end
        ok, reason = env.commit()
        if not ok then
            records[id] = record
            for group_id, prior in pairs(affected) do
                local g = store.groups[group_id]
                g.timetable, g.station_arrival = prior.execution, prior.arrival
            end
            return nil, reason
        end
        for group_id in pairs(affected) do stations.leave(group_id) end
        jobs[id] = nil
        if record.compiled then retired[record.compiled.route] = true end
        return true
    end

    function timetable.owns_path(id)
        local route = store.routes[id]
        local record = route and records[route.timetable]
        return record and record.compiled and record.compiled.route == id
    end

    local function next_stop(record, index, traversal)
        local n = #record.stops
        if record.mode == "shuttle" then
            if index == n then traversal = -1 elseif index == 1 then traversal = 1 end
        elseif index == n then
            if record.mode == "single" then return end
            return 1, 1
        end
        return index + traversal, traversal
    end

    local function get_plan(record)
        if not record or not record.compiled or record.compiled.revision ~= record.plan_revision then
            return nil, "timetable_uncompiled"
        end
        local plan = record.compiled
        local route = store.routes[plan.route]
        if not route or route.revision ~= plan.route_revision or route.timetable ~= record.id
                or route.owner ~= record.owner then return nil, "stale_route" end
        local reason = routes.is_held(route.id)
        if reason then return nil, reason end
        for i, ref in ipairs(plan.stations) do
            local s, marker = stations.reference(ref.id, record.owner, ref.revision)
            if not s then return nil, marker end
            if record.stops[i].station ~= ref.id or not route.positions[ref.index]
                    or not vector.equals(route.positions[ref.index], marker) then return nil, "station_off_route" end
        end
        return route, plan
    end

    local function station_target(g, route, ref, direction)
        return stations.stopping_coordinate(g, route, ref.index, direction)
    end

    local function toward(route, from, to)
        return route.distances[to.index] > route.distances[from.index] and 1 or -1
    end

    local function leg(g, route, from, to, distance)
        local direction = toward(route, from, to)
        local goal = station_target(g, route, to, direction)
        if not goal or (goal - distance) * direction <= epsilon then return nil, "timetable_spacing" end
        return goal, direction
    end

    local function initial_target(g, route, ref)
        -- Prefer the arrival already recorded by the railway if aligned.
        local arrival = g.station_arrival
        local direction = arrival and arrival.station == ref.id and arrival.direction or g.direction
        for _, approach in ipairs({direction, -direction}) do
            local goal = station_target(g, route, ref, approach)
            if goal and math.abs(goal - g.distance) <= epsilon then return goal, approach, true end
        end
        direction = route.distances[ref.index] > g.distance and 1 or -1
        local goal = station_target(g, route, ref, direction)
        if not goal or (goal - g.distance) * direction <= epsilon then return nil, "timetable_spacing" end
        return goal, direction, false
    end

    local function compatible(g, record, route, plan, index, traversal, approach)
        if not env.propulsion(g) then return nil, "no_propulsion" end
        local function check(from, to, incoming)
            local a, b = plan.stations[from], plan.stations[to]
            local start = station_target(g, route, a, incoming)
            if not start then return nil, "timetable_spacing" end
            local goal = leg(g, route, a, b, start)
            if not goal then return nil, "timetable_spacing" end
            return true
        end

        -- Check both shuttle traversals, the repeat wraparound, and the
        -- potentially different approach to the first stop from a parked train.
        local n = #record.stops
        local budget = {remaining = 40000}
        local checked = {}
        local function check_pose(i, direction)
            local ref = plan.stations[i]
            local key = ref.index * 2 + (direction == 1 and 1 or 0)
            if checked[key] then return true end
            local stop = station_target(g, route, ref, direction)
            if not stop then return nil, "timetable_spacing" end
            local ok, reason = env.profile(g, route, stop, budget)
            if ok then checked[key] = true end
            return ok, reason
        end

        local ok, reason = check_pose(index, approach)
        if not ok then return nil, reason end
        local to = next_stop(record, index, traversal)
        if to then
            ok, reason = check(index, to, approach)
            if not ok then return nil, reason end
        end
        local first = record.mode == "repeat_trip" and 1 or 2
        local last = record.mode == "repeat_trip" and n or n - 1
        for i = 1, n - 1 do
            local incoming = toward(route, plan.stations[i], plan.stations[i + 1])
            ok, reason = check_pose(i + 1, incoming)
            if not ok then return nil, reason end
            if record.mode == "shuttle" then
                ok, reason = check_pose(i, -incoming)
                if not ok then return nil, reason end
                local following = i == 1 and 2 or i - 1
                ok, reason = check(i, following, -incoming)
                if not ok then return nil, reason end
            end
        end
        for i = first, last do
            local previous = i == 1 and n or i - 1
            local following = i == n and 1 or i + 1
            local incoming = toward(route, plan.stations[previous], plan.stations[i])
            ok, reason = check_pose(i, incoming)
            if not ok then return nil, reason end
            ok, reason = check(i, following, incoming)
            if not ok then return nil, reason end
        end
        if record.mode == "shuttle" then
            ok, reason = check(n, n - 1, toward(route, plan.stations[n - 1], plan.stations[n]))
            if not ok then return nil, reason end
        end
        return true
    end

    function timetable.track(g)
        local id = g.id
        if g.timetable and g.timetable.enabled then
            running[id] = running[id] or {}
        else
            running[id] = nil
            loading.cancel_data("railway:timetable:" .. id)
            if g.timetable then stations.pause(id) end
        end
    end

    local function new_execution(g, record)
        local serial = env.allocate("execution")
        if not serial then return nil, "identity_exhausted" end
        return {id = record.id, revision = record.plan_revision, generation = g.generation,
            index = 1, traversal = 1, phase = "approach", enabled = false, serial = serial, leg = 0}
    end

    function api.assign_timetable(id, timetable_id, revision, context)
        local g = store.groups[id]
        local path, reason = env.guard(g, context, true)
        if not path then return nil, reason end
        if g.timetable and g.timetable.enabled then return nil, "pause_timetable_first" end
        local record
        record, reason = owned(timetable_id, context, revision)
        if not record then return nil, reason end
        if revision == nil then return nil, "stale_timetable" end
        if compiling(timetable_id) then return nil, "timetable_compiling" end
        local route, plan = get_plan(record)
        if not route then return nil, plan end
        local mapped
        mapped, reason = env.align(g, path, route)
        if not mapped then return nil, reason end
        local goal, direction = initial_target(mapped, route, plan.stations[1])
        if not goal then return nil, direction end
        local ok
        ok, reason = compatible(mapped, record, route, plan, 1, 1, direction)
        if not ok then return nil, reason end
        mapped.timetable, reason = new_execution(mapped, record)
        if not mapped.timetable then return nil, reason end
        return env.replace(g, mapped)
    end

    local function execution(g)
        local x = g.timetable
        if not x then return nil, "timetable_unassigned" end
        local record = records[x.id]
        if not record or g.owner ~= record.owner or x.revision ~= record.plan_revision then
            return nil, "stale_timetable_assignment"
        end
        if x.generation ~= g.generation then return nil, "stale_generation" end
        local route, plan = get_plan(record)
        if not route then return nil, plan end
        if g.route ~= route.id or g.revision ~= route.revision then return nil, "stale_route" end
        return record, route, plan.stations
    end

    local function update_execution(g, x)
        local original = g.timetable
        g.timetable = x
        local ok, reason = env.commit()
        if not ok then g.timetable = original; return nil, reason end
        timetable.track(g)
        return true
    end

    function api.reset_timetable(id, context)
        local g = store.groups[id]
        local path, reason = env.guard(g, context, true)
        if not path then return nil, reason end
        if not g.timetable then return nil, "timetable_unassigned" end
        if g.timetable.enabled then return nil, "pause_timetable_first" end
        local record
        record, reason = owned(g.timetable.id, context)
        if not record then return nil, reason end
        if compiling(record.id) then return nil, "timetable_compiling" end
        local route, plan = get_plan(record)
        if not route then return nil, plan end
        if path ~= route then return api.assign_timetable(id, record.id, record.revision, context) end
        local ok
        ok, reason = env.safe(g)
        if not ok then return nil, reason end
        local x
        x, reason = new_execution(g, record)
        if not x then return nil, reason end
        local arrival, goal = g.station_arrival, g.goal
        g.station_arrival, g.goal = nil, nil
        ok, reason = update_execution(g, x)
        if not ok then g.station_arrival, g.goal = arrival, goal; return nil, reason end
        stations.leave(g.id)
        return true
    end

    function api.start_timetable(id, context)
        local g = store.groups[id]
        local path, reason = env.guard(g, context, true)
        if not path then return nil, reason end
        local record, route, refs = execution(g)
        if not record then return nil, route end
        local x = table.copy(g.timetable)
        if compiling(x.id) then return nil, "timetable_compiling" end
        if x.phase == "completed" then return nil, "timetable_completed" end
        if x.enabled then return true end
        local ok
        ok, reason = env.safe(g)
        if not ok and not transient(reason) then return nil, reason end
        local direction = g.direction
        if x.phase == "approach" then
            local goal
            goal, direction = initial_target(g, route, refs[x.index])
            if not goal then return nil, direction end
        elseif x.phase == "docked" and g.station_arrival then
            direction = g.station_arrival.direction
        end
        ok, reason = compatible(g, record, route, {stations = refs}, x.index, x.traversal, direction)
        if not ok then return nil, reason end
        x.enabled, x.reason = true, nil
        ok, reason = update_execution(g, x)
        if ok and x.phase == "docked" then stations.resume(g) end
        return ok, reason
    end

    function api.pause_timetable(id, context)
        local g = store.groups[id]
        if not g or not g.timetable then return nil, "timetable_unassigned" end
        return api.request_stop(id, context)
    end

    local function read_for(g)
        local key = "railway:timetable:" .. g.id
        return function(pos) return routes.read(pos, key) end
    end

    local function destination_station(g, route, ref)
        local read = read_for(g)
        local s, reason = stations.reference(ref.id, g.owner, ref.revision, read)
        if not s then return nil, reason end
        local ok
        ok, reason = routes.check(route, ref.index, g.owner, "railway:timetable:" .. g.id, true)
        if not ok then return nil, reason end
        loading.cancel_data("railway:timetable:" .. g.id)
        return s
    end

    local function dispatch(g, x, route, ref, goal, direction, index, traversal)
        local next_x = table.copy(x)
        next_x.index, next_x.traversal, next_x.phase = index, traversal, "traveling"
        next_x.leg = x.leg + 1
        next_x.from = x.phase == "docked" and x.index or x.from
        next_x.seconds, next_x.reason, next_x.stage = nil, nil, nil
        local function fence()
            local record, current_route, refs = execution(g)
            if not record then return nil, current_route end
            if current_route ~= route or g.timetable ~= x or not x.enabled or refs[index] ~= ref then
                return nil, "stale_timetable_assignment"
            end
            if x.phase == "docked" then
                local previous = refs[x.index]
                local claim, reason = stations.service(g, previous.id, previous.index)
                if not claim then return nil, reason end
            end
            return destination_station(g, route, ref)
        end
        local ok, reason = env.depart(g, route, goal, direction, next_x, fence)
        if ok then
            statistics.departures = statistics.departures + 1
            running[g.id] = {}
        end
        return ok, reason
    end

    -- Only a freshly validated incumbent can advance the clock. A stage
    -- checkpoint must succeed before any work of the following stage.
    function timetable.transition(x, stage)
        local before = x.stage
        x.stage = stage
        local ok, reason = env.commit()
        if not ok then x.stage = before end
        return ok, reason
    end

    function timetable.window(g, entry, now)
        local x = g.timetable
        if not x.enabled then return false end
        local record, reason, refs = execution(g)
        if not record then return nil, reason end
        local ref = refs[x.index]
        if x.phase ~= "docked" or not ref or ref.id ~= entry.station or ref.index ~= entry.arrival.index
                or ref.revision ~= entry.arrival.revision then return nil, "stale_arrival" end
        local ok
        ok, reason = env.available(g)
        if not ok then return nil, reason end
        local mode = record.stops[x.index].service.mode
        local dwelling = x.stage == "complete" and mode == "minimum"
        if x.seconds and x.seconds > 0 and (dwelling or not closed(x)) then
            if entry.clock then
                x.seconds = math.max(0, x.seconds - math.min(.25, now - entry.clock))
                if x.seconds < 1e-8 then x.seconds = 0 end
                env.changed()
            end
            entry.clock = now
        end
        if mode == "timeout" and x.seconds == 0 and not closed(x) then
            ok, reason = timetable.transition(x, "expired")
            if not ok then return nil, reason end
        end
        return not closed(x)
    end

    local function depart_stop(g, x, record, route, refs)
        local next_index, traversal = next_stop(record, x.index, x.traversal)
        if not next_index then
            local finished = table.copy(x)
            finished.stage = nil
            finished.phase, finished.enabled, finished.seconds, finished.reason = "completed", false, nil, nil
            local arrival = g.station_arrival
            g.station_arrival = nil
            local ok, reason = update_execution(g, finished)
            if ok then stations.leave(g.id) else g.station_arrival = arrival end
            return ok, reason
        end
        local goal, direction = leg(g, route, refs[x.index], refs[next_index], g.distance)
        if not goal then return nil, direction end
        return dispatch(g, x, route, refs[next_index], goal, direction, next_index, traversal)
    end

    function api.depart_timetable_stop(id, context)
        local g = store.groups[id]
        local path, reason = env.guard(g, context, true)
        if not path then return nil, reason end
        local record, route, refs = execution(g)
        if not record then return nil, route end
        local x = g.timetable
        if not x.enabled or x.phase ~= "docked" then return nil, "timetable_service_required" end
        local ref = refs[x.index]
        local claim
        claim, reason = stations.service(g, ref.id, ref.index)
        if not claim then return nil, reason end
        local ok
        if claim.problem or claim.freight_problem then return nil, claim.problem or claim.freight_problem end
        if x.stage ~= "expired" and x.stage ~= "override" then
            ok, reason = timetable.transition(x, "override")
            if not ok then return nil, reason end
        end
        claim.freight, claim.last, claim.credit = nil, nil, 0
        ok, reason = depart_stop(g, x, record, route, refs)
        if not ok then
            if transient(reason) and running[id] then
                running[id].reason = reason
                return true
            end
            loading.cancel_data("railway:timetable:" .. id)
        end
        return ok, reason
    end

    local function arrive(g, x, record, route, ref, direction, goal)
        if not goal or math.abs(goal - g.distance) > epsilon then return nil, "stale_arrival" end
        local s, reason = destination_station(g, route, ref)
        if not s then return nil, reason end
        local ok
        ok, reason = env.safe(g, true, read_for(g))
        if not ok then return nil, reason end
        loading.cancel_data("railway:timetable:" .. g.id)
        x.seconds = x.seconds or record.stops[x.index].service.seconds
        x.stage = x.stage or "unload"
        local arrival = g.station_arrival
        if not arrival or arrival.station ~= s.id or arrival.direction ~= direction or arrival.index ~= ref.index
                or arrival.revision ~= s.revision or arrival.generation ~= g.generation
                or arrival.route ~= route.id or arrival.route_revision ~= route.revision then
            stations.record_arrival(g, s, ref.index, direction)
        end
        g.goal, g.direction = goal, direction
        x.phase, x.reason = "docked", nil
        statistics.arrivals = statistics.arrivals + 1
        env.changed()
        return true
    end

    local function tick(g, runtime)
        local x = g.timetable
        if not env.stationary(g) then
            return true
        end
        local record, route, refs = execution(g)
        if not record then return nil, route end
        local ok, reason = env.available(g)
        if not ok then return nil, reason end
        local ref = refs[x.index]
        if x.phase == "approach" then
            local goal, direction, aligned = initial_target(g, route, ref)
            if not goal then return nil, direction end
            if aligned then return arrive(g, x, record, route, ref, direction, goal) end
            return dispatch(g, x, route, ref, goal, direction, x.index, x.traversal)
        elseif x.phase == "traveling" then
            -- A resumed leg keeps the original numeric target and approach.
            local goal = station_target(g, route, ref, g.direction)
            if not goal or not g.goal or math.abs(g.goal - goal) > epsilon
                    or (goal - g.distance) * g.direction <= epsilon then return nil, "stale_arrival" end
            return dispatch(g, x, route, ref, goal, g.direction, x.index, x.traversal)
        elseif x.phase == "arrived" or (x.phase == "docked" and not g.station_arrival) then
            return arrive(g, x, record, route, ref, g.direction, g.goal)
        end
        local claim, service = stations.service(g, ref.id, ref.index)
        if not claim then
            if transient(service) then
                -- Queue processing owns the map requests. Check placement
                -- separately in case the queue has discarded a stale entry.
                local s
                s, reason = destination_station(g, route, ref)
                if not s then return nil, reason end
            end
            return nil, service
        end
        if claim.problem then return nil, claim.problem end
        -- A rejected cargo write remains an eligible operation. Report the
        -- failure while the freight scheduler revalidates the next attempt.
        if claim.freight_problem then
            runtime.reason = claim.freight_problem
            return true
        end
        if closed(x) then
            local minimum = record.stops[x.index].service.mode == "minimum"
            if x.stage ~= "complete" or not minimum or x.seconds == 0 then
                return depart_stop(g, x, record, route, refs)
            end
            runtime.reason = "timetable_time"
        end
        return true
    end

    function timetable.arrive(g)
        local x = g.timetable
        if x and x.phase == "traveling" and (x.enabled or g.service_stop) then
            -- Braking can finish exactly at the original target. A paused
            -- cursor records that fact without acquiring service or advancing.
            x.phase = "arrived"
            env.changed()
            return true
        end
    end

    function timetable.stopped(g, state, reason)
        local x = g.timetable
        if x and x.enabled and x.phase == "traveling" and state ~= "at_station" then
            x.enabled, x.reason = false, reason or "timetable_interrupted"
            timetable.track(g)
        end
    end

    function timetable.travel(g, now)
        local x, runtime = g.timetable, running[g.id]
        if not x or not runtime or not x.enabled or x.phase ~= "traveling" then
            return nil, "stale_timetable_assignment"
        end
        local allowed, denied = env.available(g)
        if not allowed then return nil, denied end
        if runtime.checked and now - runtime.checked < .2 then
            if runtime.travel_reason then return nil, runtime.travel_reason end
            return true
        end
        local record, route, refs = execution(g)
        local reason
        if record then
            local ref = refs[x.index]
            local goal = station_target(g, route, ref, g.direction)
            if not goal or not g.goal or math.abs(goal - g.goal) > epsilon
                    or (goal - g.distance) * g.direction < -epsilon then
                return nil, "invalid_destination"
            end
            local s
            s, reason = destination_station(g, route, ref)
        else
            reason = route
        end
        reason = retry_map(runtime, now, reason)
        runtime.checked, runtime.travel_reason = now, reason
        if reason then return nil, reason end
        return true
    end

    function timetable.structural(result, previous)
        result.station_arrival, result.timetable = nil, nil
        local x = previous.timetable
        if x and env.propulsion(result) then
            result.timetable = table.copy(x)
            result.timetable.generation = result.generation
            result.timetable.enabled = false
            result.timetable.reason = nil
            result.timetable.stage, result.timetable.seconds = nil, nil
            if x.phase ~= "completed" then result.timetable.phase = "approach" end
        end
    end

    function timetable.step(now)
        if not next(running) and not next(retired) then return end
        local started = core.get_us_time()
        local ids = {}
        for id in pairs(running) do ids[#ids + 1] = id end
        table.sort(ids)
        local first = 1
        while first <= #ids and ids[first] <= (statistics.last_id or "") do first = first + 1 end
        for i = 0, math.min(12, #ids) - 1 do
            local id = ids[(first + i - 1) % #ids + 1]
            local g, runtime = store.groups[id], running[id]
            statistics.last_id = id
            if not g or not g.timetable or not g.timetable.enabled then
                running[id] = nil
                loading.cancel_data("railway:timetable:" .. id)
            elseif now >= (runtime.retry_at or 0) then
                runtime.retry_at = now + .2
                runtime.reason = nil
                statistics.visits = statistics.visits + 1
                local ok, reason = tick(g, runtime)
                -- Active motion owns its map wait. The stationary queue
                -- tracks its own continuous unavailability.
                if env.stationary(g) then reason = retry_map(runtime, now, reason) end
                if not ok then
                    runtime.reason = reason
                    if not transient(reason) then
                        g.timetable.enabled, g.timetable.reason = false, reason
                        timetable.track(g)
                        env.changed()
                    end
                end
            end
            if env.failure() or core.get_us_time() - started > 4000 then break end
        end
        if not env.failure() and now >= (statistics.cleanup_at or 0) then
            statistics.cleanup_at = now + 1
            for id in pairs(retired) do
                if not env.path_in_use(id) and routes.collect_station_path(id) then retired[id] = nil; break end
            end
        end
        local elapsed = core.get_us_time() - started
        statistics.callback_us = statistics.callback_us + elapsed
        statistics.worst_callback_us = math.max(statistics.worst_callback_us, elapsed)
    end

    function timetable.suspend()
        for id in pairs(running) do loading.cancel_data("railway:timetable:" .. id) end
        running = {}
    end

    function timetable.restore()
        local total, owners, review = 0, {}, {}
        for id, record in pairs(records) do
            if type(id) ~= "string" or not id:match("^timetable_%d+_%x+$") or type(record) ~= "table"
                    or record.id ~= id or type(record.owner) ~= "string" or record.owner == ""
                    or not valid_name(record.name) or not modes[record.mode]
                    or not integer(record.revision, 1, 2^52) or not integer(record.plan_revision, 1, record.revision) then
                return nil, "invalid_timetable_store"
            end
            record.stops = record.stops or {}
            if type(record.stops) ~= "table" then return nil, "invalid_timetable_store" end
            for _, stop in ipairs(record.stops) do
                if type(stop) ~= "table" then return nil, "invalid_timetable_store" end
                local old = stop.condition
                if old ~= nil and stop.service == nil then
                    if type(old) ~= "table" then return nil, "invalid_timetable_store" end
                    local kind = old.kind
                    if kind == "time" and integer(old.seconds, 0, 3600) then
                        stop.service = {mode = "minimum", seconds = old.seconds}
                    elseif kind == "full_cargo" or kind == "empty_cargo" or kind == "manual"
                            or (kind == "refuel" and integer(old.target, 1, 100)) then
                        stop.service = {mode = "automatic"}
                        if kind == "manual" then review[id] = true end
                    else return nil, "invalid_timetable_store" end
                    stop.condition = nil
                    env.changed()
                end
            end
            local stops = parse_stops(record.stops, true)
            if not stops then return nil, "invalid_timetable_store" end
            record.stops = stops
            local plan = record.compiled
            if plan ~= nil then
                if type(plan) ~= "table" or type(plan.route) ~= "string"
                        or not integer(plan.revision, 1, record.plan_revision)
                        or not integer(plan.route_revision, 1, 2^31 - 1) or type(plan.stations) ~= "table"
                        or #plan.stations < 2 or #plan.stations > max_stops
                        or (plan.revision == record.plan_revision and #plan.stations ~= #stops) then
                    return nil, "invalid_timetable_store"
                end
                for i = 1, #plan.stations do
                    local ref = plan.stations[i]
                    if type(ref) ~= "table" or not station_id(ref.id) or not integer(ref.revision, 1, 2^52)
                            or not integer(ref.index, 1, 16384) then return nil, "invalid_timetable_store" end
                end
            end
            total, owners[record.owner] = total + 1, (owners[record.owner] or 0) + 1
            if total > max_records or owners[record.owner] > max_owner then return nil, "invalid_timetable_store" end
        end
        for id, route in pairs(store.routes) do
            if type(route) == "table" and route.timetable and not timetable.owns_path(id) then retired[id] = true end
        end
        for _, g in pairs(store.groups) do
            local x = g.timetable
            if x ~= nil then
                if type(x) ~= "table" or type(x.id) ~= "string" or not phases[x.phase]
                        or not integer(x.revision, 1, 2^52) or x.generation ~= g.generation
                        or not integer(x.index, 1, max_stops) or (x.traversal ~= 1 and x.traversal ~= -1)
                        or type(x.serial) ~= "string" or not x.serial:match("^execution_%d+_%x+$")
                        or not integer(x.leg, 0, 2^52)
                        or (x.reason ~= nil and type(x.reason) ~= "string")
                        or type(x.enabled) ~= "boolean" or (x.from ~= nil and not integer(x.from, 1, max_stops))
                        or (x.seconds ~= nil and (type(x.seconds) ~= "number"
                            or not (x.seconds >= 0 and x.seconds <= 3600))) then
                    return nil, "invalid_timetable_store"
                end
                local record = records[x.id]
                if review[x.id] and x.phase ~= "completed" then
                    x.enabled, x.reason = false, "review_service"
                end
                if x.phase == "docked" then
                    x.stage = x.stage or "unload"
                    if not stages[x.stage] then return nil, "invalid_timetable_store" end
                    if record and record.plan_revision == x.revision and record.stops[x.index] then
                        local policy = record.stops[x.index].service
                        if (policy.seconds == nil) ~= (x.seconds == nil)
                                or (x.seconds and x.seconds > policy.seconds)
                                or (x.stage == "expired" and (policy.mode ~= "timeout" or x.seconds ~= 0)) then
                            return nil, "invalid_timetable_store"
                        end
                    end
                elseif x.stage then return nil, "invalid_timetable_store" end
                if x.enabled and (x.phase == "completed" or not record or x.revision ~= record.plan_revision
                        or not record.stops[x.index]) then
                    x.enabled, x.reason = false, "stale_timetable_assignment"
                    env.changed()
                end
                timetable.track(g)
            end
        end
        return true
    end

    function api.get_timetable_status(id, context)
        local g = store.groups[id]
        if env.failure() then return nil, env.failure() end
        if not g or (not env.actor(context, g.owner) and not env.riding(g, context)) then
            return nil, "access_denied"
        end
        local x = g.timetable
        if not x then return nil, "timetable_unassigned" end
        local record = records[x.id]
        if not record then return nil, "stale_timetable_assignment" end
        local result = table.copy(x)
        result.name = record.name
        if x.revision ~= record.plan_revision then
            result.reason = "stale_timetable_assignment"
            return result
        end
        local docked = x.phase == "arrived" or x.phase == "docked" or x.phase == "completed"
        local current = docked and x.index or x.from
        local following
        if docked then
            if x.phase ~= "completed" then following = next_stop(record, x.index, x.traversal) end
        else
            following = x.index
        end
        local function station_label(index)
            local stop = record.stops[index]
            if not stop then return end
            local s = stations.reference(stop.station, g.owner)
            return s and s.name or stop.station
        end
        result.current_station, result.next_station = station_label(current), station_label(following)
        local runtime = running[id]
        result.reason = x.reason or (runtime and (runtime.travel_reason or runtime.reason)) or g.reason
        if x.phase == "docked" and record.stops[x.index] then
            result.service = table.copy(record.stops[x.index].service)
            result.queue_position, result.refueling = stations.position(g)
        end
        return result
    end

    function timetable.statistics()
        return {visits = statistics.visits, arrivals = statistics.arrivals, departures = statistics.departures,
            callback_us = statistics.callback_us, worst_callback_us = statistics.worst_callback_us}
    end

    return timetable
end
