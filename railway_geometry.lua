-- Track-relative shapes carry no resources or movement authority.
local geometry = {default_budget = 24000}
local V = vector
local up = V.new(0, 1, 0)
local world_axes = {V.new(1, 0, 0), up, V.new(0, 0, 1)}
local epsilon = 1e-8
local terrain_margin = 0.04
local passenger_margin = 0.005
local rail_quad_lift = 1 / 64
local grade_transition_lift = 0.065
local grade_transition_fade = 0.55
local grade_transition_range = 1.10
local max_registered_seats = 8
local corridor_radius = 3

-- Frame 100 of the Minetest Game character. Native attachment makes the
-- feet extend toward the rotating parent's +Z. Preserve asymmetric limbs.
local seated_components = {
    {-0.210, 0.102, -0.105, 0.210, 0.738, 0.122},
    {-0.236, 0.698, -0.220, 0.236, 1.191, 0.281},
    {0.206, 0.100, -0.119, 0.423, 0.740, 0.127},
    {-0.423, 0.100, -0.119, -0.206, 0.740, 0.127},
    {0, -0.033, -0.006, 0.210, 0.210, 0.635},
    {-0.210, -0.033, -0.006, 0, 0.210, 0.635},
}
local seated_collisionbox = {-0.3, 0, -0.3, 0.3, 1, 0.3}
local eye_height = 0.8

local function number(value, lower, upper)
    return type(value) == "number" and value >= lower and value <= upper
end

local function position(value, bound)
    return type(value) == "table" and number(value.x, -bound, bound)
        and number(value.y, -bound, bound) and number(value.z, -bound, bound)
end

local function box_values(value, bound)
    if type(value) ~= "table" then return false end
    for axis = 1, 3 do
        if not number(value[axis], -bound, bound) or not number(value[axis + 3], -bound, bound)
                or value[axis] >= value[axis + 3] then
            return false
        end
    end
    return true
end

local function copy_array(source, count)
    local result = {}
    for i = 1, count do result[i] = source[i] end
    return result
end

local function box_list(list, max_count)
    if list == nil then return {} end
    if type(list) ~= "table" then return nil end
    local result, count = {}, 0
    for i, box in pairs(list) do
        count = count + 1
        if count > max_count or not number(i, 1, max_count) or i % 1 ~= 0 or not box_values(box, 0.8) then
            return nil
        end
        result[i] = copy_array(box, 6)
    end
    for i = 1, count do
        if not result[i] then return nil end
    end
    return result
end

local function box_radius(bounds)
    local x = math.max(math.abs(bounds[1]), math.abs(bounds[4]))
    local y = math.max(math.abs(bounds[2]), math.abs(bounds[5]))
    local z = math.max(math.abs(bounds[3]), math.abs(bounds[6]))
    return math.sqrt(x * x + y * y + z * z)
end

