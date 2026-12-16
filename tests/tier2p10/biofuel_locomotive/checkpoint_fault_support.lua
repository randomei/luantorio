local original_get_mod_storage = core.get_mod_storage
local mode
local railway_storage
local expected_vehicle = core.settings:get_bool("coal_locomotive_fixture", false)
    and "luantorio:coal_locomotive" or "luantorio:biofuel_locomotive"

core._checkpoint_fault_test = {
    set_mode = function(value) mode = value end,
    read = function(key)
        assert(railway_storage, "railway ModStorage has not been captured")
        return railway_storage:get_string(key)
    end,
}

core.get_mod_storage = function(...)
    local original = original_get_mod_storage(...)
    return setmetatable({}, {
        __index = function(_, method_name)
            local method = original[method_name]
            if type(method) ~= "function" then return method end
            return function(_, ...)
                if method_name == "get_string" and select(1, ...) == "railway:v1" then
                    railway_storage = original
                end
                if method_name == "set_string" and select(1, ...) == "railway:v1" then
                    railway_storage = original
                    local key, value = ...
                    if mode == "before" then
                        mode = nil
                        error("injected write failure before persistence")
                    elseif mode == "after" then
                        mode = nil
                        method(original, key, value)
                        error("injected write failure after persistence")
                    elseif mode == "third" then
                        mode = nil
                        local decoded = assert(core.parse_json(value))
                        for _, group in pairs(decoded.groups or {}) do
                            for _, vehicle in ipairs(group.vehicles or {}) do
                                if vehicle.type == expected_vehicle then
                                    vehicle.fuel = 175
                                end
                            end
                        end
                        method(original, key, assert(core.write_json(decoded)))
                        error("injected indeterminate railway checkpoint")
                    end
                end
                return method(original, ...)
            end
        end,
    })
end
