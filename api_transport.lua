-- Common classification, timing and persistence for virtual belts and lifts.
local conveyor = {}
luantorio.conveyor = conveyor

local tiers, variants, families = {}, {}, {}

local function integer(value, min, max)
    return type(value) == "number" and value >= min and value <= max and value % 1 == 0
end

function conveyor.register_tier(def)
    assert(type(def) == "table" and integer(def.id, 1, 2147483647) and not tiers[def.id],
        "Transport tier must have a unique positive integer ID")
    assert(integer(def.speed, 1, 8) and 1000000 % def.speed == 0,
        "Transport speed must be supported by the 50 ms scheduler")
    assert(def.capacity_per_node == 1, "Transport capacity must be one item per node")
    tiers[def.id] = {id = def.id, speed = def.speed, capacity_per_node = 1, interval_us = 1000000 / def.speed}
end

conveyor.register_tier({id = 1, speed = 4, capacity_per_node = 1})
conveyor.register_tier({id = 2, speed = 8, capacity_per_node = 1})

function conveyor.get_tier(id)
    return tiers[id] and table.copy(tiers[id])
end

function conveyor.interval(tier)
    return tiers[tier] and tiers[tier].interval_us
end

function conveyor.register_transport_nodes(kind, tier, nodes)
    assert((kind == "belt" or kind == "lift") and tiers[tier] and type(nodes) == "table",
        "Invalid transportation node family")
    assert(not (families[kind] and families[kind][tier]), "Duplicate transportation node family")
    for _, name in pairs(nodes) do
        assert(core.registered_nodes[name] and not variants[name], "Invalid or duplicate transportation node")
        variants[name] = {kind = kind, tier = tier}
    end
    families[kind] = families[kind] or {}
    families[kind][tier] = table.copy(nodes)
end

function conveyor.transport_variant(kind, tier, style)
    local names = families[kind] and families[kind][tier]
    return names and names[style]
end

function conveyor.get_node_tier(name)
    return variants[name] and variants[name].tier
end

function conveyor.get_node_kind(name)
    return variants[name] and variants[name].kind
end

function conveyor.are_compatible(a, b)
    return a == b and tiers[a] ~= nil
end

local function unknown_transport(name)
    return core.get_item_group(name, "luantorio_conveyor") > 0
        or core.get_item_group(name, "luantorio_conveyor_lift") > 0
end

function conveyor.connection_problem(source, target)
    if source == "ignore" or target == "ignore" then return "unavailable" end
    local a, b = variants[source], variants[target]
    if (a and b and not conveyor.are_compatible(a.tier, b.tier))
            or (not a and unknown_transport(source)) or (not b and unknown_transport(target)) then
        return "incompatible"
    end
end

-- Keep timing and reentrancy state for a single shared server pass.
local steps, step_time = {}, nil
local transfers = {}
local reconciling = {}

function conveyor.now()
    return step_time or core.get_us_time()
end