function geometry.register(def)
    local g = def.geometry
    if type(g) ~= "table" or not number(g.body_length, 0.1, 1.5)
            or not number(g.body_width, 0.1, 1.3) or not number(g.body_height, 0.1, 1.3)
            or not number(g.axle_spacing, 0.2, 1.5) or not number(g.body_offset_y, 0.2, 0.85)
            or not number(g.preferred_pitch, 0.5, 4)
            or (g.rail_surface ~= nil and type(g.rail_surface) ~= "boolean")
            or not number(g.endpoint_reserve, g.axle_spacing * 0.5, 2) then
        return nil, "invalid_geometry"
    end
    local front = g.front_coupler or V.new(0, 0, g.body_length * 0.5)
    local rear = g.rear_coupler or V.new(0, 0, -g.body_length * 0.5)
    local wheel = g.wheel_box or {-0.33, -0.09, -0.07, 0.33, 0.09, 0.07}
    local wheel_offset_y = g.wheel_offset_y
    if wheel_offset_y == nil then wheel_offset_y = 0.24 end
    local extra_boxes = box_list(g.extra_boxes, 4)
    if not position(front, 0.75) or front.z <= 0 or not position(rear, 0.75) or rear.z >= 0
            or not box_values(wheel, 0.45) or not number(wheel_offset_y, 0, 0.55) or not extra_boxes then
        return nil, "invalid_geometry"
    end
    -- The axle midpoint is at most half an axle spacing from the centerline
    -- datum. Wheels are based on the centerline directly. The dimension caps
    -- above bound both primary boxes to the three-node reserved corridor.
    local body_base = g.axle_spacing * 0.5 + g.body_offset_y + terrain_margin
    if g.rail_surface then
        body_base = body_base + 0.5 + rail_quad_lift + grade_transition_lift
        local body_radius = V.length(V.new(g.body_width, g.body_height, g.body_length)) * 0.5
        local wheel_radius = box_radius(wheel) + V.length(V.new(0, wheel_offset_y, g.axle_spacing * 0.5))
        if body_base + math.max(body_radius, wheel_radius, V.length(front), V.length(rear)) > corridor_radius then
            return nil, "invalid_geometry"
        end
    end
    for _, bounds in ipairs(extra_boxes) do
        if body_base + box_radius(bounds) > corridor_radius then return nil, "invalid_geometry" end
    end
    if def.seats ~= nil and type(def.seats) ~= "table" then return nil, "invalid_seat" end
    local seats, count = {}, 0
    for id, seat in pairs(def.seats or {}) do
        count = count + 1
        if count > max_registered_seats or type(id) ~= "string" or #id > 48 or not id:match("^[%w_]+$")
                or type(seat) ~= "table" or seat.profile ~= "mtg_sit_v1"
                or not position(seat.origin, 0.65)
                or not number(seat.yaw, -180, 180) then
            return nil, "invalid_seat"
        end
        local furniture = box_list(seat.furniture, 4)
        if not furniture then return nil, "invalid_seat" end
        local anchor_base = body_base + V.length(seat.origin)
        for _, bounds in ipairs(seated_components) do
            if anchor_base + box_radius(bounds) > corridor_radius then return nil, "invalid_seat" end
        end
        for _, bounds in ipairs(furniture) do
            if anchor_base + box_radius(bounds) > corridor_radius then return nil, "invalid_seat" end
        end
        seats[id] = {
            id = id, origin = V.new(seat.origin), yaw = seat.yaw, furniture = furniture,
            profile = seat.profile, collisionbox = copy_array(seated_collisionbox, 6),
            eye_height = eye_height, frame = 100, mesh = "character.b3d",
        }
    end
    return {
        geometry = {
            body_length = g.body_length, body_width = g.body_width, body_height = g.body_height,
            axle_spacing = g.axle_spacing, body_offset_y = g.body_offset_y,
            preferred_pitch = g.preferred_pitch, endpoint_reserve = g.endpoint_reserve,
            front_coupler = V.new(front), rear_coupler = V.new(rear),
            wheel_box = copy_array(wheel, 6), wheel_offset_y = wheel_offset_y, extra_boxes = extra_boxes,
            rail_surface = g.rail_surface == true,
        },
        seats = seats,
    }
end

local function segment(route, distance)
    local lo, hi = 1, #route.distances
    while lo + 1 < hi do
        local mid = math.floor((lo + hi) / 2)
        if route.distances[mid] <= distance then lo = mid else hi = mid end
    end
    return lo
end

local function sample(route, distance)
    local i = segment(route, distance)
    local f = (distance - route.distances[i]) / (route.distances[i + 1] - route.distances[i])
    return V.add(route.positions[i], V.multiply(V.subtract(route.positions[i + 1], route.positions[i]), f))
end

local function rail_center_y(positions, i)
    local pos = positions[i]
    local before, after = positions[i - 1], positions[i + 1]
    local slopes = (before and before.y > pos.y) or (after and after.y > pos.y)
    return pos.y - (slopes and 0 or 0.5)
end

local function rail_seam_y(a, b)
    return (a.y + b.y) * 0.5 - (a.y == b.y and 0.5 or 0)
end

-- Luanti raillike quads lie at the base of a flat tile or climb one node
-- across a sloped tile. The renderer lifts the quad by 1/64 of a node.
-- Keep the route parameter in geometric distance between node centers.
local function sample_rail_surface(route, distance)
    local i = segment(route, distance)
    local positions, distances = route.positions, route.distances
    local a, b = positions[i], positions[i + 1]
    local f = (distance - distances[i]) / (distances[i + 1] - distances[i])
    local seam = rail_seam_y(a, b)
    local y = f <= 0.5 and rail_center_y(positions, i) * (1 - 2 * f) + 2 * f * seam
        or seam * (2 - 2 * f) + (2 * f - 1) * rail_center_y(positions, i + 1)
    return V.new(a.x + (b.x - a.x) * f, y + rail_quad_lift, a.z + (b.z - a.z) * f)
end

local function transition_lift(route, distance, span)
    local positions, distances = route.positions, route.distances
    local radius = grade_transition_range + span
    local nearest = radius
    local first = segment(route, math.max(0, distance - radius))
    for i = first, #positions - 1 do
        if distances[i] > distance + radius then break end
        local center = rail_center_y(positions, i)
        local seam = rail_seam_y(positions[i], positions[i + 1])
        if i > 1 then
            local previous = rail_seam_y(positions[i - 1], positions[i])
            if center - previous ~= seam - center then
                nearest = math.min(nearest, math.abs(distance - distances[i]))
            end
        end
        if seam - center ~= rail_center_y(positions, i + 1) - seam then
            nearest = math.min(nearest, math.abs(distance - (distances[i] + distances[i + 1]) * 0.5))
        end
    end
    -- The fixed wheelbase needs extra tread clearance while its two axles
    -- span a pitch break. Fade it out continuously on the uniform track.
    local function lift(d)
        local factor = (grade_transition_range - d) / grade_transition_fade
        return grade_transition_lift * math.max(0, math.min(1, factor))
    end
    local amount = lift(nearest)
    -- Distance to the nearest breakpoint is 1-Lipschitz. Its capped lift
    -- therefore stays within these endpoint bounds over the sweep.
    return amount, math.max(lift(nearest - span) - amount, amount - lift(nearest + span))
