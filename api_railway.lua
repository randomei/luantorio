local api = {}
luantorio.railway = api

local modpath = core.get_modpath("luantorio")
local geometry = dofile(modpath .. "/railway_geometry.lua")
local fuel = dofile(modpath .. "/railway_fuel.lua")
local inventory = dofile(modpath .. "/railway_inventory.lua")
local loading = luantorio.maploading
local storage = core.get_mod_storage()
local key = "railway:v1"
local conflict_key = "railway:checkpoint_conflict"
local raw = storage:get_string(key)
local checkpoint = raw
local store = raw == "" and {version = 1, serial = 0} or core.parse_json(raw)
local function integer(n, lo, hi)
    return type(n) == "number" and n % 1 == 0 and n >= lo and n <= hi
end

local function finite(n, lo, hi)
    return type(n) == "number" and n >= lo and n <= hi
end

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local failure
if type(store) ~= "table" or store.version ~= 1 or not integer(store.serial, 0, 2^52) then
    failure, store = "invalid_store", {}
    core.log("error", "[Luantorio] Railway store quarantined")
end
for _, field in ipairs({"routes", "groups", "tickets", "intents", "stations", "timetables", "freight_devices"}) do
    if store[field] == nil then store[field] = {} end
    if type(store[field]) ~= "table" then failure, store[field] = "invalid_store", {} end
end
if storage:get_string(conflict_key) ~= "" then
    failure = "ambiguous_checkpoint"
    core.log("error", "[Luantorio] Railway store held for checkpoint reconciliation")
end

local definitions, memberships, route_groups, active = {}, {}, {}, {}
local max_wagons, max_vehicles = 8, 9
local quarantine = {}
local dirty = false
local statistics = {steps = 0, substeps = 0, checkpoints = 0, checkpoint_bytes = 0, checkpoint_us = 0,
    callback_us = 0, worst_callback_us = 0, validation = 0, samples_us = {}}
local frozen = false
local passengers, minecart_projection, cargo_ui, stations
local timetables
local boot_nonce = core.sha1(SecureRandom():next_bytes(32)):sub(1, 32)

local function commit()
    if failure then return nil, failure end
    local started = core.get_us_time()
    local ok, json = pcall(core.write_json, store)
    if not ok or not json then return nil, "checkpoint_failed" end
    local written
    ok, written = pcall(storage.set_string, storage, key, json)
    if not ok or written == false then
        local read_ok, observed = pcall(storage.get_string, storage, key)
        if not read_ok or observed ~= json then
            if read_ok and observed == checkpoint then return nil, "checkpoint_failed" end
            failure = "ambiguous_checkpoint"
            local observed_hash = read_ok and type(observed) == "string" and core.sha1(observed) or "unavailable"
            local hashes = ("previous=%s intended=%s observed=%s"):format(
                core.sha1(checkpoint), core.sha1(json), observed_hash)
            local marked, result = pcall(storage.set_string, storage, conflict_key, hashes)
            core.log("error", "[Luantorio] Railway checkpoint could not be reconciled in ModStorage: " .. hashes
                .. ((marked and result ~= false) and "" or " (conflict marker write failed)"))
            return nil, failure
        end
    end
    checkpoint = json
    dirty = false
    statistics.checkpoints = statistics.checkpoints + 1
    statistics.checkpoint_us = statistics.checkpoint_us + core.get_us_time() - started
    statistics.checkpoint_bytes = #json
    return true
end

local function allocate(prefix)
    if store.serial >= 2^52 then return nil end
    store.serial = store.serial + 1
    -- A later boot can see an earlier allocator after an interrupted engine
    -- save. Its new IDs must still differ from identities already published.
    return prefix .. "_" .. string.format("%.0f", store.serial) .. "_" .. boot_nonce
end

local function actor(context, owner)
    if type(context) ~= "table" then return nil end
    local player = context.player
    if not core.is_player(player) then return nil end
    local name = player:get_player_name()
    if core.get_player_by_name(name) ~= player or (owner and owner ~= name)
            or not core.check_player_privs(name, "interact") then return nil end
    return name
end

local stock_protection, transit_authorizer
local function authorized(pos, name, offline)
    if not core.check_player_privs(name, "interact") then return false, "owner_denied" end
    if core.is_protected(pos, name) then return false, "protected" end
    if offline and core.is_protected ~= stock_protection then
        local ok, allowed = false, false
        if transit_authorizer then ok, allowed = pcall(transit_authorizer, pos, name) end
        if not ok or allowed ~= true then return false, "protection_unverified" end
    end
    return true
end

function api.register_transit_authorizer(callback)
    if frozen or transit_authorizer or type(callback) ~= "function" then return nil, "invalid_authorizer" end
    transit_authorizer = callback
    return true
end

local function path_in_use(id)
    return next(route_groups[id] or {}) ~= nil or (timetables and timetables.owns_path(id))
end

local routes = dofile(modpath .. "/railway_routes.lua")({
    store = store, commit = commit, actor = actor, authorized = authorized,
    allocate = allocate, in_use = path_in_use,
})
for _, method in ipairs({"register_track", "get_track", "request_route", "get_route", "get_route_job",
        "cancel_route_job", "get_route_at", "get_routes_at", "has_registered_tracks"}) do
    api[method] = function(...)
        if failure then return nil, failure end
        return routes[method](...)
    end
end

local function named(id)
    return type(id) == "string" and #id <= 96 and id:match("^[%w_]+:[%w_]+$")
end

