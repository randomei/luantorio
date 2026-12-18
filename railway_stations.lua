-- Station records and fuel share the consist checkpoint. Claims and indexes
-- are rebuilt from verified placements and completed arrivals.
return function(api, env)
    local S = core.get_translator("luantorio")
    local loading, routes = luantorio.maploading, env.routes
    local records, groups = env.records, env.groups
    local item = "default:coal_lump"
    local types = {
        {node = "luantorio:railway_station_t1", name = "Railway Station T1", title = S("Railway Station T1")},
        {node = "luantorio:railway_station_t2", name = "Railway Station T2", title = S("Railway Station T2")},
    }
    local ethanol_unit, ethanol_capacity = 400, 200
    local ethanol_limit = ethanol_unit * ethanol_capacity
    local biofuel = "luantorio:biofuel_locomotive"
    local fluid, network = luantorio.fluids, luantorio.fluid_network
    local capacity, rate, reach = 99, 4, 6
    local by_position, by_rail = {}, {}
    local queue, pending, claims, waiting, busy = {}, {}, {}, {}, {}
    local stations = {}
    local lines, sequence = {}, 0

    local function clear_credit(entry)
        entry.clock, entry.last, entry.credit = nil, nil, 0
        entry.freight, entry.probe, entry.fuel = nil, nil, nil
        entry.cargo_availability, entry.freight_problem = nil, nil
    end
    local audit, audit_index, audit_cursor = {}, {}, 0

    local function watch(s)
        if s.tier == 2 and not audit_index[s.id] then
            audit[#audit + 1] = s.id
            audit_index[s.id] = #audit
        end
    end

    local function unwatch(id)
        local i = audit_index[id]
        if not i then return end
        local last = table.remove(audit)
        if i <= #audit then audit[i], audit_index[last] = last, i end
        audit_index[id] = nil
        if i <= audit_cursor then audit_cursor = audit_cursor - 1 end
    end

    local function hash(pos)
        return core.hash_node_position(pos)
    end

    local function rear(s)
        return core.facedir_to_dir(s.param2)
    end

    local function right(s)
        local back = rear(s)
        return vector.new(back.z, 0, -back.x)
    end

    local function marker(s)
        return vector.subtract(s.pos, rear(s))
    end

    local function ordinal(id)
        return type(id) == "string" and tonumber(id:match("^station_(%d+)_%x+$"))
    end

    local function index(s, add)
        local key, rail = hash(s.pos), hash(marker(s))
        if add then
            by_position[key] = s.id
            by_rail[rail] = by_rail[rail] or {}
            by_rail[rail][s.id] = true
        else
            if by_position[key] == s.id then by_position[key] = nil end
            if by_rail[rail] then
                by_rail[rail][s.id] = nil
                if not next(by_rail[rail]) then by_rail[rail] = nil end
            end
        end
    end

    local function same_placement(s, node)
        return node.name == types[s.tier].node and core.get_meta(s.pos):get_string("railway_station_id") == s.id
    end

    local function valid_intake(s, intent)
        return type(intent) == "table" and intent.station == s.id
            and type(intent.id) == "string" and intent.id:match("^intake_%d+_%x+$")
            and type(intent.network) == "string" and intent.network:match("^fluid_net_%d+$")
            and fluid.integer(intent.revision, 1) and fluid.integer(intent.liters, 1, 2)
            and fluid.integer(intent.before, intent.liters) and fluid.integer(intent.station_before, 0, ethanol_limit)
            and intent.station_before + intent.liters * ethanol_unit <= ethanol_limit
            and (intent.station_before + intent.liters * ethanol_unit < ethanol_limit or s.ethanol_credit == 0)
            and (intent.credited == nil or intent.credited == true)
            and s.ethanol == intent.station_before + (intent.credited and intent.liters * ethanol_unit or 0)
    end

    local function live(s, read)
        if by_position[hash(s.pos)] ~= s.id or records[s.id] ~= s then return nil, "station_missing" end
        local node, reason = read(s.pos)
        if not node then return nil, reason end
        if not same_placement(s, node) or node.param2 ~= s.param2 then
            return nil, "station_missing"
        end
        return node
    end

    local function at(pos)
        if not loading.valid_position(pos) then return end
        return records[by_position[hash(pos)]]
    end

    local function offline(s)
        return not core.get_player_by_name(s.owner)
    end

    local function track(s, read, unattended)
        return routes.station_track(marker(s), vector.multiply(rear(s), -1), read, s.owner, unattended)
    end

    local function connection(s, read, unattended, rotating)
        local ok, reason = env.authorized(s.pos, s.owner, unattended)
        if not ok then return nil, reason end
        ok, reason = track(s, read, unattended)
        if not ok then return nil, reason end
        for other_id in pairs(by_rail[hash(marker(s))] or {}) do
            if other_id ~= s.id and (rotating or ordinal(other_id) < ordinal(s.id)) then
                local other = records[other_id]
                local node, denied = live(other, read)
                if not node and denied ~= "station_missing" then return nil, denied end
                if node and env.authorized(other.pos, other.owner, offline(other))
                        and track(other, read, offline(other)) then
                    return nil, "rail_in_use"
                end
            end
        end
        return true
    end

    local function release(entry)
        if claims[entry.station] == entry then claims[entry.station] = nil end
        if waiting[entry.station] == entry then waiting[entry.station] = nil end
        clear_credit(entry)
        entry.status = nil
        loading.cancel_data(entry.load_key)
    end

    local function unlink(entry)
        local line = lines[entry.station]
        for i, member in ipairs(line) do
            if member == entry then table.remove(line, i); break end
        end
        if #line == 0 then lines[entry.station] = nil end
        pending[entry.id] = nil
    end

    function stations.position(g)
        local entry = pending[g.id]
        if not entry then return end
        local incumbent = claims[entry.station]
        if incumbent == entry then return nil, entry.fuel == "possible" or entry.fuel == "interval" end
        for i, member in ipairs(lines[entry.station]) do
            if member == entry then return i - (incumbent and 1 or 0) end
        end
    end

    function stations.leave(id)
        local entry = pending[id]
        if not entry then return end
        release(entry)
        unlink(entry)
        for i, current in ipairs(queue) do
            if current == entry then table.remove(queue, i); break end
        end
    end

    local function enqueue(g)
        local arrival = g.station_arrival
        local entry = {id = g.id, station = arrival.station, arrival = arrival,
            load_key = "railway:station:" .. g.id, credit = 0}
        if not arrival.order then
            sequence = sequence + 1
            arrival.order = sequence
            env.changed()
        end
        local line = lines[arrival.station] or {}
        lines[arrival.station] = line
        local i = #line + 1
        while i > 1 and line[i - 1].arrival.order > arrival.order do i = i - 1 end
        table.insert(line, i, entry)
        pending[g.id] = entry
        queue[#queue + 1] = entry
    end

    function stations.pause(id)
        local entry = pending[id]
        if not entry then return end
        clear_credit(entry)
        local x = groups[id] and groups[id].timetable
        if claims[entry.station] ~= entry or (x and x.reason and entry.problem) then
            entry.arrival.order = nil
            stations.leave(id)
            env.changed()
        end
    end

    function stations.resume(g)
        if g.station_arrival and not pending[g.id] then enqueue(g) end
    end

    local function current(entry)
        local s, g = records[entry.station], groups[entry.id]
        local a = entry.arrival
        if env.failure() or not s or not g or g.station_arrival ~= a or a.revision ~= s.revision
                or a.generation ~= g.generation or a.route ~= g.route or a.route_revision ~= g.revision
                or g.owner ~= s.owner or g.intent or env.quarantined(g) then return end
        return s, g
    end

    local function stopping_coordinate(g, route, index, direction)
        local left, right = env.extent(g)
        local offset = direction == 1 and -right or left
        return env.destination(g, route, route.distances[index] + offset)
    end
    stations.stopping_coordinate = stopping_coordinate

    -- Private railway capabilities. Callers hold the record only for the
    -- duration of a synchronous validation and never expose it to forms.
    function stations.reference(id, owner, revision, read)
        local s = records[id]
        if not s then return nil, "station_missing" end
        if owner ~= s.owner then return nil, "access_denied" end
        if revision and s.revision ~= revision then return nil, "station_revision_changed" end
        if read then
            local node, reason = live(s, read)
            if not node then return nil, reason end
            local ok
            ok, reason = connection(s, read, offline(s))
            if not ok then return nil, reason end
        end
        return s, marker(s)
    end

    function stations.record_arrival(g, s, index, direction)
        stations.leave(g.id)
        g.station_arrival = {station = s.id, direction = direction, index = index,
            generation = g.generation, revision = s.revision, route = g.route, route_revision = g.revision}
        enqueue(g)
    end

    function stations.arrive(g, route)
        local left, right = env.extent(g)
        local leading = g.distance + (g.direction == 1 and right or -left)
        local index = env.coordinate_index(route, leading)
        if route.distances[index + 1] and math.abs(route.distances[index + 1] - leading) <= 1e-8 then
            index = index + 1
        end
        if math.abs(route.distances[index] - leading) > 1e-8 then return end
        local chosen, unresolved
        for id in pairs(by_rail[hash(route.positions[index])] or {}) do
            local s = records[id]
            if s.owner == g.owner then
                local node, reason = live(s, routes.read)
                local connected
                if node then connected, reason = connection(s, routes.read, offline(s)) end
                if connected and (not chosen or ordinal(id) < ordinal(chosen.id)) then
                    chosen = s
                elseif reason == "unavailable_map" and (not unresolved or ordinal(id) < ordinal(unresolved.id)) then
                    unresolved = s
                end
            end
        end
        chosen = chosen or unresolved
        if not chosen then return end
        stations.record_arrival(g, chosen, index, g.direction)
    end

    local function valid_arrival(a)
        return type(a) == "table" and ordinal(a.station) and (a.direction == 1 or a.direction == -1)
            and type(a.index) == "number" and a.index % 1 == 0 and a.index >= 1
    end

    function stations.restore()
        local pending_intakes = {}
        for id, s in pairs(records) do
            if not ordinal(id) or type(s) ~= "table" or s.id ~= id or not types[s.tier]
                    or type(s.owner) ~= "string" or s.owner == "" or type(s.name) ~= "string" or #s.name > 96
                    or type(s.enabled) ~= "boolean" or not loading.valid_position(s.pos)
                    or type(s.coal) ~= "number" or s.coal % 1 ~= 0 or s.coal < 0 or s.coal > capacity
                    or type(s.param2) ~= "number" or s.param2 % 1 ~= 0 or s.param2 < 0 or s.param2 > 3
                    or type(s.revision) ~= "number" or s.revision % 1 ~= 0 or s.revision < 1
                    or not loading.valid_position(marker(s)) then
                return nil, "invalid_station_store"
            end
            if s.tier == 2 then
                if not luantorio.fluids.integer(s.ethanol, 0, ethanol_limit)
                        or type(s.ethanol_credit) ~= "number"
                        or not (s.ethanol_credit >= 0 and s.ethanol_credit < 1)
                        or (s.ethanol == ethanol_limit and s.ethanol_credit > 0)
                        or (s.intake ~= nil and not valid_intake(s, s.intake)) then
                    return nil, "invalid_station_store"
                end
                watch(s)
                if s.intake then
                    if pending_intakes[s.intake.id] then return nil, "invalid_station_store" end
                    pending_intakes[s.intake.id] = true
                end
            end
            local previous = at(s.pos)
            if not previous or ordinal(id) > ordinal(previous.id) then
                if previous then index(previous, false) end
                index(s, true)
            end
        end
        network.restore_station_intakes(pending_intakes)
        local ids = {}
        for id, g in pairs(groups) do
            local a = g.station_arrival
            if valid_arrival(a) then
                if a.order ~= nil then
                    if type(a.order) ~= "number" or a.order % 1 ~= 0 or a.order < 1 or a.order >= 2^52 then
                        return nil, "invalid_station_store"
                    end
                    sequence = math.max(sequence, a.order)
                end
                ids[#ids + 1] = id
            else g.station_arrival = nil end
        end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local g = groups[id]
            local x = g.timetable
            if not x or (x.enabled and x.phase == "docked") then enqueue(g)
            else g.station_arrival.order = nil end
        end
        return true
    end

    local function access(s, player, remote)
        if env.failure() then return nil, env.failure() end
        if not s or not env.actor({player = player}, s.owner) then return nil, "access_denied" end
        if not remote and vector.distance(s.pos, player:get_pos()) > reach then return nil, "out_of_reach" end
        local allowed, reason = env.authorized(s.pos, s.owner, false)
        if not allowed then return nil, reason end
        return live(s, routes.read)
    end

    local function snapshot(s)
        local node, reason = live(s, routes.read)
        local connected
        if node then connected, reason = connection(s, routes.read, false) end
        local entry = claims[s.id]
        if entry and (not connected or not current(entry) or not env.stationary(groups[entry.id])) then entry = nil end
        local blocked = waiting[s.id]
        if blocked and not current(blocked) then blocked = nil end
        return {id = s.id, owner = s.owner, name = s.name, tier = s.tier, pos = vector.copy(s.pos),
            param2 = s.param2, rail = marker(s), connected = connected == true, reason = reason,
            coal = s.coal, capacity = capacity, enabled = s.enabled, title = types[s.tier].title,
            default_name = types[s.tier].name,
            ethanol = s.tier == 2 and (s.ethanol + s.ethanol_credit) / ethanol_unit or nil,
            ethanol_capacity = s.tier == 2 and ethanol_capacity or nil,
            ethanol_pending = s.intake ~= nil,
            discardable = s.tier == 2 and (s.ethanol > 0 or s.ethanol_credit > 0)
                and s.ethanol < luantorio.fluid_containers.get("ethanol_canister").capacity * ethanol_unit,
            waiting = #(lines[s.id] or {}) - (entry and 1 or 0),
            execution = entry and groups[entry.id].timetable and table.copy(groups[entry.id].timetable),
            problem = entry and (entry.problem or entry.freight_problem),
            freight = entry and entry.cargo_availability,
            refueling = entry and entry.fuel,
            consist = entry and entry.id, service = entry and entry.status or blocked and blocked.status or "idle"}
    end

    function api.get_station(id, context)
        local s = records[id]
        if not s then return nil, "station_missing" end
        local _, reason = access(s, type(context) == "table" and context.player, true)
        if reason == "unavailable_map" then return snapshot(s) end
        if reason then return nil, reason end
        return snapshot(s)
    end

    function api.list_stations(context)
        local name = env.actor(context)
        if not name or env.failure() then return {} end
        local result = {}
        for id, s in pairs(records) do
            if s.owner == name then
                local node, reason = access(s, context.player, true)
                if node or reason == "unavailable_map" then result[#result + 1] = snapshot(s) end
            end
        end
        table.sort(result, function(a, b) return ordinal(a.id) < ordinal(b.id) end)
        return result
    end

    function api.get_station_at(pos, context)
        local s = at(pos)
        if not s then return nil, "station_missing" end
        return api.get_station(s.id, context)
    end

    function api.get_station_stop(id, consist, direction, context)
        if direction ~= 1 and direction ~= -1 then return nil, "invalid_direction" end
        local s = records[id]
        local node, reason = access(s, type(context) == "table" and context.player, true)
        if not node then return nil, reason end
        local g = groups[consist]
        local route
        route, reason = env.group_guard(g, context, true)
        if not route then return nil, reason end
        if not route.id then return nil, "route_required" end
        local ok
        ok, reason = connection(s, routes.read, false)
        if not ok then return nil, reason end
        local i = routes.index(route, marker(s))
        if not i then return nil, "station_off_route" end
        ok, reason = routes.check(route, i, s.owner, nil, false)
        if not ok then return nil, reason end
        local target = stopping_coordinate(g, route, i, direction)
        if not target then return nil, "invalid_destination" end
        return target
    end

    function api.release_station_service(id, context)
        local g = groups[id]
        local route, reason = env.group_guard(g, context, true)
        if not route then return nil, reason end
        if g.timetable and g.timetable.enabled then return nil, "pause_timetable_first" end
        local arrival = g.station_arrival
        if not arrival then return true end
        if busy[arrival.station] then return nil, "station_busy" end
        g.station_arrival = nil
        local ok
        ok, reason = env.commit()
        if not ok then g.station_arrival = arrival; return nil, reason end
        stations.leave(id)
        return true
    end

    local function station_reader(entry)
        local cache = {}
        return function(pos)
            if not loading.valid_position(pos) then return nil, "invalid_position" end
            local key = hash(pos)
            if cache[key] then return cache[key] end
            local node, reason = routes.read(pos, entry.load_key)
            cache[key] = node
            return node, reason
        end
    end

    local function docked(entry, s, g, read)
        if not env.stationary(g) then return nil, "stop_required" end
        local route = env.path(g)
        local i = entry.arrival.index
        if not route or route.id ~= g.route or route.revision ~= entry.arrival.route_revision
                or not route.positions[i] or not vector.equals(marker(s), route.positions[i]) then
            return nil, "stale_arrival"
        end
        local held = routes.is_held(route.id)
        if held then return nil, held end
        local target = stopping_coordinate(g, route, i, entry.arrival.direction)
        if not target or math.abs(target - g.distance) > 1e-8 then return nil, "stale_arrival" end
        local unattended = offline(s)
        local node, reason = live(s, read)
        if not node then return nil, reason end
        local ok
        ok, reason = connection(s, read, unattended)
        if not ok then return nil, reason end
        -- Verify the occupied track as well as the marker, including protection
        -- at the locomotive when the other end of the consist is leading.
        return env.verify(g, route, g.distance, g.distance, read, {}, {remaining = 40000}, unattended)
    end

    function stations.service(g, id, index)
        local entry = pending[g.id]
        local s, owner
        if entry then s, owner = current(entry) end
        if not s or owner ~= g or s.id ~= id or entry.arrival.index ~= index then
            return nil, "stale_arrival"
        end
        if claims[id] ~= entry then
            if lines[id][1] ~= entry then return nil, "station_contended" end
            return nil, entry.status or "station_pending"
        end
        local ok, reason = docked(entry, s, g, routes.read)
        if not ok then return nil, reason end
        return entry, entry.status
    end

    local function ethanol_room(v, prop)
        return prop.capacity - v.fuel - v.fuel_credit
    end

    local function move_ethanol(s, v, prop, budget)
        -- Transfer whole units and a separately calculated fraction. Adding
        -- the two before splitting would lose precision at large balances.
        local amount = math.min(s.ethanol, prop.capacity - v.fuel - math.ceil(v.fuel_credit), math.floor(budget))
        local credit = math.min(s.ethanol_credit + (s.ethanol - amount),
            prop.capacity - v.fuel - amount - v.fuel_credit, budget - amount)
        if amount == 0 and credit <= 0 then return nil, "tank_full" end
        local before, before_credit, fuel, fuel_credit = s.ethanol, s.ethanol_credit, v.fuel, v.fuel_credit
        local carry = math.ceil(credit - before_credit)
        local add = math.floor(fuel_credit + credit)
        s.ethanol, s.ethanol_credit = before - amount - carry, (before_credit + carry) - credit
        if s.ethanol_credit >= 1 then
            s.ethanol, s.ethanol_credit = s.ethanol + 1, s.ethanol_credit - 1
        end
        v.fuel, v.fuel_credit = fuel + amount + add, fuel_credit + credit - add
        busy[s.id] = true
        local ok, reason = env.commit()
        if not ok then
            s.ethanol, s.ethanol_credit, v.fuel, v.fuel_credit = before, before_credit, fuel, fuel_credit
        end
        busy[s.id] = nil
        return ok, reason, amount + credit
    end

    -- The source receipt is definitive for whether the pending debit happened.
    -- Recovery only finalizes or cancels that debit, never initiates it again.
    local function settle_intake(s)
        local intent = s.intake
        local state = network.station_intake_status(intent)
        if not intent.credited and (state == "debited" or state == "finished") then
            s.ethanol, intent.credited = s.ethanol + intent.liters * ethanol_unit, true
            local ok, reason = env.commit()
            if not ok then
                s.ethanol, intent.credited = intent.station_before, nil
                return nil, reason
            end
        end
        if intent.credited and state == "debited" then
            local ok, reason = network.finish_station_intake(intent)
            if not ok then return nil, reason end
            state = "finished"
        end
        if (intent.credited and state ~= "finished") or (not intent.credited and state ~= "unchanged") then
            return nil, "station_intake_pending"
        end
        s.intake = nil
        local ok, reason = env.commit()
        if not ok then s.intake = intent; return nil, reason end
        if intent.credited then network.release_station_intake(intent) end
        return true
    end

    local function intake_space(pos, target)
        if type(target) ~= "table" then return end
        local s = at(pos)
        if not s or s.id ~= target.id or s.revision ~= target.revision or s.tier ~= 2 or s.intake
                or busy[s.id] or env.failure() or env.inventory.is_busy(s.owner)
                or not live(s, routes.read) or not env.authorized(pos, s.owner, offline(s)) then return end
        local free = math.floor((ethanol_limit - s.ethanol - math.ceil(s.ethanol_credit)) / ethanol_unit)
        return {key = s.id, state = "ready", direction = "fluid_input", fluid_id = "ethanol",
            filter = "ethanol", capacity = ethanol_capacity, amount = ethanol_capacity - free,
            max_input = rate, max_output = 0}
    end

    local function intake(pos, source, target, liters)
        if type(source) ~= "table" or not fluid.integer(liters, 1, 2) then return 0 end
        local room = intake_space(pos, target)
        if not room or liters > room.capacity - room.amount then return 0 end
        local s = at(pos)
        local dir = right(s)
        local pipe = vector.add(pos, dir)
        local adjacent = network.neighbor(pos, dir)
        if not adjacent or source.kind ~= "network" or source.id ~= adjacent.id
                or source.revision ~= adjacent.revision or not env.authorized(pipe, s.owner, offline(s)) then return 0 end
        local resource = network.resolve(source)
        if not resource or resource.fluid_id ~= "ethanol" or resource.amount < liters then return 0 end
        local id = env.allocate("intake")
        if not id then return 0 end
        local intent = {id = id, station = s.id, network = source.id, revision = source.revision,
            before = resource.amount, station_before = s.ethanol, liters = liters}
        s.intake = intent
        if not env.commit() then s.intake = nil; return 0 end
        local ok, reason = network.station_intake_debit(intent)
        if ok or reason == "checkpoint_failed" then settle_intake(s) end
        return ok and liters or 0
    end

    fluid.register_endpoint(types[2].node, {
        faces = function(_, node) return {fluid.face(node, "right")} end,
        max_transfer = rate, intake_space = intake_space, commit_intake = intake,
        requests = function(pos)
            local s = at(pos)
            if not s or s.tier ~= 2 then return {} end
            local source = network.neighbor(pos, right(s))
            if not source then return {} end
            return {{source = source, target = {id = s.id, revision = s.revision}, limit = rate}}
        end,
    })

    local function refuel(entry, s, g, now)
        local v, prop = env.propulsion(g)
        local ethanol = v and v.type == biofuel and s.tier == 2
        local supply = v and env.definitions[v.type].solid_fuel
        local coal = supply and supply.item == item and v.type == "luantorio:coal_locomotive"
        local room = ethanol and ethanol_room(v, prop)
            or coal and math.floor(env.fuel_space(prop, v) / supply.units_per_item) or 0
        local reason = not s.enabled and "refueling_disabled"
            or (not ethanol and not coal) and "incompatible_fuel"
            or s.intake and "station_intake_pending"
            or ethanol and s.ethanol == 0 and s.ethanol_credit == 0 and "ethanol_empty"
            or coal and s.coal == 0 and "coal_empty"
            or room <= 0 and (ethanol and "ethanol_tank_full" or "tank_full")
            or env.inventory.is_busy(s.owner) and "inventory_conflict"
            or busy[s.id] and "station_busy"
        if reason then
            entry.last, entry.credit = nil, 0
            local unresolved = s.enabled and (ethanol or coal) and s.intake
            if unresolved then return reason, "pending" end
            if busy[s.id] or env.inventory.is_busy(s.owner) then return reason, "failed" end
            return reason, "none"
        end

        local elapsed = entry.last and math.min(now - entry.last, .25) or 0
        entry.last = now
        entry.credit = entry.credit + elapsed * rate * (ethanol and ethanol_unit or 1)
        if ethanol then
            if entry.credit < 1 and entry.credit < room
                    and entry.credit < s.ethanol + s.ethanol_credit then return "refueling", "interval" end
            if entry.credit <= 0 then return "refueling", "interval" end
            local ok, denied, moved = move_ethanol(s, v, prop, entry.credit)
            entry.credit = ok and math.min(1, math.max(0, entry.credit - moved)) or 0
            if not ok then entry.last = nil end
            return ok and "refueling" or denied, ok and "possible" or "failed"
        end
        local amount = math.min(s.coal, room, math.floor(entry.credit + 1e-9))
        if amount == 0 then return "refueling", "interval" end

        local before, fuel_before = s.coal, v.fuel
        busy[s.id] = true
        s.coal, v.fuel = before - amount, fuel_before + amount * supply.units_per_item
        local ok
        ok, reason = env.commit()
        if not ok then
            s.coal, v.fuel = before, fuel_before
            entry.last, entry.credit = nil, 0
        else
            entry.credit = math.max(0, entry.credit - amount)
        end
        busy[s.id] = nil
        return ok and "refueling" or reason, ok and "possible" or "failed"
    end

    local function audit_placements()
        local started = core.get_us_time()
        for _ = 1, math.min(16, #audit) do
            if env.failure() or #audit == 0 then break end
            audit_cursor = audit_cursor % #audit + 1
            local s = records[audit[audit_cursor]]
            if s.intake then settle_intake(s) end
            local node = routes.read(s.pos)
            local placed = node and same_placement(s, node)
            if placed and at(s.pos) ~= s then
                local indexed = at(s.pos)
                if indexed then index(indexed, false) end
                index(s, true)
            end
            if not s.intake and node and not placed and not busy[s.id]
                    and not env.inventory.is_busy(s.owner) then
                records[s.id] = nil
                if env.commit() then
                    if claims[s.id] then release(claims[s.id]) end
                    index(s, false)
                    unwatch(s.id)
                else
                    records[s.id] = s
                end
            end
            if core.get_us_time() - started > 4000 then break end
        end
    end

    local function service_visit(entry, s, g, now, timetable)
        local x = g.timetable
        entry.problem = nil
        if x then
            local open, reason = timetable.window(g, entry, now)
            if not open then
                entry.last, entry.credit, entry.freight, entry.probe = nil, 0, nil, nil
                entry.cargo_availability, entry.freight_problem = nil, nil
                if s.intake and x.enabled then reason = reason or "station_intake_pending" end
                if reason or not x.enabled then entry.clock = nil end
                entry.fuel, entry.status, entry.problem = nil, reason or "idle", reason
                return
            end
        end
        entry.status, entry.fuel = refuel(entry, s, g, now)
        if entry.fuel == "failed" then entry.problem = entry.status; return end
        -- At most two discovery passes, even at an empty stop. A confirmed
        -- write is the boundary between the two independent matching sets.
        while not x or x.stage == "unload" or x.stage == "load" do
            local stage = x and x.stage
            local availability, problem = env.freight.visit(g, env.path(g), entry, function()
                return g.timetable == x and (not x or (x.enabled and x.stage == stage))
                    and stations.service(g, s.id, entry.arrival.index) == entry
            end, stage, now)
            entry.cargo_availability, entry.freight_problem = availability, nil
            if not x or availability ~= "none" then
                entry.problem = problem
                return availability == "pending"
            end
            local ok, reason = timetable.transition(x, stage == "unload" and "load" or "fuel")
            if not ok then entry.problem = reason; return end
            entry.freight, entry.probe = nil, nil
        end
        if entry.fuel == "none" then
            local ok, reason = timetable.transition(x, "complete")
            if not ok then entry.problem = reason end
        end
    end

    function stations.step(now, timetable)
        audit_placements()
        local started = core.get_us_time()
        for _ = 1, math.min(16, #queue) do
            if env.failure() then break end
            local entry = table.remove(queue, 1)
            local s, g = current(entry)
            if s then
                local incumbent = claims[s.id]
                if incumbent and not current(incumbent) then release(incumbent); incumbent = nil end
                if lines[s.id][1] == entry and (not incumbent or incumbent == entry) and now >= (entry.retry_at or 0) then
                    local ok, reason = docked(entry, s, g, station_reader(entry))
                    if ok then
                        entry.unavailable_since = nil
                        waiting[s.id] = nil
                        if claims[s.id] ~= entry then entry.epoch = (entry.epoch or 0) + 1 end
                        claims[s.id] = entry
                        local pending_map = service_visit(entry, s, g, now, timetable)
                        if not pending_map then loading.cancel_data(entry.load_key) end
                    elseif reason == "waiting_for_map" then
                        -- Retain the pending data request for the loader, but
                        -- require a fresh live validation before another debit.
                        if claims[s.id] == entry then claims[s.id] = nil end
                        clear_credit(entry)
                        entry.retry_at = now + .05
                        entry.status, waiting[s.id] = reason, entry
                    else
                        release(entry)
                        if reason == "station_missing" or reason == "stale_arrival" then s = nil end
                        if s then
                            entry.status, waiting[s.id] = reason, entry
                            entry.retry_at = now + .25
                        end
                    end
                    if not ok and s then
                        -- Automatic waiters have the timetable retry budget.
                        -- Manual arrivals have no cursor to retire them.
                        if g.timetable then
                            if not g.timetable.enabled then s = nil end
                        elseif reason ~= "stop_required" then
                            entry.unavailable_since = entry.unavailable_since or now
                            if now - entry.unavailable_since >= 30 then
                                g.station_arrival = nil
                                env.changed()
                                s = nil
                            end
                        end
                    end
                end
            end
            if s then queue[#queue + 1] = entry else
                release(entry)
                entry.arrival.order = nil
                unlink(entry)
                env.changed()
            end
            if core.get_us_time() - started > 4000 then break end
        end
    end

    function stations.suspend()
        for _, entry in ipairs(queue) do release(entry) end
        queue, pending, lines = {}, {}, {}
    end

    local function create(pos, player, tier)
        local owner = env.actor({player = player})
        local node = routes.read(pos)
        local meta = core.get_meta(pos)
        if env.failure() or not owner or not node or node.name ~= types[tier].node or node.param2 > 3
                or meta:get_string("railway_station_id") ~= "" or not env.authorized(pos, owner, false) then
            return nil, env.failure() or "access_denied"
        end
        local id = env.allocate("station")
        if not id then return nil, "station_limit" end
        local s = {id = id, pos = vector.copy(pos), param2 = node.param2, tier = tier, revision = 1,
            owner = owner, name = types[tier].name, coal = 0, enabled = true}
        if tier == 2 then s.ethanol, s.ethanol_credit = 0, 0 end
        if not loading.valid_position(marker(s)) then return nil, "invalid_position" end
        local previous = at(pos)
        records[id] = s
        local ok, reason = env.commit()
        if not ok then records[id] = nil; return nil, reason end
        if previous then index(previous, false) end
        meta:set_string("railway_station_id", id)
        meta:mark_as_private("railway_station_id")
        index(s, true)
        watch(s)
        return true
    end

    function api.rotate_station(pos, player)
        local s = at(pos)
        local node, reason = access(s, player)
        if not node then return nil, reason end
        if busy[s.id] or s.intake then return nil, "station_busy" end
        local rotated = table.copy(s)
        rotated.param2, rotated.revision = (s.param2 + 1) % 4, s.revision + 1
        if not loading.valid_position(marker(rotated)) then return nil, "invalid_position" end
        local _, denied = connection(rotated, routes.read, false, true)
        if denied == "rail_in_use" then return nil, denied end
        -- A peer at the new marker must be verifiable before a rotation can
        -- take its place. Empty and invalid rail locations are allowed.
        local peers = by_rail[hash(marker(rotated))]
        if peers and (denied == "unavailable_map" or denied == "waiting_for_map") then return nil, denied end
        records[s.id] = rotated
        local ok
        ok, reason = env.commit()
        if not ok then records[s.id] = s; return nil, reason end
        if claims[s.id] then release(claims[s.id]) end
        index(s, false)
        index(rotated, true)
        node.param2 = rotated.param2
        core.swap_node(pos, node)
        luantorio.conveyor.update_adjacent(pos)
        if s.tier == 2 then luantorio.fluid_transfer.touch(pos) end
        return true
    end

    local digging = {}
    local function can_dig(pos, player)
        local s = at(pos)
        -- During core.node_dig the record has been checkpointed out, but
        -- the placement and the exact authorized digger still have to match.
        local token = digging[hash(pos)]
        if token and token.player == player then
            local node = routes.read(pos)
            return node and node.param2 == token.station.param2 and same_placement(token.station, node)
        end
        return access(s, player) and s.coal == 0 and (s.ethanol or 0) == 0 and (s.ethanol_credit or 0) == 0
            and not s.intake and not busy[s.id] and not env.inventory.is_busy(s.owner)
    end

    local function dig(pos, node, player)
        local s = at(pos)
        if not s or node.param2 ~= s.param2 or not can_dig(pos, player) then return end
        local key = hash(pos)
        records[s.id] = nil
        local ok, reason = env.commit()
        if not ok then records[s.id] = s; return nil, reason end
        index(s, false)
        if claims[s.id] then release(claims[s.id]) end
        digging[key] = {station = s, player = player}
        local removed = core.node_dig(pos, node, player)
        digging[key] = nil
        if not removed then
            records[s.id] = s
            index(s, true)
            env.commit()
        else
            unwatch(s.id)
        end
        return removed
    end

    local function automate(pos, node, name, count, source)
        if env.failure() or name ~= item or type(count) ~= "number" or count % 1 ~= 0 or count < 1
                or not source or not loading.valid_position(source) then return count end
        local s = at(pos)
        if not s or node.name ~= types[s.tier].node or node.param2 ~= s.param2
                or busy[s.id] or s.intake or env.inventory.is_busy(s.owner)
                or not vector.equals(source, vector.add(pos, rear(s))) or not routes.read(source)
                or not live(s, routes.read) then return count end
        local unattended = offline(s)
        if not env.authorized(pos, s.owner, unattended) or not env.authorized(source, s.owner, unattended) then
            return count
        end
        local before = s.coal
        local amount = math.min(capacity - before, count)
        if amount == 0 then return count end
        busy[s.id] = true
        s.coal = before + amount
        local ok = env.commit()
        if not ok then s.coal = before end
        busy[s.id] = nil
        return ok and count - amount or count
    end

    local function configure(s, player, name, toggle)
        local node, reason = access(s, player)
        if not node then return nil, reason end
        if busy[s.id] then return nil, "station_busy" end
        local old_name, old_enabled = s.name, s.enabled
        if name then s.name = name end
        if toggle then s.enabled = not s.enabled end
        local ok
        ok, reason = env.commit()
        if not ok then s.name, s.enabled = old_name, old_enabled end
        if ok and toggle and claims[s.id] then
            local entry = claims[s.id]
            entry.last, entry.credit = nil, 0
        end
        return ok, reason
    end

    local function exchange(s, player, recovering)
        local node, reason = access(s, player)
        if not node then return nil, reason end
        if busy[s.id] then return nil, "station_busy" end
        local inv = player:get_inventory()
        local before, amount, changes = s.coal, 0, {}
        if recovering then
            if before == 0 then return nil, "coal_empty" end
            -- Plan the largest return that fits the player's main inventory.
            local stack = ItemStack(item)
            for _, slot in ipairs(inv:get_list("main")) do
                if slot:is_empty() then
                    amount = amount + stack:get_stack_max()
                elseif slot:get_name() == item and luantorio.storage.is_plain_stack(slot) then
                    amount = amount + slot:get_free_space()
                end
            end
            amount = math.min(before, amount)
            stack:set_count(amount)
            if amount == 0 or not luantorio.fluid_containers.plan_return(inv, changes, stack) then
                return nil, "return_space"
            end
            amount = -amount
        else
            if before == capacity then return nil, "bunker_full" end
            local slot = luantorio.drills.find_plain(inv, item)
            if not slot then return nil, "missing_coal" end
            local stack = inv:get_stack("main", slot)
            amount = math.min(capacity - before, stack:get_count())
            local after = ItemStack(stack)
            after:take_item(amount)
            changes[1] = {list = "main", index = slot, before = stack, after = after}
        end
        local context = {station = s.id, generation = s.revision, placement = s.pos,
            fuel_before = before, fuel_after = before + amount}
        busy[s.id] = true
        local ok
        ok, reason = env.inventory.commit(player, inv, changes, context,
            recovering and "station_recover_coal" or "station_deposit_coal", function()
                local valid, denied = access(s, player)
                if not valid then return nil, denied end
                if s.coal ~= before then return nil, "fuel_changed" end
                s.coal = before + amount
                local saved, failure = env.commit()
                if not saved then s.coal = before end
                return saved, failure
            end)
        busy[s.id] = nil
        return ok, reason
    end

    local function ethanol_access(s, player)
        local node, reason = access(s, player)
        if not node then return nil, reason end
        if s.tier ~= 2 then return nil, "incompatible_fuel" end
        if s.intake then return nil, "station_intake_pending" end
        if busy[s.id] or env.inventory.is_busy(s.owner) then return nil, "station_busy" end
        return true
    end

    local function nearby_train(s, player, id, generation)
        local v, g = env.lookup(id)
        if not v or v.type ~= biofuel or g.owner ~= s.owner then return nil, "incompatible_fuel" end
        local pose = env.pose(v, g)
        if not pose or vector.distance(pose.position, s.pos) > reach then return nil, "out_of_reach" end
        local ok, reason = api.check_vehicle_access(id, {player = player, generation = generation}, reach, true)
        if not ok then return nil, reason end
        return v, env.definitions[v.type].propulsion
    end

    local function nearby(s, player)
        local result = {}
        if not ethanol_access(s, player) then return result end
        for id, g in pairs(groups) do
            if g.owner == s.owner and env.stationary(g) then
                local v = env.propulsion(g)
                if v and nearby_train(s, player, v.id, g.generation) then
                    result[#result + 1] = {id = v.id, generation = g.generation, train = id}
                end
            end
        end
        table.sort(result, function(a, b) return a.train < b.train end)
        return result
    end

    local function handoff(s, player, target)
        local ok, reason = ethanol_access(s, player)
        if not ok then return nil, reason end
        if s.ethanol == 0 and s.ethanol_credit == 0 then return nil, "ethanol_empty" end
        if not target then return nil, "select_ethanol_train" end
        local v, prop = nearby_train(s, player, target.id, target.generation)
        if not v then return nil, prop end
        return move_ethanol(s, v, prop, ethanol_limit)
    end

    local function fill_canister(s, player)
        local ok, reason = ethanol_access(s, player)
        if not ok then return nil, reason end
        local containers = luantorio.fluid_containers
        local canister = containers.get("ethanol_canister")
        local units = canister.capacity * ethanol_unit
        if s.ethanol < units then return nil, "not_enough_ethanol" end
        local inv = player:get_inventory()
        local source
        for i = 1, math.min(256, inv:get_size("main")) do
            local stack = inv:get_stack("main", i)
            if stack:get_name() == canister.empty and luantorio.storage.is_plain_stack(stack)
                    and (not source or stack:get_count() < source.before:get_count()) then
                source = {list = "main", index = i, before = stack, after = ItemStack(stack)}
                if stack:get_count() == 1 then break end
            end
        end
        if not source then return nil, "missing_ethanol_canister" end
        source.after:take_item(1)
        local changes = {source}
        if not containers.plan_return(inv, changes, ItemStack(canister.filled), source) then
            return nil, "ethanol_return_space"
        end
        local before, credit = s.ethanol, s.ethanol_credit
        local context = {station = s.id, generation = s.revision, placement = s.pos,
            fuel_before = before, fuel_after = before - units, fuel_credit = credit}
        busy[s.id] = true
        ok, reason = env.inventory.commit(player, inv, changes, context, "station_recover_ethanol", function()
            local valid, denied = access(s, player)
            if not valid then return nil, denied end
            if s.intake or s.ethanol ~= before or s.ethanol_credit ~= credit then return nil, "fuel_changed" end
            s.ethanol = before - units
            local saved, failure = env.commit()
            if not saved then s.ethanol = before end
            return saved, failure
        end)
        busy[s.id] = nil
        return ok, reason
    end

    local function discard(s, player, expected)
        local ok, reason = ethanol_access(s, player)
        if not ok then return nil, reason end
        local units, credit = s.ethanol, s.ethanol_credit
        if expected and (expected.units ~= units or expected.credit ~= credit) then return nil, "fuel_changed" end
        if units == 0 and credit == 0 then return nil, "ethanol_empty" end
        if units >= luantorio.fluid_containers.get("ethanol_canister").capacity * ethanol_unit then
            return nil, "recover_ethanol_first"
        end
        if not expected then return {units = units, credit = credit, liters = (units + credit) / ethanol_unit} end
        s.ethanol, s.ethanol_credit = 0, 0
        ok, reason = env.commit()
        if not ok then s.ethanol, s.ethanol_credit = units, credit end
        return ok, reason
    end

    -- A station rail and its adjacent continuation can depend on support up
    -- to two nodes below the marker. Invalidate only the nearby contenders.
    local adjacent = {{0, 0}, {-1, 0}, {1, 0}, {0, -1}, {0, 1}}
    local function topology_changed(pos)
        if not next(claims) then return end
        for _, offset in ipairs(adjacent) do
            for y = -1, 2 do
                local rail = vector.offset(pos, offset[1], y, offset[2])
                if loading.valid_position(rail) then
                    for id in pairs(by_rail[hash(rail)] or {}) do
                        if claims[id] then release(claims[id]) end
                    end
                end
            end
        end
    end
    core.register_on_placenode(topology_changed)
    core.register_on_dignode(topology_changed)
    if luantorio.mining then
        luantorio.mining.register_dig_observer(topology_changed, function(plan) topology_changed(plan.pos) end)
    end

    local modpath = core.get_modpath("luantorio")
    local controls = {
        access = access, at = at, place = create, dig = dig,
        can_dig = can_dig, automate = automate, snapshot = snapshot, configure = configure, exchange = exchange,
        nearby = nearby, handoff = handoff, fill_canister = fill_canister, discard = discard,
        destroyed = function(pos)
            local s = at(pos)
            if s and claims[s.id] then release(claims[s.id]) end
        end,
    }
    controls.ui = dofile(modpath .. "/railway_station_ui.lua")(controls)
    local register = dofile(modpath .. "/railway_station_t1.lua")
    for tier, def in ipairs(types) do register(controls, def, tier) end
    api.describe_station_error = controls.ui.describe
    return stations
end
