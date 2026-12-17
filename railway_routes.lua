-- Commissioned paths use registered track. Route indexes and compiler jobs
-- are derived state. Several routes can reference the same rails.
local function create_routes(env)
    local routes = {}
    local maploading = luantorio.maploading
    local records = env.store.routes
    local tracks, jobs, active, finished = {}, {}, {}, {}
    local buckets, reservations, retired, holds = {}, {}, {}, {}
    local rebuilding, invalid_reservation, recoveries = true, false, {}
    local record_count, reserved_positions = 0, 0
    local active_limit, history_limit, max_positions = 8, 64, 16384
    local max_records = 256
    local max_verify_positions = 64
    local geometry_version = 1
    local root_two = math.sqrt(2)
    local cardinal = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}}
    local steps = {}
    local statistics = {compiled = 0, rejected = 0, compilation_us = 0,
        track_checks = 0, node_reads = 0, load_requests = 0}
    local bucket_size = 8

    for _, direction in ipairs(cardinal) do
        for y = -1, 1 do
            steps[#steps + 1] = vector.new(direction[1], y, direction[2])
        end
    end

    local function setting(name, default, minimum, maximum)
        local value = tonumber(core.settings:get("luantorio_railway_" .. name))
        if not value or value ~= value then return default end
        return math.max(minimum, math.min(maximum, value))
    end

    local slice = math.floor(setting("route_slice", 128, 1, 256))
    local global_slice = math.floor(setting("route_budget", 256, 1, 1024))
    local timeout = setting("route_timeout", 1800, 10, 3600) * 1000000
    local max_reserved_positions = math.floor(setting("reserved_positions", 131072, max_positions, 262144))

    local function integer(value, low, high)
        return type(value) == "number" and value >= low and value <= high and value % 1 == 0
    end

    local function finite(value)
        return type(value) == "number" and value > -math.huge and value < math.huge
    end

    local function valid_position(pos)
        return maploading.valid_position(pos)
    end

    local function step_key(x, y, z)
        return (y + 1) * 9 + (x + 1) * 3 + z + 1
    end

    local function node_name(name)
        if type(name) ~= "string" or #name > 128 then return end
        for _ = 1, 16 do
            if rawget(core.registered_nodes, name) then return name end
            name = core.registered_aliases[name]
            if not name or name == "" then return end
        end
    end

    local function register_track(def)
        if type(def) ~= "table" then return nil, "invalid_track" end
        local name = node_name(def.name)
        if not name or name == "ignore" or name == "air" or tracks[name] then
            return nil, "invalid_track"
        end
        local version = def.version == nil and 1 or def.version
        local family = def.family == nil and name or def.family
        if not integer(version, 1, 2147483647)
                or type(family) ~= "string" or #family == 0 or #family > 128
                or (def.speed_limit ~= nil and
                   (not finite(def.speed_limit) or def.speed_limit <= 0 or def.speed_limit > 128))
                or (def.match_param2 ~= nil and type(def.match_param2) ~= "boolean")
                or (def.level ~= nil and type(def.level) ~= "boolean")
                or (def.grade ~= nil and type(def.grade) ~= "boolean")
                or (def.support ~= nil and def.support ~= "solid_below") then
            return nil, "invalid_track"
        end

        local connections, allowed = {}, {}
        if def.connections ~= nil then
            if type(def.connections) ~= "table" or #def.connections < 1 or #def.connections > #steps then
                return nil, "invalid_track"
            end
            local count = 0
            for index in pairs(def.connections) do
                if not integer(index, 1, #def.connections) then return nil, "invalid_track" end
                count = count + 1
            end
            if count ~= #def.connections then return nil, "invalid_track" end
        end
        for _, connection in ipairs(def.connections or steps) do
            if not valid_position(connection) or math.abs(connection.x) + math.abs(connection.z) ~= 1
                    or math.abs(connection.y) > 1 then
                return nil, "invalid_track"
            end
            if (connection.y == 0 and def.level ~= false) or (connection.y ~= 0 and def.grade ~= false) then
                local key = step_key(connection.x, connection.y, connection.z)
                if allowed[key] then return nil, "invalid_track" end
                allowed[key] = true
                connections[#connections + 1] = vector.new(connection)
            end
        end
        if #connections == 0 then return nil, "invalid_track" end
        tracks[name] = {name = name, version = version, family = family, connections = connections,
            support = "solid_below", allowed = allowed, match_param2 = def.match_param2 == true,
            speed_limit = def.speed_limit}
        return true
    end
    routes.register_track = register_track

    local function read(pos, load_key)
        if not valid_position(pos) then return nil, "invalid_position" end
        statistics.node_reads = statistics.node_reads + 1
        local node = core.get_node_or_nil(pos)
        if node and node.name ~= "ignore" then return node end
        if load_key then
            statistics.load_requests = statistics.load_requests + 1
            local status = maploading.request_data(load_key, pos)
            if status == "readable" then
                node = core.get_node_or_nil(pos)
                if node and node.name ~= "ignore" then return node end
            end
            if status == "pending" or status == "limit_reached" then return nil, "waiting_for_map" end
        end
        return nil, "unavailable_map"
    end
    routes.read = read

    local function track_for(node)
        return node and (tracks[node.name] or tracks[node_name(node.name)])
    end

    function routes.get_track(pos)
        local node, reason = read(pos)
        if not node then return nil, reason end
        local def = track_for(node)
        if not def then return nil, "missing_rail" end
        local snapshot = table.copy(def)
        snapshot.allowed = nil
        snapshot.position = vector.new(pos)
        snapshot.param2 = def.match_param2 and node.param2 or nil
        return snapshot
    end

    function routes.has_registered_tracks()
        return next(tracks) ~= nil
    end

    local function has_support(pos, node)
        local def = core.registered_nodes[node.name]
        if not def or not def.walkable then return false end
        local box = def.collision_box or def.node_box
        if not box and def.drawtype ~= "mesh" and def.drawtype ~= "nodebox" then return true end
        if not box or box.type == "connected" then return false end
        local boxes = core.get_node_boxes("collision_box", pos, node)
        if #boxes > 64 then return false end
        for _, bounds in ipairs(boxes) do
            if bounds[1] <= -.125 and bounds[3] <= -.125 and bounds[4] >= .125
                    and bounds[6] >= .125 and bounds[2] <= .5 and bounds[5] >= .5 then
                return true
            end
        end
        return false
    end

    local function inspect(pos, read_node, owner, offline)
        statistics.track_checks = statistics.track_checks + 1
        local allowed, denied = env.authorized(pos, owner, offline)
        if not allowed then return nil, denied or "protected" end
        local node, reason = read_node(pos)
        if not node then return nil, reason or "unavailable_map" end
        local def = track_for(node)
        if not def then return nil, "missing_rail" end

        local base_pos = vector.offset(pos, 0, -1, 0)
        local base
        base, reason = read_node(base_pos)
        if not base then return nil, reason or "unavailable_map" end
        if not has_support(base_pos, base) then return nil, "missing_support" end

        local neighbors = {}
        for _, offset in ipairs(def.connections) do
            local candidate = vector.add(pos, offset)
            local target
            target, reason = read_node(candidate)
            if not target then return nil, reason or "unavailable_map" end
            local next_track = track_for(target)
            if next_track and next_track.family == def.family
                    and next_track.allowed[step_key(-offset.x, -offset.y, -offset.z)] then
                if #neighbors == 2 then return nil, "ambiguous_junction" end
                neighbors[#neighbors + 1] = candidate
            end
        end
        return {name = def.name, version = def.version,
            param2 = def.match_param2 and node.param2 or nil}, nil, neighbors
    end

    local function same_position(first, second)
        return first and second and first.x == second.x and first.y == second.y and first.z == second.z
    end

    function routes.station_track(pos, front, read_node, owner, offline)
        local signature, reason, neighbors = inspect(pos, read_node, owner, offline)
        if not signature then return nil, reason end
        if #neighbors == 0 then return nil, "missing_connected_rail" end
        for _, neighbor in ipairs(neighbors) do
            local offset = vector.subtract(neighbor, pos)
            if offset.y ~= 0 or offset.x * front.x + offset.z * front.z ~= 0 then
                return nil, "invalid_station_track"
            end
            local base = vector.offset(neighbor, 0, -1, 0)
            local support
            support, reason = read_node(base)
            if not support then return nil, reason end
            if not has_support(base, support) then return nil, "missing_support" end
        end
        return true
    end

    local function matches_neighbors(positions, index, neighbors)
        local before, after = positions[index - 1], positions[index + 1]
        for _, node in ipairs(neighbors) do
            if same_position(node, before) then before = nil end
            if same_position(node, after) then after = nil end
        end
        return not before and not after
    end

    local function valid_signature(sig)
        return type(sig) == "table" and type(sig.name) == "string" and #sig.name > 0 and #sig.name <= 128
            and integer(sig.version, 1, 2147483647)
            and (sig.param2 == nil or integer(sig.param2, 0, 255))
    end

    local function matches_signature(first, second)
        return first.name == second.name and first.version == second.version and first.param2 == second.param2
    end

    local function verify_index(route, index, read_node, owner, offline)
        local expected = route.signatures[index]
        local pos = route.positions[index]
        if not expected or not pos then return nil, "invalid_route" end
        local actual, reason, neighbors = inspect(pos, read_node, owner, offline)
        if not actual then return nil, reason end
        if not matches_signature(expected, actual) then return nil, "track_changed" end
        if not matches_neighbors(route.positions, index, neighbors) then return nil, "track_changed" end
        return true
    end

    function routes.is_held(id)
        if invalid_reservation then return "reservation_reconciliation" end
        if rebuilding then return "reservation_rebuilding" end
        return holds[id]
    end

    function routes.check(route, index, owner, load_key, offline)
        local held = routes.is_held(route.id)
        if held then return nil, held end
        if records[route.id] ~= route then return nil, "invalid_route" end
        return verify_index(route, index, function(pos) return read(pos, load_key) end, owner, offline ~= false)
    end

    -- Find the left-hand end of a path segment on the cumulative distance axis.
    local function segment(route, distance)
        local low, high = 1, #route.positions - 1
        while low < high do
            local mid = math.floor((low + high + 1) / 2)
            if route.distances[mid] <= distance then low = mid else high = mid - 1 end
        end
        return low
    end

    function routes.verify(route, from, to, read_node, owner, checked, offline, active_only)
        local held = route.id and routes.is_held(route.id)
        if held then return nil, held end
        if (route.id and records[route.id] ~= route) or not finite(from) or not finite(to)
                or from < -.000001 or to > route.length + .000001 or to < from then
            return nil, "invalid_route"
        end
        if route.parking_only then
            local pos = route.positions[2]
            local actual, reason = inspect(pos, read_node, owner, offline ~= false)
            if not actual then return nil, reason end
            if not matches_signature(route.signatures[2], actual) then return nil, "track_changed" end
            return true
        end
        local first, last = segment(route, math.max(0, from)), segment(route, math.min(route.length, to)) + 1
        if last - first + 1 > max_verify_positions then return nil, "validation_budget" end
        for index = first, last do
            if not (checked and checked[index]) then
                if active_only and not core.compare_block_status(route.positions[index], "active") then
                    return nil, "unavailable_map"
                end
                local ok, reason = verify_index(route, index, read_node, owner, offline ~= false)
                if not ok then return nil, reason end
                if checked then checked[index] = true end
            end
        end
        return true
    end

    function routes.speed_limit(route, index)
        local signature = route.signatures[index]
        local def = signature and tracks[signature.name]
        return def and def.speed_limit or math.huge
    end

    local function bucket_key(x, y, z)
        return core.hash_node_position(vector.new(x, y, z))
    end

    local function begin_reservation(id)
        return {id = id, live = true, links = {}}
    end

    local function add_position(reservation, pos)
        local key = bucket_key(math.floor(pos.x / bucket_size),
            math.floor(pos.y / bucket_size), math.floor(pos.z / bucket_size))
        local bucket = buckets[key] or {}
        local entry = {reservation = reservation, pos = pos, key = key, index = #reservation.links + 1}
        buckets[key], bucket[entry] = bucket, true
        reservation.links[#reservation.links + 1] = entry
    end

    local function visit_neighbors(pos, visit, radius)
        radius = radius or 0
        for x = math.floor((pos.x - radius) / bucket_size), math.floor((pos.x + radius) / bucket_size) do
            for y = math.floor((pos.y - radius) / bucket_size), math.floor((pos.y + radius) / bucket_size) do
                for z = math.floor((pos.z - radius) / bucket_size), math.floor((pos.z + radius) / bucket_size) do
                    local bucket = buckets[bucket_key(x, y, z)]
                    if bucket then
                        for entry in pairs(bucket) do
                            if entry.reservation.live and math.abs(pos.x - entry.pos.x) <= radius
                                    and math.abs(pos.y - entry.pos.y) <= radius
                                    and math.abs(pos.z - entry.pos.z) <= radius and visit(entry) then
                                return true
                            end
                        end
                    end
                end
            end
        end
        return false
    end

    local function retire(reservation)
        reservation.live = false
        retired[#retired + 1] = reservation.links
        reservation.links = nil
    end

    local function clean_retired(budget)
        while budget > 0 and retired[1] do
            local list = retired[1]
            local entry = table.remove(list)
            if entry then
                local bucket = buckets[entry.key]
                bucket[entry] = nil
                if not next(bucket) then buckets[entry.key] = nil end
                budget = budget - 1
            end
            if #list == 0 then table.remove(retired, 1) end
        end
    end

    local function contiguous(first, second)
        return math.abs(first.x - second.x) + math.abs(first.z - second.z) == 1
            and math.abs(first.y - second.y) <= 1
    end

    local function distance_increment(first, second)
        return first.y == second.y and 1 or root_two
    end

    local function is_turn(before, current, after)
        return before and after and (current.x - before.x ~= after.x - current.x
            or current.z - before.z ~= after.z - current.z)
    end

    local function initial_route_valid(route, key)
        return type(route) == "table" and route.id == key and type(route.owner) == "string"
            and route.owner ~= "" and route.access == "owner" and integer(route.revision, 1, 2147483647)
            and route.geometry_version == geometry_version
            and type(route.positions) == "table" and #route.positions >= 2
            and #route.positions <= max_positions and type(route.distances) == "table"
            and type(route.signatures) == "table" and #route.signatures == #route.positions
            and #route.distances == #route.positions and route.distances[1] == 0
            and finite(route.length) and route.length == route.distances[#route.positions]
            and type(route.endpoints) == "table" and route.endpoints.start == 1
            and route.endpoints.finish == #route.positions
            and type(route.has_turns) == "boolean"
    end

    function routes.restore()
        for id, route in pairs(records) do
            record_count = record_count + 1
            if initial_route_valid(route, id) then
                reserved_positions = reserved_positions + #route.positions
                if record_count > max_records or reserved_positions > 262144 then
                    invalid_reservation = true
                    core.log("error", "[Luantorio] Railway reservation store exceeds recovery limits")
                    break
                end
                local reservation = begin_reservation(id)
                reservations[id] = reservation
                recoveries[#recoveries + 1] = {route = route, reservation = reservation, at = 1,
                    seen = {}, turns = false}
            else
                holds[id], invalid_reservation = "invalid_route", true
                core.log("error", "[Luantorio] Railway reservation could not be reconstructed: " .. tostring(id))
            end
        end
        rebuilding = #recoveries > 0
    end

    local function rebuild(budget)
        while budget > 0 and recoveries[1] do
            local recovery = recoveries[1]
            local route, index = recovery.route, recovery.at
            local pos = route.positions[index]
            local prior = route.positions[index - 1]
            local sig = route.signatures[index]
            local safe = valid_position(pos) and valid_signature(sig) and finite(route.distances[index])
                and (not prior or (contiguous(prior, pos) and
                    math.abs(route.distances[index] - route.distances[index - 1] -
                        distance_increment(prior, pos)) < .000001))
            local hash = safe and core.hash_node_position(pos)
            if not safe or recovery.seen[hash] then
                holds[route.id], invalid_reservation = "invalid_route", true
                table.remove(recoveries, 1)
            else
                local def = tracks[sig.name]
                if not def or def.version ~= sig.version or def.match_param2 ~= (sig.param2 ~= nil) then
                    holds[route.id] = holds[route.id] or "unknown_track"
                end
                recovery.seen[hash] = true
                add_position(recovery.reservation, pos)
                recovery.turns = recovery.turns or is_turn(route.positions[index - 2], prior, pos) == true
                recovery.at = index + 1
                if index == #route.positions then
                    if route.has_turns ~= recovery.turns then
                        holds[route.id], invalid_reservation = "invalid_route", true
                    end
                    table.remove(recoveries, 1)
                end
            end
            budget = budget - 1
        end
        rebuilding = #recoveries > 0
        return budget
    end

    function routes.get_route(id, summary)
        local route = records[id]
        if not route then return nil, "unknown_route" end
        local snapshot
        if summary then
            if not initial_route_valid(route, id) then return nil, "invalid_route" end
            snapshot = {id = id, owner = route.owner, length = route.length, revision = route.revision,
                start = vector.copy(route.positions[1]), finish = vector.copy(route.positions[#route.positions])}
        else
            snapshot = table.copy(route)
        end
        snapshot.reason = routes.is_held(id)
        snapshot.status = snapshot.reason and "held" or "reserved"
        return snapshot
    end

    function routes.index(route, pos)
        if not route.id then
            for index, point in ipairs(route.positions) do
                if same_position(point, pos) then return index end
            end
        else
            local index
            visit_neighbors(pos, function(entry)
                if entry.reservation.id == route.id then index = entry.index; return true end
            end)
            return index
        end
    end

    function routes.get_routes_at(pos, context, include_changed)
        if not valid_position(pos) then return nil, "invalid_position" end
        local owner = env.actor(context)
        if not owner then return nil, "owner_denied" end
        local held = routes.is_held()
        if held then return nil, held end
        local allowed, reason = env.authorized(pos, owner, false)
        if not allowed then return nil, reason end
        local current
        current, reason = routes.get_track(pos)
        if not current then return nil, reason end
        local result = {}
        visit_neighbors(pos, function(entry)
            local route, index = records[entry.reservation.id], entry.index
            if route and route.owner == owner and (include_changed
                    or (not holds[route.id] and matches_signature(route.signatures[index], current))) then
                local endpoint = index == 1 and "start" or (index == #route.positions and "end" or nil)
                result[#result + 1] = {id = route.id, index = index, endpoint = endpoint}
            end
        end)
        table.sort(result, function(a, b)
            if (a.endpoint ~= nil) ~= (b.endpoint ~= nil) then return a.endpoint ~= nil end
            return a.id < b.id
        end)
        return result
    end

    function routes.get_route_at(pos, context)
        local matching, reason = routes.get_routes_at(pos, context)
        if not matching then return nil, reason end
        local first = matching[1]
        if first then return first.id, first.index, first.endpoint end
        return nil, "unknown_route"
    end

    -- Read a bounded window around an unassigned consist. Powered travel
    -- restricts the window to active mapblocks.
    function routes.local_path(start, owner, toward, active_only)
        if not valid_position(start) then return nil, "invalid_position" end
        if active_only and not core.compare_block_status(start, "active") then return nil, "unavailable_map" end
        local sig, reason, neighbors = inspect(start, read, owner, false)
        if not sig then return nil, reason end
        if #neighbors == 0 then
            local axis = toward and vector.subtract(toward, start) or vector.new(0, 0, 1)
            if math.abs(axis.x) + math.abs(axis.z) ~= 1 then axis = vector.new(0, 0, 1) end
            axis.y = 0
            return {owner = owner, revision = 1, parking_only = true, length = 2,
                positions = {vector.subtract(start, axis), start, vector.add(start, axis)},
                signatures = {sig, sig, sig}, distances = {0, 1, 2}}, 2
        end
        local forward = neighbors[1]
        if toward and neighbors[2] and neighbors[2].x == toward.x and neighbors[2].z == toward.z then
            forward = neighbors[2]
        end
        local backward = neighbors[forward == neighbors[1] and 2 or 1]
        local seen = {[core.hash_node_position(start)] = true}
        local lower = {next = backward, previous = start, positions = {}, signatures = {}}
        local higher = {next = forward, previous = start, positions = {}, signatures = {}}
        local function collect(side)
            local pos = side.next
            if not pos then return end
            side.next = nil
            local key = core.hash_node_position(pos)
            if seen[key] or (active_only and not core.compare_block_status(pos, "active")) then return end
            local signature, _, adjacent = inspect(pos, read, owner, false)
            if not signature then return end
            side.positions[#side.positions + 1], side.signatures[#side.signatures + 1] = pos, signature
            seen[key] = true
            local next_pos = same_position(adjacent[1], side.previous) and adjacent[2] or adjacent[1]
            if not same_position(next_pos, side.previous) then side.next = next_pos end
            side.previous = pos
        end
        -- Grow both sides together so a short loop closes away from the train.
        for _ = 1, 24 do
            if not lower.next and not higher.next then break end
            collect(lower)
            collect(higher)
        end
        local path = {owner = owner, revision = 1, positions = {}, signatures = {}, distances = {}}
        local function append(pos, signature)
            local index = #path.positions + 1
            path.positions[index], path.signatures[index] = pos, signature
            path.distances[index] = index == 1 and 0
                or path.distances[index - 1] + distance_increment(path.positions[index - 1], pos)
        end
        for i = #lower.positions, 1, -1 do append(lower.positions[i], lower.signatures[i]) end
        append(start, sig)
        local index = #path.positions
        for i, pos in ipairs(higher.positions) do append(pos, higher.signatures[i]) end
        path.length = path.distances[#path.distances]
        if #path.positions < 2 then return nil, "missing_connected_rail" end
        return path, index
    end

    function routes.valid_local(path, owner)
        if type(path) ~= "table" or path.owner ~= owner or path.id ~= nil or path.revision ~= 1
                or type(path.positions) ~= "table" or type(path.signatures) ~= "table"
                or type(path.distances) ~= "table" or #path.positions < 2 or #path.positions > 49
                or #path.signatures ~= #path.positions or #path.distances ~= #path.positions
                or path.distances[1] ~= 0 or path.length ~= path.distances[#path.distances] then return false end
        if path.parking_only ~= nil and (path.parking_only ~= true or #path.positions ~= 3
                or path.length ~= 2 or not valid_position(path.positions[2])
                or not valid_position(path.positions[1]) or not valid_position(path.positions[3])
                or not same_position(path.positions[2], vector.multiply(
                    vector.add(path.positions[1], path.positions[3]), .5))
                or path.positions[1].y ~= path.positions[3].y) then return false end
        local seen = {}
        for i, pos in ipairs(path.positions) do
            local previous = path.positions[i - 1]
            if not valid_position(pos) or not valid_signature(path.signatures[i]) or not finite(path.distances[i])
                    or (previous and (not contiguous(previous, pos) or math.abs(path.distances[i]
                        - path.distances[i - 1] - distance_increment(previous, pos)) > 1e-6)) then return false end
            local key = core.hash_node_position(pos)
            if seen[key] then return false end
            seen[key] = true
        end
        return true
    end

    local function release_data(job)
        maploading.cancel_data(job.load_key)
    end

    local function finish(job, state, reason)
        release_data(job)
        if state ~= "completed" then
            if job.reservation then retire(job.reservation) end
            if state == "rejected" then statistics.rejected = statistics.rejected + 1 end
        end
        job.state, job.reason = state, reason
        job.elapsed_us = core.get_us_time() - job.start_us
        job.route, job.reservation, job.seen, job.position, job.plan = nil, nil, nil, nil, nil
        finished[#finished + 1] = job.id
        if #finished > history_limit then jobs[table.remove(finished, 1)] = nil end
    end

    local function request_route(start_pos, finish_pos, context, plan)
        local owner = env.actor(context)
        if not owner then return nil, "owner_denied" end
        if not valid_position(start_pos) or (not plan and (not valid_position(finish_pos)
                or same_position(start_pos, finish_pos))) then return nil, "invalid_position" end
        local expected = context.endpoint_signatures
        if expected ~= nil then
            if type(expected) ~= "table" or not valid_signature(expected.start)
                    or not valid_signature(expected.finish) then
                return nil, "invalid_endpoint"
            end
            expected = {start = table.copy(expected.start), finish = table.copy(expected.finish)}
        end
        if rebuilding or invalid_reservation then return nil, "reservation_reconciliation" end
        for _, pos in ipairs({start_pos, finish_pos}) do
            local allowed, reason = env.authorized(pos, owner, false)
            if not allowed then return nil, reason or "protected" end
        end
        if #active >= active_limit or #retired >= history_limit
                or record_count >= max_records or reserved_positions >= max_reserved_positions then
            return nil, "route_budget"
        end
        local id = env.allocate("job")
        if not id then return nil, "identity_exhausted" end
        local persisted, failure = env.commit()
        if not persisted then return nil, failure or "storage_failure" end
        local job = {id = id, owner = owner, state = "pending", phase = "discovering",
            start = vector.new(start_pos), finish = finish_pos and vector.new(finish_pos),
            position = vector.new(start_pos), plan = plan,
            expected = expected,
            route = {owner = owner, access = "owner", revision = 1, geometry_version = geometry_version,
                positions = {}, distances = {}, signatures = {}, has_turns = false},
            seen = {}, at = 1, count = 0, start_us = core.get_us_time(), load_key = "railway:job:" .. id}
        jobs[id] = job
        active[#active + 1] = job
        return id
    end

    function routes.request_route(start_pos, finish_pos, context)
        return request_route(start_pos, finish_pos, context)
    end

    function routes.request_station_path(anchor, context, prepare, publish)
        return request_route(anchor, nil, context, {prepare = prepare, publish = publish,
            chain = {}, cursor = 0, side = 1, remaining = 0})
    end

    function routes.get_route_job(id)
        local job = jobs[id]
        if not job then return nil, "unknown_job" end
        return {id = id, owner = job.owner, state = job.state, reason = job.reason, route_id = job.route_id,
            start = vector.new(job.start), finish = job.finish and vector.new(job.finish), count = job.count,
            elapsed_us = job.elapsed_us, processing_us = job.processing_us}
    end

    function routes.cancel_route_job(id, context)
        local job = jobs[id]
        if not job then return nil, "unknown_job" end
        if env.actor(context, job.owner) ~= job.owner then return nil, "owner_denied" end
        for index, pending in ipairs(active) do
            if job == pending then
                table.remove(active, index)
                finish(job, "cancelled")
                return true
            end
        end
        return nil, "job_finished"
    end

    local function remove_route(route)
        local id = route.id
        -- Rebuild/repair owns these indexes until they have been validated.
        if rebuilding or invalid_reservation then return nil, "reservation_reconciliation" end
        if env.in_use(id) then return nil, "route_in_use" end
        records[id] = nil
        local ok, err = env.commit()
        if not ok then records[id] = route; return nil, err end
        retire(reservations[id])
        reservations[id], holds[id] = nil, nil
        record_count = record_count - 1
        reserved_positions = reserved_positions - #route.positions
        return true
    end

    function routes.collect_station_path(id)
        local route = records[id]
        if not route or not route.timetable then return true end
        return remove_route(route)
    end

    function routes.release_route(id, context)
        local route = records[id]
        if not route then return nil, "unknown_route" end
        if env.actor(context, route.owner) ~= route.owner then return nil, "owner_denied" end
        if rebuilding or invalid_reservation then return nil, "reservation_reconciliation" end
        if env.in_use(id) then return nil, "route_in_use" end
        local allowed, reason = env.authorized(route.positions[1], route.owner, false)
        if not allowed then return nil, reason or "protected" end
        allowed, reason = env.authorized(route.positions[#route.positions], route.owner, false)
        if not allowed then return nil, reason or "protected" end
        return remove_route(route)
    end

    local function continuation(previous, neighbors)
        if not previous then return neighbors[1], neighbors[2] end
        if same_position(previous, neighbors[1]) then return neighbors[2] end
        if same_position(previous, neighbors[2]) then return neighbors[1] end
        return nil, nil, "track_changed"
    end

    local function append(route, pos, signature)
        local i = #route.positions + 1
        local previous = route.positions[i - 1]
        route.positions[i], route.signatures[i] = pos, signature
        route.distances[i] = previous and route.distances[i - 1] + distance_increment(previous, pos) or 0
        route.has_turns = route.has_turns or is_turn(route.positions[i - 2], previous, pos) == true
    end

    local function begin_validation(job)
        local route = job.route
        route.length = route.distances[#route.positions]
        route.endpoints = {start = 1, finish = #route.positions}
        job.phase, job.at, job.seen = "validating", 1, nil
        job.reservation = begin_reservation(job.id)
    end

    local function discover(job, read_node)
        local route, pos = job.route, job.position
        local signature, reason, neighbors = inspect(pos, read_node, job.owner, true)
        if not signature then return nil, reason end
        local index = #route.positions + 1
        local key = core.hash_node_position(pos)
        if job.seen[key] then return nil, "route_loop" end
        local previous = route.positions[index - 1]
        local is_finish = same_position(pos, job.finish)
        if job.expected then
            local expected = index == 1 and job.expected.start or (is_finish and job.expected.finish)
            if expected and not matches_signature(expected, signature) then return nil, "track_changed" end
        end
        local following, alternate, denied = continuation(previous, neighbors)
        if denied then return nil, denied end
        if not previous then
            job.alternate = alternate
            if job.alternate and vector.distance(job.alternate, job.finish) < vector.distance(following, job.finish) then
                following, job.alternate = job.alternate, following
            end
        end
        if not is_finish and not following then
            if not job.alternate then return nil, "endpoint_unreachable" end
            for i = 2, #route.positions do
                route.positions[i], route.signatures[i], route.distances[i] = nil, nil, nil
            end
            route.has_turns = false
            job.seen, job.position, job.alternate = {[core.hash_node_position(job.start)] = true}, job.alternate, nil
            return true
        end
        if index > max_positions or (index == max_positions and not is_finish) then return nil, "route_too_long" end
        job.seen[key], job.count = true, index
        append(route, pos, signature)
        if is_finish then
            begin_validation(job)
        else
            job.position = following
        end
        return true
    end

    local function discover_stations(job, read_node)
        local plan, pos = job.plan, job.position
        if not plan.markers then
            local markers, reason = plan.prepare(read_node)
            if not markers then return nil, reason end
            plan.markers = markers
            for _ in pairs(markers) do plan.remaining = plan.remaining + 1 end
        end
        local key = core.hash_node_position(pos)
        if job.seen[key] then return nil, "route_loop" end
        if job.count >= max_positions then return nil, "route_too_long" end
        local signature, reason, neighbors = inspect(pos, read_node, job.owner, true)
        if not signature then return nil, reason end
        local at, side = plan.cursor, plan.side
        local previous = plan.chain[at - side]
        local following, alternate, denied = continuation(previous and previous.pos, neighbors)
        if denied then return nil, denied end
        if at == 0 then plan.alternate = alternate end
        plan.chain[at] = {pos = pos, signature = signature}
        job.seen[key], job.count = true, job.count + 1
        if plan.markers[key] then
            plan.remaining = plan.remaining - 1
            plan.low = math.min(plan.low or at, at)
            plan.high = math.max(plan.high or at, at)
        end
        if following then
            job.position, plan.cursor = following, at + side
        elseif plan.alternate then
            job.position, plan.cursor, plan.side, plan.alternate = plan.alternate, -1, -1, nil
        elseif plan.remaining ~= 0 then
            return nil, "endpoint_unreachable"
        else
            plan.cursor = plan.low
            job.start, job.finish = plan.chain[plan.low].pos, plan.chain[plan.high].pos
            job.phase = "assembling"
        end
        return true
    end

    local function assemble(job)
        local plan = job.plan
        local entry = plan.chain[plan.cursor]
        append(job.route, entry.pos, entry.signature)
        local key = core.hash_node_position(entry.pos)
        if plan.markers[key] then plan.markers[key] = #job.route.positions end
        plan.cursor = plan.cursor + 1
        if plan.cursor > plan.high then
            plan.chain = nil
            begin_validation(job)
        end
        return true
    end

    local function validate(job, read_node)
        local route, index = job.route, job.at
        if record_count >= max_records or reserved_positions + #route.positions > max_reserved_positions then
            return nil, "route_budget"
        end
        local ok, reason = verify_index(route, index, read_node, job.owner, true)
        if not ok then return nil, reason end
        local pos = route.positions[index]
        if index > #job.reservation.links then add_position(job.reservation, pos) end
        job.at = index + 1
        if index < #route.positions then return true end

        job.phase = "publishing"
        return true
    end

    local function publish(job, read_node)
        local route = job.route
        route.id = route.id or env.allocate("route")
        if not route.id then return nil, "identity_exhausted" end
        records[route.id] = route
        local committed, failure
        if job.plan then
            committed, failure = job.plan.publish(route, read_node, job.plan.markers)
        else
            committed, failure = env.commit()
        end
        if not committed then records[route.id] = nil; return nil, failure or "storage_failure" end
        job.reservation.id = route.id
        reservations[route.id] = job.reservation
        job.route_id = route.id
        record_count = record_count + 1
        reserved_positions = reserved_positions + #route.positions
        statistics.compiled = statistics.compiled + 1
        return true, "completed"
    end

    local phases = {assembling = assemble, validating = validate, publishing = publish}

    local function advance(job, budget)
        local started = core.get_us_time()
        if started - job.start_us >= timeout then
            finish(job, "rejected", "route_timeout")
            return budget
        end
        if job.changed then
            job.phase, job.at, job.changed = "validating", 1, nil
        end
        local function read_node(pos) return read(pos, job.load_key) end
        for _ = 1, math.min(budget, slice) do
            job.state, job.reason = job.phase, nil
            local perform = phases[job.phase] or (job.plan and discover_stations or discover)
            local ok, reason = perform(job, read_node)
            budget = budget - 1
            if not ok then
                if reason == "waiting_for_map" or reason == "unavailable_map" then
                    job.state, job.reason = "waiting_for_map", reason
                else
                    finish(job, "rejected", reason)
                end
                break
            end
            if reason == "completed" then
                finish(job, "completed")
                break
            end
        end
        local elapsed = core.get_us_time() - started
        job.processing_us = (job.processing_us or 0) + elapsed
        statistics.compilation_us = statistics.compilation_us + elapsed
        return budget
    end

    function routes.step()
        if not rebuilding and #active == 0 and #retired == 0 then return end
        clean_retired(global_slice)
        local budget = rebuilding and rebuild(global_slice) or global_slice
        if rebuilding or budget == 0 then return end
        for _ = 1, #active do
            local job = table.remove(active, 1)
            budget = advance(job, budget)
            if job.route then active[#active + 1] = job end
            if budget == 0 then break end
        end
    end

    function routes.suspend()
        for i = #active, 1, -1 do finish(table.remove(active, i), "cancelled") end
    end

    function routes.get_statistics()
        local snapshot = table.copy(statistics)
        snapshot.pending_jobs = #active
        snapshot.rebuilding = rebuilding
        snapshot.reserved_routes = record_count
        snapshot.reserved_positions = reserved_positions
        return snapshot
    end

    local function mark_changed(pos)
        if #active == 0 then return end
        visit_neighbors(pos, function(entry)
            local reservation = entry.reservation
            local job = jobs[reservation.id]
            if job and (job.phase == "validating" or job.phase == "publishing") then job.changed = true end
            return false
        end, 1)
    end

    -- A compilation snapshot spans server callbacks. Restart its live check
    -- when a normal edit touches cells that the job has already checked.
    core.register_on_placenode(mark_changed)
    core.register_on_dignode(mark_changed)
    if luantorio.mining then
        luantorio.mining.register_dig_observer(mark_changed, function(plan)
            mark_changed(plan.pos)
        end)
    end

    local brake_limit = setting("brake_speed", 4, .25, 128)
    for _, name in ipairs({"carts:rail", "carts:powerrail", "carts:brakerail"}) do
        if node_name(name) then
            register_track({name = name, family = "carts:standard",
                speed_limit = name == "carts:brakerail" and brake_limit or nil})
        end
    end
    return routes
end

return create_routes
