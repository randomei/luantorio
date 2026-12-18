local get_storage = core.get_mod_storage
local railway, target, result
local function contents(record, wanted)
    for _, group in pairs(record.groups) do
        for _, v in ipairs(group.vehicles) do
            if v.id == wanted.wagon then
                return v.cargo, record.freight_devices[wanted.device].slots
            end
        end
    end
end
core._freight_fixture = {
    read = function(key) return railway:get_string(key or "railway:v1") end,
    arm = function(wagon, device, mode) target = {wagon = wagon, device = device, mode = mode}; result = nil end,
    reject_phase = function(train) target = {train = train}; result = nil end,
    clear = function() target = nil end,
    result = function() return result end,
}
core.get_mod_storage = function()
    local store = get_storage()
    return setmetatable({}, {__index = function(_, name)
        return function(_, key, value)
            if name == "get_string" and key == "railway:v1" then railway = store end
            if name == "set_string" and key == "railway:v1" and target then
                local previous, proposed = core.parse_json(store:get_string(key)), core.parse_json(value)
                if target.train then
                    if proposed.groups[target.train].timetable.stage == "load" then
                        result = previous.groups[target.train].timetable.stage
                        target = nil
                        return false
                    end
                    return store[name](store, key, value)
                end
                local before_wagon, before_buffer = contents(previous, target)
                local after_wagon, after_buffer = contents(proposed, target)
                if before_wagon and table.concat(before_wagon, "|") ~= table.concat(after_wagon, "|")
                        and table.concat(before_buffer, "|") ~= table.concat(after_buffer, "|") then
                    result = {before_wagon = before_wagon, before_buffer = before_buffer,
                        after_wagon = after_wagon, after_buffer = after_buffer}
                    if target.mode == "uncertain" then
                        proposed.serial = proposed.serial + 1
                        store:set_string(key, assert(core.write_json(proposed)))
                        target = nil
                    end
                    return false
                end
            end
            return store[name](store, key, value)
        end
    end})
end