function api.register_vehicle(def)
    if frozen or type(def) ~= "table" or not named(def.id) or definitions[def.id]
            or not integer(def.version, 1, 65535) or (def.role ~= "wagon" and def.role ~= "locomotive") then
        return nil, "invalid_definition"
    end
    local parsed, reason = geometry.register(def)
    if not parsed then return nil, reason end
    parsed.id, parsed.role, parsed.version = def.id, def.role, def.version
    if def.max_wagons ~= nil then
        if def.role ~= "locomotive" or not integer(def.max_wagons, 0, max_wagons) then
            return nil, "invalid_wagon_limit"
        end
        parsed.max_wagons = def.max_wagons
    end
    if def.cargo ~= nil then
        local cargo = def.cargo
        if type(cargo) ~= "table" then return nil, "invalid_cargo_definition" end
        if cargo.mode == "inventory" and integer(cargo.slots, 1, 128)
                and cargo.capacity == nil and cargo.accepts == nil then
            parsed.cargo = {mode = "inventory", slots = cargo.slots}
        elseif (cargo.mode == nil or cargo.mode == "count") and integer(cargo.capacity, 1, 1000000000)
                and (cargo.accepts == nil or type(cargo.accepts) == "function") then
            parsed.cargo = {mode = "count", capacity = cargo.capacity, accepts = cargo.accepts}
        else
            return nil, "invalid_cargo_definition"
        end
    end
    if def.propulsion ~= nil then
        local p = def.propulsion
        if type(p) ~= "table" or def.role ~= "locomotive" or not integer(p.capacity, 1, 1000000000) then
            return nil, "invalid_propulsion"
        end
        parsed.propulsion = fuel.register(p)
        if not parsed.propulsion then return nil, "invalid_propulsion" end
        parsed.propulsion.capacity = p.capacity
        for _, name in ipairs({"level", "uphill", "downhill", "curve", "acceleration", "braking"}) do
            if not finite(p[name], .1, 64) then return nil, "invalid_propulsion" end
            parsed.propulsion[name] = p[name]
        end
    end
    local supply = def.fuel_supply
    if parsed.propulsion and type(supply) == "table" and supply.kind == "solid_item"
            and named(supply.item) and integer(supply.units_per_item, 1, parsed.propulsion.capacity) then
        parsed.solid_fuel = {item = supply.item, units_per_item = supply.units_per_item}
    end
    if def.speed_limit ~= nil and not finite(def.speed_limit, .1, 64) then return nil, "invalid_speed" end
    parsed.speed_limit = def.speed_limit
    local visual = def.visuals or {}
    if type(visual) ~= "table" or (visual.texture ~= nil and
            (type(visual.texture) ~= "string" or #visual.texture > 256)) then return nil, "invalid_visual" end
    if visual.mesh ~= nil and (type(visual.mesh) ~= "string" or #visual.mesh > 96
            or not visual.mesh:match("^[%w_.-]+%.obj$")) then return nil, "invalid_visual" end
    if visual.integrated_wheels ~= nil and (type(visual.integrated_wheels) ~= "boolean"
            or (visual.integrated_wheels and not visual.mesh)) then return nil, "invalid_visual" end
    parsed.visuals = {texture = visual.texture or "default_steel_block.png", mesh = visual.mesh,
        integrated_wheels = visual.integrated_wheels}
    definitions[def.id] = parsed
    return true
end

function api.register_vehicle_interaction(id, handler)
    local def = definitions[id]
    if frozen or not def or not def.visuals.mesh or def.interaction or type(handler) ~= "function" then
        return nil, "invalid_interaction"
    end
    def.interaction = handler
    return true
end

local function cargo_slots(v)
    local cargo = definitions[v.type] and definitions[v.type].cargo
    return cargo and cargo.slots
end

local function new_vehicle(type_id, orientation)
    local def = definitions[type_id]
    local slots = def.cargo and def.cargo.slots
    return {id = allocate("vehicle"), type = type_id, definition_version = def.version, offset = 0,
        orientation = orientation, cargo = slots and inventory.empty(slots) or {}, fuel = 0, fuel_credit = 0}
end

local function has_cargo(v)
    if cargo_slots(v) then return not inventory.is_empty(v.cargo) end
    return next(v.cargo) ~= nil
end

local function group_path(g)
    return g.path or store.routes[g.route]
end

local function stationary(g)
    return not active[g.id] and g.speed == 0 and not passengers.paused(g.id)
end

local function extent(g)
    local low, high = 0, 0
    for _, v in ipairs(g.vehicles) do
        local shape = definitions[v.type].geometry
        local reserve = math.max(shape.endpoint_reserve, shape.axle_spacing / 2)
        if g.path and #g.vehicles == 1 and g.path.length == 1 then
            reserve = math.min(reserve, .5)
        end
        low = math.min(low, v.offset - reserve)
        high = math.max(high, v.offset + reserve)
    end
    return -low, high
end

local function coordinate_index(route, distance)
    local low, high = 1, #route.distances
    while low < high do
        local middle = math.floor((low + high + 1) / 2)
        if route.distances[middle] <= distance then low = middle else high = middle - 1 end
    end
    return low
end

local function propulsion(g)
    for _, v in ipairs(g.vehicles) do
        local p = definitions[v.type].propulsion
        if p then return v, p end
    end
end

local function lookup(id)
    local g = store.groups[memberships[id]]
    if g then
        for index, v in ipairs(g.vehicles) do
            if v.id == id then return v, g, index end
        end
    end
end

local function stopped(g, state, reason)
    active[g.id] = nil
    g.speed, g.state, g.reason, g.hand_push = 0, state, reason, nil
    loading.cancel_data("railway:" .. g.id)
    if timetables then timetables.stopped(g, state, reason) end
    dirty = true
end

local function group_guard(g, context, require_stationary, allow_rider)
    if failure then return nil, failure end
    local name = actor(context)
    if not g or not name or (name ~= g.owner and not (allow_rider and g.rider_access and g.rider_access[name])) then
        return nil, "access_denied"
    end
    if quarantine[g.id] then return nil, quarantine[g.id] end
    if context.generation ~= nil and context.generation ~= g.generation then return nil, "stale_generation" end
    if require_stationary and not stationary(g) then return nil, "stop_required" end
    if g.intent then return nil, "ambiguous_transaction" end
    local route = group_path(g)
    if not route or g.revision ~= route.revision then return nil, "stale_route" end
    local held = route.id and routes.is_held(route.id)
    if held then return nil, held end
    return route
end

local function reader_for(g, resident, key_override)
    local cache = {}
    local load_key = not resident and (key_override or "railway:" .. g.id) or nil
    return function(pos)
        if not loading.valid_position(pos) then return nil, "invalid_position" end
        local hash = core.hash_node_position(pos)
        local node = cache[hash]
        if node then return node end
        statistics.validation = statistics.validation + 1
        local value, reason = routes.read(pos, load_key)
        if value then cache[hash] = value end
        return value, reason
    end
end

local function verify(g, route, from, to, read, checked, budget, offline, active_only)
    local front, back = extent(g)
    local ok, reason = routes.verify(route, math.max(0, math.min(from, to) - front),
        math.min(route.length, math.max(from, to) + back),
        read, g.owner, checked, offline, active_only)
    if not ok then return nil, reason end
    return geometry.verify(route, from, to, g.vehicles, definitions, read, budget)
end

local function live_guard(g, route)
    local ok, reason = verify(g, route, g.distance, g.distance, reader_for(g, true), {},
        {remaining = 40000}, false)
    return ok, reason
end

-- Separate presentation and native attachment from logical movement.
passengers = dofile(modpath .. "/railway_passengers.lua")(api, {
    store = store, definitions = definitions, geometry = geometry, lookup = lookup, actor = actor,
    path = group_path,
    authorized = authorized, guard = group_guard, stopped = stopped,
    commit = commit, changed = function() dirty = true end,
    available = function() return frozen and not failure end,
    restorable = function(g)
        local route = group_path(g)
        return not failure and not quarantine[g.id] and not g.intent and route and g.revision == route.revision
    end,
    reset_clock = function(g)
        local run = active[g.id]
        if run then run.last = nil end
    end,
    show_cargo = function(v, ref) minecart_projection.show(v, ref) end,
    hide_cargo = function(id, ref) minecart_projection.hide(id, ref) end,
})

local contact = dofile(modpath .. "/railway_contacts.lua")(geometry, definitions, passengers)

local function add_group(g)
    store.groups[g.id] = g
    if g.route then
        route_groups[g.route] = route_groups[g.route] or {}
        route_groups[g.route][g.id] = true
    end
    for _, v in ipairs(g.vehicles) do memberships[v.id] = g.id end
end

local function remove_group(g)
    store.groups[g.id] = nil
    if g.route then route_groups[g.route][g.id] = nil end
    for _, v in ipairs(g.vehicles) do memberships[v.id] = nil end
    cargo_ui.invalidate(g.id)
    passengers.clear_visuals(g)
end

local function validate_group(g, route)
    if type(route) ~= "table" or type(route.length) ~= "number" or g.revision ~= route.revision
            or not finite(g.distance, 0, route.length)
            or not integer(g.generation, 1, 2^52) or (g.direction ~= 1 and g.direction ~= -1)
            or type(g.vehicles) ~= "table" or #g.vehicles < 1 or #g.vehicles > max_vehicles
            or count(g.vehicles) ~= #g.vehicles
            or type(g.owner) ~= "string" or g.owner ~= route.owner then return nil, "invalid_consist" end
    local engines, wagons, seats, last, ids = 0, 0, 0, nil, {}
    local wagon_limit = max_wagons
    for _, v in ipairs(g.vehicles) do
        local def = type(v) == "table" and definitions[v.type]
        if not def or v.definition_version ~= def.version then return nil, "invalid_definition" end
        if type(v.id) ~= "string" or ids[v.id] or (v.orientation ~= 1 and v.orientation ~= -1)
                or not finite(v.offset, 0, route.length)
                or (last and v.offset <= last) or (not last and v.offset ~= 0) then
            return nil, "invalid_membership"
        end
        ids[v.id] = true
        last = v.offset
        if def.role == "locomotive" then
            engines = engines + 1
            wagon_limit = def.max_wagons or max_wagons
        else
            wagons = wagons + 1
        end
        seats = seats + count(def.seats)
    end
    if engines > 1 or wagons > wagon_limit or seats > 8 then return nil, "consist_limit" end
    if route.parking_only and (#g.vehicles ~= 1 or g.distance ~= 1) then return nil, "route_extent" end
    local a, b = extent(g)
    if g.distance < a - 1e-8 or g.distance + b > route.length + 1e-8 then return nil, "route_extent" end
    return true
end

local function placement_clear(result, route, vehicle, player)
    local center, overlaps = geometry.static_overlap_probe(route, result.distance, vehicle, definitions[vehicle.type])
    if not center then return nil, "route_occupied" end
    for id, saved in pairs(store.groups) do
        local group = id == result.id and result or saved
        local path = group_path(group)
        if path and not quarantine[id] and (not path.id or not routes.is_held(path.id)) then
            for _, member in ipairs(group.vehicles) do
                local rail = path.positions[coordinate_index(path, group.distance + member.offset)]
                -- Rail frames and their clearance shapes stay within the reserved rail corridor.
                if member ~= vehicle and vector.distance(center, rail) <= 2 * geometry.corridor_radius
                        and overlaps(path, group.distance, member, definitions[member.type]) then
                    return nil, "route_occupied"
                end
            end
        end
    end
    return contact.placement_clear(route, result, vehicle, player)
end

function api.create_vehicle(type_id, placement, context)
    local name = actor(context)
    if failure then return nil, failure end
    if not name then return nil, "access_denied" end
    local def = definitions[type_id]
    if not frozen or not def or type(placement) ~= "table" then return nil, "invalid_definition" end
    if count(store.groups) >= 256 then return nil, "group_limit" end
    local route, distance, direction, orientation
    if placement.route_id then
        route = store.routes[placement.route_id]
        if not route or route.owner ~= name then return nil, "access_denied" end
        if routes.is_held(route.id) then return nil, routes.is_held(route.id) end
        distance, direction, orientation = placement.distance, placement.direction, placement.orientation
    else
        local index
        route, index = routes.local_path(placement.position, name, placement.toward)
        if not route then return nil, index end
        local shape = def.geometry
        local reserve = math.min(route.length * .5, math.max(shape.axle_spacing / 2, shape.endpoint_reserve))
        if reserve < shape.axle_spacing / 2 then return nil, "route_extent" end
        distance = math.max(reserve, math.min(route.length - reserve, route.distances[index]))
        direction = index == #route.positions and -1 or 1
        if placement.reverse then direction = -direction end
        orientation = direction
    end
    local v = new_vehicle(type_id, orientation or 1)
    local g = {id = allocate("train"), generation = 1, owner = name, route = route.id,
        path = not route.id and route or nil, revision = route.revision, distance = distance,
        direction = direction or 1, speed = 0, state = "stopped", vehicles = {v}}
    if not v.id or not g.id then return nil, "identity_limit" end
    local ok, reason = validate_group(g, route)
    if not ok then return nil, reason end
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    ok, reason = placement_clear(g, route, v, context.player)
    if not ok then return nil, reason end
    add_group(g)
    ok, reason = commit()
    if not ok then remove_group(g); return nil, reason end
    return v.id, g.id
end

local function rebase(g, source, target, align_endpoint)
    if target.parking_only then return nil, "route_alignment" end
    local index = math.min(#source.positions - 1, coordinate_index(source, g.distance))
    local function matching_edge(at)
        local first = routes.index(target, source.positions[at])
        local next_index = routes.index(target, source.positions[at + 1])
        if first and next_index and math.abs(next_index - first) == 1 then return first, next_index - first end
    end
    local first, sign = matching_edge(index)
    if not first and index > 1 and math.abs(g.distance - source.distances[index]) < 1e-8 then
        index = index - 1
        first, sign = matching_edge(index)
    end
    if not first then return nil, "route_alignment" end
    local result = table.copy(g)
    result.route, result.path, result.revision = target.id, not target.id and target or nil, target.revision
    result.distance = target.distances[first] + sign * (g.distance - source.distances[index])
    result.direction = g.direction * sign
    if sign == -1 then
        local span = result.vehicles[#result.vehicles].offset
        local reversed = {}
        for i = #result.vehicles, 1, -1 do
            local v = result.vehicles[i]
            v.offset, v.orientation = span - v.offset, -v.orientation
            reversed[#reversed + 1] = v
        end
        result.vehicles, result.distance = reversed, result.distance - span
    end
    local shift = 0
    if align_endpoint then
        local left, right = extent(result)
        local stop = math.max(left, math.min(target.length - right, result.distance))
        if math.abs(stop - result.distance) <= .55 + 1e-8 then
            shift = (stop - result.distance) * sign
            result.distance = stop
        end
    end
    local ok, reason = validate_group(result, target)
    if not ok then return nil, reason end
    for i, original in ipairs(g.vehicles) do
        local replacement = result.vehicles[sign == 1 and i or #result.vehicles - i + 1]
        local def = definitions[original.type]
        local before = geometry.pose(source, g.distance + shift + original.offset, def, original.orientation)
        local after = geometry.pose(target, result.distance + replacement.offset, def, replacement.orientation)
        if not before or not after or vector.distance(before.position, after.position) > 1e-5
                or vector.distance(before.axes[3], after.axes[3]) > 1e-5 then return nil, "route_alignment" end
    end
    return result, nil, shift
end

-- An isolated rail has no real axis until it is connected.
local function rebase_for_travel(g, source, target, align_endpoint)
    if not source.parking_only then return rebase(g, source, target, align_endpoint) end
    local index = not target.parking_only and routes.index(target, source.positions[2])
    if not index then return nil, "route_alignment" end

    local result = table.copy(g)
    result.route, result.path, result.revision = target.id, not target.id and target or nil, target.revision
    local distance = target.distances[index]
    local left, right = extent(result)
    result.distance = math.max(left, math.min(target.length - right, distance))
    local before = target.positions[index - 1] or target.positions[index]
    local after = target.positions[index + 1] or target.positions[index]
    local old_axis = vector.subtract(source.positions[3], source.positions[2])
    local alignment = vector.dot(old_axis, vector.subtract(after, before))
    local sign = 1
    if alignment < 0 then
        sign = -1
    elseif alignment == 0 and (index == 1 or index == #target.positions) then
        sign = g.direction * (index == 1 and 1 or -1)
    end
    result.direction = g.direction * sign
    result.vehicles[1].orientation = g.vehicles[1].orientation * sign
    local ok, reason = validate_group(result, target)
    if not ok then return nil, reason end
    return result, nil, result.distance - distance
end

local function verify_alignment(g, path, shift, result)
    if path.parking_only then
        local ok, reason = live_guard(g, path)
        if not ok then return nil, reason end
        local target = group_path(result)
        local half_axle = definitions[result.vehicles[1].type].geometry.axle_spacing * .5
        local entry = math.max(half_axle, math.min(target.length - half_axle, result.distance - shift))
        return verify(result, target, entry, result.distance, reader_for(result, true), {},
            {remaining = 40000}, false)
    end
    if shift == 0 then return true end
    return verify(g, path, g.distance, g.distance + shift, reader_for(g, true), {},
        {remaining = 40000}, false)
end

local function local_window(g, path, active_only, extension)
    local midpoint = g.distance + (g.vehicles[#g.vehicles].offset + (extension or 0)) * .5
    local index = math.min(#path.positions - 1, coordinate_index(path, midpoint))
    if path.parking_only then index = 2 end
    return routes.local_path(path.positions[index], g.owner, path.positions[index + 1], active_only)
end

local function change_group(g, replacement)
    remove_group(g)
    add_group(replacement)
    local ok, reason = commit()
    if not ok then remove_group(replacement); add_group(g); return nil, reason end
    stations.leave(g.id)
    timetables.track(replacement)
    return true
end

local function tail_is_high(g)
    for _, member in ipairs(g.vehicles) do
        if definitions[member.type].role == "locomotive" then return member.orientation == -1 end
    end
    return g.direction == -1
end

-- Attach at an exact terminal pitch while preserving every existing center.
function api.create_coupled_vehicle(type_id, anchor_id, anchor_end, context)
    local anchor, g, index = lookup(anchor_id)
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if g.timetable and g.timetable.enabled then return nil, "pause_timetable_first" end
    if context.generation ~= g.generation then return nil, "stale_generation" end
    if #g.vehicles >= max_vehicles then return nil, "consist_limit" end
    local def = definitions[type_id]
    if not def or def.role ~= "wagon" or passengers.occupied(g) then return nil, "coupling_denied" end
    local tail = anchor_end == "tail"
    local result, high
    if tail then
        if g.path then
            local rear_high = tail_is_high(g)
            local rear = g.vehicles[rear_high and #g.vehicles or 1]
            local pitch = math.max(def.geometry.preferred_pitch, definitions[rear.type].geometry.preferred_pitch)
            local fresh = local_window(g, route, false, rear_high and pitch or -pitch)
            result = fresh and rebase(g, route, fresh)
            if result then route = fresh end
        end
        result = result or table.copy(g)
        high = tail_is_high(result)
        anchor = result.vehicles[high and #result.vehicles or 1]
    else
        if anchor_end ~= "front" and anchor_end ~= "rear" then return nil, "incompatible_ends" end
        high = (anchor_end == "front") == (anchor.orientation == 1)
        if index ~= (high and #g.vehicles or 1) then return nil, "incompatible_ends" end
        result = table.copy(g)
    end
    local pitch = math.max(def.geometry.preferred_pitch, definitions[anchor.type].geometry.preferred_pitch)
    local center = result.distance + anchor.offset + (high and pitch or -pitch)
    local reserve = math.max(def.geometry.endpoint_reserve, def.geometry.axle_spacing / 2)
    if center < reserve - 1e-8 or center + reserve > route.length + 1e-8 then
        return nil, tail and "tail_track_short" or "route_extent"
    end
    local v = new_vehicle(type_id, anchor.orientation)
    if not v.id then return nil, "identity_limit" end
    if high then
        v.offset = anchor.offset + pitch
        result.vehicles[#result.vehicles + 1] = v
    else
        result.distance = result.distance - pitch
        for _, member in ipairs(result.vehicles) do member.offset = member.offset + pitch end
        table.insert(result.vehicles, 1, v)
    end
    result.generation = g.generation + 1
    result.state, result.reason, result.goal, result.service_stop = "stopped", nil, nil, nil
    timetables.structural(result, g)
    local ok
    ok, reason = validate_group(result, route)
    if not ok then return nil, reason end
    ok, reason = live_guard(result, route)
    if not ok then return nil, reason end
    ok, reason = placement_clear(result, route, v, context.player)
    if not ok then return nil, reason end
    ok, reason = change_group(g, result)
    if not ok then return nil, reason end
    return v.id, result.id
end

function api.get_placement_distance(type_id, route_id, endpoint)
    local def, route = definitions[type_id], store.routes[route_id]
    if failure then return nil, failure end
    if not def or not route or (endpoint ~= "start" and endpoint ~= "end") then
        return nil, "invalid_placement"
    end
    local held = routes.is_held(route.id)
    if held then return nil, held end
    local reserve = def.geometry.endpoint_reserve
    if route.length < reserve * 2 then return nil, "route_extent" end
    return endpoint == "start" and reserve or route.length - reserve
end

function api.remove_vehicle(id, context)
    local v, g = lookup(id)
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if g.timetable and g.timetable.enabled then return nil, "pause_timetable_first" end
    if #g.vehicles ~= 1 or passengers.reserved(v) or has_cargo(v) or v.fuel > 0 or v.fuel_credit > 0 then
        return nil, "vehicle_in_use"
    end
    local ok
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    remove_group(g)
    ok, reason = commit()
    if not ok then add_group(g); return nil, reason end
    stations.leave(g.id)
    timetables.track({id = g.id})
    return true
end

function api.couple(first_id, first_end, second_id, second_end, context)
    local first, a, i = lookup(first_id)
    local second, b, j = lookup(second_id)
    local route, reason = group_guard(a, context, true)
    if not route then return nil, reason end
    local other
    other, reason = group_guard(b, {player = context.player, generation = context.other_generation}, true)
    if not other then return nil, reason end
    if (a.timetable and a.timetable.enabled) or (b.timetable and b.timetable.enabled) then
        return nil, "pause_timetable_first"
    end
    if a == b or passengers.occupied(a) or passengers.occupied(b) then return nil, "coupling_denied" end
    local originals = {a, b}
    if route ~= other then
        local mapped
        mapped, reason = rebase(b, other, route)
        if not mapped then return nil, reason end
        b = mapped
        for index, member in ipairs(b.vehicles) do
            if member.id == second_id then j, second = index, member; break end
        end
    end
    if a.distance > b.distance then
        a, b, i, j, first, second, first_end, second_end = b, a, j, i, second, first, second_end, first_end
    end
    local high_end = first.orientation == 1 and "front" or "rear"
    local low_end = second.orientation == 1 and "rear" or "front"
    if i ~= #a.vehicles or j ~= 1 or first_end ~= high_end or second_end ~= low_end then
        return nil, "incompatible_ends"
    end
    local pitch = math.max(definitions[first.type].geometry.preferred_pitch,
        definitions[second.type].geometry.preferred_pitch)
    if math.abs(b.distance - (a.distance + first.offset) - pitch) > .05 then return nil, "coupler_alignment" end
    local result = table.copy(a)
    for _, v in ipairs(b.vehicles) do
        local copy = table.copy(v)
        copy.offset = b.distance - a.distance + v.offset
        result.vehicles[#result.vehicles + 1] = copy
    end
    result.generation = math.max(a.generation, b.generation) + 1
    result.state, result.reason, result.goal, result.service_stop = "stopped", nil, nil, nil
    timetables.structural(result, a.timetable and a or b)
    local ok
    ok, reason = validate_group(result, route)
    if not ok then return nil, reason end
    ok, reason = live_guard(result, route)
    if not ok then return nil, reason end
    remove_group(originals[1])
    remove_group(originals[2])
    add_group(result)
    ok, reason = commit()
    if not ok then
        remove_group(result)
        add_group(originals[1])
        add_group(originals[2])
        return nil, reason
    end
    for _, original in ipairs(originals) do
        stations.leave(original.id)
        timetables.track({id = original.id})
    end
    return result.id, result.generation
end

function api.uncouple(id, boundary, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if g.timetable and g.timetable.enabled then return nil, "pause_timetable_first" end
    if passengers.occupied(g) or not integer(boundary, 1, #g.vehicles - 1) then return nil, "uncoupling_denied" end
    if count(store.groups) >= 256 then return nil, "group_limit" end
    local a, b = table.copy(g), table.copy(g)
    b.id = allocate("train")
    if not b.id then return nil, "identity_limit" end
    a.generation, b.generation = g.generation + 1, g.generation + 1
    a.state, a.reason, a.goal, a.service_stop = "stopped", nil, nil, nil
    b.state, b.reason, b.goal, b.service_stop = "stopped", nil, nil, nil
    a.vehicles, b.vehicles = {}, {}
    local offset = g.vehicles[boundary + 1].offset
    b.distance = b.distance + offset
    for i, v in ipairs(g.vehicles) do
        local copy = table.copy(v)
        local members = i <= boundary and a.vehicles or b.vehicles
        if i > boundary then copy.offset = v.offset - offset end
        members[#members + 1] = copy
    end
    timetables.structural(a, g)
    timetables.structural(b, g)
    local ok
    ok, reason = validate_group(a, route)
    if not ok then return nil, reason end
    ok, reason = validate_group(b, route)
    if not ok then return nil, reason end
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    remove_group(g)
    add_group(a)
    add_group(b)
    ok, reason = commit()
    if not ok then remove_group(a); remove_group(b); add_group(g); return nil, reason end
    stations.leave(g.id)
    timetables.track(a)
    timetables.track(b)
    return a.id, b.id
end

function api.get_compatible_routes(id, context)
    local g = store.groups[id]
    local path, reason = group_guard(g, context, false)
    if not path then return nil, reason end
    local index = coordinate_index(path, g.distance)
    local candidates = api.get_routes_at(path.positions[index], context) or {}
    local result = {}
    for _, candidate in ipairs(candidates) do
        local route = store.routes[candidate.id]
        local mapped = path == route or rebase_for_travel(g, path, route, true)
        if mapped then result[#result + 1] = routes.get_route(candidate.id, true) end
    end
    return result
end

function api.assign_route(id, route_id, context)
    local g = store.groups[id]
    local path, reason = group_guard(g, context, true)
    if not path then return nil, reason end
    if g.timetable and g.timetable.enabled then return nil, "pause_timetable_first" end
    local route = store.routes[route_id]
    if not route or route.owner ~= g.owner then return nil, "unknown_route" end
    local held = routes.is_held(route_id)
    if held then return nil, held end
    if path == route then
        local ok
        ok, reason = live_guard(g, path)
        if not ok or not g.timetable then return ok, reason end
        local prior, arrival = g.timetable, g.station_arrival
        g.timetable, g.station_arrival = nil, nil
        ok, reason = commit()
        if not ok then g.timetable, g.station_arrival = prior, arrival; return nil, reason end
        stations.leave(id)
        timetables.track(g)
        return true
    end
    if passengers.occupied(g) then return nil, "passenger_recovery" end
    local result, shift
    result, reason, shift = rebase_for_travel(g, path, route, true)
    if not result then return nil, reason end
    local ok
    ok, reason = verify_alignment(g, path, shift, result)
    if not ok then return nil, reason end
    ok, reason = live_guard(result, route)
    if not ok then return nil, reason end
    result.generation = g.generation + 1
    result.state, result.reason, result.goal, result.service_stop = "stopped", nil, nil, nil
    result.timetable, result.station_arrival = nil, nil
    return change_group(g, result)
end

-- Keep the occupied rail frame when a saved route is removed, even if its
-- mapblocks are cold. Only the local track needed by the parked train is kept.
local function local_copy(g, path)
    local first = math.max(1, coordinate_index(path, g.distance) - 5)
    local last = math.min(#path.positions, coordinate_index(path, g.distance + g.vehicles[#g.vehicles].offset) + 6)
    local copy = {owner = path.owner, revision = 1, positions = {}, signatures = {}, distances = {}}
    for i = first, last do
        local j = i - first + 1
        copy.positions[j], copy.signatures[j] = path.positions[i], path.signatures[i]
        copy.distances[j] = path.distances[i] - path.distances[first]
    end
    copy.length = copy.distances[#copy.distances]
    local result = table.copy(g)
    result.route, result.path, result.revision = nil, copy, copy.revision
    result.distance, result.generation = g.distance - path.distances[first], g.generation + 1
    result.state, result.reason, result.goal, result.service_stop = "stopped", nil, nil, nil
    result.timetable, result.station_arrival = nil, nil
    return result
end

function api.use_local_travel(id, context)
    local g = store.groups[id]
    local path, reason = group_guard(g, context, true)
    if not path then return nil, reason end
    if not g.route then return true end
    if g.timetable and g.timetable.enabled then return nil, "pause_timetable_first" end
    if passengers.occupied(g) then return nil, "passenger_recovery" end
    local result = local_copy(g, path)
    local ok
    ok, reason = validate_group(result, result.path)
    if not ok then return nil, reason end
    ok, reason = live_guard(result, result.path)
    if not ok then return nil, reason end
    return change_group(g, result)
end

function api.release_route(id, context)
    if failure then return nil, failure end
    local path = store.routes[id]
    if not path or not actor(context, path.owner) then return nil, "access_denied" end
    if timetables.owns_path(id) then return nil, "route_in_use" end
    local changes = {}
    for group_id in pairs(route_groups[id] or {}) do
        local g = store.groups[group_id]
        if not stationary(g) or quarantine[group_id] or g.intent or passengers.occupied(g)
                or (g.timetable and g.timetable.enabled) then return nil, "route_in_use" end
        local result = local_copy(g, path)
        local ok, reason = validate_group(result, result.path)
        if not ok then return nil, reason end
        changes[#changes + 1] = {before = g, after = result}
    end
    for _, change in ipairs(changes) do remove_group(change.before); add_group(change.after) end
    local ok, reason = routes.release_route(id, context)
    if not ok then
        for _, change in ipairs(changes) do remove_group(change.after); add_group(change.before) end
    else
        for _, change in ipairs(changes) do
            stations.leave(change.before.id)
            timetables.track(change.after)
        end
    end
    return ok, reason
end

function api.get_vehicle(id)
    local v, g = lookup(id)
    if not v then return nil end
    local copy = table.copy(v)
    copy.consist_id, copy.generation = g.id, g.generation
    return copy
end

function api.get_consist(id)
    return store.groups[id] and table.copy(store.groups[id]) or nil
end

function api.get_status(id)
    local g = store.groups[id]
    if not g then return nil, "unknown_consist" end
    local target
    local route = g.route and group_path(g)
    if route and not quarantine[id] then
        local front, back = extent(g)
        local goal = (active[id] or g.state == "at_station") and g.goal
        if not goal then
            target = g.direction == 1 and "end" or "start"
        elseif goal == front then
            target = "start"
        elseif goal == route.length - back then
            target = "end"
        else
            target = goal
        end
    end
    return {state = passengers.paused(id) and "restoring_passenger" or g.state,
        reason = quarantine[id] or g.reason, direction = g.direction,
        speed = g.speed, distance = g.distance, generation = g.generation, destination = target}
end

local function resource_guard(id, context)
    local v, g = lookup(id)
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if context.generation ~= g.generation then return nil, "stale_generation" end
    local ok
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    return v, g
end

function api.check_vehicle_access(id, context, max_distance, require_stationary)
    local v, g = lookup(id)
    local route, reason = group_guard(g, context, require_stationary)
    if not route then return nil, reason end
    if context.generation ~= g.generation then return nil, "stale_generation" end
    if not finite(max_distance, .1, 8) or context.player:get_hp() <= 0 then return nil, "access_denied" end
    local distance = g.distance + v.offset
    local pose = geometry.pose(route, distance, definitions[v.type], v.orientation)
    if not pose then return nil, "too_far" end
    if context.passenger_vehicle then
        if definitions[v.type].role ~= "locomotive"
                or not passengers.seated_in(context.player, context.passenger_vehicle, g) then
            return nil, "no_passenger_claim"
        end
    else
        local pos = context.player:get_pos()
        if not pos or vector.distance(pos, pose.position) > max_distance then return nil, "too_far" end
    end
    local allowed, denied = authorized(route.positions[coordinate_index(route, distance)], g.owner, false)
    if not allowed then return nil, denied end
    if cargo_slots(v) then
        allowed, denied = authorized(vector.round(pose.position), g.owner, false)
        if not allowed then return nil, denied end
    end
    if require_stationary then
        local ok
        ok, reason = live_guard(g, route)
        if not ok then return nil, reason end
    end
    return api.get_vehicle(id), table.copy(g)
end

local function replace_slots(v, slots)
    local before = v.cargo
    v.cargo = slots
    local ok, reason = commit()
    if not ok then v.cargo = before end
    return ok, reason
end

-- Snapshot returns detached ItemStacks, including empty slots.
function api.get_inventory_snapshot(id, context)
    local v, reason = resource_guard(id, context)
    if not v then return nil, reason end
    local size = cargo_slots(v)
    if not size then return nil, "no_inventory" end
    return inventory.decode(v.cargo, size)
end

function api.insert_stack(id, source, context)
    local stack = ItemStack(source)
    if stack:is_empty() or not stack:is_known() then return stack, "invalid_stack" end
    local v, reason = resource_guard(id, context)
    if not v then return stack, reason end
    if not cargo_slots(v) then return stack, "no_inventory" end
    local after, left = inventory.insert(v.cargo, stack)
    if left:get_count() == stack:get_count() then return left end
    local ok
    ok, reason = replace_slots(v, after)
    if not ok then return stack, reason end
    return left
end

function api.extract_stack(id, slot, amount, context)
    local v, reason = resource_guard(id, context)
    if not v then return nil, reason end
    local size = cargo_slots(v)
    if not size then return nil, "no_inventory" end
    if not integer(slot, 1, size) or not integer(amount, 1, 65535) then return nil, "invalid_count" end
    local stack = inventory.decode(v.cargo, size)[slot]
    local taken = stack:take_item(amount)
    if taken:is_empty() then return taken end
    local after = table.copy(v.cargo)
    after[slot] = inventory.encode(stack)
    local ok
    ok, reason = replace_slots(v, after)
    if not ok then return nil, reason end
    return taken
end

local function mark_inventory_conflict(v, g)
    g.inventory_conflict = v.id
    quarantine[g.id] = "inventory_conflict"
    stopped(g, "recovery", "inventory_conflict")
    cargo_ui.invalidate(g.id)
end

luantorio.railway_player_inventory = dofile(modpath .. "/railway_player_inventory.lua")
cargo_ui = dofile(modpath .. "/railway_cargo_ui.lua")(api, {
    lookup = lookup, slots = cargo_slots, replace = replace_slots, projection = passengers.get_projection,
    stationary = function(g) return not failure and not quarantine[g.id] and not g.intent and stationary(g) end,
    hold = function(id)
        local v, g = lookup(id)
        if not v then return nil, "unknown_vehicle" end
        mark_inventory_conflict(v, g)
        return commit()
    end,
}, inventory)

local function projected_pose(v, g)
    return geometry.pose(group_path(g), g.distance + v.offset, definitions[v.type], v.orientation)
end

function api.get_vehicle_couplers(id, context)
    local v, g = api.check_vehicle_access(id, context, 5, true)
    if not v then return nil, g end
    local actual, _, index = lookup(id)
    local pose = projected_pose(actual, g)
    local high = actual.orientation == 1 and "front" or "rear"
    local low = high == "front" and "rear" or "front"
    return {
        [low] = {position = pose[low .. "_coupler"], boundary = index > 1 and index - 1 or nil},
        [high] = {position = pose[high .. "_coupler"], boundary = index < #g.vehicles and index or nil},
    }, g
end

local function cargo_available(g)
    return not failure and not quarantine[g.id] and not g.intent
end

local function collection_eligible(g)
    return cargo_available(g) and stationary(g) and (not g.route or not routes.is_held(g.route))
end

local function collection_authorized(v, g, pos)
    local route = group_path(g)
    local offline = core.get_player_by_name(g.owner) == nil
    if not authorized(vector.round(pos), g.owner, offline) then return false end
    local pose = projected_pose(v, g)
    if not pose or not authorized(vector.round(pose.position), g.owner, offline) then return false end
    return verify(g, route, g.distance, g.distance, reader_for(g, true), {},
        {remaining = 40000}, offline)
end

local function collection_hold(v, g, evidence)
    mark_inventory_conflict(v, g)
    local encoded, json = pcall(core.write_json, evidence)
    local saved, result
    if encoded and json then
        saved, result = pcall(storage.set_string, storage, "railway_collection_conflict:" .. v.id, json)
    end
    core.log("error", "[Luantorio] Minecart pickup held for reconciliation for " .. v.id ..
        ((saved and result ~= false) and "" or " (evidence write failed)") .. ": " .. (json or evidence.reason))
    commit()
end

minecart_projection = dofile(modpath .. "/railway_minecart_projection.lua")({
    lookup = lookup, valid = cargo_available, eligible = collection_eligible, authorize = collection_authorized,
    hold = collection_hold, replace = replace_slots, pose = projected_pose,
}, inventory)

local function cargo_change(id, item, amount, context, inserting)
    if not integer(amount, 1, 1000000000) then return 0, amount, "invalid_count" end
    if type(item) ~= "string" then
        local ok, stack = pcall(ItemStack, item)
        if not ok or stack:is_empty() or not luantorio.storage.is_plain_stack(stack) or stack:get_count() < amount then
            return 0, amount, "invalid_stack"
        end
        item = stack:get_name()
    end
    if not core.registered_items[item] then return 0, amount, "unknown_item" end
    local v, g = resource_guard(id, context)
    if not v then return 0, amount, g end
    local def = definitions[v.type].cargo
    if not def then return 0, amount, "no_cargo" end
    if def.slots then
        local after, moved
        if inserting then
            after, moved = inventory.insert_plain(v.cargo, item, amount)
        else
            after, moved = inventory.extract_plain(v.cargo, item, amount)
        end
        if moved == 0 then return 0, amount end
        local ok, reason = replace_slots(v, after)
        if not ok then return 0, amount, reason end
        return moved, amount - moved
    end
    local before = v.cargo[item] or 0
    local moved = math.min(before, amount)
    if inserting then
        if def.accepts then
            local ok, accepted = pcall(def.accepts, item)
            if not ok or accepted ~= true then return 0, amount, "cargo_rejected" end
            local current, current_group = resource_guard(id, context)
            if not current then return 0, amount, current_group end
            if current ~= v or current_group ~= g then return 0, amount, "stale_generation" end
            before = v.cargo[item] or 0
        end
        local total = 0
        for _, n in pairs(v.cargo) do total = total + n end
        if before == 0 and count(v.cargo) >= 256 then return 0, amount, "item_limit" end
        moved = math.min(amount, def.capacity - total)
    end
    if moved <= 0 then return 0, amount end
    local after = before + (inserting and moved or -moved)
    v.cargo[item] = after > 0 and after or nil
    local ok, reason = commit()
    if not ok then v.cargo[item] = before > 0 and before or nil; return 0, amount, reason end
    return moved, amount - moved
end

function api.insert_cargo(id, item, amount, context)
    return cargo_change(id, item, amount, context, true)
end

function api.extract_cargo(id, item, amount, context)
    return cargo_change(id, item, amount, context, false)
end

function api.get_cargo(id)
    local v, g = lookup(id)
    if failure or not v or quarantine[g.id] or g.intent then return nil end
    if cargo_slots(v) then
        local counts = inventory.counts(v.cargo, true)
        return counts
    end
    return table.copy(v.cargo)
end

function api.change_fuel(id, amount, context, exact)
    if not integer(amount, -1000000000, 1000000000) then return 0, "invalid_count" end
    local v, reason = resource_guard(id, context)
    if not v then return 0, reason end
    local prop = definitions[v.type].propulsion
    if not prop then return 0, "no_propulsion" end
    local before = v.fuel
    local space = fuel.space(prop, v)
    local moved = math.max(-before, math.min(amount, space))
    if exact and moved ~= amount then
        return 0, amount > 0 and "tank_full" or "insufficient_fuel"
    end
    if moved == 0 then return 0 end
    v.fuel = before + moved
    local ok
    ok, reason = commit()
    if not ok then v.fuel = before; return 0, reason end
    return moved
end

function api.discard_residual_fuel(id, limit, expected_units, expected_credit, context)
    if not integer(limit, 1, 1000000000) then return nil, "invalid_count" end
    local v, reason = resource_guard(id, context)
    if not v then return nil, reason end
    if not definitions[v.type].propulsion then return nil, "no_propulsion" end
    if v.fuel ~= expected_units or v.fuel_credit ~= expected_credit then return nil, "fuel_changed" end
    if v.fuel_credit >= limit - v.fuel then return nil, "recover_fuel_first" end
    v.fuel, v.fuel_credit = 0, 0
    local ok
    ok, reason = commit()
    if not ok then v.fuel, v.fuel_credit = expected_units, expected_credit; return nil, reason end
    return true
end

function api.hold_inventory_conflict(id, context)
    local v, g = lookup(id)
    if failure then return nil, failure end
    if not v or not actor(context, g.owner) or context.generation ~= g.generation or not stationary(g) then
        return nil, "access_denied"
    end
    mark_inventory_conflict(v, g)
    core.log("error", "[Luantorio] Railway inventory conflict for " .. id .. " owned by " .. g.owner)
    return commit()
end

local function destination(g, route, target)
    local low, back = extent(g)
    local high = route.length - back
    if target == "start" then target = low end
    if target == "end" then target = high end
    if not finite(target, low, high) then return nil end
    return target
end

local function forward_limit(g, path)
    return destination(g, path, g.direction == 1 and "end" or "start")
end

local freight = dofile(modpath .. "/railway_freight.lua")(api, {
    records = store.freight_devices, actor = actor, authorized = authorized, allocate = allocate, commit = commit,
    failure = function() return failure end,
    routes = routes, coordinate_index = coordinate_index, cargo_slots = cargo_slots,
    player_inventory = luantorio.railway_player_inventory,
}, inventory)

stations = dofile(modpath .. "/railway_stations.lua")(api, {
    changed = function() dirty = true end,
    records = store.stations, groups = store.groups, definitions = definitions,
    actor = actor, authorized = authorized, allocate = allocate, commit = commit,
    failure = function() return failure end,
    routes = routes, path = group_path, extent = extent, destination = destination,
    group_guard = group_guard, stationary = stationary, quarantined = function(g) return quarantine[g.id] end,
    verify = verify, coordinate_index = coordinate_index, propulsion = propulsion, fuel_space = fuel.space,
    inventory = luantorio.railway_player_inventory, freight = freight, lookup = lookup, pose = projected_pose,
})

local function depart(g, route, target, direction, execution, fence)
    local id = g.id
    local prior = g.timetable
    local ok, reason = validate_group(g, route)
    if not ok then return nil, reason end
    local local_run = not route.id
    if local_run and target ~= nil then return nil, "route_required" end
    local v = propulsion(g)
    if not v then return nil, "no_propulsion" end
    if v.fuel == 0 and v.fuel_credit < 1e-10 then return nil, "out_of_fuel" end
    local result
    if local_run then
        route, reason = local_window(g, route, true)
        if not route then return nil, reason end
        if route.parking_only then return nil, "missing_connected_rail" end
        local shift
        result, reason, shift = rebase_for_travel(g, g.path, route, false)
        if not result then return nil, reason end
        ok, reason = verify_alignment(g, g.path, shift, result)
        if not ok then return nil, reason end
    else
        result = table.copy(g)
    end
    result.direction = direction
    local goal = local_run and forward_limit(result, route) or destination(result, route, target)
    if not goal or (goal - result.distance) * result.direction <= 1e-8 then return nil, "invalid_destination" end
    if execution then
        local key = "railway:timetable:" .. id
        ok, reason = verify(result, route, result.distance, result.distance, reader_for(g, false, key), {},
            {remaining = 40000}, true)
        if ok then loading.cancel_data(key) end
    else
        ok, reason = live_guard(result, route)
    end
    if not ok and (execution or local_run or (reason ~= "unavailable_map" and reason ~= "map_unavailable"
            and reason ~= "waiting_for_map")) then return nil, reason end
    if fence then
        ok, reason = fence()
        if not ok then return nil, reason end
    end
    if store.groups[id] ~= g or g.timetable ~= prior or not stationary(g) then return nil, "stale_generation" end
    result.goal, result.state, result.reason, result.service_stop = goal, "preparing", nil, nil
    result.station_arrival = nil
    result.timetable = execution
    store.groups[id] = result
    ok, reason = commit()
    if not ok then store.groups[id] = g; return nil, reason end
    active[id] = local_run and {refresh_at = result.distance + result.direction * 2} or {}
    stations.leave(id)
    cargo_ui.invalidate(id)
    return true
end

function api.request_departure(id, target, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if g.timetable then return nil, "timetable_manual_mode" end
    return depart(g, route, target, g.direction)
end

local function timetable_available(g)
    if failure then return nil, failure end
    if store.groups[g.id] ~= g then return nil, "stale_generation" end
    if quarantine[g.id] or g.intent or luantorio.railway_player_inventory.is_busy(g.owner) then
        return nil, quarantine[g.id] or (g.intent and "ambiguous_transaction" or "inventory_conflict")
    end
    if not core.check_player_privs(g.owner, "interact") then return nil, "owner_denied" end
    return true
end

timetables = dofile(modpath .. "/railway_timetables.lua")(api, {
    store = store, routes = routes, stations = stations, definitions = definitions,
    actor = actor, authorized = authorized, allocate = allocate, commit = commit,
    failure = function() return failure end,
    changed = function() dirty = true end,
    available = timetable_available, stationary = stationary, guard = group_guard,
    propulsion = propulsion,
    path_in_use = path_in_use, replace = change_group,
    safe = function(g, offline, reader)
        local ok, reason = timetable_available(g)
        if not ok then return nil, reason end
        local path = group_path(g)
        if not reader then return live_guard(g, path) end
        return verify(g, path, g.distance, g.distance, reader, {}, {remaining = 40000}, offline)
    end,
    profile = function(g, route, distance, budget)
        return geometry.verify_profile(route, distance, distance, g.vehicles, definitions, budget)
    end,
    align = function(g, path, target)
        if passengers.occupied(g) then return nil, "passenger_recovery" end
        local result, reason
        if path == target then
            result = table.copy(g)
        else
            if path.parking_only then return nil, "route_alignment" end
            result, reason = rebase(g, path, target, false)
            if not result then return nil, reason end
            result.generation = g.generation + 1
        end
        local ok
        ok, reason = live_guard(result, target)
        if not ok then return nil, reason end
        result.goal, result.service_stop, result.state, result.reason, result.station_arrival =
            nil, nil, "stopped", nil, nil
        return result
    end,
    riding = function(g, context)
        return actor(context) and context.passenger_vehicle
            and passengers.seated_in(context.player, context.passenger_vehicle, g)
    end,
    depart = function(g, route, goal, direction, execution, fence)
        local ok, reason = timetable_available(g)
        if not ok then return nil, reason end
        if not stationary(g) or not g.timetable or not g.timetable.enabled
                or g.timetable.id ~= execution.id or g.timetable.revision ~= execution.revision
                or g.generation ~= execution.generation or group_path(g) ~= route
                or route.revision ~= g.revision then return nil, "stale_timetable_assignment" end
        return depart(g, route, goal, direction, execution, fence)
    end,
})
dofile(modpath .. "/railway_timetable_ui.lua")

function api.push_vehicle(id, context)
    local checked, denied = api.check_vehicle_access(id, context, 5, true)
    if not checked then return nil, denied end
    local player = context.player
    if not player:get_wielded_item():is_empty() then return nil, "empty_hand_required" end
    local member, g = lookup(id)
    if g.timetable then return nil, "timetable_manual_mode" end
    for _, vehicle in ipairs(g.vehicles) do
        if passengers.reserved(vehicle) then return nil, "seat_claimed" end
    end
    local path = group_path(g)
    local result, shift = nil, 0
    if g.path then
        local fresh, reason = local_window(g, path)
        if not fresh then return nil, reason end
        if fresh.parking_only then return nil, "missing_connected_rail" end
        result, reason, shift = rebase_for_travel(g, path, fresh, false)
        if not result then return nil, reason end
        local ok
        ok, reason = verify_alignment(g, path, shift, result)
        if not ok then return nil, reason end
        path = fresh
    else
        result = table.copy(g)
    end
    local pushed
    for _, v in ipairs(result.vehicles) do
        if v.id == member.id then pushed = v; break end
    end
    local pose = geometry.pose(path, result.distance + pushed.offset, definitions[pushed.type], pushed.orientation)
    local along = vector.dot(player:get_look_dir(), pose.axes[3]) * pushed.orientation
    result.direction = math.abs(along) < .1 and result.direction or (along < 0 and -1 or 1)
    if shift * result.direction < 0 then return nil, "invalid_destination" end
    local endpoint = destination(result, path, result.direction == 1 and "end" or "start")
    local room = (endpoint - result.distance) * result.direction
    if room < 1e-6 and shift == 0 then return nil, "invalid_destination" end
    local ok, reason = live_guard(result, path)
    if not ok then return nil, reason end
    result.goal, result.reason, result.service_stop = nil, nil, nil
    result.state, result.hand_push = "stopped", nil
    if room >= 1e-6 then
        result.goal = result.distance + result.direction * math.min(3 - math.abs(shift), room)
        result.state, result.hand_push = "preparing", true
    end
    store.groups[g.id] = result
    ok, reason = commit()
    if not ok then store.groups[g.id] = g; return nil, reason end
    if result.hand_push then active[g.id] = {push = true} end
    cargo_ui.invalidate(g.id)
    return true
end

function api.request_reverse(id, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if g.timetable then return nil, "timetable_manual_mode" end
    local ok
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    g.direction = -g.direction
    ok, reason = commit()
    if not ok then g.direction = -g.direction; return nil, reason end
    return true
end

function api.request_stop(id, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, false)
    if not route then return nil, reason end
    local x, run = g.timetable, active[id]
    if not run and not (x and x.enabled) then return true end
    local state, service_stop, hand_push = g.state, g.service_stop, g.hand_push
    local enabled = x and x.enabled
    if x then x.enabled = false end
    if run then
        g.service_stop = true
        g.state = g.speed == 0 and "stopped" or "braking"
        if g.speed == 0 then g.hand_push = nil end
    end
    local ok
    ok, reason = commit()
    if not ok then
        if x then x.enabled = enabled end
        g.state, g.service_stop, g.hand_push = state, service_stop, hand_push
        return nil, reason
    end
    if run and g.speed == 0 then
        active[id] = nil
        loading.cancel_data("railway:" .. id)
    end
    timetables.track(g)
    return true
end

local function track_cap(route, index, dir, p)
    local left, point, right = route.positions[index - 1], route.positions[index], route.positions[index + 1]
    local cap = math.min(p.level, routes.speed_limit(route, index))
    if left and right and (point.x - left.x ~= right.x - point.x or point.z - left.z ~= right.z - point.z) then
        cap = math.min(cap, p.curve)
    end
    for _, dy in ipairs({left and point.y - left.y or 0, right and right.y - point.y or 0}) do
        if dy ~= 0 then cap = math.min(cap, dy * dir > 0 and p.uphill or p.downhill) end
    end
    return cap
end

local function speed_limit(route, g, p, left, right, dt)
    local direction = g.direction
    local nose = g.distance + (direction == 1 and right or -left)
    local stop = math.abs(g.goal - g.distance)
    local base = p.level
    for _, v in ipairs(g.vehicles) do
        base = math.min(base, definitions[v.type].speed_limit or base)
    end
    local limit = math.min(base, math.sqrt(2 * p.braking * stop))
    local horizon = 64
    limit = math.min(limit, math.sqrt(2 * p.braking * (horizon - base * dt - 2)))
    local look = math.min(horizon, limit * limit / (2 * p.braking) + base * dt + 1)
    local low = math.max(0, g.distance - left - (direction == -1 and look or 0))
    local high = math.min(route.length, g.distance + right + (direction == 1 and look or 0))
    for i = coordinate_index(route, low), math.min(#route.positions, 1 + coordinate_index(route, high)) do
        local cap = track_cap(route, i, direction, p)
        local at = (route.distances[i] - nose) * direction - 1 - g.speed * dt
        limit = math.min(limit, at <= 0 and cap or math.sqrt(cap * cap + 2 * p.braking * at))
    end
    if g.service_stop then return 0 end
    return limit
end

local shove = {level = 2.25, uphill = 1.65, downhill = 2.25, curve = 1.65, acceleration = 4, braking = 3}

local function extend_local_run(g, run)
    local remaining = (g.goal - g.distance) * g.direction
    if remaining > 10 or (g.distance - run.refresh_at) * g.direction < 0 then return end
    run.refresh_at = g.distance + g.direction * 2
    local path = local_window(g, g.path, true)
    local result = path and rebase(g, g.path, path, false)
    if not result then return end
    local goal = forward_limit(result, path)
    if (goal - result.distance) * result.direction <= remaining + 1e-8 or not live_guard(result, path) then return end
    g.path, g.distance, g.direction, g.vehicles, g.goal = path, result.distance, result.direction, result.vehicles, goal
    run.refresh_at = g.distance + g.direction * 2
    dirty = true
end

local function advance(id, dt, now)
    if failure then return end
    local g, run = store.groups[id], active[id]
    if passengers.paused(id) then return end
    if g.service_stop and g.speed == 0 then stopped(g, "stopped"); return end
    local route = group_path(g)
    local held = route and route.id and routes.is_held(route.id)
    if held == "reservation_rebuilding" then return end
    if quarantine[id] or not route or g.revision ~= route.revision or not core.check_player_privs(g.owner, "interact")
            or held or g.intent then
        stopped(g, "recovery", held or "route_unavailable")
        return
    end
    if g.timetable and not g.service_stop then
        local ok, reason = timetables.travel(g, now)
        if not ok then
            if reason == "waiting_for_map" or reason == "unavailable_map" or reason == "pending" then
                g.speed, g.state, g.reason = 0, "preparing", reason
            else
                stopped(g, "blocked", reason)
            end
            return
        end
    end
    local local_run = not run.push and not route.id
    local resident = run.push or local_run
    if resident and not core.get_player_by_name(g.owner) then stopped(g, "stopped"); return end
    if local_run and not g.service_stop then
        extend_local_run(g, run)
        route = g.path
    end
    local v, p = propulsion(g)
    if run.push then p = shove end
    local goal = destination(g, route, g.goal)
    if not p or not goal then stopped(g, "recovery", "invalid_dispatch"); return end
    local read, checked, budget = reader_for(g, resident), {}, {remaining = 40000}
    local contacts = {remaining = 128}
    local left, right = extent(g)
    local ok, reason = verify(g, route, g.distance, g.distance, read, checked, budget, not resident, local_run)
    if not ok then
        if reason == "waiting_for_map" or reason == "pending" then
            g.speed, g.state, g.reason = 0, "preparing", "waiting_for_map"
            return
        end
        stopped(g, "blocked", reason)
        return
    end
    for _ = 1, 48 do
        if dt <= 1e-6 then return end
        local remaining = (goal - g.distance) * g.direction
        if remaining <= 1e-8 then
            stopped(g, resident and "stopped" or "at_station")
            if route.id and not timetables.arrive(g) and not g.service_stop then stations.arrive(g, route) end
            return
        end
        local slice = math.min(dt, .05, .24 / (g.speed + p.acceleration * .05))
        dt = dt - slice
        local limit = speed_limit(route, g, p, left, right, slice)
        local old_speed = g.speed
        local new_speed = math.max(g.speed - p.braking * slice, math.min(limit, g.speed + p.acceleration * slice))
        local delta = math.min(remaining, (g.speed + new_speed) * slice * .5)
        if delta <= 1e-10 then stopped(g, "stopped"); return end
        local target = g.distance + delta * g.direction
        if delta == remaining then target = goal end
        local cost, exhausted
        if not run.push then
            target, cost, exhausted = fuel.affordable(route, g.vehicles, v, p, g.distance, target)
            if target == g.distance then stopped(g, "blocked", "out_of_fuel"); return end
        end
        ok, reason = verify(g, route, g.distance, target, read, checked, budget, not resident, local_run)
        if not ok then
            if reason == "waiting_for_map" or reason == "pending" then
                g.speed, g.state, g.reason = 0, "preparing", "waiting_for_map"
            else
                stopped(g, "blocked", reason)
            end
            return
        end
        local from = g.distance
        if cost then fuel.debit(v, cost) end
        g.distance, g.speed, g.reason = target, new_speed, nil
        local braking = g.service_stop or new_speed < old_speed
        g.state = braking and "braking" or "moving"
        statistics.substeps = statistics.substeps + 1
        dirty = true
        local contact_ok, err = pcall(contact.impact, route, g, from, target, math.max(old_speed, new_speed), contacts)
        if not contact_ok then
            core.log("warning", "[Luantorio] Railway contact callback failed: " .. tostring(err))
            contacts.remaining = 0
        end
        if active[id] ~= run or store.groups[id] ~= g then return end
        if target == goal then
            stopped(g, resident and "stopped" or "at_station")
            if route.id and not timetables.arrive(g) and not g.service_stop then stations.arrive(g, route) end
            return
        end
        if exhausted then stopped(g, "blocked", "out_of_fuel"); return end
        if g.service_stop and new_speed <= 1e-8 then stopped(g, "stopped"); return end
    end
    if dt > 1e-6 then stopped(g, "blocked", "validation_budget") end
end

-- An endpoint must durably lock its item, then provide before/after amounts
-- under that lock. An ambiguous intent has no automatic retry or replay.
local endpoints, durable_intents = {}, {}
function api.register_transfer_endpoint(id, endpoint)
    if frozen or not named(id) or endpoints[id] or type(endpoint) ~= "table" then
        return nil, "invalid_endpoint"
    end
    local copy = {}
    for _, method in ipairs({"lock", "read", "apply", "unlock"}) do
        if type(endpoint[method]) ~= "function" then return nil, "invalid_endpoint" end
        copy[method] = endpoint[method]
    end
    endpoints[id] = copy
    return true
end

local endpoint_busy = false
local function call_endpoint(adapter, method, intent)
    endpoint_busy = true
    local ok, result = pcall(adapter[method], table.copy(intent))
    endpoint_busy = false
    return ok and result or nil
end

local function clear_intent(g, intent, endpoint)
    if not call_endpoint(endpoint, "unlock", intent) then return nil, "ambiguous_transaction" end
    local old_state, old_reason = g.state, g.reason
    g.state, g.reason = "stopped", nil
    g.intent, store.intents[intent.id] = nil, nil
    local ok, reason = commit()
    if not ok then
        g.state, g.reason = old_state, old_reason
        g.intent, store.intents[intent.id] = intent.id, intent
        return nil, reason
    end
    durable_intents[intent.id] = nil
    return true
end

function api.transfer_cargo(id, endpoint_id, pos, item, amount, context)
    if endpoint_busy or not loading.valid_position(pos) or type(item) ~= "string" or not core.registered_items[item]
            or not integer(amount, 1, 1000000000) then return nil, "invalid_transfer" end
    local v, g = resource_guard(id, context)
    if not v then return nil, g end
    if cargo_slots(v) then return nil, "unsupported_cargo_mode" end
    if not g.route then return nil, "route_required" end
    local adapter = endpoints[endpoint_id]
    if not adapter or not authorized(pos, g.owner, false) or not routes.read(pos) then
        return nil, "endpoint_unavailable"
    end
    local route = store.routes[g.route]
    local rail = route.positions[coordinate_index(route, g.distance + v.offset)]
    if vector.distance(rail, pos) > 4 or count(store.intents) >= 64 then return nil, "transfer_limit" end
    local before = v.cargo[item] or 0
    if amount > before then return nil, "insufficient_cargo" end
    local nonce = core.sha1(SecureRandom():next_bytes(32))
    local intent = {id = "intent_" .. nonce, endpoint = endpoint_id, position = vector.new(pos),
        consist = g.id, generation = g.generation, vehicle = id, owner = g.owner,
        route = g.route, revision = g.revision, item = item, count = amount, before = before, phase = "locking"}
    local old_state, old_reason = g.state, g.reason
    g.state, g.reason = "recovery", "ambiguous_transaction"
    g.intent, store.intents[intent.id] = intent.id, intent
    local ok, reason = commit()
    if not ok then
        g.state, g.reason = old_state, old_reason
        g.intent, store.intents[intent.id] = nil, nil
        return nil, reason
    end
    local identity = call_endpoint(adapter, "lock", intent)
    if type(identity) ~= "string" or #identity == 0 or #identity > 256 then return intent.id, "ambiguous_transaction" end
    intent.identity = identity
    intent.external_before = call_endpoint(adapter, "read", intent)
    if not integer(intent.external_before, 0, 1000000000 - amount) then return intent.id, "ambiguous_transaction" end
    -- Stock ModStorage exposes no flush acknowledgement. Never expose a
    -- destination credit until the source debit has survived a server boot.
    v.cargo[item] = before > amount and before - amount or nil
    intent.phase = "source_debited"
    ok, reason = commit()
    if not ok then v.cargo[item], intent.phase = before, "locking"; return intent.id, reason end
    return intent.id, "checkpoint_pending"
end

function api.get_transfer_intent(id, context)
    local intent = store.intents[id]
    return intent and actor(context, intent.owner) and table.copy(intent) or nil
end

function api.reconcile_transfer(id, outcome, context)
    if endpoint_busy or failure then return nil, "reconciliation_unavailable" end
    local intent = store.intents[id]
    if not intent or not actor(context, intent.owner) or not authorized(intent.position, intent.owner, false)
            or not routes.read(intent.position) then return nil, "access_denied" end
    local v, g = lookup(intent.vehicle)
    local adapter = endpoints[intent.endpoint]
    if not v or cargo_slots(v) or quarantine[g.id] or g.intent ~= id or g.generation ~= intent.generation or
            g.id ~= intent.consist or g.revision ~= intent.revision or not adapter or not stationary(g) then
        return nil, "stale_intent"
    end
    local before = intent.external_before
    if not integer(before, 0, 1000000000 - intent.count) then return nil, "ambiguous_transaction" end
    local observed = call_endpoint(adapter, "read", intent)
    local current = v.cargo[intent.item] or 0
    if outcome == "cancel" and observed == before then
        if intent.phase == "source_debited" then
            if current ~= intent.before - intent.count then return nil, "ambiguous_transaction" end
            v.cargo[intent.item], intent.phase = intent.before, "cancelled"
            local ok, reason = commit()
            if not ok then v.cargo[intent.item], intent.phase = current > 0 and current or nil, "source_debited"; return nil, reason end
        elseif current ~= intent.before then
            return nil, "ambiguous_transaction"
        end
        return clear_intent(g, intent, adapter)
    end
    if outcome ~= "deliver" or intent.phase ~= "source_debited" or current ~= intent.before - intent.count then
        return nil, "ambiguous_transaction"
    end
    if not durable_intents[id] then return nil, "checkpoint_pending" end
    if observed == before then
        if not call_endpoint(adapter, "apply", intent) then return nil, "ambiguous_transaction" end
        observed = call_endpoint(adapter, "read", intent)
    end
    if observed ~= before + intent.count then return nil, "ambiguous_transaction" end
    return clear_intent(g, intent, adapter)
end

local function restore()
    frozen = true
    if debug.getinfo(core.is_protected, "S").source:match("/builtin/game/misc%.lua$") then
        stock_protection = core.is_protected
    end
    if failure then return end
    if count(store.groups) > 256 or count(store.tickets) > 256 or count(store.intents) > 64 then
        failure = "invalid_store"
        return
    end
    routes.restore()
    local inventory_conflicts = {}
    for id, g in pairs(store.groups) do
        if type(g) ~= "table" or g.id ~= id or (g.route ~= nil and type(g.route) ~= "string")
                or (g.route == nil and g.path == nil) or type(g.vehicles) ~= "table"
                or (g.rider_access ~= nil and type(g.rider_access) ~= "table") then
            failure = "invalid_store"
            return
        end
        if g.path and (g.route or not routes.valid_local(g.path, g.owner)) then
            quarantine[id] = "invalid_route"
        else
            local ok, reason = validate_group(g, group_path(g))
            if not ok then quarantine[id] = reason end
        end
        if g.inventory_conflict ~= nil then quarantine[id] = quarantine[id] or "inventory_conflict" end
        local conflict
        if type(g.owner) == "string" then
            if inventory_conflicts[g.owner] == nil then
                local record = storage:get_string("railway_inventory_conflict:" .. g.owner)
                local decoded = record ~= "" and core.parse_json(record)
                inventory_conflicts[g.owner] = type(decoded) == "table" and decoded or record ~= ""
            end
            conflict = inventory_conflicts[g.owner]
            if conflict == true or (type(conflict) == "table" and not conflict.vehicle and conflict.route == g.route) then
                quarantine[id] = quarantine[id] or "inventory_conflict"
            end
        end
        if g.route then
            route_groups[g.route] = route_groups[g.route] or {}
            route_groups[g.route][id] = true
        end
        for _, v in ipairs(g.vehicles) do
            if type(v) ~= "table" or type(v.id) ~= "string" then
                failure = "invalid_store"
                return
            end
            local prior = memberships[v.id]
            if prior then quarantine[id], quarantine[prior] = "duplicate_vehicle", "duplicate_vehicle" end
            memberships[v.id] = id
            if storage:get_string("railway_collection_conflict:" .. v.id) ~= ""
                    or (type(conflict) == "table" and conflict.vehicle == v.id) then
                quarantine[id] = quarantine[id] or "inventory_conflict"
            end
            local size = cargo_slots(v)
            if v.cargo == nil and not size then v.cargo = {} end
            local def, total = definitions[v.type], 0
            local prop = def and def.propulsion
            if prop and prop.fuel_model and integer(v.fuel, 0, prop.capacity - 1) and v.fuel_credit == 1 then
                v.fuel, v.fuel_credit = v.fuel + 1, 0
                dirty = true
            end
            if type(v.cargo) ~= "table" or not integer(v.fuel, 0, prop and prop.capacity or 0)
                    or not finite(v.fuel_credit, 0, 1)
                    or (prop and prop.fuel_model and v.fuel == prop.capacity and v.fuel_credit > 0) then
                quarantine[id] = quarantine[id] or "invalid_resources"
            elseif size then
                if not inventory.decode(v.cargo, size) then quarantine[id] = "invalid_resources" end
                if g.intent then quarantine[id] = quarantine[id] or "unsupported_cargo_mode" end
            else
                for item, amount in pairs(v.cargo) do
                    if not core.registered_items[item] or not integer(amount, 1, 1000000000) then
                        quarantine[id] = "invalid_resources"
                        break
                    end
                    total = total + amount
                end
                if count(v.cargo) > 256 or total > (def and def.cargo and def.cargo.capacity or 0) then
                    quarantine[id] = "invalid_resources"
                end
            end
        end
    end
    local ok, migrated = passengers.load()
    if not ok then
        failure = migrated
        core.log("error", "[Luantorio] Railway passenger reservations held: " .. failure)
        return
    end
    if migrated then dirty = true end
    for id, intent in pairs(store.intents) do
        if type(intent) ~= "table" or intent.id ~= id or not store.groups[intent.consist]
                or store.groups[intent.consist].intent ~= id or not loading.valid_position(intent.position)
                or not integer(intent.before, 1, 1000000000) or not integer(intent.count, 1, intent.before)
                or type(intent.owner) ~= "string" or type(intent.vehicle) ~= "string"
                or type(intent.endpoint) ~= "string" or type(intent.item) ~= "string" then
            failure = "invalid_store"
            return
        end
        if intent.phase == "source_debited" then durable_intents[id] = true end
    end
    local valid, reason = timetables.restore()
    if not valid then
        failure = reason
        core.log("error", "[Luantorio] Railway timetables held: " .. failure)
        return
    end
    for id, g in pairs(store.groups) do
        local had_dispatch = g.state == "moving" or g.state == "preparing" or g.state == "braking"
        local was_running = not g.service_stop and not g.hand_push and had_dispatch
        if g.timetable then
            was_running = was_running and g.timetable.enabled and g.timetable.phase == "traveling"
        end
        g.speed = 0
        if quarantine[id] or g.intent then
            stopped(g, "recovery", quarantine[id] or "ambiguous_transaction")
        elseif was_running and g.route then
            g.state = "preparing"
            active[id] = {}
        elseif had_dispatch or g.service_stop or g.hand_push then
            g.state, g.service_stop, g.hand_push = "stopped", nil, nil
            dirty = true
        end
    end
    valid, reason = freight.restore()
    if not valid then
        failure = reason
        core.log("error", "[Luantorio] Freight devices held: " .. failure)
        return
    end
    valid, reason = stations.restore()
    if not valid then
        failure = reason
        core.log("error", "[Luantorio] Railway stations held: " .. failure)
    end
end
core.register_on_mods_loaded(restore)

core.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    for id in pairs(active) do
        local g = store.groups[id]
        if g.path and g.owner == name then stopped(g, "stopped") end
    end
end)

local elapsed, checkpoint_time, sim_time, last = 0, 0, 0, ""
local visible_time = 0
core.register_globalstep(function(dt)
    if not frozen then return end
    if failure then
        routes.suspend()
        stations.suspend()
        timetables.suspend()
        passengers.cleanup()
        cargo_ui.step()
        return
    end
    elapsed = elapsed + dt
    if elapsed < .05 then return end
    sim_time = sim_time + elapsed
    checkpoint_time, visible_time = checkpoint_time + elapsed, visible_time + elapsed
    local step = elapsed
    elapsed = 0
    local started = core.get_us_time()
    routes.step()
    if failure then return end
    passengers.update()
    if failure then return end
    if next(active) then
        local pending = {}
        for id in pairs(active) do pending[#pending + 1] = id end
        table.sort(pending)
        local index = 1
        while index <= #pending and pending[index] <= last do index = index + 1 end
        for i = 0, math.min(#pending, 25) - 1 do
            local id = pending[(index + i - 1) % #pending + 1]
            local run = active[id]
            local run_dt = math.min(.25, sim_time - (run.last or sim_time - .05))
            run.last, last = sim_time, id
            advance(id, run_dt, sim_time)
            if core.get_us_time() - started > 16000 then break end
        end
    end
    stations.step(sim_time, timetables)
    if not failure then freight.step(sim_time) end
    if not failure then timetables.step(sim_time) end
    passengers.step(visible_time >= .2, quarantine)
    minecart_projection.step(step)
    cargo_ui.step()
    if visible_time >= .2 then visible_time = 0 end
    if dirty and checkpoint_time >= 5 then
        local ok, reason = commit()
        if not ok then
            for id in pairs(active) do stopped(store.groups[id], "recovery", reason) end
        end
        checkpoint_time = 0
    end
    if next(store.groups) or next(active) then
        local us = core.get_us_time() - started
        statistics.steps = statistics.steps + 1
        statistics.callback_us = statistics.callback_us + us
        statistics.worst_callback_us = math.max(statistics.worst_callback_us, us)
        local slot = (statistics.steps - 1) % 512 + 1
        statistics.samples_us[slot] = us
    end
end)

core.register_on_shutdown(function()
    if dirty and not failure then commit() end
end)

function api.get_statistics()
    local copy = table.copy(statistics)
    local samples = copy.samples_us
    table.sort(samples)
    copy.median_us = samples[math.max(1, math.ceil(#samples * .5))]
    copy.p95_us = samples[math.max(1, math.ceil(#samples * .95))]
    copy.samples_us = nil
    copy.groups, copy.active = count(store.groups), count(active)
    copy.maploading, copy.routes = loading.get_data_statistics(), routes.get_statistics()
    copy.geometry = geometry.get_statistics()
    copy.timetables = timetables.statistics()
    copy.entity_count = passengers.entity_count()
    copy.passengers = passengers.statistics()
    copy.failure = failure
    return copy
end