end

local function frame(forward)
    local right = V.normalize(V.cross(up, forward))
    return {right, V.cross(forward, right), forward}
end

local function local_position(origin, axes, offset)
    return V.add(origin, V.add(V.multiply(axes[1], offset.x),
        V.add(V.multiply(axes[2], offset.y), V.multiply(axes[3], offset.z))))
end

function geometry.pose(route, distance, def, orientation, span)
    local g = def.geometry
    local half = g.axle_spacing * 0.5
    if not number(distance - half, -epsilon, route.length)
            or not number(distance + half, 0, route.length + epsilon) then
        return nil, "outside_route"
    end
    orientation = orientation or 1
    local sample_axle = g.rail_surface and sample_rail_surface or sample
    local front = sample_axle(route, distance + half * orientation)
    local rear = sample_axle(route, distance - half * orientation)
    local chord = V.subtract(front, rear)
    if chord.x * chord.x + chord.z * chord.z < epsilon then return nil, "invalid_axle_pose" end
    local axes = frame(V.normalize(chord))
    local rise = g.rail_surface and axes[2] or up
    local lift, lift_change = 0, 0
    if g.rail_surface then lift, lift_change = transition_lift(route, distance, span or 0) end
    local body_offset = g.body_offset_y + lift
    local center = V.add(V.multiply(V.add(front, rear), 0.5), V.multiply(rise, body_offset))
    return {
        position = center, axes = axes, rotation = V.dir_to_rotation(axes[3], axes[2]),
        front_axle = front, rear_axle = rear, chord = chord,
        body_offset = body_offset, lift_change = lift_change,
        front_coupler = local_position(center, axes, g.front_coupler),
        rear_coupler = local_position(center, axes, g.rear_coupler),
    }
end

local function seat_frame(pose, seat)
    local anchor = local_position(pose.position, pose.axes, seat.origin)
    local yaw = math.rad(seat.yaw)
    local forward = V.add(V.multiply(pose.axes[3], math.cos(yaw)), V.multiply(pose.axes[1], math.sin(yaw)))
    return anchor, {V.cross(pose.axes[2], forward), pose.axes[2], forward}
end

function geometry.seat_pose(pose, seat)
    local anchor, axes = seat_frame(pose, seat)
    return anchor, V.dir_to_rotation(axes[3], axes[2])
end

local function projection(shape, axis)
    return shape.half.x * math.abs(V.dot(shape.axes[1], axis))
        + shape.half.y * math.abs(V.dot(shape.axes[2], axis))
        + shape.half.z * math.abs(V.dot(shape.axes[3], axis))
end

local function separated(a, b, delta, axis, margin)
    local length = V.length(axis)
    return length > epsilon and math.abs(V.dot(delta, axis))
        > projection(a, axis) + projection(b, axis) + margin * length + epsilon
end

local function intersects(a, b, margin)
    local delta = V.subtract(a.center, b.center)
    -- Face axes usually suffice. Include cross products for angled boxes.
    for i = 1, 3 do
        if separated(a, b, delta, b.axes[i], margin) then return false end
    end
    if a.axes == b.axes then return true end
    for i = 1, 3 do
        if separated(a, b, delta, a.axes[i], margin) then return false end
        for j = 1, 3 do
            if separated(a, b, delta, V.cross(a.axes[i], b.axes[j]), margin) then return false end
        end
    end
    return true
end

local function shape(center, axes, half, pad)
    return {center = center, axes = axes, half = half, pad = pad or 0}
end

local function box(origin, axes, bounds, translation, rotation)
    local offset = V.new((bounds[1] + bounds[4]) * 0.5,
        (bounds[2] + bounds[5]) * 0.5, (bounds[3] + bounds[6]) * 0.5)
    local half = V.new((bounds[4] - bounds[1]) * 0.5,
        (bounds[5] - bounds[2]) * 0.5, (bounds[6] - bounds[3]) * 0.5)
    return shape(local_position(origin, axes, offset), axes, half,
        (translation or 0) + (rotation and V.dot(V.add(V.abs(offset), half), rotation) or 0))
end

local function axis_change(change, length)
    -- The widest angle made by a vector within a ball about the midpoint
    -- vector is the tangent angle, provided the ball excludes the origin.
    if change >= length then return 2 end
    return 2 * math.sin(math.asin(change / length) * 0.5)