function conveyor.register_transport_step(callback)
    steps[#steps + 1] = callback
end

local elapsed, since_pass = 0, 0
core.register_globalstep(function(dtime)
    elapsed, since_pass = elapsed + dtime, since_pass + dtime
    if elapsed < .05 then return end
    -- Discard excess whole passes. A server stall never produces a burst.
    elapsed = elapsed % .05
    step_time = core.get_us_time()
    for _, step in ipairs(steps) do step(step_time, since_pass) end
    step_time, since_pass = nil, 0
end)

function conveyor.defer_rebuild(callback, pos)
    local positions = reconciling[callback]
    if not positions then
        positions = {}
        reconciling[callback] = positions
        core.after(0, function()
            reconciling[callback] = nil
            for _, point in pairs(positions) do callback(point) end
        end)
    end
    positions[core.hash_node_position(pos)] = vector.copy(pos)
end

function conveyor.transferring()
    return next(transfers) ~= nil
end

-- A deadline can be late by less than one slot. Once a whole slot is
-- missed, resume at the current time without accumulating transfer debt.
local function slot(deadline, now, interval)
    if not deadline or now - deadline >= interval then return now end
    if now >= deadline then return deadline end
end

function conveyor.admission_time(line, now)
    local interval = conveyor.interval(line.tier)
    if not interval or line.jammed or line.invalid or transfers[line]
            or #line.queue >= (line.length or line.height) then return end
    if line.tier == 1 then return now end
    return slot(line.next_input, now, interval)
end

function conveyor.record_admission(line, logical_time)
    if line.tier ~= 1 then line.next_input = logical_time + conveyor.interval(line.tier) end
end

local visuals = setmetatable({}, {__mode = "k"})
function conveyor.track_visual(item, object)
    if item and object then visuals[item] = object end
end

function conveyor.retire_visual(item)
    local object = visuals[item]
    if object and object:is_valid() then object:remove() end
    visuals[item] = nil
end

function conveyor.simulate_queue(id, line, now, check, push, enqueue, sync, mark_dirty)
    local interval = conveyor.interval(line.tier)
    if not interval or line.invalid then return end
    local phased, changed = line.tier ~= 1, false
    local was_jammed, was_reason = line.jammed, line.block_reason
    local first = line.queue[1]
    if not first then
        line.jammed, line.block_reason = false, nil
    elseif now >= first.ready_time and (not phased or not line.next_output or now >= line.next_output) then
        local valid = check(id, line)
        if valid then
            local deadline = math.max(first.ready_time, line.next_output or 0)
            local due = phased and (line.jammed and now or slot(deadline, now, interval))
            transfers[line] = true
            local accepted, reason = push(line, id, first)
            transfers[line] = nil
            line.jammed, line.block_reason = not accepted, reason
            if accepted then
                conveyor.retire_visual(first)
                first.count = first.count - 1
                if first.count == 0 then table.remove(line.queue, 1) end
                if phased then line.next_output = due + interval end
                changed = true
            elseif phased then
                line.next_output = nil
            end
        elseif not line.invalid then
            line.jammed, line.block_reason = true, "unavailable"
        end
    end

    local logical = conveyor.admission_time(line, now)
    if logical and (phased or now >= line.last_pull_time + interval) then
        local source = core.get_node(line.source_pos).name
        local name, count
        if source ~= "air" and source ~= "ignore" and check(id, line) then
            transfers[line] = true
            name, count = luantorio.storage.extract_any(line.source_pos, 1, line.tail_pos or line.entry_pos)
            transfers[line] = nil
        end
        if name and count == 1 then
            line.last_pull_time = now
            conveyor.record_admission(line, logical)
            enqueue(line, id, name, logical)
            changed = true
        elseif phased then
            -- A genuinely empty source ends the continuous logical phase.
            line.next_input = nil
        end
    end

    if line.block_reason ~= was_reason and (line.block_reason == "incompatible" or line.block_reason == "unavailable") then
        for _, entry in ipairs(line.queue) do conveyor.retire_visual(entry) end
    end
    if changed then sync(id, line) end
    if changed or was_jammed ~= line.jammed or was_reason ~= line.block_reason then mark_dirty() end
end

function conveyor.restore_timing(line, now)
    if line.tier == nil then line.tier = 1 end
    local interval = conveyor.interval(line.tier)
    if not interval then
        line.jammed, line.invalid, line.block_reason = true, true, "incompatible"
        return
    end
    local clock = line.saved_at
    local rebased = line.tier ~= 1 and type(clock) == "number" and clock >= 0 and clock < math.huge
    line.last_pull_time = 0
    line.jammed = line.jammed == true
    local function phase(value)
        if rebased and type(value) == "number" and math.abs(value - clock) < math.huge then
            return now + math.max(0, math.min(value - clock, interval))
        end
    end
    line.next_input, line.next_output = phase(line.next_input), phase(line.next_output)
    local max_travel = ((line.length or line.height) + #line.queue) * interval
    for i, item in ipairs(line.queue) do
        local ready, spawned = item.ready_time, item.spawn_time
        -- Legacy T1 saves have no meaningful clock reference after restart.
        if rebased and type(ready) == "number" and math.abs(ready - clock) < math.huge then
            item.ready_time = now + math.max(0, math.min(ready - clock, max_travel))
        else
            item.ready_time = now + i * interval
        end
        if rebased and type(spawned) == "number" and math.abs(spawned - clock) < math.huge then
            item.spawn_time = now + math.max(-max_travel, math.min(0, spawned - clock))
        else
            item.spawn_time = now
        end
        item.start_index = item.start_index or 1
    end
    line.saved_at = nil
end

function conveyor.write_lines(mod_storage, key, lines)
    local records, now = {}, core.get_us_time()
    for id, line in pairs(lines) do
        if line.tier ~= 1 and conveyor.interval(line.tier) then
            local record = {}
            for field, value in pairs(line) do record[field] = value end
            record.saved_at = now
            records[id] = record
        else
            records[id] = line
        end
    end
    mod_storage:set_string(key, core.write_json(records))
end

local S = core.get_translator("luantorio")
function conveyor.describe_line(line)
    local definition = tiers[line.tier]
    local capacity = line.length or line.height
    local count = 0
    for _, entry in ipairs(line.queue) do count = count + entry.count end
    local reason = line.block_reason
    local status = line.jammed and S("Jammed") or S("Running")
    if reason == "incompatible" then status = S("Incompatible transportation tier") end
    if reason == "mixed" then status = S("Mixed transportation lift column") end
    if reason == "unavailable" then status = S("Transportation path unavailable") end
    if not definition then return status end
    return S("T@1 · @2 blocks/s · Nominal throughput @3 items/s", line.tier, definition.speed, definition.speed)
        .. "\n" .. S("@1 blocks · Nominal travel @2 s · Queue @3 / @4", capacity,
            capacity * definition.interval_us / 1000000, count, capacity)
        .. "\n" .. status
end
