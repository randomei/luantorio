local fluid = luantorio.fluids
local network = {max_pipes = 1024}
luantorio.fluid_network = network

local hash, position = core.hash_node_position, core.get_position_from_hash
local directions = fluid.directions
local storage = core.get_mod_storage()
local pipes, families, records, owners, blocked = {}, {}, {}, {}, {}
local pending, retry, watched, watch_index, observed = {}, {}, {}, {}, {}
local retries, retry_head = {}, 1
local serial, revision = 0, 0
local dirty, incompatible_save = false, false
local version = 1
local save_key = "fluid_networks"
local conflict_key = "fluid_networks_checkpoint_conflict"
local checkpoint = storage:get_string(save_key)

function network.register_pipe(name, spec)
    assert(not pipes[name] and fluid.integer(spec.capacity, 1, 32768)
        and fluid.integer(spec.max_input) and fluid.integer(spec.max_output), "Invalid pipe definition")
    spec = table.copy(spec)
    spec.family = spec.family or name
    pipes[name] = spec
    families[spec.family] = spec
end

function network.is_pipe(name)
    return pipes[name] ~= nil
end

local function permits(spec, pos, dir, node)
    return not spec.connects or spec.connects(pos, dir, node)
end

local function compatible(a, p, a_node, b, q, b_node, dir)
    return a and b and permits(a, p, dir, a_node) and permits(b, q, vector.multiply(dir, -1), b_node)
end

local function unregister_watch(key)
    local idx = watch_index[key]
    if not idx then return end
    local last = table.remove(watched)
    if idx <= #watched then
        watched[idx] = last
        watch_index[last] = idx
    end
    watch_index[key] = nil
    observed[key] = nil
end