end

local function motion(route, distance, span, pose, half, orientation, rail_surface)
    if span == 0 then return V.zero(), V.zero(), false end
    local lo, hi = distance - span, distance + span
    local chord, axes = pose.chord, pose.axes
    local sample_axle = rail_surface and sample_rail_surface or sample
    local raw_change, side_change, forward_change = 0, 0, 0
    local forward = rail_surface and V.normalize(chord)
    local flat = rail_surface and V.normalize(V.new(chord.x, 0, chord.z))
    local axle_center = rail_surface and V.multiply(V.add(pose.front_axle, pose.rear_axle), 0.5)
    local translation = V.zero()
    local yaw_only = rail_surface and chord.y == 0
    local function include(d)
        local front = sample_axle(route, d + half * orientation)
        local rear = sample_axle(route, d - half * orientation)
        local new_chord = V.subtract(front, rear)
        if not rail_surface then
            raw_change = math.max(raw_change, V.distance(new_chord, chord))
            return
        end
        local function cone_bound(direction, reference)
            -- A chord is affine until the next sample breakpoint. A cone
            -- narrower than 90 degrees is convex, so its endpoint chords
            -- also bound every normalized direction between them.
            if V.dot(direction, reference) <= 0 then return 2 end
            return V.distance(V.normalize(direction), reference)
        end
        side_change = math.max(side_change, cone_bound(V.new(new_chord.x, 0, new_chord.z), flat))
        forward_change = math.max(forward_change, cone_bound(new_chord, forward))
        yaw_only = yaw_only and new_chord.y == 0
        local delta = V.subtract(V.multiply(V.add(front, rear), 0.5), axle_center)
        translation.x = math.max(translation.x, math.abs(V.dot(delta, axes[1])))
        translation.y = math.max(translation.y, math.abs(V.dot(delta, axes[2])))
        translation.z = math.max(translation.z, math.abs(V.dot(delta, axes[3])))
    end
    include(lo)
    include(hi)
    -- Each axle is affine between rail nodes. The chord norm difference
    -- reaches its maximum at an endpoint or when either axle changes segment.
    for sign = -1, 1, 2 do
        local offset = sign * half
        local start = segment(route, lo + offset) + (rail_surface and 0 or 1)
        for i = start, #route.distances do
            local d = route.distances[i] - offset
            if d >= hi then break end
            if d > lo then include(d) end
            if rail_surface and route.distances[i + 1] then
                local seam = (route.distances[i] + route.distances[i + 1]) * 0.5 - offset
                if seam > lo and seam < hi then include(seam) end
            end
        end
    end
    if not rail_surface then
        forward_change = axis_change(raw_change, V.length(chord))
        side_change = axis_change(raw_change, math.sqrt(chord.x * chord.x + chord.z * chord.z))
    end
    local up_change = yaw_only and 0 or math.min(2, forward_change + side_change)
    return V.new(side_change, up_change, forward_change), translation, yaw_only
end

