local railway = luantorio.railway
local storage = core.get_mod_storage()
local busy, conflicts = {}, {}

local function player_conflict(name)
    return conflicts[name] or storage:get_string("railway_inventory_conflict:" .. name) ~= ""
end

local function quarantine(name, context, operation, changes, detail, cargo, hold)
    conflicts[name] = true
    local record = {operation = operation, vehicle = context.vehicle, station = context.station, device = context.device,
        generation = context.generation,
        route = context.route, placement = context.placement, fuel_before = context.fuel_before,
        fuel_after = context.fuel_after, fuel_credit = context.fuel_credit,
        cargo = cargo, detail = tostring(detail), slots = {}}
    for _, change in ipairs(changes) do
        local before, after = change.before:to_string(), change.after:to_string()
        record.slots[#record.slots + 1] = {list = change.list, index = change.index,
            before = cargo and core.encode_base64(before) or before,
            after = cargo and core.encode_base64(after) or after}
    end
    local encoded, json = pcall(core.write_json, record)
    if not encoded then json = nil end
    local saved = false
    if json then
        local ok, result = pcall(storage.set_string, storage, "railway_inventory_conflict:" .. name, json)
        saved = ok and result ~= false
    end
    core.log("error", "[Luantorio] Railway inventory conflict for " .. name .. ": " ..
        (json or operation) .. (saved and "" or " (conflict record write failed)"))
    if context.vehicle then
        local ok, held, reason = pcall(hold or railway.hold_inventory_conflict, context.vehicle, context)
        if not ok or not held then
            core.log("error", "[Luantorio] Railway consist hold failed: " .. tostring(reason or held))
        end
    end
end

local function matching_slots(inv, changes, side)
    for _, change in ipairs(changes) do
        if not inv:get_stack(change.list, change.index):equals(change[side]) then return false end
    end
    return true
end

local function restore_slots(inv, changes)
    local restore = {}
    for _, change in ipairs(changes) do
        restore[#restore + 1] = {list = change.list, index = change.index,
            before = change.after, after = change.before}
    end
    return luantorio.drills.commit_slots(inv, restore)
end

-- Lua callbacks are synchronous. Writes are verified separately for the two
-- owners because the engine can persist their state at different times.
local function commit_inventory(player, inv, changes, context, operation, mutate, cargo)
    local name = player:get_player_name()
    if busy[name] or player_conflict(name) then return nil, "inventory_conflict" end
    if not matching_slots(inv, changes, "before") then return nil, "inventory_changed" end
    busy[name] = true
    local function run()
        if not luantorio.drills.commit_slots(inv, changes) then
            if matching_slots(inv, changes, "before") then return nil, "inventory_changed" end
            error("inventory update rollback incomplete")
        end
        local result, reason = mutate()
        if result then return result end
        if reason == "ambiguous_checkpoint" then error(reason) end
        if not restore_slots(inv, changes) then
            error("inventory rollback after rejected railway operation: " .. tostring(reason))
        end
        return nil, reason
    end
    local ok, result, reason = pcall(run)
    if not ok then
        quarantine(name, context, operation, changes, result, cargo)
        result, reason = nil, "inventory_conflict"
    end
    busy[name] = nil
    return result, reason
end

return {
    commit = commit_inventory,
    restore = restore_slots,
    quarantine = quarantine,
    is_busy = function(name) return busy[name] or player_conflict(name) end,
}
