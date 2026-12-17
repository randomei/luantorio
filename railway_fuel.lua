local fuel = {}

function fuel.space(propulsion, vehicle)
    return math.max(0, propulsion.capacity - vehicle.fuel - math.ceil(vehicle.fuel_credit))
end

local function number(value, lower, upper)
    return type(value) == "number" and value >= lower and value <= upper
end

local model_limits = {
    base_units_per_node = {0.001, 10000},
    wagon_units_per_node = {0, 10000},
    level_multiplier = {0.01, 100},
    uphill_multiplier = {0.01, 100},
    downhill_multiplier = {0.01, 100},
}

function fuel.register(propulsion)
    if propulsion.fuel_model == nil then
        if number(propulsion.units_per_node, .001, 1000000) then
            return {units_per_node = propulsion.units_per_node}
        end
        return nil
    end
    if propulsion.units_per_node ~= nil or type(propulsion.fuel_model) ~= "table" then return nil end
    local model = {}
    for key in pairs(propulsion.fuel_model) do
        if not model_limits[key] and key ~= "units_per_liter" then return nil end
    end
    for key, limits in pairs(model_limits) do
        local value = propulsion.fuel_model[key]
        if not number(value, limits[1], limits[2]) then return nil end
        model[key] = value
    end
    -- Older structured profiles may still declare a presentation denomination.
    local legacy_liters = propulsion.fuel_model.units_per_liter
    if legacy_liters ~= nil then
        if not number(legacy_liters, 1, 1000000000) or legacy_liters % 1 ~= 0 then return nil end
        model.units_per_liter = legacy_liters
    end
    return {fuel_model = model}
end

local function segment(route, distance, offset)
    local low, high = 1, #route.distances - 1
    while low < high do
        local middle = math.floor((low + high + 1) / 2)
        if route.distances[middle] - offset <= distance then low = middle else high = middle - 1 end
    end
    return low
end

function fuel.cost(route, vehicles, locomotive, propulsion, from, to)
    if not propulsion.fuel_model then return math.abs(to - from) * propulsion.units_per_node end
    local model = propulsion.fuel_model
    local direction = to >= from and 1 or -1
    local low, high = math.min(from, to), math.max(from, to)
    local cost = 0
    for _, vehicle in ipairs(vehicles) do
        local offset = vehicle.offset
        local rate = (vehicle == locomotive) and model.base_units_per_node or model.wagon_units_per_node
        local i = segment(route, low, offset)
        while i < #route.distances do
            local boundary = route.distances[i + 1] - offset
            local span = math.min(high, boundary) - math.max(low, route.distances[i] - offset)
            if span > 0 then
                local grade = (route.positions[i + 1].y - route.positions[i].y) * direction
                local multiplier = model.level_multiplier
                if grade ~= 0 then
                    multiplier = grade > 0 and model.uphill_multiplier or model.downhill_multiplier
                end
                cost = cost + span * rate * multiplier
            end
            if boundary >= high then break end
            i = i + 1
        end
    end
    return cost
end

function fuel.affordable(route, vehicles, locomotive, propulsion, from, target)
    local balance, credit = locomotive.fuel, locomotive.fuel_credit
    local cost = fuel.cost(route, vehicles, locomotive, propulsion, from, target)
    local remaining = cost - balance
    if remaining <= credit then return target, cost, remaining == credit end
    if not propulsion.fuel_model then
        local direction = target > from and 1 or -1
        local cutoff = from + direction * (balance + credit) / propulsion.units_per_node
        cost = fuel.cost(route, vehicles, locomotive, propulsion, from, cutoff)
        if cost - balance <= credit then return cutoff, cost, true end
    end
    -- On exhaustion find the affordable boundary to movement precision.
    -- Each movement slice spans less than one rail edge, and the number of
    -- evaluations is bounded independently of route length and vehicle count.
    local affordable, unaffordable, debit = from, target, 0
    for _ = 1, 48 do
        local middle = (affordable + unaffordable) * 0.5
        if middle == affordable or middle == unaffordable then break end
        cost = fuel.cost(route, vehicles, locomotive, propulsion, from, middle)
        if cost - balance <= credit then
            affordable, debit = middle, cost
        else
            unaffordable = middle
        end
    end
    return affordable, debit, true
end

function fuel.debit(vehicle, cost)
    local integer = math.min(vehicle.fuel, math.max(0, math.ceil(cost - vehicle.fuel_credit)))
    vehicle.fuel = vehicle.fuel - integer
    vehicle.fuel_credit = math.max(0, vehicle.fuel_credit + integer - cost)
    if vehicle.fuel_credit >= 1 then
        vehicle.fuel = vehicle.fuel + 1
        vehicle.fuel_credit = vehicle.fuel_credit - 1
    end
end

return fuel