local function vehicle_shapes(route, distance, span, vehicle, def, occupied)
    local g = def.geometry
    local orientation = vehicle.orientation or 1
    local pose, reason = geometry.pose(route, distance, def, orientation, span)
    if not pose then return nil, reason end
    local half_axle = g.axle_spacing * 0.5
    local change, travel, yaw_only = motion(route, distance, span, pose, half_axle, orientation, g.rail_surface)
    local half = V.new(g.body_width * 0.5, g.body_height * 0.5, g.body_length * 0.5)
    -- Center displacement follows the affine axle samples. Add movement
    -- from the rotating normal and the bounded pitch-break lift separately.
    local body_translation = span
    local pose_pad = span
    if g.rail_surface then
        local lift_change = pose.lift_change
        pose_pad = (pose.body_offset + lift_change) * change.y
        if yaw_only then
            travel.y = travel.y + lift_change
        else
            pose_pad = pose_pad + lift_change
        end
        body_translation = V.length(travel) + pose_pad
    end
    local function body_piece(piece)
        if g.rail_surface and span > 0 then
            if yaw_only then
                local pad = piece.pad
                piece.sweep = V.offset(travel, pad, 0, pad)
                piece.pad = 0
            else
                piece.sweep = travel
            end
        end
        return piece
    end
    local pieces = {body_piece(shape(pose.position, pose.axes, half, pose_pad + V.dot(half, change)))}
    if g.rail_surface then
        local wheel = g.wheel_box
        for _, z in ipairs({half_axle, -half_axle}) do
            pieces[#pieces + 1] = body_piece(box(pose.position, pose.axes, {
                wheel[1], wheel[2] - g.wheel_offset_y, wheel[3] + z,
                wheel[4], wheel[5] - g.wheel_offset_y, wheel[6] + z,
            }, pose_pad, change))
        end
    else
        for _, axle in ipairs({pose.front_axle, pose.rear_axle}) do
            pieces[#pieces + 1] = box(V.offset(axle, 0, g.wheel_offset_y, 0),
                pose.axes, g.wheel_box, span, change)
        end
    end
    for _, bounds in ipairs(g.extra_boxes) do
        pieces[#pieces + 1] = body_piece(box(pose.position, pose.axes, bounds, pose_pad, change))
    end
    local seats = {}
    local radius = 0
    for id, seat in pairs(def.seats) do
        local anchor, axes = seat_frame(pose, seat)
        local translation = body_translation + V.dot(V.abs(seat.origin), change)
        local yaw = math.rad(seat.yaw)
        local cosine, sine = math.abs(math.cos(yaw)), math.abs(math.sin(yaw))
        local seat_change = V.new(cosine * change.x + sine * change.z, change.y,
            sine * change.x + cosine * change.z)
        local seat_pieces = {}
        local function add(piece, rider)
            piece.seat = id
            piece.rider = rider
            pieces[#pieces + 1] = piece
            seat_pieces[#seat_pieces + 1] = piece
        end
        for _, bounds in ipairs(seat.furniture) do add(box(anchor, axes, bounds, translation, seat_change)) end
        if occupied == true or (occupied and occupied[id]) then
            for _, bounds in ipairs(seated_components) do add(box(anchor, axes, bounds, translation, seat_change), true) end
            -- LocalPlayer skips solid collisions while attached. Its seated
            -- AABB at the parent position remains a conservative hazard probe.
            -- The camera also uses the parent position, while the visible
            -- avatar follows the full seat transform.
            local seated = box(pose.position, world_axes, seated_collisionbox, body_translation)
            seated.hazards_only = true
            add(seated, true)
            add(shape(V.offset(pose.position, 0, eye_height, 0), world_axes,
                V.new(0.055, 0.055, 0.055), body_translation), true)
            add(shape(V.add(anchor, V.multiply(axes[2], eye_height)), world_axes, V.new(0.055, 0.055, 0.055),
                translation + eye_height * change.y), true)
        end
        seats[#seats + 1] = seat_pieces
    end
    for _, piece in ipairs(pieces) do
        radius = math.max(radius, V.distance(pose.position, piece.center)
            + V.length(piece.sweep and V.add(piece.half, piece.sweep) or piece.half) + piece.pad)
    end
    local function pivot(local_pivot, position)
        return {position = position, pad = body_translation + V.dot(V.abs(local_pivot), change)}
    end
    local plus = pivot(g.front_coupler, pose.front_coupler)
    local minus = pivot(g.rear_coupler, pose.rear_coupler)
    if orientation == -1 then plus, minus = minus, plus end
    return {pieces = pieces, seats = seats, pose = pose, radius = radius,
        plus = plus, minus = minus, distance = distance}
end

local function coupler(left, right, forward)
    local delta = V.subtract(right.position, left.position)
    local length = V.length(delta)
    local axis = length > epsilon and V.divide(delta, length) or forward
    local basis = math.abs(axis.y) > 0.999 and {world_axes[1], V.cross(axis, world_axes[1]), axis} or frame(axis)
    local center = V.multiply(V.add(left.position, right.position), 0.5)
    -- The interval displaces no point of the link farther than the farthest
    -- pivot. An extra spherical margin contains the rotating square section.
    local piece = shape(center, basis, V.new(0, 0, length * 0.5), math.max(left.pad, right.pad))
    piece.radius = 0.05
    return piece
end

local function link_deviation(route, left, right, link)
    local from, to = left.distance, right.distance
    local start, finish = left.plus.position, right.minus.position
    local deviation = math.max(V.distance(start, sample(route, from)), V.distance(finish, sample(route, to)))
    local delta = V.subtract(finish, start)
    -- Both paths are affine between rail stations, so checking the junctions
    -- and ends bounds the whole link against the fixed route centerline.
    for i = segment(route, from) + 1, #route.distances do
        local distance = route.distances[i]
        if distance >= to then break end
        local point = V.add(start, V.multiply(delta, (distance - from) / (to - from)))
        deviation = math.max(deviation, V.distance(point, route.positions[i]))
    end
    return deviation + link.radius
end

local function spend(budget)
    if budget.remaining <= 0 then return nil, "geometry_budget" end
    budget.remaining = budget.remaining - 1
    return true
end

local function hazard(def)
    return (def.damage_per_second or 0) > 0 or (def.liquidtype and def.liquidtype ~= "none")
end

local connected_neighbors = {
    V.new(1, 0, 0), V.new(-1, 0, 0), V.new(0, 1, 0),
    V.new(0, -1, 0), V.new(0, 0, 1), V.new(0, 0, -1),
}

local function terrain(reader, budget)
    local cache, nodes = {}, {}
    local function read(pos)
        local key = core.hash_node_position(pos)
        if nodes[key] then return nodes[key].node, nodes[key].def end
        local ok, reason = spend(budget)
        if not ok then return nil, reason end
        local node, failure = reader(pos)
        local def = node and node.name ~= "ignore" and core.registered_nodes[node.name]
        if not def then return nil, failure or "map_unavailable" end
        nodes[key] = {node = node, def = def}
        return node, def
    end
    local function cell(pos)
        local key = core.hash_node_position(pos)
        if cache[key] then return cache[key] end
        local node, def = read(pos)
        if not node then return nil, def end
        local result = {hazard = hazard(def), boxes = {}}
        if def.walkable then
            local config = def.collision_box or def.node_box
            if config and config.type == "connected" then
                for _, offset in ipairs(connected_neighbors) do
                    local neighbor, reason = read(V.add(pos, offset))
                    if not neighbor then return nil, reason end
                end
            end
            local boxes = core.get_node_boxes("collision_box", pos, node)
            for _, bounds in ipairs(boxes) do
                local ok, reason = spend(budget)
                if not ok then return nil, reason end
                if not box_values(bounds, 0.50001) then return nil, "unsupported_collision_box" end
                result.boxes[#result.boxes + 1] = box(pos, world_axes, bounds)
            end
        end
        cache[key] = result
        return result
    end
    local function clear(piece, margin, reject_hazard)
        local half = V.new(projection(piece, world_axes[1]), projection(piece, world_axes[2]),
            projection(piece, world_axes[3]))
        local function bounds(value, extent)
            return math.floor(value - extent - margin + 0.5 - epsilon),
                math.floor(value + extent + margin + 0.5 + epsilon)
        end
        local x0, x1 = bounds(piece.center.x, half.x)
        local y0, y1 = bounds(piece.center.y, half.y)
        local z0, z1 = bounds(piece.center.z, half.z)
        for x = x0, x1 do
            for y = y0, y1 do
                for z = z0, z1 do
                    local ok, reason = spend(budget)
                    if not ok then return nil, reason end
                    local pos = V.new(x, y, z)
                    local resolved, failure = cell(pos)
                    if not resolved then return nil, failure end
                    if reject_hazard and resolved.hazard then return false, "unsafe_terrain" end
                    if not piece.hazards_only then
                        for _, obstacle in ipairs(resolved.boxes) do
                            ok, reason = spend(budget)
                            if not ok then return nil, reason end
                            if intersects(piece, obstacle, margin) then return false, "obstructed" end
                        end
                    end
                end
            end
        end
        return true
    end
    return clear, cell
end

local function compare(a, b, margin, budget)
    local ok, reason = spend(budget)
    if not ok then return nil, reason end
    if V.distance(a.center, b.center) > V.length(a.half) + V.length(b.half) + margin then return true end
    return not intersects(a, b, margin)
end

local function swept_shape(piece)
    if not piece.sweep then return piece end
    return shape(piece.center, piece.axes, V.add(piece.half, piece.sweep), piece.pad)
end

local function check_pair(a, b, budget)
    if a.hazards_only or b.hazards_only then return true end
    local margin = passenger_margin + (a.radius or 0) + (b.radius or 0)
    local safe, reason = compare(swept_shape(a), swept_shape(b), margin + a.pad + b.pad, budget)
    if safe ~= false then return safe, reason end
    local clear, failure = compare(a, b, margin, budget)
    if clear == nil then return nil, failure end
    if not clear then return nil, "passenger_clearance" end
    return false
end

local function validate_interval(route, lo, hi, vehicles, definitions, clear, occupied, budget, depth, check_static,
        covered)
    local ok, reason = spend(budget)
    if not ok then return nil, reason end
    local midpoint, span = (lo + hi) * 0.5, (hi - lo) * 0.5
    local cars, certain = {}, true
    local coverage = clear and {}
    local function terrain_check(piece, pieces, index)
        if not clear or pieces[index] then return true end
        local margin = terrain_margin + (piece.radius or 0)
        local safe, why = clear(swept_shape(piece), margin + piece.pad, piece.rider)
        if safe then pieces[index] = true; return true end
        if safe == nil then return nil, why end
        if piece.pad > 0 or piece.sweep then
            safe, why = clear(piece, margin, piece.rider)
            if safe then return false end
        end
        return nil, why
    end
    for i, vehicle in ipairs(vehicles) do
        -- A child sweep only needs to retry terrain envelopes the parent
        -- could not certify. Both children inherit the same parent proof.
        local terrain_pieces = coverage and (covered and table.copy(covered[i]) or {})
        if coverage then coverage[i] = terrain_pieces end
        local assigned = occupied == true or (occupied and occupied[vehicle.id])
        local car, failure = vehicle_shapes(route, midpoint + vehicle.offset,
            span, vehicle, definitions[vehicle.type], assigned)
        if not car then return nil, failure end
        local previous = cars[i - 1]
        if previous then
            if car.distance - previous.distance > 4.05 + epsilon then return nil, "invalid_coupler_spacing" end
            local link = coupler(previous.plus, car.minus, previous.pose.axes[3])
            local deviation = link_deviation(route, previous, car, link)
            if deviation > corridor_radius then return nil, "corridor_clearance" end
            certain = certain and deviation + link.pad <= corridor_radius
            local safe, why = terrain_check(link, terrain_pieces, 0)
            if safe == nil then return nil, why end
            certain = certain and safe
        end
        for index, piece in ipairs(car.pieces) do
            local safe, why = terrain_check(piece, terrain_pieces, index)
            if safe == nil then return nil, why end
            certain = certain and safe
        end
        -- Pieces sharing a seat include the furniture intentionally supporting
        -- the occupant. Two separate seats on the same wagon must still clear.
        if check_static then
            for j, seat in ipairs(car.seats) do
                for k = 1, j - 1 do
                    for _, a in ipairs(seat) do
                        for _, b in ipairs(car.seats[k]) do
                            local safe, why = check_pair(a, b, budget)
                            if safe == nil then return nil, why end
                            certain = certain and safe
                        end
                    end
                end
            end
            for _, other in ipairs(cars) do
                local near = V.distance(other.pose.position, car.pose.position)
                    <= other.radius + car.radius + passenger_margin
                if near then
                    for _, a in ipairs(car.pieces) do
                        for _, b in ipairs(other.pieces) do
                            if a.seat or b.seat then
                                local safe, why = check_pair(a, b, budget)
                                if safe == nil then return nil, why end
                                certain = certain and safe
                            end
                        end
                    end
                end
            end
        end
        cars[i] = car
    end
    if certain then return true end
    if depth >= 12 or span < 0.00002 then return nil, "unverified_clearance" end
    ok, reason = validate_interval(route, lo, midpoint, vehicles, definitions, clear, occupied, budget, depth + 1,
        check_static, coverage)
    if not ok then return nil, reason end
    return validate_interval(route, midpoint, hi, vehicles, definitions, clear, occupied, budget, depth + 1,
        check_static, coverage)
end

local cache_limit = 512
local cache, queue, next_slot = {}, {}, 1
local cache_hits, cache_misses = 0, 0
local identities = setmetatable({}, {__mode = "k"})
local last_identity = 0

local function identity(record)
    if not identities[record] then
        last_identity = last_identity + 1
        identities[record] = last_identity
    end
    return identities[record]
end

local function profile_key(route, vehicles, definitions, occupied)
    local parts, has_seats = {identity(route), route.revision or 0}, false
    for _, vehicle in ipairs(vehicles) do
        local def = definitions[vehicle.type]
        local claims = occupied == true or (occupied and occupied[vehicle.id])
        parts[#parts + 1] = identity(def)
        parts[#parts + 1] = def.version or 0
        parts[#parts + 1] = string.format("%.17g", vehicle.offset)
        parts[#parts + 1] = tostring(vehicle.orientation or 1)
        local seat_set = {}
        for id in pairs(def.seats) do
            has_seats = true
            if claims == true or (claims and claims[id]) then seat_set[#seat_set + 1] = id end
        end
        table.sort(seat_set)
        parts[#parts + 1] = table.concat(seat_set, ",")
    end
    return has_seats and table.concat(parts, "/") or nil
end

local function remember(key, lo, hi)
    local record = {key = key, lo = lo, hi = hi}
    local old = queue[next_slot]
    if old and cache[old.key] == old then cache[old.key] = nil end
    queue[next_slot] = record
    cache[key] = record
    next_slot = next_slot % cache_limit + 1
end

function geometry.get_statistics()
    return {profile_cache_hits = cache_hits, profile_cache_misses = cache_misses,
        profile_cache_limit = cache_limit}
end

local function sweep(route, from, to, vehicles, definitions, clear, occupied, budget)
    local profile = profile_key(route, vehicles, definitions, occupied)
    if not clear and not profile then return true end
    local slices = math.max(1, math.ceil(math.abs(to - from) / 0.25))
    for i = 1, slices do
        local a = from + (to - from) * (i - 1) / slices
        local b = from + (to - from) * i / slices
        local lo, hi = math.min(a, b), math.max(a, b)
        -- The bin is only an index. A hit must enclose the entire interval.
        -- Terrain is always read again, even when the profile is cached.
        local key = profile and (profile .. "/" .. math.floor(lo * 4))
        local old = key and cache[key]
        local cached = old and old.lo <= lo and old.hi >= hi
        if key then
            if cached then cache_hits = cache_hits + 1 else cache_misses = cache_misses + 1 end
        end
        if clear or not cached then
            local ok, reason = validate_interval(route, lo, hi, vehicles, definitions, clear, occupied, budget, 0,
                profile ~= nil and not cached)
            if not ok then return nil, reason end
            if key and not cached then remember(key, lo, hi) end
        end
    end
    return true
end

function geometry.verify(route, from, to, vehicles, definitions, reader, occupied, budget)
    budget = budget or {remaining = geometry.default_budget}
    local clear = terrain(reader, budget)
    return sweep(route, from, to, vehicles, definitions, clear, occupied, budget)
end

function geometry.verify_profile(route, from, to, vehicles, definitions, occupied, budget)
    budget = budget or {remaining = geometry.default_budget}
    return sweep(route, from, to, vehicles, definitions, nil, occupied, budget)
end

-- Build contacts from the same swept chassis and axle shapes as terrain
-- checks. Only the entity's world-space collision box is compared here.
function geometry.contact_probe(route, from, to, vehicle, def)
    local co = vehicle.offset + (from + to) * .5
    local vehicle_frame = vehicle_shapes(route, co, math.abs(to - from) * .5, vehicle, def)
    if not vehicle_frame then return end
    local pieces, pose = vehicle_frame.pieces, vehicle_frame.pose
    local low, high
    for i, original in ipairs(pieces) do
        local piece = swept_shape(original)
        pieces[i] = piece
        local x = projection(piece, world_axes[1]) + piece.pad
        local y = projection(piece, world_axes[2]) + piece.pad
        local z = projection(piece, world_axes[3]) + piece.pad
        local a, b = V.offset(piece.center, -x, -y, -z), V.offset(piece.center, x, y, z)
        low = low and V.new(math.min(low.x, a.x), math.min(low.y, a.y), math.min(low.z, a.z)) or a
        high = high and V.new(math.max(high.x, b.x), math.max(high.y, b.y), math.max(high.z, b.z)) or b
    end
    return low, high, function(pos, bounds)
        if not box_values(bounds, 8) then return false end
        local target = box(pos, world_axes, bounds)
        for _, piece in ipairs(pieces) do
            if intersects(piece, target, piece.pad) then return true end
        end
        return false
    end, pose
end

function geometry.verify_exit(pos, collisionbox, route, distance, vehicles, definitions, reader, occupied, budget)
    if not box_values(collisionbox, 2) then return nil, "invalid_exit_box" end
    budget = budget or {remaining = geometry.default_budget}
    local clear, cell = terrain(reader, budget)
    local standing = box(pos, world_axes, collisionbox)
    local floor_y = pos.y + collisionbox[2]
    -- Permit a standing box to touch its support without accepting a body
    -- penetration. An exit needs a solid top surface beneath its footprint.
    local body = copy_array(collisionbox, 6)
    body[2] = body[2] + 0.00001
    local ok, reason = clear(box(pos, world_axes, body), 0, true)
    if not ok then return nil, reason end
    for _, x in ipairs({-0.75, 0.75}) do
        for _, z in ipairs({-0.75, 0.75}) do
            local point = V.new(standing.center.x + standing.half.x * x, floor_y,
                standing.center.z + standing.half.z * z)
            local nearest = V.round(V.offset(point, 0, -0.00001, 0))
            local lowest = V.round(V.offset(point, 0, -0.08, 0))
            local supported = false
            for y = nearest.y, lowest.y, -1 do
                local node, failure = cell(V.new(nearest.x, y, nearest.z))
                if not node then return nil, failure end
                if node.hazard then return nil, "unsafe_exit_support" end
                for _, support in ipairs(node.boxes) do
                    local top = support.center.y + support.half.y
                    supported = supported or (top <= floor_y + epsilon and top >= floor_y - 0.08
                        and math.abs(point.x - support.center.x) <= support.half.x
                        and math.abs(point.z - support.center.z) <= support.half.z)
                end
                if supported then break end
            end
            if not supported then return nil, "unsafe_exit_support" end
        end
    end
    local previous
    for _, vehicle in ipairs(vehicles) do
        local assigned = occupied == true or (occupied and occupied[vehicle.id])
        local car, failure = vehicle_shapes(route, distance + vehicle.offset,
            0, vehicle, definitions[vehicle.type], assigned)
        if not car then return nil, failure end
        if previous then
            local link = coupler(previous.plus, car.minus, previous.pose.axes[3])
            local safe, why = compare(standing, link, link.radius, budget)
            if not safe then return nil, why or "exit_occupied" end
        end
        for _, piece in ipairs(car.pieces) do
            if not piece.hazards_only then
                local safe, why = compare(standing, piece, 0, budget)
                if not safe then return nil, why or "exit_occupied" end
            end
        end
        previous = car
    end
    return true
end

return geometry
