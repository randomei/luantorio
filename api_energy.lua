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

local saved = storage:get_string("energy_grids")
if saved ~= "" then energy.grids = core.parse_json(saved) or {} end
energy.next_id = math.max(1, storage:get_int("energy_next_id"))
for id, grid in pairs(energy.grids) do
    for _, list in pairs(role_lists) do grid[list] = grid[list] or {} end
    energy.next_id = math.max(energy.next_id, (tonumber(id:match("^grid_(%d+)$")) or 0) + 1)
end

local function save()
    storage:set_string("energy_grids", core.write_json(energy.grids))
    storage:set_int("energy_next_id", energy.next_id)
end

function energy.register_node(name, spec)
    energy.nodes[name] = spec
end

local function topology_spec(pos)
    local node = core.get_node(pos)
    if node.name == "ignore" then
        core.load_area(pos)
        node = core.get_node(pos)
    end
    return energy.nodes[node.name]
end

local function rebuild(start_pos, visited)
    local start = topology_spec(start_pos)
    if not start then return nil end

    local id = "grid_" .. energy.next_id
    energy.next_id = energy.next_id + 1
    local grid = {
        id = id, tier = start.tier,
        generators = {}, consumers = {}, storages = {}, cable_count = 0,
        last_supply = 0, last_demand = 0, satisfaction = 1,
        total_stored = 0, total_storage_cap = 0,
    }
    local queue = {{pos = start_pos, spec = start}}
    local checked = {[core.hash_node_position(start_pos)] = true}
    local head = 1
    while head <= #queue do
        local entry = queue[head]
        head = head + 1
        local pos = entry.pos
        if visited then visited[core.hash_node_position(pos)] = true end
        local meta = core.get_meta(pos)
        energy.grids[meta:get_string("energy_grid_id")] = nil
        meta:set_string("energy_grid_id", id)
        local list = role_lists[entry.spec.role]
        if list then
            table.insert(grid[list], pos)
        else
            grid.cable_count = grid.cable_count + 1
        end

        for _, dir in ipairs(directions) do
            local neighbor = vector.add(pos, dir)
            local hash = core.hash_node_position(neighbor)
            if not checked[hash] then
                checked[hash] = true
                local spec = topology_spec(neighbor)
                if spec and spec.tier == grid.tier then
                    queue[#queue + 1] = {pos = neighbor, spec = spec}
                end
            end
        end
    end
    energy.grids[id] = grid
    return id
end

function energy.rebuild_grid_at(pos, visited)
    local id = rebuild(pos, visited)
    if id then save() end
    return id
end

function energy.on_node_placed(pos)
    return energy.rebuild_grid_at(pos)
end

function energy.on_node_removed(pos, oldmetadata)
    local old = oldmetadata or {}
    local id = old.energy_grid_id or (old.fields and old.fields.energy_grid_id)
    if id and id ~= "" then energy.grids[id] = nil end
    local visited = {}
    for _, dir in ipairs(directions) do
        local neighbor = vector.add(pos, dir)
        if not visited[core.hash_node_position(neighbor)] then rebuild(neighbor, visited) end
    end
    save()
end

local function collect(grid, role)
    local entries, supply, demand, stored, capacity = {}, 0, 0, 0, 0
    for _, pos in ipairs(grid[role_lists[role]]) do
        local spec = energy.nodes[core.get_node(pos).name]
        if spec and spec.role == role and spec.tier == grid.tier then
            local meta = core.get_meta(pos)
            if meta:get_string("energy_grid_id") == grid.id then
                local amount = meta:get_int("energy")
                local offer = math.min(math.max(0, amount), math.floor(spec.max_output * TICK_SEC))
                local want = math.min(math.max(0, spec.capacity - amount), math.floor(spec.max_input * TICK_SEC))
                entries[#entries + 1] = {pos = pos, meta = meta, spec = spec, amount = amount, offer = offer, want = want, delta = 0}
                supply, demand = supply + offer, demand + want
                stored, capacity = stored + amount, capacity + spec.capacity
            end
        end
    end
    return entries, supply, demand, stored, capacity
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

local function balance(grid)
    local generators, supply = collect(grid, "generator")
    local consumers, _, demand = collect(grid, "consumer")
    local batteries, discharge, charge, stored, capacity = collect(grid, "storage")
    if supply >= demand then
        local absorbed = math.min(supply - demand, charge)
        distribute(consumers, "want", demand, demand, 1)
        distribute(batteries, "want", absorbed, charge, 1)
        distribute(generators, "offer", demand + absorbed, supply, -1)
        grid.satisfaction = 1
        stored = stored + absorbed
    else
        local drawn = math.min(demand - supply, discharge)
        distribute(batteries, "offer", drawn, discharge, -1)
        distribute(generators, "offer", supply, supply, -1)
        distribute(consumers, "want", supply + drawn, demand, 1)
        grid.satisfaction = (supply + drawn) / demand
        stored = stored - drawn
    end
    grid.last_supply = supply / TICK_SEC
    grid.last_demand = demand / TICK_SEC
    grid.total_stored = stored
    grid.total_storage_cap = capacity

    for _, entries in ipairs({generators, consumers, batteries}) do
        for _, entry in ipairs(entries) do
            if entry.delta ~= 0 then entry.meta:set_int("energy", entry.amount + entry.delta) end
        end
    end
    for _, entry in ipairs(generators) do
        if entry.delta < 0 and entry.spec.on_energy_drawn then
            entry.spec.on_energy_drawn(entry.pos, -entry.delta)
        end
    end
    for _, entry in ipairs(consumers) do
        if entry.delta > 0 and entry.spec.on_energy_received then
            entry.spec.on_energy_received(entry.pos, entry.delta)
        end
    end
end

local elapsed = 0
core.register_globalstep(function(dtime)
    elapsed = elapsed + dtime
    while elapsed >= TICK_SEC do
        elapsed = elapsed - TICK_SEC
        for _, grid in pairs(energy.grids) do balance(grid) end
    end
end)
