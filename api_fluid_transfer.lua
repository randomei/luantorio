local fluid, network = luantorio.fluids, luantorio.fluid_network
local transfer = {interval = 0.5}
luantorio.fluid_transfer = transfer

local hash = core.hash_node_position
local devices, snapshots, credit, totals, device_totals = {}, {}, {}, {}, {}
local dormant, dormant_index, dormant_cursor = {}, {}, 0
local epoch, cursor = 0, 0

function transfer.budget(rate)
    return math.floor(rate / 2) + (epoch % 2 == 0 and rate % 2 or 0)
end

local function snapshot(resource)
    local result = snapshots[resource.key]
    if not result then
        result = {
            fluid_id = resource.fluid_id, amount = resource.amount, free = resource.capacity - resource.amount,
            input = transfer.budget(resource.max_input), output = transfer.budget(resource.max_output),
            received = 0, sent = 0, incoming_fluid = resource.fluid_id,
        }
        snapshots[resource.key] = result
    end
    return result
end

function transfer.allowance(resource, dir, id)
    local state = snapshot(resource)
    if dir == "input" then
        if state.incoming_fluid and state.incoming_fluid ~= id then return 0 end
        return math.max(0, math.min(state.free, state.input) - state.received)
    end
    if state.fluid_id ~= resource.fluid_id then return 0 end
    return math.max(0, math.min(state.amount, state.output) - state.sent)
end

function transfer.account(resource, dir, amount, id)
    local state = snapshot(resource)
    local key = resource.rate_key or resource.key
    local data = totals[key] or {input = 0, output = 0}
    totals[key] = data
    data[dir] = data[dir] + amount
    if dir == "input" then
        state.received = state.received + amount
        state.incoming_fluid = id
    else
        state.sent = state.sent + amount
    end
end

function transfer.statistics(key)
    local data = totals[key]
    return {input = data and data.input / transfer.interval or 0, output = data and data.output / transfer.interval or 0}
end

function transfer.device_statistics(pos)
    local data = device_totals[hash(pos)] or {}
    return {
        production = (data.production or 0) / transfer.interval,
        throughput = (data.throughput or 0) / transfer.interval,
        energy = (data.energy or 0) / transfer.interval,
        fluid_id = data.fluid_id,
    }
end

local function remove_dormant(key)
    local index = dormant_index[key]
    if not index then return end
    local last = table.remove(dormant)
    if index <= #dormant then
        dormant[index] = last
        dormant_index[hash(last)] = index
    end
    dormant_index[key] = nil
end

function transfer.touch(pos)
    local key = hash(pos)
    remove_dormant(key)
    devices[key] = vector.copy(pos)
    network.refresh_endpoint(pos)
end

function transfer.forget(pos)
    local key = hash(pos)
    devices[key] = nil
    remove_dormant(key)
    core.after(0, network.refresh_endpoint, vector.copy(pos))
end

local function evaluate(ref, mode)
    local resource = fluid.resolve(ref)
    if not resource or resource.state ~= "ready" then return end
    if mode == "output" and resource.direction == "fluid_input" then return end
    if mode == "input" and resource.direction == "fluid_output" then return end
    if ref.kind == "node" and not core.compare_block_status(resource.pos, "active") then return end
    return resource
end

local function request(pos, uid, def, request, i)
    if type(request) ~= "table" or not fluid.integer(request.limit, 1, 2000) then return end
    local destination
    if def.commit_intake and not request.production then
        destination = def.intake_space(pos, request.target)
    else
        destination = evaluate(request.target, "input")
    end
    if not destination then return end
    local source, id, demand
    if request.production then
        if request.target.kind ~= "node" or request.target.port
                or not vector.equals(request.target.pos, pos) then return end
        id = request.fluid_id
        demand = math.min(request.limit, fluid.space(destination, id), snapshot(destination).free)
    else
        source = evaluate(request.source, "output")
        if not source or source.key == destination.key then return end
        id = source.fluid_id
        demand = math.min(request.limit, fluid.available(source, id), fluid.space(destination, id),
            transfer.allowance(source, "output"), transfer.allowance(destination, "input", id))
    end
    if demand <= 0 then return end
    local energy_cost = request.energy_cost or 0
    if not fluid.integer(energy_cost, 0, 1000000) then return end
    local energy = energy_cost > 0 and math.floor(core.get_meta(pos):get_int("energy") / energy_cost) or demand
    demand = math.min(demand, energy)
    if demand <= 0 then return end
    return {
        key = uid .. ":" .. tostring(request.id or i) .. ":" .. (source and source.key or "production")
            .. ":" .. destination.key .. ":" .. id,
        pos = pos, uid = uid, def = def,
        source = source, target = destination, source_ref = request.source, target_ref = request.target,
        id = id, demand = demand, granted = 0, production = request.production, cost = energy_cost,
    }
