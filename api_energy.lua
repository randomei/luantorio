local energy = {nodes = {}, grids = {}, next_id = 1}
luantorio.energy = energy

local storage = core.get_mod_storage()
local TICK_SEC = 0.5
local directions = {
    vector.new(1, 0, 0), vector.new(-1, 0, 0),
    vector.new(0, 1, 0), vector.new(0, -1, 0),
    vector.new(0, 0, 1), vector.new(0, 0, -1),
}
local role_lists = {generator = "generators", consumer = "consumers", storage = "storages"}
local endpoints = {}
local after_cycle = {}
local transfers = {}
local generation, generation_periods = {}, {}
local quarantined = {}
energy.interval = TICK_SEC

local saved = storage:get_string("energy_grids")
if saved ~= "" then energy.grids = core.parse_json(saved) or {} end
energy.next_id = math.max(1, storage:get_int("energy_next_id"))
local retries = {}
for id, grid in pairs(energy.grids) do
    for _, list in pairs(role_lists) do grid[list] = grid[list] or {} end
    grid.id = id
    grid.last_supply, grid.last_demand, grid.satisfaction = 0, 0, 1
    grid.total_stored, grid.total_storage_cap = 0, 0
    energy.next_id = math.max(energy.next_id, (tonumber(id:match("^grid_(%d+)$")) or 0) + 1)
    if grid.blocked then retries[#retries + 1] = {positions = {}, previous = {id}, tier = grid.tier} end
end

local function save()
    local records = {}
    for id, grid in pairs(energy.grids) do
        records[id] = {
            id = id, tier = grid.tier, members = grid.members, blocked = grid.blocked,
            generators = grid.generators, consumers = grid.consumers, storages = grid.storages,
            cable_count = grid.cable_count,
        }
    end
    storage:set_string("energy_grids", core.write_json(records))
    storage:set_int("energy_next_id", energy.next_id)
end

function energy.register_node(name, spec)
    energy.nodes[name] = spec
end

function energy.register_endpoint(name, resolve)
    endpoints[name] = resolve
end

local function node_spec(pos, node, verification)
    local mb = luantorio.multiblock
    local resolve = endpoints[node.name] or (mb and endpoints[mb.base_node(node.name)])
    return resolve and resolve(pos, verification) or energy.nodes[node.name]
end

local function known_node(pos, load)
    local node = core.get_node_or_nil(pos)
    if (not node or node.name == "ignore") and load then
        core.load_area(pos)
        node = core.get_node_or_nil(pos)
    end
    if node and node.name ~= "ignore" then return node end
end

local function compatible(a, b, dir)
    return a and b and a.tier == b.tier
        and (not a.face or vector.equals(a.face, dir))
        and (not b.face or vector.equals(b.face, vector.multiply(dir, -1)))
end

function energy.get_neighbor(pos, direction)
    local neighbor = vector.add(pos, direction)
    local first, second = known_node(pos), known_node(neighbor)
    if not first or not second then return nil, "unavailable" end
    local a, b = node_spec(pos, first), node_spec(neighbor, second)
    if compatible(a, b, direction) then return neighbor end
    if a and b and a.tier ~= b.tier then return nil, "incompatible_tier" end
    return nil, "disconnected"
end

local hash = core.hash_node_position

local function rebuild(job, visited)
    local seeds, required, affected, probes, checked, components = {}, {}, {}, {}, {}, {}
    local missing = false
    for _, pos in ipairs(job.positions) do seeds[#seeds + 1] = pos end
    local function remember(id)
        local grid = energy.grids[id]
        if not grid or affected[id] or (job.tier and grid.tier ~= job.tier) then return end
        affected[id] = grid
        local lists = grid.members and {grid.members} or {grid.generators, grid.consumers, grid.storages}
        for _, list in ipairs(lists) do
            for _, pos in ipairs(list) do
                seeds[#seeds + 1] = pos
                required[hash(pos)] = true
            end
        end
    end
    for _, id in ipairs(job.previous) do remember(id) end

    local function probe(pos, key)
        if not probes[key] then
            local node = known_node(pos, true)
            local spec = node and node_spec(pos, node)
            if spec and job.tier and spec.tier ~= job.tier then spec = nil end
            probes[key] = {node = node, spec = spec, pos = pos}
        end
        return probes[key]
    end

    local seed = 1
    while seed <= #seeds do
        local pos = seeds[seed]
        seed = seed + 1
        local key = hash(pos)
        if not checked[key] then
            local entry = probe(pos, key)
            if not entry.node and required[key] then missing = true end
            if entry.node then remember(core.get_meta(pos):get_string("energy_grid_id")) end
            if entry.spec then
                local queue = {entry}
                components[#components + 1] = queue
                checked[key] = true
                local head = 1
                while head <= #queue do
                    local member = queue[head]
                    head = head + 1
                    remember(core.get_meta(member.pos):get_string("energy_grid_id"))
                    local mask = 0
                    for i, dir in ipairs(directions) do
                        if not member.spec.face or vector.equals(member.spec.face, dir) then
                            local neighbor = vector.add(member.pos, dir)
                            local next_key = hash(neighbor)
                            local next_entry = probe(neighbor, next_key)
                            if compatible(member.spec, next_entry.spec, dir) then
                                mask = mask + 2 ^ (i - 1)
                                if not checked[next_key] then
                                    checked[next_key] = true
                                    queue[#queue + 1] = next_entry
                                end
                            end
                        end
                    end
                    member.mask = mask
                end
            end
        end
    end

    if missing then
        for id, grid in pairs(affected) do
            grid.blocked = true
            if table.indexof(job.previous, id) == -1 then
                job.previous[#job.previous + 1] = id
            end
        end
        save()
        return false
    end
    if not next(affected) and #components == 0 then return true end

    for id in pairs(affected) do energy.grids[id] = nil end
    for _, entry in pairs(probes) do
        if entry.node and not entry.spec then
            local meta = core.get_meta(entry.pos)
            if affected[meta:get_string("energy_grid_id")] then meta:set_string("energy_grid_id", "") end
        end
    end
    for _, component in ipairs(components) do
        local id = "grid_" .. energy.next_id
        energy.next_id = energy.next_id + 1
        local grid = {
            id = id, tier = component[1].spec.tier, members = {},
            generators = {}, consumers = {}, storages = {}, cable_count = 0,
            last_supply = 0, last_demand = 0, satisfaction = 1, total_stored = 0, total_storage_cap = 0,
        }
        energy.grids[id] = grid
        for _, entry in ipairs(component) do
            local pos, spec = entry.pos, entry.spec
            grid.members[#grid.members + 1] = pos
            if visited then visited[hash(pos)] = true end
            core.get_meta(pos):set_string("energy_grid_id", id)
            local list = role_lists[spec.role]
            if list then
                grid[list][#grid[list] + 1] = pos
            else
                grid.cable_count = grid.cable_count + 1
                if spec.on_connections_changed then spec.on_connections_changed(pos, entry.mask) end
            end
        end
    end
    save()
    return true
end

local function rebuild_or_retry(positions, previous, visited, tier)
    local job = {positions = positions, previous = previous, tier = tier}
    if not rebuild(job, visited) then retries[#retries + 1] = job end
end

function energy.rebuild_grid_at(pos, visited)
    rebuild_or_retry({pos}, {}, visited)
    local grid = energy.get_grid(pos)
    return grid and not grid.blocked and grid.id or nil
end

function energy.on_node_placed(pos)
    return energy.rebuild_grid_at(pos)
end

-- A structure can change several endpoints together. The same connected
-- component is visited only once even when more than one affected face reaches it.
function energy.refresh_endpoints(changes)
    local queues = {}
    for _, change in ipairs(changes) do
        local tier = change.tier or 0
        local queue = queues[tier] or {positions = {}, previous = {}}
        queues[tier] = queue
        queue.positions[#queue.positions + 1] = change.pos
        if change.previous_id and change.previous_id ~= "" then
            queue.previous[#queue.previous + 1] = change.previous_id
        end
        for _, dir in ipairs(change.direction and {change.direction} or directions) do
            queue.positions[#queue.positions + 1] = vector.add(change.pos, dir)
        end
    end
    for tier, queue in pairs(queues) do
        rebuild_or_retry(queue.positions, queue.previous, nil, tier ~= 0 and tier or nil)
    end
end

function energy.refresh_endpoint(pos, previous_id)
    energy.refresh_endpoints({{pos = pos, previous_id = previous_id}})
end

function energy.on_node_removed(pos, oldmetadata)
    local old = oldmetadata or {}
    energy.refresh_endpoint(pos, old.energy_grid_id or (old.fields and old.fields.energy_grid_id))
end

local function resolve(grid, role, pos, verification)
    if grid.blocked or energy.grids[grid.id] ~= grid then return end
    local node = core.get_node_or_nil(pos)
    local spec = node and node_spec(pos, node, verification)
    if spec and spec.role == role and spec.tier == grid.tier
            and core.get_meta(pos):get_string("energy_grid_id") == grid.id then
        return spec, node
    end
end

local function snapshot(owners, pos, spec)
    local key = core.hash_node_position(pos)
    if quarantined[key] then return end
    local owner = owners[key]
    if not owner then
        local node = core.get_node_or_nil(pos)
        if not node or node.name == "ignore" then return end
        local meta = core.get_meta(pos)
        owner = {
            key = key, pos = pos, meta = meta, node = node, identity = spec.owner_id,
            initial = meta:get_int("energy"), capacity = spec.capacity, received = 0, drawn = 0,
        }
        owners[key] = owner
    end
    if owner.identity == spec.owner_id and owner.capacity == spec.capacity
            and owner.initial >= 0 and owner.initial <= owner.capacity then return owner end
end

local function collect(grid, role, owners, verification)
    local entries, supply, demand = {}, 0, 0
    for _, pos in ipairs(grid[role_lists[role]]) do
        local spec, node = resolve(grid, role, pos, verification)
        local owner = spec and snapshot(owners, spec.storage_pos or pos, spec)
        if owner then
            local offer = math.min(owner.initial - owner.drawn, math.floor(spec.max_output * TICK_SEC))
            local want = math.min(owner.capacity - owner.initial - owner.received, math.floor(spec.max_input * TICK_SEC))
            entries[#entries + 1] = {
                pos = pos, node = node, owner = owner, spec = spec, role = role, offer = offer, want = want, delta = 0,
            }
            supply, demand = supply + offer, demand + want
        end
    end
    return entries, supply, demand
end

local function distribute(entries, field, amount, total, sign)
    if amount == 0 then return end
    local remaining = amount
    for _, entry in ipairs(entries) do
        local share = math.floor(entry[field] * amount / total)
        entry.delta = sign * share
        remaining = remaining - share
    end
    for _, entry in ipairs(entries) do
        if remaining == 0 then break end
        if math.abs(entry.delta) < entry[field] then
            entry.delta = entry.delta + sign
            remaining = remaining - 1
        end
    end
end

local function allocate(grid, owners, verification)
    local generators, supply = collect(grid, "generator", owners, verification)
    local consumers, _, demand = collect(grid, "consumer", owners, verification)
    local batteries, discharge, charge = collect(grid, "storage", owners, verification)
    if supply >= demand then
        local absorbed = math.min(supply - demand, charge)
        distribute(consumers, "want", demand, demand, 1)
        distribute(batteries, "want", absorbed, charge, 1)
        distribute(generators, "offer", demand + absorbed, supply, -1)
    else
        local drawn = math.min(demand - supply, discharge)
        distribute(batteries, "offer", drawn, discharge, -1)
        distribute(generators, "offer", supply, supply, -1)
        distribute(consumers, "want", supply + drawn, demand, 1)
    end
    return {
        grid = grid, groups = {generators, consumers, batteries}, supply = supply, demand = demand, discharge = discharge,
        entries = {}, reservations = {},
    }
end

local function reserve(plan)
    for _, entries in ipairs(plan.groups) do
        for _, entry in ipairs(entries) do
            if entry.delta ~= 0 then
                local owner = entry.owner
                local budget = plan.reservations[owner] or {received = 0, drawn = 0}
                budget.received = budget.received + math.max(0, entry.delta)
                budget.drawn = budget.drawn + math.max(0, -entry.delta)
                plan.reservations[owner] = budget
                plan.entries[#plan.entries + 1] = entry
            end
        end
    end
    for owner, budget in pairs(plan.reservations) do
        if owner.received + budget.received > owner.capacity - owner.initial
                or owner.drawn + budget.drawn > owner.initial then
            core.log("warning", "[Luantorio] Conflicting energy reservations on " .. plan.grid.id
                .. " at " .. core.pos_to_string(owner.pos))
            return false
        end
    end
    for owner, budget in pairs(plan.reservations) do
        owner.received = owner.received + budget.received
        owner.drawn = owner.drawn + budget.drawn
    end
    return true
end

local function cancel(plan)
    for owner, budget in pairs(plan.reservations) do
        owner.received = owner.received - budget.received
        owner.drawn = owner.drawn - budget.drawn
    end
end

local function unchanged(a, b)
    return a and b and a.name == b.name and a.param2 == b.param2
end

local function same_face(a, b)
    return a == b or (a and b and vector.equals(a, b))
end

local function validate(plan, verification)
    for _, entry in ipairs(plan.entries) do
        local spec, node = resolve(plan.grid, entry.role, entry.pos, verification)
        local owner, before = entry.owner, entry.spec
        if not unchanged(node, entry.node) or spec.binding_id ~= before.binding_id
                or spec.owner_id ~= owner.identity or spec.capacity ~= owner.capacity
                or spec.max_input ~= before.max_input or spec.max_output ~= before.max_output
                or not same_face(spec.face, before.face)
                or not vector.equals(spec.storage_pos or entry.pos, owner.pos)
                or not unchanged(core.get_node_or_nil(owner.pos), owner.node)
                or owner.meta:get_int("energy") ~= owner.initial then return false end
    end
    return true
end

local function commit(owners)
    local changed = {}
    for _, owner in pairs(owners) do
        local final = owner.initial + owner.received - owner.drawn
        if (owner.received > 0 or owner.drawn > 0) and (final < 0 or final > owner.capacity
                or not unchanged(core.get_node_or_nil(owner.pos), owner.node)
                or owner.meta:get_int("energy") ~= owner.initial) then
            core.log("warning", "[Luantorio] Energy owner changed during allocation at " .. core.pos_to_string(owner.pos))
            return false
        end
        if final ~= owner.initial then changed[#changed + 1] = owner end
    end
    table.sort(changed, function(a, b) return a.key < b.key end)
    for index, owner in ipairs(changed) do
        local final = owner.initial + owner.received - owner.drawn
        local ok, err = pcall(owner.meta.set_int, owner.meta, "energy", final)
        if not ok or owner.meta:get_int("energy") ~= final then
            core.log("error", "[Luantorio] Energy commit failed at " .. core.pos_to_string(owner.pos)
                .. ": " .. tostring(err or "metadata write did not persist"))
            for i = index, 1, -1 do
                local entry = changed[i]
                local restored = pcall(entry.meta.set_int, entry.meta, "energy", entry.initial)
                if not restored or entry.meta:get_int("energy") ~= entry.initial then
                    quarantined[entry.key] = true
                    core.log("error", "[Luantorio] Energy buffer quarantined at " .. core.pos_to_string(entry.pos))
                end
            end
            return false
        end
    end
    return true
end

local function update_statistics(plan, applied)
    local grid = plan.grid
    local supplied, demand_met, imported = 0, 0, 0
    local generators, consumers, storages, inputs, outputs = 0, 0, 0, 0, 0
    local stored, capacity, counted = 0, 0, {}
    for _, entries in ipairs(plan.groups) do
        for _, entry in ipairs(entries) do
            local owner = entry.owner
            local delta = applied and entry.delta or 0
            if applied then
                transfers[core.hash_node_position(entry.pos)] = {grid = grid.id, rate = delta / TICK_SEC}
            end
            if entry.spec.transformer then
                if entry.role == "consumer" then inputs = inputs + 1 else outputs = outputs + 1 end
                imported = imported + math.max(0, -delta)
            elseif entry.role == "generator" then
                generators = generators + 1
            elseif entry.role == "consumer" then
                consumers = consumers + 1
            else
                storages = storages + 1
            end
            if entry.role == "storage" and not counted[owner] then
                counted[owner] = true
                stored, capacity = stored + owner.meta:get_int("energy"), capacity + owner.capacity
            end
            supplied = supplied + math.max(0, -delta)
            if entry.role == "consumer" then demand_met = demand_met + delta end
        end
    end
    grid.last_supply, grid.last_demand = plan.supply / TICK_SEC, plan.demand / TICK_SEC
    grid.last_storage_supply, grid.last_generation = plan.discharge / TICK_SEC, 0
    grid.last_allocated, grid.last_transformer_supply = supplied / TICK_SEC, imported / TICK_SEC
    grid.satisfaction = plan.demand == 0 and 1 or demand_met / plan.demand
    grid.total_stored, grid.total_storage_cap = stored, capacity
    grid.generator_count, grid.consumer_count, grid.storage_count = generators, consumers, storages
    grid.transformer_inputs, grid.transformer_outputs = inputs, outputs
end

local function notify(entry)
    local event
    if entry.delta > 0 then event = entry.spec.on_energy_received else event = entry.spec.on_energy_drawn end
    if event then
        local ok, err = pcall(event, entry.owner.pos, math.abs(entry.delta))
        if not ok then core.log("error", "[Luantorio] Energy notification failed: " .. tostring(err)) end
    end
end

function energy.get_grid(pos)
    local grid = energy.grids[core.get_meta(pos):get_string("energy_grid_id")]
    local node = core.get_node_or_nil(pos)
    local spec = node and node_spec(pos, node)
    if grid and spec and grid.tier == spec.tier then return grid end
end

-- Rates are signed: positive into the participant and negative out of it.
function energy.get_transfer_rate(pos)
    local last = transfers[core.hash_node_position(pos)]
    local grid = last and energy.get_grid(pos)
    return grid and not grid.blocked and grid.id == last.grid and last.rate or 0
end

function energy.register_after_cycle(callback)
    after_cycle[#after_cycle + 1] = callback
end

function energy.report_generation(pos, amount, interval)
    if type(amount) ~= "number" or amount <= 0 or amount % 1 ~= 0 then return end
    local key = hash(pos)
    if interval then
        assert(type(interval) == "number" and interval >= TICK_SEC and interval <= 60
            and interval % TICK_SEC == 0, "Expected a generation reporting interval in grid ticks")
        generation_periods[key] = {pos = vector.copy(pos), rate = amount / interval, remaining = interval}
        return
    end
    local reported = generation[key] or {pos = vector.copy(pos), amount = 0}
    reported.amount = reported.amount + amount
    generation[key] = reported
end

function energy.clear_generation(pos)
    local key = hash(pos)
    generation[key], generation_periods[key] = nil, nil
end

local function cycle()
    local start = core.get_us_time()
    local ids, plans, owners, planning, checking = {}, {}, {}, {}, {}
    for id in pairs(energy.grids) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local grid = energy.grids[id]
        if grid then
            local plan = allocate(grid, owners, planning)
            plan.accepted = reserve(plan)
            plans[#plans + 1] = plan
        end
    end
    -- No resource has been changed. Cancel complete grid allocations when a
    -- participant changed, so neither end can observe a one-sided transfer.
    for _, plan in ipairs(plans) do
        if plan.accepted and not validate(plan, checking) then
            cancel(plan)
            plan.accepted = false
        end
    end
    local committed = commit(owners)
    transfers = {}
    for _, plan in ipairs(plans) do update_statistics(plan, committed and plan.accepted) end
    for _, reported in pairs(generation) do
        local grid = energy.get_grid(reported.pos)
        if grid and not grid.blocked then
            grid.last_generation = (grid.last_generation or 0) + reported.amount / TICK_SEC
        end
    end
    generation = {}
    for key, sample in pairs(generation_periods) do
        local grid = energy.get_grid(sample.pos)
        if grid and not grid.blocked then
            grid.last_generation = (grid.last_generation or 0) + sample.rate
        end
        sample.remaining = sample.remaining - TICK_SEC
        if sample.remaining <= 0 then generation_periods[key] = nil end
    end
    if committed then
        for _, plan in ipairs(plans) do
            if plan.accepted then
                for _, entry in ipairs(plan.entries) do notify(entry) end
            end
        end
    end
    energy.last_cycle_us = core.get_us_time() - start
    for _, callback in ipairs(after_cycle) do
        local ok, err = pcall(callback)
        if not ok then core.log("error", "[Luantorio] Energy cycle listener failed: " .. tostring(err)) end
    end
end

local elapsed = 0
local retry_elapsed = 0
core.register_globalstep(function(dtime)
    if #retries > 0 then
        retry_elapsed = retry_elapsed + dtime
        if retry_elapsed >= 2 then
            retry_elapsed = 0
            local job = table.remove(retries, 1)
            if not rebuild(job) then retries[#retries + 1] = job end
        end
    end
    elapsed = elapsed + dtime
    while elapsed >= TICK_SEC do
        elapsed = elapsed - TICK_SEC
        cycle()
    end
end)
