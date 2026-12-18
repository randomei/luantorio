local get = core.get_mod_storage
local captured, fault, hits = {}, nil, 0
core._station_t2_test = {
    fault = function(key, predicate, mode) fault = {key = key, predicate = predicate, mode = mode} end,
    hits = function() return hits end,
    read = function(key) return core.parse_json(captured[key]:get_string(key)) end,
}
core.get_mod_storage = function(...)
    local storage = get(...)
    return setmetatable({}, {__index = function(_, name)
        return function(_, ...)
            local key, value = ...
            if key == "railway:v1" or key == "fluid_networks" then captured[key] = storage end
            if name == "set_string" and fault and key == fault.key and fault.predicate(core.parse_json(value)) then
                local mode = fault.mode
                if mode ~= "repeat_before" then fault = nil end
                hits = hits + 1
                if mode == "after" then storage:set_string(key, value) end
                if mode == "third" then storage:set_string(key, value .. " ") end
                error("injected station checkpoint fault " .. mode)
            end
            return storage[name](storage, ...)
        end
    end})
end