end

local function collect()
    local requests = {}
    local keys = {}
    for key in pairs(devices) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local pos = devices[key]
        local def, node = fluid.endpoint(pos, true)
        if def then
            local uid = fluid.identity(pos)
            local ok, offered = pcall(def.requests, pos, node)
            if ok and type(offered) == "table" then
                for i, intent in ipairs(offered) do
                    local entry = request(pos, uid, def, intent, i)
                    if entry then requests[#requests + 1] = entry end
                end
            elseif not ok then
                core.log("error", "[Luantorio] Fluid endpoint failed: " .. tostring(offered))
            end
        else
            devices[key] = nil
            if not node or node.name == "ignore" then
                dormant[#dormant + 1] = pos
                dormant_index[key] = #dormant
            end
        end
    end
    return requests
end

local function reactivate()
    for _ = 1, math.min(64, #dormant) do
        if #dormant == 0 then break end
        dormant_cursor = dormant_cursor % #dormant + 1
        local pos = dormant[dormant_cursor]
        local def, node = fluid.endpoint(pos, true)
        if def then
            transfer.touch(pos)
        elseif node and node.name ~= "ignore" then
            remove_dormant(hash(pos))
        end
    end
end

local function allocate(requests)
    local incoming, outgoing, free, device_energy, selected, sent, received, production = {}, {}, {}, {}, {}, {}, {}, {}
    local device_available = {}
    local seen = {}
    for _, entry in ipairs(requests) do
        local b, a = entry.target.key, entry.source and entry.source.key
        if a then outgoing[a] = (outgoing[a] or 0) + entry.demand end
        local group = entry.production and b .. ":production" or b
        incoming[group] = (incoming[group] or 0) + entry.demand
        free[b] = snapshot(entry.target).free
        if entry.cost > 0 and not device_energy[entry.uid] then
            device_energy[entry.uid] = core.get_meta(entry.pos):get_int("energy")
        end
        if entry.def.max_transfer and device_available[entry.uid] == nil then
            device_available[entry.uid] = transfer.budget(entry.def.max_transfer)
        end
    end
    local function cap(entry)
        local b = entry.target.key
        if entry.production then return free[b] end
        return transfer.allowance(entry.target, "input", entry.id)
    end
    for i, entry in ipairs(requests) do
        local b = entry.target.key
        local group = entry.production and b .. ":production" or b
        local ideal = math.min(entry.demand, entry.demand * cap(entry) / incoming[group])
        if entry.source then
            local a = entry.source.key
            ideal = math.min(ideal, entry.demand * transfer.allowance(entry.source, "output") / outgoing[a])
        end
        local prior = credit[entry.key] or 0
        entry.score = math.max(-16, math.min(16, prior + ideal))
        entry.order = (i - 1 - cursor) % #requests
        seen[entry.key] = entry
    end
    local heap = {}
    local function higher(a, b)
        if a.score == b.score then return a.order < b.order end
        return a.score > b.score
    end
    local function push(entry)
        local at = #heap + 1
        while at > 1 do
            local parent = math.floor(at / 2)
            if not higher(entry, heap[parent]) then break end
            heap[at] = heap[parent]
            at = parent
        end
        heap[at] = entry
    end
    local function pop()
        local result = heap[1]
        local last = table.remove(heap)
        if #heap == 0 then return result end
        local at = 1
        while at * 2 <= #heap do
            local child = at * 2
            if heap[child + 1] and higher(heap[child + 1], heap[child]) then child = child + 1 end
            if not higher(heap[child], last) then break end
            heap[at] = heap[child]
            at = child
        end
        heap[at] = last
        return result
    end
    for _, entry in ipairs(requests) do push(entry) end
    -- Re-rank after each integer grant using proportional debt and deterministic tie breaks.
    while #heap > 0 do
        local entry = pop()
        local b, a = entry.target.key, entry.source and entry.source.key
        local used = entry.production and (production[b] or 0) or (received[b] or 0)
        if free[b] > 0 and used < cap(entry) and (not selected[b] or selected[b] == entry.id)
                and (not a or (sent[a] or 0) < transfer.allowance(entry.source, "output"))
                and (not device_available[entry.uid] or device_available[entry.uid] > 0)
                and (entry.cost == 0 or device_energy[entry.uid] >= entry.cost) then
            selected[b] = entry.id
            free[b] = free[b] - 1
            if entry.production then production[b] = used + 1 else received[b] = used + 1 end
            if a then sent[a] = (sent[a] or 0) + 1 end
            if entry.cost > 0 then device_energy[entry.uid] = device_energy[entry.uid] - entry.cost end
            if device_available[entry.uid] then device_available[entry.uid] = device_available[entry.uid] - 1 end
            entry.granted = entry.granted + 1
            entry.score = entry.score - 1
            if entry.granted < entry.demand then push(entry) end
        end
    end
    local updated = {}
    for key, entry in pairs(seen) do updated[key] = math.max(-16, math.min(16, entry.score)) end
    credit = updated
    if #requests > 0 then cursor = (cursor + 1) % #requests else cursor = 0 end
end

local function commit(entry)
    if entry.granted == 0 then return end
    local def, node = fluid.endpoint(entry.pos, true)
    if def ~= entry.def or fluid.identity(entry.pos) ~= entry.uid then return end
    if def.validate then
        local ok, allowed = pcall(def.validate, entry.pos, node, entry.production)
        if not ok then core.log("error", "[Luantorio] Fluid endpoint validation failed: " .. tostring(allowed)) end
        if not ok or not allowed then return end
    end
    local meta = core.get_meta(entry.pos)
    local amount = entry.granted
    if entry.cost > 0 then amount = math.min(amount, math.floor(meta:get_int("energy") / entry.cost)) end
    local actual
    if def.commit_intake and not entry.production then
        local source = evaluate(entry.source_ref, "output")
        local target = def.intake_space(entry.pos, entry.target_ref)
        if not source or not target or source.fluid_id ~= entry.id then return end
        amount = math.min(amount, fluid.available(source, entry.id), fluid.space(target, entry.id),
            transfer.allowance(source, "output"), transfer.allowance(target, "input", entry.id))
        if amount <= 0 then return end
        actual = def.commit_intake(entry.pos, entry.source_ref, entry.target_ref, amount)
        if actual > 0 then
            transfer.account(source, "output", actual, entry.id)
            transfer.account(target, "input", actual, entry.id)
        end
    elseif entry.production then
        actual = amount - fluid.insert_ref(entry.target_ref, entry.id, amount, {kind = "internal"})
    else
        actual = fluid.transfer(entry.source_ref, entry.target_ref, amount)
    end
    if actual <= 0 then return end
    local spent = actual * entry.cost
    if spent > 0 then meta:set_int("energy", meta:get_int("energy") - spent) end
    local key = hash(entry.pos)
    local stats = device_totals[key] or {production = 0, throughput = 0, energy = 0}
    device_totals[key] = stats
    local field = entry.production and "production" or "throughput"
    stats[field] = stats[field] + actual
    stats.energy = stats.energy + spent
    stats.fluid_id = entry.id
end

local function cycle()
    epoch = epoch + 1
    snapshots, totals, device_totals = {}, {}, {}
    reactivate()
    local requests = collect()
    allocate(requests)
    -- Output snapshots are populated in collect before any resource is changed.
    for _, entry in ipairs(requests) do if not entry.production then commit(entry) end end
    for _, entry in ipairs(requests) do if entry.production then commit(entry) end end
end

local elapsed = 0
core.register_globalstep(function(dtime)
    elapsed = elapsed + dtime
    if elapsed < transfer.interval then return end
    elapsed = elapsed % transfer.interval
    cycle()
end)

core.register_lbm({
    name = "luantorio:activate_fluid_devices",
    nodenames = {"group:luantorio_fluid_endpoint"},
    run_at_every_load = true,
    action = function(pos) transfer.touch(pos) end,
})
