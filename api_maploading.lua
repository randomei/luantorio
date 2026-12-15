local api = {}
luantorio.maploading = api

local size = core.MAP_BLOCKSIZE
local limit = math.min(1024, math.max(1, tonumber(core.settings:get("luantorio_maploading_max_blocks")) or 64))
local per_cycle = math.min(32, math.max(1, math.floor(tonumber(core.settings:get("luantorio_maploading_acquisitions_per_cycle")) or 4)))
local retry = math.max(1, tonumber(core.settings:get("luantorio_maploading_retry_interval")) or 5)
local blocks, owners, queue, services = {}, {}, {}, {}
local active, owner_count, group = 0, 0, nil
local bound = math.min(30912, tonumber(core.get_mapgen_setting("mapgen_limit")) or 30912)

function api.valid_position(pos)
    if type(pos) ~= "table" then return false end
    for _, axis in ipairs({"x", "y", "z"}) do
        local n = pos[axis]
        if type(n) ~= "number" or n % 1 ~= 0 or math.abs(n) > bound then return false end
    end
    return true
end

function api.block(pos)
    local x, y, z = math.floor(pos.x / size), math.floor(pos.y / size), math.floor(pos.z / size)
    return core.hash_node_position(vector.new(x, y, z)), vector.new(x * size, y * size, z * size)
end

function api.is_ready(pos)
    local node = core.get_node_or_nil(pos)
    return node and node.name ~= "ignore" and core.compare_block_status(pos, "active") == true
end

-- Engine activation may queue a missing block. Admit only complete resident
-- node data after the disk-only load, and never call emerge_area.
local function probe(pos)
    core.load_area(pos)
    local node = core.get_node_or_nil(pos)
    if not node or node.name == "ignore" then return false end
    return #core.find_nodes_in_area(pos, vector.offset(pos, size-1, size-1, size-1), {"ignore"}) == 0
end

local function free(owner, key)
    local block = blocks[key]
    if not block or not block.owners[owner] then return end
    block.owners[owner] = nil
    owners[owner].held[key] = nil
    if not next(block.owners) then
        core.forceload_free_block(block.pos, true)
        blocks[key], active = nil, active - 1
    end
end

function api.has_lease(owner, pos)
    return owners[owner] and owners[owner].held[api.block(pos)] == true
end

