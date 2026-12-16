-- Run in a disposable server with Minetest Game and the production mod loaded.
local path = core.get_modpath("luantorio")
local geometry = dofile(path .. "/railway_geometry.lua")
local profiles = dofile(path .. "/tests/tier2p10/railway_core/profiles.lua")
local research = path .. "/tests/railway_research/prototype/"
local V = vector

local definitions = {}
for key, def in pairs(profiles) do
    definitions[key] = assert(geometry.register(def))
end

local directions = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}}
local start_heights = {tunnel_horizontal = 1, tunnel_up = 0, tunnel_down = 2}
local scenarios = {
    {name = "straight", sections = {{30, 0}}},
    {name = "up", sections = {{30, 1}}},
    {name = "down", sections = {{30, -1}}},
    {name = "transitions", sections = {{8, 0}, {9, 1}, {6, 0}, {9, -1}, {8, 0}}},
    {name = "widened", sections = {{14, 0}}, turn = 1},
}

local function make_route(cardinal, sections, turn)
    local positions = {V.zero()}
    local function extend(dx, dy, dz, count)
        for _ = 1, count do
            positions[#positions + 1] = V.offset(positions[#positions], dx, dy, dz)
        end
    end
    local x, z = directions[cardinal][1], directions[cardinal][2]
    for _, section in ipairs(sections) do
        extend(x, section[2], z, section[1])
    end
    local corner
    if turn then
        corner = #positions
        extend(-z * turn, 0, x * turn, 13)
    end
    local distances = {0}
    for i = 2, #positions do
        distances[i] = distances[i - 1] + V.distance(positions[i], positions[i - 1])
    end

    local air, rails = {}, {}
    local function open(pos) air[core.hash_node_position(pos)] = true end
    for i, pos in ipairs(positions) do
        local previous, following = positions[i - 1], positions[i + 1]
        local along = previous and V.subtract(pos, previous) or V.subtract(following, pos)
        local normal = V.new(-along.x, 0, -along.z)
        local mode = along.y == 0 and "tunnel_horizontal" or along.y > 0 and "tunnel_up" or "tunnel_down"
        local start = V.offset(pos, 0, start_heights[mode], 0)
        for _, cell in ipairs(luantorio.drills.pattern(start, normal, nil, mode, 2)) do
            open(cell)
        end
        if corner and math.abs(i - corner) <= 2 then
            for y = 0, 2 do open(V.offset(pos, -along.z, y, along.x)) end
            if i == corner then
                for dx = -1, 1 do
                    for dz = -1, 1 do
                        for y = 0, 2 do open(V.offset(pos, dx, y, dz)) end
                    end
                end
            end
        end
        rails[core.hash_node_position(pos)] = true
    end
    for _, index in ipairs({1, #positions}) do
        local pos = positions[index]
        local neighbor = positions[index == 1 and 2 or index - 1]
        for x_offset = -2, 2 do
            for y_offset = -1, 3 do
                for z_offset = -2, 2 do
                    if x_offset * (pos.x - neighbor.x) + z_offset * (pos.z - neighbor.z) > 0 then
                        open(V.offset(pos, x_offset, y_offset, z_offset))
                    end
                end
            end
        end
    end
    for _, pos in ipairs(positions) do
        air[core.hash_node_position(V.offset(pos, 0, -1, 0))] = nil
    end
    return {positions = positions, distances = distances, length = distances[#distances]}, function(pos)
        local key = core.hash_node_position(pos)
        return {name = rails[key] and "carts:rail" or air[key] and "air" or "default:stone", param2 = 0}
    end
end

local function test_matrix(production)
    local counts, max_budget = production and {1, 2, 5, 9} or {2, 5, 9}, 0
    local budget_limit = production and geometry.default_budget or 40000
    local timing, complete = {[1] = {}, [2] = {}, [5] = {}, [9] = {}}, 0
    for _, scenario in ipairs(scenarios) do
        for cardinal = 1, 4 do
            local route, read = make_route(cardinal, scenario.sections, scenario.turn)
            for _, count in ipairs(counts) do
                if production and count - 1 > production.max_wagons then break end
                local cars, occupied = {}, {}
                for i = 1, count do
                    local kind = i == 1 and "locomotive" or i < count - 1 and "freight" or "passenger"
                    cars[i] = {id = tostring(i), type = kind, offset = (i - 1) * 1.95}
                    if kind == "passenger" then occupied[tostring(i)] = {seat_1 = true} end
                end
                for sign = -1, 1, 2 do
                    if production then cars[1].orientation = sign end
                    local from, to = 0.55, route.length - 0.55 - cars[count].offset
                    if sign < 0 then from, to = to, from end
                    while math.abs(to - from) > 1e-8 do
                        local stop = from + sign * math.min(0.4, math.abs(to - from))
                        local budget = {remaining = budget_limit}
                        local start = core.get_us_time()
                        local ok, reason = geometry.verify(route, from, stop, cars, definitions, read, occupied, budget)
                        timing[count][#timing[count] + 1] = core.get_us_time() - start
                        assert(ok, ("%s cardinal=%d vehicles=%d direction=%d from=%.3f %s")
                            :format(scenario.name, cardinal, count, sign, from, tostring(reason)))
                        max_budget = math.max(max_budget, budget_limit - budget.remaining)
                        from = stop
                    end
                    complete = complete + 1
                end
            end
        end
    end
    for _, count in ipairs(counts) do
        local times = timing[count]
        if #times == 0 then break end
        table.sort(times)
        core.log("action", ("GEOMETRY TIMING n=%d samples=%d median_us=%d p95_us=%d")
            :format(count, #times, times[math.ceil(#times * 0.5)], times[math.ceil(#times * 0.95)]))
    end
    return complete, max_budget
end

local function test_production_asset(profile)
    local g = profile.geometry
    local half = {g.body_width / 2, g.body_height / 2, g.body_length / 2}
    local boxes = {{-half[1], -half[2], -half[3], half[1], half[2], half[3]}}
    for sign = -1, 1, 2 do
        local origin = {0, -g.wheel_offset_y, sign * g.axle_spacing / 2}
        local bounds = {}
        for i = 1, 6 do bounds[i] = g.wheel_box[i] + origin[(i - 1) % 3 + 1] end
        boxes[#boxes + 1] = bounds
    end
    local vertices = 0
    for line in io.lines(path .. "/models/" .. profile.visuals.mesh) do
        local x, y, z = line:match("^v (%S+) (%S+) (%S+)$")
        if x then
            -- The entity loader uses 10 engine units per node and mirrors OBJ X.
            local point = {-tonumber(x) / 10, tonumber(y) / 10, tonumber(z) / 10}
            local contained = false
            for _, bounds in ipairs(boxes) do
                local inside = true
                for i = 1, 3 do
                    inside = inside and point[i] >= bounds[i] - 1e-5 and point[i] <= bounds[i + 3] + 1e-5
                end
                contained = contained or inside
            end
            assert(contained, "production locomotive vertex outside registered geometry " .. line)
            vertices = vertices + 1
        end
    end
    assert(vertices > 0)
    -- Check axle positions against the actual Luanti raillike quads. At the
    -- node-center sample on flat track the quad is down half a node, while
    -- on a sustained grade it climbs through the node center. Both use 1/64.
    for _, step in ipairs({0, 1, -1}) do
        for cardinal = 1, 4 do
            local route = make_route(cardinal, {{20, step}})
            for facing = -1, 1, 2 do
                local pose = assert(geometry.pose(route, route.distances[10], profile, facing))
                local rail_y = route.positions[10].y + 1 / 64 - (step == 0 and 0.5 or 0)
                local normal = V.direction(V.zero(),
                    V.new(-directions[cardinal][1] * step, 1, -directions[cardinal][2] * step))
                local rail_origin = V.new(route.positions[10].x, rail_y, route.positions[10].z)
                local tread_offset = g.wheel_offset_y - g.wheel_box[2]
                for _, axle in ipairs({g.axle_spacing / 2, -g.axle_spacing / 2}) do
                    local tread = V.subtract(V.add(pose.position, V.multiply(pose.axes[3], axle)),
                        V.multiply(pose.axes[2], tread_offset))
                    local gap = V.dot(V.subtract(tread, rail_origin), normal)
                    assert(gap >= 0.024 and gap <= 0.040, "wheel clearance outside production contact band")
                end
            end
        end
    end
    core.log("action", ("GEOMETRY PRODUCTION_ASSET vertices=%d contact_cases=24"):format(vertices))
end

local function test_clearance()
    local route, read = make_route(1, {{30, 0}})
    local car = {{id = "passenger", type = "passenger", offset = 0}}
    local ok, reason = geometry.verify(route, 3, 3.4, car, definitions, read, true, {remaining = 1})
    assert(not ok and reason == "geometry_budget")
    assert(geometry.verify(route, 3, 4, car, definitions, read, true))
    local function blocked(pos)
        if pos.x == 4 and pos.y == 1 and pos.z == 0 then return {name = "default:stone", param2 = 0} end
        return read(pos)
    end
    local function unavailable(pos)
        if pos.x == 4 and pos.y == 1 and pos.z == 0 then return nil, "map_unavailable" end
        return read(pos)
    end
    assert(not geometry.verify(route, 3, 4, car, definitions, blocked, true))
    assert(not geometry.verify(route, 3, 4, car, definitions, unavailable, true))

    local tight = table.copy(definitions.freight)
    tight.geometry.preferred_pitch = 0.6
    tight.geometry.body_length = 0.75
    local touching = {{id = "a", type = "tight", offset = 0}, {id = "b", type = "tight", offset = 0.6}}
    assert(geometry.verify(route, 3, 3.4, touching, {tight = tight}, read))
    touching[1].type = "passenger"
    assert(not geometry.verify(route, 3, 3.4, touching, {tight = tight, passenger = definitions.passenger}, read, true))

    local standing = {-0.3, 0, -0.3, 0.3, 1.7, 0.3}
    local exit = V.new(4, -0.5, -1)
    assert(geometry.verify_exit(exit, standing, route, 10, car, definitions, read))
    assert(not geometry.verify_exit(V.new(4, -0.5, 0), standing, route, 4, car, definitions, read))
    local function unsafe_exit(pos)
        if pos.x == 4 and pos.y == 0 and pos.z == -1 then return {name = "default:lava_source", param2 = 0} end
        return read(pos)
    end
    assert(not geometry.verify_exit(exit, standing, route, 10, car, definitions, unsafe_exit))

    local compact = {{id = "cab", type = "passenger", offset = 0}, {id = "car", type = "freight", offset = 1.40}}
    local valid, failure = geometry.verify(route, 3, 3.4, compact, definitions, read, true)
    core.log("action", ("GEOMETRY EXPERIMENT pitch=1.40 flat_window=%s"):format(valid and "clear" or failure))
end

local function test_transverse()
    local profile = table.copy(profiles.passenger)
    profile.seats.seat_1.origin = V.new(0.10, -0.325, 0)
    profile.seats.seat_1.yaw = 90
    local types = {passenger = assert(geometry.register(profile))}
    local cars = {{id = "passenger", type = "passenger", offset = 0}}
    local complete = 0
    for _, scenario in ipairs(scenarios) do
        if not scenario.turn then
            for cardinal = 1, 4 do
                local route, read = make_route(cardinal, scenario.sections)
                local finish = route.length - 0.55
                local from = 0.55
                while from < finish do
                    local to = math.min(from + 0.4, finish)
                    assert(geometry.verify(route, from, to, cars, types, read, true))
                    from = to
                end
                complete = complete + 1
            end
        end
    end
    core.log("action", ("GEOMETRY TRANSVERSE yaw=90 full_sweeps=%d"):format(complete))
end

local function benchmark_profiles()
    local envelope_available, research_envelope = pcall(dofile, research .. "envelope.lua")
    local couplers_available, research_couplers = pcall(dofile, research .. "couplers.lua")
    local seat_available, research_seat = pcall(dofile, research .. "seat_geometry.lua")
    if not envelope_available or not couplers_available or not seat_available then
        core.log("warning", "GEOMETRY strict comparison skipped because railway research sources are unavailable")
        return
    end
    local route = make_route(1, {{30, 0}})
    local stock, strict_times, relaxed_times = {}, {}, {}
    local research_track = {
        sample = function(_, distance) return V.new(distance, 0, 0) end,
        segment = function(r, distance)
            return math.max(1, math.min(#r.positions - 1, math.floor(distance) + 1))
        end,
    }
    local old_envelope = research_envelope(research_track)
    local old_solver = research_couplers(research_track, old_envelope)
    local old_seat = research_seat(old_envelope)
    route.stations = route.distances
    local profile = old_seat.optimized
    for i = 1, 9 do
        stock[i] = {id = tostring(i), type = i >= 8 and "passenger" or "freight", offset = (i - 1) * 1.95}
    end
    local occupied = {["8"] = {seat_1 = true}, ["9"] = {seat_1 = true}}
    local strict = old_solver.context(profile, {max_interval = 0.25, passengers = {
        old_seat.compact_spec(profile, true), old_seat.compact_spec(profile, true),
    }})
    local anchor = 8 * 1.95
    for i = 1, 50 do
        local distance = 0.6 + i * 0.2
        local start = core.get_us_time()
        assert(strict(route, 9, distance + anchor, distance + anchor + 0.4))
        strict_times[i] = core.get_us_time() - start
        start = core.get_us_time()
        assert(geometry.verify_profile(route, distance, distance + 0.4, stock, definitions, occupied))
        relaxed_times[i] = core.get_us_time() - start
    end
    local function report(name, timings)
        table.sort(timings)
        core.log("action", ("GEOMETRY %s n=9 samples=%d median_us=%d p95_us=%d")
            :format(name, #timings, timings[25], timings[48]))
    end
    report("STRICT_PROFILE", strict_times)
    report("RELAXED_PROFILE", relaxed_times)
    local hits = geometry.get_statistics().profile_cache_hits
    local last = 0.6 + 50 * 0.2
    assert(geometry.verify_profile(route, last, last + 0.4, stock, definitions, occupied))
    assert(geometry.get_statistics().profile_cache_hits > hits)
end

return function(production)
    if production then
        local profile = assert(geometry.register(production))
        profile.visuals = production.visuals
        definitions.locomotive = profile
        test_production_asset(profile)
        local complete, budget = test_matrix(production)
        core.log("action", ("GEOMETRY PASS production=true full_sweeps=%d peak_budget=%d"):format(complete, budget))
        return
    end
    test_clearance()
    local complete, budget = test_matrix()
    test_transverse()
    benchmark_profiles()
    core.log("action", ("GEOMETRY PASS full_sweeps=%d peak_budget=%d"):format(complete, budget))
end
