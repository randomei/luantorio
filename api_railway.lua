local api = {}
luantorio.railway = api

local modpath = core.get_modpath("luantorio")
local geometry = dofile(modpath .. "/railway_geometry.lua")
local fuel = dofile(modpath .. "/railway_fuel.lua")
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
for _, field in ipairs({"routes", "groups", "tickets", "intents"}) do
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
local statistics = {steps = 0, substeps = 0, checkpoints = 0, checkpoint_bytes = 0,
    callback_us = 0, worst_callback_us = 0, validation = 0, samples_us = {}}
local frozen = false
local boot_nonce = core.sha1(SecureRandom():next_bytes(32)):sub(1, 32)

local function commit()
    if failure then return nil, failure end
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

local routes = dofile(modpath .. "/railway_routes.lua")({
    store = store, commit = commit, actor = actor, authorized = authorized,
    allocate = allocate, in_use = function(id) return next(route_groups[id] or {}) ~= nil end,
})
for _, method in ipairs({"register_track", "get_track", "request_route", "get_route", "get_route_job",
        "cancel_route_job", "release_route", "get_route_at", "has_registered_tracks"}) do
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
        if type(def.cargo) ~= "table" or not integer(def.cargo.capacity, 1, 1000000000)
                or (def.cargo.accepts ~= nil and type(def.cargo.accepts) ~= "function") then
            return nil, "invalid_cargo_definition"
        end
        parsed.cargo = {capacity = def.cargo.capacity, accepts = def.cargo.accepts}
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

local function stationary(g)
    return not active[g.id] and g.speed == 0
end

local function extent(g)
    local low, high = 0, 0
    for _, v in ipairs(g.vehicles) do
        local shape = definitions[v.type].geometry
        local reserve = math.max(shape.endpoint_reserve, shape.axle_spacing / 2)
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
    g.speed, g.state, g.reason = 0, state, reason
    loading.cancel_data("railway:" .. g.id)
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
    local route = store.routes[g.route]
    if not route or g.revision ~= route.revision then return nil, "stale_route" end
    local held = routes.is_held(route.id)
    if held then return nil, held end
    return route
end

local function ticket_for_group(g)
    for _, ticket in pairs(store.tickets) do
        if ticket.consist == g.id and not ticket.local_only then return true end
    end
    return false
end

local function reader_for(g, resident)
    local cache = {}
    local load_key = not resident and "railway:" .. g.id or nil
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

local passengers