function api.release(owner, pos)
    local state = owners[owner]
    if not state or not api.valid_position(pos) then return end
    local key = api.block(pos)
    local keep = {}
    for id, p in pairs(state.desired) do if id ~= key then keep[#keep+1] = p end end
    return api.request(owner, keep)
end

function api.release_all(owner)
    local state = owners[owner]
    if not state then return end
    for key in pairs(state.held) do free(owner, key) end
    owners[owner] = nil
    owner_count = owner_count - 1
    for i = #queue, 1, -1 do
        if queue[i] == owner then table.remove(queue, i) end
    end
    if group == owner then group = nil end
end

-- A request replaces the owner's complete desired lease set. Stationary
-- groups are admitted serially, so incomplete groups cannot deadlock.
function api.request(owner, positions, ahead)
    if type(owner) ~= "string" or owner == "" or #owner > 256 then return "invalid_owner" end
    if type(positions) ~= "table" or (ahead ~= nil and not api.valid_position(ahead)) then
        return "invalid_position"
    end
    local desired, order = {}, {}
    for _, pos in ipairs(positions) do
        if not api.valid_position(pos) then return "invalid_position" end
        local key, origin = api.block(pos)
        if not desired[key] then
            desired[key] = origin
            order[#order+1] = key
        end
    end
    if #order > 9 then return "limit_reached" end
    table.sort(order)
    local extra = ahead and api.block(ahead)
    local signature = table.concat(order, ",") .. ":" .. tostring(extra)
    local state = owners[owner]
    if not state then
        if owner_count >= 256 then return "limit_reached" end
        state = {held = {}}
        owners[owner] = state
        owner_count = owner_count + 1
    end
    if state.signature ~= signature then
        if group == owner then
            for key in pairs(state.staged) do free(owner, key) end
            group = nil
        end
        for key in pairs(state.held) do if not desired[key] then free(owner, key) end end
        state.signature, state.desired, state.order = signature, desired, order
        state.ahead = extra and not desired[extra] and select(2, api.block(ahead)) or nil
        state.cursor, state.status, state.retry_at, state.staged = 1, "pending", 0, {}
    end
    if not state.queued and state.status ~= "ready" then
        state.queued = true
        queue[#queue+1] = owner
    end
    return state.status
end

function api.preload(owner, pos)
    local state = owners[owner]
    local positions = {}
    for _, p in pairs(state and state.desired or {}) do positions[#positions+1] = p end
    return api.request(owner, positions, pos)
end

function api.acquire(owner, pos)
    if not api.valid_position(pos) then return "invalid_position" end
    local positions = {pos}
    for _, p in pairs(owners[owner] and owners[owner].desired or {}) do positions[#positions+1] = p end
    return api.request(owner, positions)
end

function api.get_statistics(owner)
    local state = owners[owner]
    local count = 0
    for _ in pairs(state and state.held or {}) do count = count + 1 end
    return {active = active, held = count, maximum = limit, pending = #queue, status = state and state.status}
end

local function fail(owner, state, reason, now)
    for key in pairs(state.staged) do free(owner, key) end
    state.cursor, state.staged, state.status, state.retry_at = 1, {}, reason, now + retry * 1000000
    group = nil
end

local function advance(owner, state, budget, now)
    if state.cursor == 1 then
        local needed = active
        for key in pairs(state.desired) do if not blocks[key] then needed = needed + 1 end end
        if needed > limit then fail(owner, state, "limit_reached", now); return budget end
    end
    while state.order[state.cursor] and budget > 0 do
        local key = state.order[state.cursor]
        local pos = state.desired[key]
        local block = blocks[key]
        if not block then
            budget = budget - 1
            if not probe(pos) then fail(owner, state, "not_generated", now); return budget end
            if not core.forceload_block(pos, true) then fail(owner, state, "engine_refused", now); return budget end
            block = {pos = pos, owners = {}}
            blocks[key], active = block, active + 1
        end
        if not state.held[key] then
            block.owners[owner], state.held[key], state.staged[key] = true, true, true
        end
        state.cursor = state.cursor + 1
    end
    if state.order[state.cursor] then return budget end
    if state.ahead and budget > 0 then
        probe(state.ahead)
        state.ahead = nil
        budget = budget - 1
    end
    if not state.ahead then
        state.status, state.staged, group = "ready", {}, nil
    end
    return budget
end

function api.register_service(callback)
    services[#services+1] = callback
end

local discovery_budget, cycle_number = 0, 0
local data_owners, data_queue = {}, {}
local data_pending, data_loads = 0, 0

function api.cancel_data(owner)
    if not data_owners[owner] then return end
    data_owners[owner] = nil
    for i = #data_queue, 1, -1 do
        if data_queue[i] == owner then table.remove(data_queue, i) end
    end
    data_pending = data_pending - 1
end

-- A data request never takes an activation lease. Check the actual target
-- node even when a previous request for its block has already been serviced.
function api.request_data(owner, pos)
    if type(owner) ~= "string" or owner == "" or #owner > 256 or not api.valid_position(pos) then
        return "invalid_position"
    end
    local node = core.get_node_or_nil(pos)
    if node and node.name ~= "ignore" then return "readable" end
    local key, origin = api.block(pos)
    local state = data_owners[owner]
    if state then
        if state.key == key or state.status == "pending" then return state.key == key and state.status or "pending" end
        api.cancel_data(owner)
    end
    if data_pending == 256 then return "limit_reached" end
    data_owners[owner] = {key = key, pos = origin, status = "pending"}
    data_pending = data_pending + 1
    data_queue[#data_queue + 1] = owner
    return "pending"
end

function api.get_data_statistics()
    return {pending = #data_queue, owners = data_pending, loads = data_loads}
end

local function service_data()
    local owner = table.remove(data_queue, 1)
    local state = data_owners[owner]
    core.load_area(state.pos)
    data_loads = data_loads + 1
    -- Let the caller inspect the target, including blocks with partial data.
    state.status = "unavailable"
    core.after(.25, function()
        if data_owners[owner] == state then api.cancel_data(owner) end
    end)
end

function api.discover(pos)
    if discovery_budget==0 or not api.valid_position(pos) then return false end
    discovery_budget=discovery_budget-1
    core.load_area(pos)
    return true
end

local function cycle()
    cycle_number=cycle_number+1
    local discovery_limit=(per_cycle>1 or #queue==0 or cycle_number%2==0) and 1 or 0
    discovery_budget=discovery_limit
    if discovery_budget > 0 and #data_queue > 0 and math.floor(cycle_number / 2) % 2 == 0 then
        service_data()
        discovery_budget = 0
    end
    for _, callback in ipairs(services) do
        local ok, err = pcall(callback)
        if not ok then core.log("error","[Luantorio] Maploading service failed: "..tostring(err)) end
    end
    if discovery_budget > 0 and #data_queue > 0 then
        service_data()
        discovery_budget = 0
    end
    local now, budget = core.get_us_time(), per_cycle-discovery_limit+discovery_budget
    discovery_budget=0
    for _ = 1, math.min(#queue, per_cycle * 2) do
        if budget == 0 then break end
        local owner = group or queue[1]
        local state = owners[owner]
        if not state then break end
        if now >= state.retry_at then
            group = owner
            budget = advance(owner, state, budget, now)
        end
        if group then break end
        for i, id in ipairs(queue) do
            if id == owner then table.remove(queue, i); break end
        end
        if state.status == "ready" then state.queued = false else queue[#queue+1] = owner end
    end
    while budget > 0 and #data_queue > 0 do
        service_data()
        budget = budget - 1
    end
    core.after(.25, cycle)
end
core.after(.25, cycle)
core.register_on_shutdown(function()
    for owner in pairs(owners) do api.release_all(owner) end
end)