local function watch(key)
    if not watch_index[key] then
        watched[#watched + 1] = key
        watch_index[key] = #watched
    end
end

local function save()
    if incompatible_save then return nil, "recovery_required" end
    local encoded, count = {}, 0
    for id, record in pairs(records) do
        count = count + 1
        encoded[id] = {revision = record.revision, fluid_id = record.fluid_id, amount = record.amount,
            members = record.members, quarantined = record.quarantined or nil, intake = record.intake}
    end
    local ok, encoded_save = pcall(core.write_json, {
        version = version, serial = serial, revision = revision, count = count, networks = encoded,
    })
    if not ok or not encoded_save then return nil, "checkpoint_failed" end
    local written
    ok, written = pcall(storage.set_string, storage, save_key, encoded_save)
    if not ok or written == false then
        local read_ok, observed_save = pcall(storage.get_string, storage, save_key)
        if not read_ok or observed_save ~= encoded_save then
            if read_ok and observed_save == checkpoint then return nil, "checkpoint_failed" end
            incompatible_save = true
            for _, record in pairs(records) do record.state = "recovery_required" end
            pcall(storage.set_string, storage, conflict_key,
                core.sha1(checkpoint) .. ":" .. core.sha1(encoded_save))
            core.log("error", "[Luantorio] Fluid checkpoint needs reconciliation")
            return nil, "ambiguous_checkpoint"
        end
    end
    checkpoint = encoded_save
    dirty = false
    return true
end

local function index(record)
    record.capacity, record.max_input, record.max_output = 0, math.huge, math.huge
    record.boundary, record.member_types = {}, {}
    local members = {}
    for _, member in ipairs(record.members) do
        local key = member.key
        members[key] = true
        record.member_types[key] = member.family
        local spec = families[member.family]
        record.capacity = record.capacity + (spec and spec.capacity or member.capacity or 0)
        if spec then
            record.max_input = math.min(record.max_input, spec.max_input)
            record.max_output = math.min(record.max_output, spec.max_output)
        end
        owners[key] = owners[key] or record
        watch(key)
    end
    for _, member in ipairs(record.members) do
        local pos = position(member.key)
        for _, dir in ipairs(directions) do
            local neighbor = hash(vector.add(pos, dir))
            if not members[neighbor] then record.boundary[neighbor] = true end
        end
    end
    if record.max_input == math.huge then record.max_input, record.max_output = 0, 0 end
    record.endpoint_cache = nil
end

local function get_record(pos)
    local key = hash(pos)
    return owners[key] or blocked[key]
end

local function snapshot(record)
    if not record then return end
    return {
        id = record.id, revision = record.revision, fluid_id = record.fluid_id ~= "" and record.fluid_id or nil,
        amount = record.amount, capacity = record.capacity, max_input = record.max_input,
        max_output = record.max_output, state = record.state, diagnostic = record.diagnostic,
        pipe_count = #record.members,
    }
end

function network.get_network(pos)
    return snapshot(get_record(pos))
end

function network.get_network_by_id(id)
    return snapshot(records[id])
end

function network.get_members(id)
    local result = {}
    for i, member in ipairs(records[id] and records[id].members or {}) do result[i] = position(member.key) end
    return result
end

function network.ref(pos)
    local record = owners[hash(pos)]
    if record and record.state == "ready" and not record.intake_held then
        return {kind = "network", id = record.id, revision = record.revision}
    end
end

function network.resolve(ref)
    local record = records[ref.id]
    if incompatible_save or not record or record.revision ~= ref.revision
            or record.state ~= "ready" or record.intake_held then return end
    return {
        key = record.id .. ":" .. record.revision, rate_key = record.id,
        state = record.state, amount = record.amount,
        capacity = record.capacity, fluid_id = record.fluid_id ~= "" and record.fluid_id or nil,
        max_input = record.max_input, max_output = record.max_output,
        write = function(id, amount)
            record.fluid_id, record.amount = amount > 0 and id or "", amount
            dirty = true
        end,
    }
end

-- Debit and receipt live in the same fluid snapshot. Hold topology and all
-- other transfers until the railway has checkpointed the matching credit.
function network.station_intake_debit(intent)
    local ref = {id = intent.network, revision = intent.revision}
    local source = network.resolve(ref)
    if not source or source.fluid_id ~= "ethanol" or source.amount ~= intent.before
            or not fluid.integer(intent.liters, 1, source.amount) then return nil, "checkpoint_failed" end
    local record = records[ref.id]
    local previous, previous_dirty = record.intake, dirty
    record.intake = {id = intent.id, station = intent.station, after = intent.before - intent.liters}
    record.intake_held = true
    source.write("ethanol", record.intake.after)
    local ok, reason = save()
    if not ok and reason == "checkpoint_failed" then
        record.amount, record.fluid_id = intent.before, "ethanol"
        record.intake, record.intake_held, dirty = previous, nil, previous_dirty
    end
    return ok, reason
end

function network.station_intake_status(intent)
    local record = records[intent.network]
    if incompatible_save or not record or record.quarantined or record.revision ~= intent.revision then return end
    local receipt = record.intake
    if receipt and receipt.id == intent.id then
        if receipt.station ~= intent.station or receipt.after ~= intent.before - intent.liters then return end
        if record.amount == receipt.after and record.fluid_id == (receipt.after > 0 and "ethanol" or "") then
            return receipt.finished and "finished" or "debited"
        end
    elseif not record.intake_held then
        -- With this revision still present, any persisted debit would have
        -- its receipt. A pre-debit snapshot may also predate upstream inflow.
        return "unchanged"
    end
end

-- A finished source receipt can still have a live railway intent if the
-- last railway checkpoint was rejected. Restore that hold before any
-- map-driven network rebuild can replace the record and discard its proof.
function network.restore_station_intakes(pending)
    if incompatible_save then return end
    for _, record in pairs(records) do
        local receipt = record.intake
        if receipt and receipt.finished and not pending[receipt.id] then
            record.intake_held = nil
        end
    end
end

function network.finish_station_intake(intent)
    if network.station_intake_status(intent) ~= "debited" then return end
    local record = records[intent.network]
    record.intake.finished = true
    local ok, reason = save()
    if not ok then record.intake.finished = nil end
    return ok, reason
end

function network.release_station_intake(intent)
    local record = records[intent.network]
    if not incompatible_save and record and record.revision == intent.revision
            and record.intake and record.intake.id == intent.id then
        record.intake_held = nil
        if record.state == "station_intake_pending" then
            record.state = "unavailable"
            for _, member in ipairs(record.members) do pending[member.key] = true end
        end
    end
end

local function registered_neighbor(pos, other, node, def)
    for _, face in ipairs(def.faces(other, node) or {}) do
        if vector.equals(vector.add(other, face), pos) then return true end
    end
    return false
end

function network.can_connect(pos, other)
    local dir = vector.subtract(other, pos)
    if math.abs(dir.x) + math.abs(dir.y) + math.abs(dir.z) ~= 1 then return false end
    local a, b = core.get_node_or_nil(pos), core.get_node_or_nil(other)
    local a_spec, b_spec = a and pipes[a.name], b and pipes[b.name]
    if not a_spec then return false end
    if b_spec then return compatible(a_spec, pos, a, b_spec, other, b, dir) == true end
    local endpoint, node = fluid.endpoint(other)
    return permits(a_spec, pos, dir, a) and endpoint and registered_neighbor(pos, other, node, endpoint) or false
end

function network.known_connection(pos, other)
    local node = core.get_node_or_nil(other)
    if node and node.name ~= "ignore" then return false end
    local record = owners[hash(pos)]
    return record ~= nil and record.state == "ready" and owners[hash(other)] == record
end

function network.neighbor(pos, dir)
    local p = vector.add(pos, dir)
    local node = core.get_node_or_nil(p)
    local spec = node and pipes[node.name]
    local record = owners[hash(p)]
    if spec and record and record.member_types[hash(p)] == spec.family
            and permits(spec, p, vector.multiply(dir, -1), node) then return network.ref(p) end
end

function network.get_endpoints(id)
    local record = records[id]
    if not record then return {} end
    if not record.endpoint_cache then
        local endpoints = {}
        for key in pairs(record.boundary) do
            local pos = position(key)
            local def, node = fluid.endpoint(pos, true)
            if def then
                local faces = {}
                for _, dir in ipairs(def.faces(pos, node) or {}) do
                    local pipe = vector.add(pos, dir)
                    if owners[hash(pipe)] == record and network.can_connect(pipe, pos) then
                        faces[#faces + 1] = dir
                    end
                end
                if #faces > 0 then endpoints[#endpoints + 1] = {pos = pos, name = node.name, faces = faces} end
            end
        end
        table.sort(endpoints, function(a, b) return hash(a.pos) < hash(b.pos) end)
        record.endpoint_cache = endpoints
    end
    -- A device can become inactive without a node or topology callback.
    local result = {}
    for _, entry in ipairs(record.endpoint_cache) do
        if core.compare_block_status(entry.pos, "active") then result[#result + 1] = table.copy(entry) end
    end
    return result
end

function network.get_statistics(id)
    local result = network.get_network_by_id(id)
    if not result then return end
    local totals = luantorio.fluid_transfer.statistics(id)
    result.input, result.output = totals.input, totals.output
    result.net = totals.input - totals.output
    result.endpoints = #network.get_endpoints(id)
    return result
end

function network.refresh_endpoint(pos)
    for _, dir in ipairs(directions) do
        local pipe = vector.add(pos, dir)
        local record = owners[hash(pipe)]
        if record then record.endpoint_cache = nil end
        local node = core.get_node_or_nil(pipe)
        local spec = node and pipes[node.name]
        if spec and spec.update_visual then spec.update_visual(pipe, node) end
    end
end

local function mark(pos)
    local key = hash(pos)
    pending[key] = true
    local record = owners[key]
    if record and record.state == "ready" then record.state = "dirty" end
    for _, dir in ipairs(directions) do
        local other = owners[hash(vector.add(pos, dir))]
        if other and other.state == "ready" then other.state = "dirty" end
    end
end

function network.notify_node_changed(pos)
    mark(pos)
end

local function read_node(pos, checked_blocks)
    local node = core.get_node_or_nil(pos)
    if node and node.name ~= "ignore" then return node end
    local block = vector.apply(pos, function(n) return math.floor(n / core.MAP_BLOCKSIZE) end)
    local key = hash(block)
    if not checked_blocks[key] then
        checked_blocks[key] = true
        core.load_area(pos)
        node = core.get_node_or_nil(pos)
    end
    if node and node.name ~= "ignore" then return node end
end

local function discover(pos, proposed)
    local old, groups, membership, touched, checked_blocks, known = {}, {}, {}, {}, {}, {}
    local seeds, queued = {}, {}
    local problem
    local function enqueue(key)
        if not queued[key] then
            queued[key] = true
            seeds[#seeds + 1] = key
        end
    end
    local function include(record)
        if record and not old[record.id] then
            old[record.id] = record
            for _, member in ipairs(record.members) do enqueue(member.key) end
        end
    end
    local function node_at(key)
        if known[key] == nil then
            known[key] = proposed and key == hash(pos) and proposed or read_node(position(key), checked_blocks) or false
        end
        return known[key]
    end
    enqueue(hash(pos))
    if not proposed then
        for _, dir in ipairs(directions) do enqueue(hash(vector.add(pos, dir))) end
    end
    local at = 1
    while at <= #seeds do
        local key = seeds[at]
        at = at + 1
        include(owners[key])
        local node = node_at(key)
        if not node and (owners[key] or key == hash(pos)) then problem = problem or "unavailable" end
        if node and pipes[node.name] and not touched[key] then
            local group = {members = {}, capacity = 0, amount = 0, fluid_id = "", first = key}
            groups[#groups + 1] = group
            local queue, head = {key}, 1
            touched[key] = true
            while head <= #queue do
                local where = queue[head]
                head = head + 1
                local p = position(where)
                local actual = node_at(where)
                local spec = pipes[actual.name]
                include(owners[where])
                membership[where] = group
                group.first = math.min(group.first, where)
                group.capacity = group.capacity + spec.capacity
                group.members[#group.members + 1] = {key = where, family = spec.family, capacity = spec.capacity}
                if #group.members > network.max_pipes then
                    problem = "oversized"
                    if proposed then return {problem = problem} end
                end
                if #group.members > 16384 then
                    return {old = old, groups = groups, membership = membership, problem = problem, touched = touched}
                end
                if not owners[where] and not (proposed and where == hash(pos)) then
                    local hint = core.get_meta(p):get_string("fluid_network_id")
                    if hint ~= "" then problem = "recovery_required" end
                end
                for _, dir in ipairs(directions) do
                    if permits(spec, p, dir, actual) then
                        local q = vector.add(p, dir)
                        local neighbor = hash(q)
                        local next_node = node_at(neighbor)
                        if not next_node then
                            problem = problem or "unavailable"
                        elseif not touched[neighbor] and compatible(spec, p, actual,
                                pipes[next_node.name], q, next_node, dir) then
                            touched[neighbor] = true
                            queue[#queue + 1] = neighbor
                        end
                    end
                end
            end
        end
    end
    return {old = old, groups = groups, membership = membership, problem = problem, touched = touched}
end

local function apportion(plan)
    local lost = 0
    for _, record in pairs(plan.old) do
        if record.quarantined then return "recovery_required" end
        local weights, shares, removed = {}, {}, 0
        for _, member in ipairs(record.members) do
            local group = plan.membership[member.key]
            if group then
                weights[group] = (weights[group] or 0) + member.capacity
            else
                removed = removed + member.capacity
            end
        end
        if removed > 0 and record.recovering then return "recovery_required" end
        if record.amount > 0 then
            local left = record.amount
            local function share(group, capacity)
                local product = record.amount * capacity
                local amount = math.floor(product / record.capacity)
                left = left - amount
                shares[#shares + 1] = {group = group, amount = amount, remainder = product % record.capacity}
            end
            for group, capacity in pairs(weights) do share(group, capacity) end
            if removed > 0 then share(nil, removed) end
            table.sort(shares, function(a, b)
                if a.remainder == b.remainder then
                    return (a.group and a.group.first or math.huge) < (b.group and b.group.first or math.huge)
                end
                return a.remainder > b.remainder
            end)
            for i, item in ipairs(shares) do
                local amount = item.amount + (i <= left and 1 or 0)
                local group = item.group
                if not group then
                    lost = lost + amount
                elseif amount > 0 then
                    if group.fluid_id ~= "" and group.fluid_id ~= record.fluid_id then return "conflict" end
                    group.fluid_id = record.fluid_id
                    group.amount = group.amount + amount
                    if group.amount > group.capacity then return "recovery_required" end
                end
            end
        end
        -- A placement must also reject different assigned fluids whose fractional share rounds to zero.
        for group in pairs(weights) do
            if record.amount > 0 then
                if group.compatibility and group.compatibility ~= record.fluid_id then return "conflict" end
                group.compatibility = record.fluid_id
            end
        end
    end
    return nil, lost
end

local function validate_plan(plan)
    if incompatible_save then return "recovery_required" end
    for _, record in pairs(plan.old or {}) do
        if record.intake_held then return "station_intake_pending" end
    end
    if plan.problem then return plan.problem end
    return apportion(plan)
end

function network.preflight(pos, node)
    local problem = validate_plan(discover(pos, node))
    return problem == nil, problem
end

local function commit(plan)
    local keep
    for id, record in pairs(plan.old) do
        if not keep or id < keep then keep = id end
        records[id] = nil
        for _, member in ipairs(record.members) do
            if owners[member.key] == record then owners[member.key] = nil end
            pending[member.key], retry[member.key], blocked[member.key] = nil, nil, nil
            if not plan.membership[member.key] then unregister_watch(member.key) end
        end
    end
    table.sort(plan.groups, function(a, b) return a.first < b.first end)
    for _, group in ipairs(plan.groups) do
        if keep then
            group.id, keep = keep, nil
        else
            serial = serial + 1
            group.id = "fluid_net_" .. serial
        end
        revision = revision + 1
        group.revision, group.state = revision, "ready"
        records[group.id] = group
        index(group)
        for _, member in ipairs(group.members) do
            pending[member.key], retry[member.key], blocked[member.key] = nil, nil, nil
            local pos = position(member.key)
            local node = core.get_node_or_nil(pos)
            local spec = node and pipes[node.name]
            if spec then
                observed[member.key] = spec.family .. ":" .. node.param2
                local meta = core.get_meta(pos)
                meta:set_string("fluid_network_id", group.id)
                meta:set_int("fluid_network_revision", group.revision)
                if spec.update_visual then spec.update_visual(pos, node) end
            end
        end
    end
    if next(plan.old) or #plan.groups > 0 then
        dirty = true
        save()
    end
end

function network.rebuild(pos)
    local key = hash(pos)
    pending[key], retry[key] = nil, nil
    local plan = discover(pos)
    local problem, lost = validate_plan(plan)
    if problem then
        local fallback = {members = {}, state = problem, amount = 0, capacity = 0, diagnostic = problem,
            max_input = 0, max_output = 0}
        for _, record in pairs(plan.old) do
            record.state, record.diagnostic = problem, problem
            fallback = record
        end
        for at in pairs(plan.touched) do
            pending[at] = nil
            if not owners[at] then
                blocked[at] = fallback
                watch(at)
            end
        end
        if problem == "unavailable" then
            local request = {key = key}
            retry[key] = request
            retries[#retries + 1] = request
        end
        return nil, problem
    end
    blocked[key] = nil
    commit(plan)
    if not owners[key] then unregister_watch(key) end
    return network.get_network(pos), nil, lost
end

function network.activate(pos, node)
    local key = hash(pos)
    local record = owners[key]
    if not record or record.state ~= "ready" or not pipes[node.name] then
        mark(pos)
    else
        local meta = core.get_meta(pos)
        if meta:get_string("fluid_network_id") ~= record.id or meta:get_int("fluid_network_revision") ~= record.revision then
            meta:set_string("fluid_network_id", record.id)
            meta:set_int("fluid_network_revision", record.revision)
        end
        local spec = pipes[node.name]
        if spec.update_visual then spec.update_visual(pos, node) end
    end
end

local function restore()
    if storage:get_string(conflict_key) ~= "" then
        incompatible_save = true
        core.log("error", "[Luantorio] Fluid checkpoint held for reconciliation")
    end
    local raw = checkpoint
    if raw == "" then return end
    local data = core.parse_json(raw)
    if type(data) ~= "table" or data.version ~= version
            or (type(data.networks) ~= "table" and data.count ~= 0)
            or not fluid.integer(data.serial) or not fluid.integer(data.revision) then
        incompatible_save = true
        core.log("error", "[Luantorio] Fluid saved format requires recovery")
        return
    end
    serial, revision = data.serial, data.revision
    for id, saved in pairs(type(data.networks) == "table" and data.networks or {}) do
        if type(saved) ~= "table" or type(saved.members) ~= "table" or not fluid.integer(saved.revision, 1)
                or not id:match("^fluid_net_%d+$") then
            incompatible_save = true
            break
        end
        local record = {
            id = id, revision = saved.revision, fluid_id = saved.fluid_id or "", amount = saved.amount,
            members = {}, state = "unavailable", recovering = true,
        }
        if saved.intake ~= nil then
            local receipt = saved.intake
            if type(receipt) ~= "table" or type(receipt.id) ~= "string" or type(receipt.station) ~= "string"
                    or not fluid.integer(receipt.after)
                    or (receipt.finished ~= nil and receipt.finished ~= true) then
                incompatible_save = true
                break
            end
            record.intake, record.intake_held = receipt, true
        end
        local keys = {}
        for _, member in ipairs(saved.members) do
            if type(member) ~= "table" or not fluid.integer(member.key, 0, 281474976710655)
                    or type(member.family) ~= "string" or not fluid.integer(member.capacity, 1)
                    or keys[member.key] then
                incompatible_save = true
                break
            end
            keys[member.key] = true
            record.members[#record.members + 1] = member
            local spec = families[member.family]
            if not spec or spec.capacity ~= member.capacity then record.quarantined = true end
        end
        if incompatible_save then break end
        if #record.members == 0 then incompatible_save = true; break end
        record.quarantined = record.quarantined or saved.quarantined
        for _, member in ipairs(record.members) do
            local other = owners[member.key]
            if other then
                other.quarantined, record.quarantined = true, true
                other.state = "recovery_required"
            end
        end
        records[id] = record
        index(record)
        if not fluid.integer(record.amount, 0, record.capacity)
                or (record.amount > 0 and not fluid.get_fluid(record.fluid_id)) then record.quarantined = true end
        if record.quarantined then record.state = "recovery_required" end
        serial = math.max(serial, tonumber(id:match("%d+$")))
        revision = math.max(revision, record.revision)
    end
    if incompatible_save then
        for _, record in pairs(records) do record.state = "recovery_required" end
        core.log("error", "[Luantorio] Malformed fluid network registry. Saved data preserved.")
    end
end

core.register_on_mods_loaded(restore)
core.register_on_shutdown(function() if dirty then save() end end)

local cursor, elapsed, since_save = 0, 0, 0
core.register_globalstep(function(dtime)
    elapsed, since_save = elapsed + dtime, since_save + dtime
    if since_save >= 5 then
        since_save = 0
        if dirty then save() end
    end
    if elapsed < 0.25 then return end
    elapsed = 0
    for _ = 1, math.min(32, #watched) do
        cursor = cursor % #watched + 1
        local key = watched[cursor]
        local pos = position(key)
        local node = core.get_node_or_nil(pos)
        if node and node.name ~= "ignore" then
            local owner = owners[key]
            local spec = pipes[node.name]
            local current = spec and spec.family .. ":" .. node.param2 or node.name
            local previous = observed[key]
            observed[key] = current
            local mismatch = not spec or (owner and owner.member_types[key] ~= spec.family)
            if (owner or blocked[key]) and (mismatch or (previous and previous ~= current)) then
                if previous ~= current or (owner and owner.state == "ready") then mark(pos) end
                if not owner then blocked[key] = nil; unregister_watch(key) end
            elseif owner and owner.state == "ready" then
                for _, dir in ipairs(directions) do
                    local other = vector.add(pos, dir)
                    if owners[hash(other)] ~= owner and network.can_connect(pos, other) then
                        local neighbor = core.get_node_or_nil(other)
                        if neighbor and pipes[neighbor.name] then mark(other) end
                    end
                end
            end
        end
    end
    for _ = 1, 2 do
        local key = next(pending)
        if not key then break end
        network.rebuild(position(key))
    end
    if not next(pending) then
        for _ = 1, 8 do
            local request = retries[retry_head]
            if not request then break end
            retry_head = retry_head + 1
            if retry[request.key] == request then
                network.rebuild(position(request.key))
                break
            end
        end
        if retry_head > 256 then
            local available = {}
            for i = retry_head, #retries do available[#available + 1] = retries[i] end
            retries, retry_head = available, 1
        end
    end
end)