local function external_conflict(route, g, from, to)
    local first, last = extent(g)
    local low = coordinate_index(route, math.min(from, to) - first)
    local high = math.min(#route.positions, coordinate_index(route, math.max(from, to) + last) + 1)
    -- Separate local probes avoid enclosing unrelated sections of a bent route.
    for i = low, high do
        local pos = route.positions[i]
        for object in core.objects_in_area(vector.offset(pos, -.75, -.5, -.75), vector.offset(pos, .75, 1.65, .75)) do
            if object:is_player() then
                if not passengers.is_rider(object, g) then return true end
            else
                local ent = object:get_luaentity()
                if ent and not passengers.is_projection(ent) then
                    local props = object:get_properties()
                    if ent.name:match("^carts:") or ent.name:match("^advtrains:") or
                            ent.name:match("^minecart:") or (props and props.physical) then return true end
                end
            end
        end
    end
    return false
end

local function verify(g, route, from, to, occupied, read, checked, budget, offline)
    local front, back = extent(g)
    local ok, reason = routes.verify(route, math.max(0, math.min(from, to) - front),
        math.min(route.length, math.max(from, to) + back),
        read, g.owner, checked, offline)
    if not ok then return nil, reason end
    return geometry.verify(route, from, to, g.vehicles, definitions, read, occupied, budget)
end

local function live_guard(g, route, occupied)
    local ok, reason = verify(g, route, g.distance, g.distance, occupied, reader_for(g, true), {},
        {remaining = 40000}, false)
    return ok, reason
end

local function other_exit_clear(g, pos, box, budget)
    for id, other in pairs(store.groups) do
        if id ~= g.id then
            local route = store.routes[other.route]
            local rail = route and route.positions and route.distances and
                route.positions[coordinate_index(route, other.distance)]
            if rail and vector.distance(pos, rail) <= 42 then
                if quarantine[id] then return false end
                local ok = geometry.verify_exit(pos, box, route, other.distance, other.vehicles, definitions,
                    reader_for(g, true), passengers.occupants(other), budget)
                if not ok then return false end
            end
        end
    end
    return true
end

local function parking_clear(route, a, b)
    for _, first in ipairs(a.vehicles) do
        local first_def = definitions[first.type]
        local d1 = a.distance + first.offset
        local p1 = geometry.pose(route, d1, first_def, first.orientation)
        if not p1 then return false end
        for _, second in ipairs(b.vehicles) do
            local second_def = definitions[second.type]
            local d2 = b.distance + second.offset
            local p2 = geometry.pose(route, d2, second_def, second.orientation)
            local pitch = math.max(first_def.geometry.preferred_pitch, second_def.geometry.preferred_pitch)
            local min_spacing = math.max(1.38, (first_def.geometry.body_length + second_def.geometry.body_length) / 2)
            if not p2 or math.abs(d1 - d2) < pitch - .05 - 1e-8 or
                    vector.distance(p1.position, p2.position) < min_spacing then return false end
        end
    end
    return true
end

-- Separate presentation and native attachment from logical movement.
passengers = dofile(modpath .. "/railway_passengers.lua")(api, {
    store = store, definitions = definitions, geometry = geometry, lookup = lookup, actor = actor,
    authorized = authorized, stationary = stationary, guard = group_guard, stopped = stopped,
    commit = commit, reader = reader_for, verify_placement = live_guard, other_exit_clear = other_exit_clear,
})

local function add_group(g)
    store.groups[g.id] = g
    route_groups[g.route] = route_groups[g.route] or {}
    route_groups[g.route][g.id] = true
    for _, v in ipairs(g.vehicles) do memberships[v.id] = g.id end
end

local function remove_group(g)
    store.groups[g.id] = nil
    route_groups[g.route][g.id] = nil
    for _, v in ipairs(g.vehicles) do memberships[v.id] = nil end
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
    local a, b = extent(g)
    if g.distance < a - 1e-8 or g.distance + b > route.length + 1e-8 then return nil, "route_extent" end
    return true
end

function api.create_vehicle(type_id, placement, context)
    local name = actor(context)
    if failure then return nil, failure end
    if not name then return nil, "access_denied" end
    local def = definitions[type_id]
    if not frozen or not def or type(placement) ~= "table" then return nil, "invalid_definition" end
    local route = store.routes[placement.route_id]
    if not route or route.owner ~= name then return nil, "access_denied" end
    if routes.is_held(route.id) then return nil, routes.is_held(route.id) end
    if count(store.groups) >= 256 then return nil, "group_limit" end
    local v = {id = allocate("vehicle"), type = type_id, definition_version = def.version, offset = 0,
        orientation = placement.orientation or 1, cargo = {}, fuel = 0, fuel_credit = 0}
    local g = {id = allocate("train"), generation = 1, owner = name, route = route.id,
        revision = route.revision, distance = placement.distance, direction = placement.direction or 1,
        speed = 0, state = "stopped", vehicles = {v}}
    if not v.id or not g.id then return nil, "identity_limit" end
    local ok, reason = validate_group(g, route)
    if not ok then return nil, reason end
    for id in pairs(route_groups[route.id] or {}) do
        local other = store.groups[id]
        if quarantine[id] or not stationary(other) or not parking_clear(route, g, other) then return nil, "route_occupied" end
    end
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    if external_conflict(route, g, g.distance, g.distance) then return nil, "external_object" end
    add_group(g)
    ok, reason = commit()
    if not ok then remove_group(g); return nil, reason end
    return v.id, g.id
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
    if #g.vehicles ~= 1 or ticket_for_group(g) or next(v.cargo) or v.fuel > 0 or v.fuel_credit > 0 then
        return nil, "vehicle_in_use"
    end
    local ok
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    remove_group(g)
    ok, reason = commit()
    if not ok then add_group(g); return nil, reason end
    return true
end

function api.couple(first_id, first_end, second_id, second_end, context)
    local first, a, i = lookup(first_id)
    local second, b, j = lookup(second_id)
    local route, reason = group_guard(a, context, true)
    if not route then return nil, reason end
    local other
    other, reason = group_guard(b, context, true)
    if not other then return nil, reason end
    if a == b or route ~= other or ticket_for_group(a) or ticket_for_group(b) then return nil, "coupling_denied" end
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
    local ok
    ok, reason = validate_group(result, route)
    if not ok then return nil, reason end
    ok, reason = live_guard(result, route)
    if not ok then return nil, reason end
    remove_group(a)
    remove_group(b)
    add_group(result)
    ok, reason = commit()
    if not ok then remove_group(result); add_group(a); add_group(b); return nil, reason end
    return result.id, result.generation
end

function api.uncouple(id, boundary, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if ticket_for_group(g) or not integer(boundary, 1, #g.vehicles - 1) then return nil, "uncoupling_denied" end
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
    local ok
    ok, reason = validate_group(a, route)
    if not ok then return nil, reason end
    ok, reason = validate_group(b, route)
    if not ok then return nil, reason end
    ok, reason = live_guard(g, route)
    if not ok then return nil, reason end
    if not parking_clear(route, a, b) then return nil, "parking_clearance" end
    remove_group(g)
    add_group(a)
    add_group(b)
    ok, reason = commit()
    if not ok then remove_group(a); remove_group(b); add_group(g); return nil, reason end
    return a.id, b.id
end

function api.assign_route(id, route_id, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    -- Every parked group is placed inside an exclusive reservation. Another
    -- reservation cannot overlap it, and assignment must preserve positions.
    if route.id ~= route_id then return nil, "route_alignment" end
    local ok
    ok, reason = validate_group(g, route)
    if not ok then return nil, reason end
    return live_guard(g, route, passengers.occupants(g))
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
    return {state = g.state, reason = quarantine[id] or g.reason, direction = g.direction,
        speed = g.speed, distance = g.distance, generation = g.generation}
end

local function resource_guard(id, context)
    local v, g = lookup(id)
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    if context.generation ~= g.generation then return nil, "stale_generation" end
    local ok
    ok, reason = live_guard(g, route, passengers.occupants(g))
    if not ok then return nil, reason end
    return v, g
end

function api.check_vehicle_access(id, context, max_distance, require_stationary)
    local v, g = lookup(id)
    local route, reason = group_guard(g, context, require_stationary)
    if not route then return nil, reason end
    if context.generation ~= g.generation then return nil, "stale_generation" end
    if not finite(max_distance, .1, 8) or context.player:get_hp() <= 0 then return nil, "access_denied" end
    local pos = context.player:get_pos()
    local distance = g.distance + v.offset
    local pose = geometry.pose(route, distance, definitions[v.type], v.orientation)
    if not pos or not pose or vector.distance(pos, pose.position) > max_distance then
        return nil, "too_far"
    end
    local allowed, denied = authorized(route.positions[coordinate_index(route, distance)], g.owner, false)
    if not allowed then return nil, denied end
    if require_stationary then
        local occupied
        occupied, reason = passengers.check(g)
        if not occupied then return nil, reason end
        local ok
        ok, reason = live_guard(g, route, occupied)
        if not ok then return nil, reason end
    end
    return api.get_vehicle(id), table.copy(g)
end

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
    if not v or quarantine[g.id] or g.intent then return nil end
    return table.copy(v.cargo)
end

function api.change_fuel(id, amount, context, exact)
    if not integer(amount, -1000000000, 1000000000) then return 0, "invalid_count" end
    local v, reason = resource_guard(id, context)
    if not v then return 0, reason end
    local prop = definitions[v.type].propulsion
    if not prop then return 0, "no_propulsion" end
    local before = v.fuel
    local space = math.max(0, prop.capacity - before - math.ceil(v.fuel_credit))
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
    g.inventory_conflict = v.id
    quarantine[g.id] = "inventory_conflict"
    stopped(g, "recovery", "inventory_conflict")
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

function api.request_departure(id, target, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    local ok
    ok, reason = validate_group(g, route)
    if not ok then return nil, reason end
    if count(route_groups[route.id]) ~= 1 then return nil, "detached_group" end
    local v = propulsion(g)
    if not v then return nil, "no_propulsion" end
    if v.fuel == 0 and v.fuel_credit < 1e-10 then return nil, "out_of_fuel" end
    local goal = destination(g, route, target)
    if not goal or (goal - g.distance) * g.direction <= 1e-8 then return nil, "invalid_destination" end
    local occupants
    occupants, reason = passengers.check(g)
    if not occupants then return nil, reason end
    ok, reason = live_guard(g, route, occupants)
    if not ok and reason ~= "unavailable_map" and reason ~= "map_unavailable" and
            reason ~= "waiting_for_map" then return nil, reason end
    local old = table.copy(g)
    g.goal, g.state, g.reason = goal, "preparing", nil
    g.service_stop = nil
    ok, reason = commit()
    if not ok then store.groups[id] = old; return nil, reason end
    active[id] = {}
    return true
end

function api.request_reverse(id, context)
    local g = store.groups[id]
    local route, reason = group_guard(g, context, true)
    if not route then return nil, reason end
    local ok
    ok, reason = live_guard(g, route, passengers.occupants(g))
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
    if not active[id] then return true end
    if g.speed == 0 then
        stopped(g, "stopped")
    else
        g.service_stop, g.state = true, "braking"
    end
    return commit()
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

local function advance(id, dt)
    if failure then return end
    local g = store.groups[id]
    local route = store.routes[g.route]
    local held = route and routes.is_held(route.id)
    if held == "reservation_rebuilding" then return end
    if quarantine[id] or not route or g.revision ~= route.revision or not core.check_player_privs(g.owner, "interact")
            or held or g.intent or count(route_groups[g.route]) ~= 1 then
        stopped(g, "recovery", held or "route_unavailable")
        return
    end
    local occupied, reason = passengers.check(g)
    if not occupied then stopped(g, "recovery", reason); return end
    local v, p = propulsion(g)
    local goal = destination(g, route, g.goal)
    if not v or not goal then stopped(g, "recovery", "invalid_dispatch"); return end
    local read, checked, budget = reader_for(g), {}, {remaining = 40000}
    local left, right = extent(g)
    local ok
    ok, reason = verify(g, route, g.distance, g.distance, occupied, read, checked, budget, true)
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
        if remaining <= 1e-8 then stopped(g, "at_station"); return end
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
        target, cost, exhausted = fuel.affordable(route, g.vehicles, v, p, g.distance, target)
        if target == g.distance then stopped(g, "blocked", "out_of_fuel"); return end
        ok, reason = verify(g, route, g.distance, target, occupied, read, checked, budget, true)
        if not ok then
            if reason == "waiting_for_map" or reason == "pending" then
                g.speed, g.state, g.reason = 0, "preparing", "waiting_for_map"
            else
                stopped(g, "blocked", reason)
            end
            return
        end
        if external_conflict(route, g, g.distance, target) then stopped(g, "blocked", "external_object"); return end
        fuel.debit(v, cost)
        g.distance, g.speed, g.reason = target, new_speed, nil
        local braking = g.service_stop or new_speed < old_speed
        g.state = braking and "braking" or "moving"
        statistics.substeps = statistics.substeps + 1
        dirty = true
        if target == goal then stopped(g, "at_station"); return end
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
    if not v or quarantine[g.id] or g.intent ~= id or g.generation ~= intent.generation or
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
        if type(g) ~= "table" or g.id ~= id or type(g.route) ~= "string" or type(g.vehicles) ~= "table"
                or (g.rider_access ~= nil and type(g.rider_access) ~= "table") then
            failure = "invalid_store"
            return
        end
        local ok, reason = validate_group(g, store.routes[g.route])
        if not ok then quarantine[id] = reason end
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
        route_groups[g.route] = route_groups[g.route] or {}
        route_groups[g.route][id] = true
        for _, v in ipairs(g.vehicles) do
            if type(v) ~= "table" or type(v.id) ~= "string" then
                failure = "invalid_store"
                return
            end
            local prior = memberships[v.id]
            if prior then quarantine[id], quarantine[prior] = "duplicate_vehicle", "duplicate_vehicle" end
            memberships[v.id] = id
            if type(conflict) == "table" and conflict.vehicle == v.id then
                quarantine[id] = quarantine[id] or "inventory_conflict"
            end
            v.cargo = v.cargo or {}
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
    for name, ticket in pairs(store.tickets) do
        if type(ticket) ~= "table" or ticket.player ~= name or type(ticket.consist) ~= "string"
                or type(ticket.anchor) ~= "table" or not finite(ticket.distance, 0, 24000)
                or type(ticket.route) ~= "string" or type(ticket.vehicle) ~= "string" or type(ticket.seat) ~= "string"
                or not integer(ticket.generation, 1, 2^52) or not integer(ticket.revision, 1, 2^52) then
            failure = "invalid_store"
            return
        end
        for _, axis in ipairs({"x", "y", "z"}) do
            if not finite(ticket.anchor[axis], -30915, 30915) then failure = "invalid_store"; return end
        end
        if ticket.standing_box then
            if type(ticket.standing_box) ~= "table" then failure = "invalid_store"; return end
            for i = 1, 6 do
                if not finite(ticket.standing_box[i], -2, 2) then failure = "invalid_store"; return end
            end
        end
    end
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
    for id, g in pairs(store.groups) do
        local was_running = not g.service_stop and (g.state == "moving" or g.state == "preparing" or g.state == "braking")
        g.speed = 0
        if quarantine[id] or g.intent or ticket_for_group(g) then
            stopped(g, "recovery", quarantine[id] or (g.intent and "ambiguous_transaction") or "passenger_recovery")
        elseif was_running then
            g.state = "preparing"
            active[id] = {}
        elseif g.service_stop then
            g.state, g.service_stop = "stopped", nil
        end
    end
end
core.register_on_mods_loaded(restore)

local elapsed, checkpoint_time, sim_time, last = 0, 0, 0, ""
local visible_time = 0
core.register_globalstep(function(dt)
    if failure or not frozen then return end
    elapsed = elapsed + dt
    if elapsed < .05 then return end
    sim_time = sim_time + elapsed
    checkpoint_time, visible_time = checkpoint_time + elapsed, visible_time + elapsed
    elapsed = 0
    local started = core.get_us_time()
    routes.step()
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
            advance(id, run_dt)
            if core.get_us_time() - started > 16000 then break end
        end
    end
    passengers.step(visible_time >= .2, quarantine)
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
    copy.entity_count = passengers.entity_count()
    copy.failure = failure
    return copy
end
