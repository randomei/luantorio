local fuel = dofile("railway_fuel.lua")
local coal = arg and arg[1] == "coal"
local base_rate, wagon_rate = coal and .60 or .20, coal and .15 or .05
local model = {
    units_per_liter = 400, base_units_per_node = .20, wagon_units_per_node = .05,
    level_multiplier = 1, uphill_multiplier = 2, downhill_multiplier = .5,
}
if coal then
    luantorio = {railway = {register_vehicle = function() return true end}}
    core = {get_translator = function() return function(value) return value end end}
    dofile("coal_rolling_stock.lua")
    local profile = luantorio.coal_rolling_stock
    assert(profile.id == "luantorio:coal_locomotive" and profile.max_wagons == 4)
    assert(profile.propulsion.capacity == 8000 and profile.fuel_supply.units_per_item == 400)
    assert(profile.fuel_supply.item == "default:coal_lump" and not profile.cargo and not profile.seats)
    local motion = profile.propulsion
    assert(motion.level == 4 and motion.uphill == 2 and motion.downhill == 2 and motion.curve == 2)
    assert(motion.acceleration == 2 and motion.braking == 4)
    model = motion.fuel_model
    assert(model.units_per_liter == nil)
end
local prop = assert(fuel.register({fuel_model = model}))
local legacy = assert(fuel.register({units_per_node = 1}))
assert(not fuel.register({fuel_model = model, units_per_node = 1}))
for _, bad in ipairs({0/0, math.huge, -math.huge, -1, 0}) do
    local value = model.base_units_per_node
    model.base_units_per_node = bad
    assert(not fuel.register({fuel_model = model}))
    model.base_units_per_node = value
end
model.custom = true
assert(not fuel.register({fuel_model = model}))
model.custom = nil

local function close(actual, expected)
    assert(math.abs(actual - expected) < 1e-8, ("%.15f != %.15f"):format(actual, expected))
end

local function route(grades)
    local distances, positions = {0}, {{y = 0}}
    for i, grade in ipairs(grades) do
        distances[i + 1] = distances[i] + math.sqrt(1 + grade * grade)
        positions[i + 1] = {y = positions[i].y + grade}
    end
    return {distances = distances, positions = positions}
end

-- Sum intersection with every edge, independently of the binary search and
-- route-coordinate integration used in the production scheduler.
local function reference(track, vehicles, engine, a, b)
    local cost = 0
    for e = 1, #track.distances - 1 do
        local dy = track.positions[e + 1].y - track.positions[e].y
        if a > b then dy = -dy end
        local multiplier = ({[-1] = .5, [0] = 1, [1] = 2})[dy]
        for _, vehicle in ipairs(vehicles) do
            local lo = math.max(math.min(a, b) + vehicle.offset, track.distances[e])
            local hi = math.min(math.max(a, b) + vehicle.offset, track.distances[e + 1])
            cost = cost + math.max(0, hi - lo) * multiplier * (vehicle == engine and base_rate or wagon_rate)
        end
    end
    return cost
end

for _, wagon_count in ipairs(coal and {0, 1, 2, 4} or {0, 1, 4, 8}) do
    for _, locomotive_first in ipairs({true, false}) do
        local vehicles = {}
        for i = 0, wagon_count do vehicles[#vehicles + 1] = {offset = i * 1.95, orientation = -1} end
        local engine = vehicles[locomotive_first and 1 or #vehicles]
        for _, grade in ipairs({-1, 0, 1}) do
            local grades = {}
            for i = 1, 60 do grades[i] = grade end
            local uniform = route(grades)
            for _, direction in ipairs({1, -1}) do
                local multiplier = ({[-1] = .5, [0] = 1, [1] = 2})[grade * direction]
                close(fuel.cost(uniform, vehicles, engine, prop, 15, 15 + direction * 7), 7 *
                    (base_rate + wagon_rate * wagon_count) * multiplier)
            end
        end
        local grades = {}
        for i = 1, 55 do grades[i] = ({0, 0, 1, 1, -1, -1, 0})[(i - 1) % 7 + 1] end
        local mixed = route(grades)
        for _, endpoints in ipairs({{.55, 39.521}, {39.521, .55}, {1.95, 2.19}, {2.19, 1.95}}) do
            local a, b = endpoints[1], endpoints[2]
            local expected = reference(mixed, vehicles, engine, a, b)
            close(fuel.cost(mixed, vehicles, engine, prop, a, b), expected)
            for _, slices in ipairs({1, 3, 241, 4000}) do
                engine.fuel, engine.fuel_credit = 100, 0
                local from = a
                for i = 1, slices do
                    local to = a + (b - a) * i / slices
                    local target, cost = fuel.affordable(mixed, vehicles, engine, prop, from, to)
                    assert(target == to)
                    fuel.debit(engine, cost)
                    assert(engine.fuel_credit >= 0 and engine.fuel_credit <= 1 and engine.fuel % 1 == 0)
                    from = target
                end
                close(100 - engine.fuel - engine.fuel_credit, expected)
            end
            engine.fuel, engine.fuel_credit = 0, expected / (1 + expected) / 3
            local available = engine.fuel_credit
            local target, cost, exhausted = fuel.affordable(mixed, vehicles, engine, prop, a, b)
            assert(exhausted and target ~= a and target ~= b and cost <= available)
            close(cost, available)
            close(reference(mixed, vehicles, engine, a, target), available)
            fuel.debit(engine, cost)
            close(engine.fuel_credit, 0)
        end
    end
end

local straight, engine = route({0, 0, 0, 0, 0}), {offset = 0, fuel = 1, fuel_credit = 0}
engine.fuel = coal and 3 or 1
local target, cost, exhausted = fuel.affordable(straight, {engine}, engine, prop, 0, 5)
assert(target == 5 and cost == engine.fuel and exhausted)
fuel.debit(engine, cost)
assert(engine.fuel == 0 and engine.fuel_credit == 0)
assert(fuel.affordable(straight, {engine}, engine, prop, 0, 5) == 0)
assert(fuel.cost(straight, {engine}, engine, prop, 1, 1) == 0)
engine.fuel, engine.fuel_credit = 2, .125
target, cost, exhausted = fuel.affordable(straight, {engine}, engine, legacy, 0, 3)
assert(exhausted and target == 2.125 and cost == 2.125)
fuel.debit(engine, cost)
assert(engine.fuel == 0 and engine.fuel_credit == 0)
engine.fuel, engine.fuel_credit = 2000, .1
fuel.debit(engine, .10000000000000002)
assert(engine.fuel == 2000 and engine.fuel_credit == 0)
engine.fuel, engine.fuel_credit = 1999, .9999999999999999
target, cost, exhausted = fuel.affordable(straight, {engine}, engine, {units_per_node = 1000}, 0, 2)
assert(target < 2 and cost < 2000 and exhausted)
if coal then
    local grade, cars = {}, {}
    for i = 1, 2056 do grade[i] = 1 end
    for i = 0, 4 do cars[i + 1] = {offset = i * 1.95} end
    local slope = route(grade)
    local distance = 2048 * math.sqrt(2)
    local forward = fuel.cost(slope, cars, cars[1], prop, 0, distance)
    local reverse = fuel.cost(slope, cars, cars[1], prop, distance, 0)
    close((forward + reverse) / 400, distance * 1.2 * 2.5 / 400)
    assert(forward + reverse > 8000)
end
print((coal and "COAL" or "BIOFUEL") .. " LOCOMOTIVE FUEL PASS")
