-- Local disembarkation using the player's standing box and native node boxes.
local V = vector
local epsilon = 0.00001
local offsets = {{1.08, 0}, {1.55, 0}, {1.25, .65}, {1.25, -.65}}
local connected = {V.new(1, 0, 0), V.new(-1, 0, 0), V.new(0, 1, 0),
    V.new(0, -1, 0), V.new(0, 0, 1), V.new(0, 0, -1)}

local function bounds(pos, box)
    return V.offset(pos, box[1], box[2], box[3]), V.offset(pos, box[4], box[5], box[6])
end

local function valid_box(box)
    if type(box) ~= "table" or #box ~= 6 then return false end
    for axis = 1, 3 do
        if not (box[axis] >= -8 and box[axis] < box[axis + 3] and box[axis + 3] <= 8) then
            return false
        end
    end
    return true
end

local function available(pos)
    local node = core.get_node_or_nil(pos)
    return node and node.name ~= "ignore" and core.registered_nodes[node.name]
end

local function clear(low, high, authorize)
    local first = V.round(V.offset(low, epsilon, epsilon, epsilon))
    local last = V.round(V.offset(high, -epsilon, -epsilon, -epsilon))
    -- Check neighboring cells for protruding node boxes.
    for x = first.x - 1, last.x + 1 do
        for y = first.y - 1, last.y + 1 do
            for z = first.z - 1, last.z + 1 do
                local pos = V.new(x, y, z)
                local inside = x >= first.x and x <= last.x and y >= first.y and y <= last.y
                    and z >= first.z and z <= last.z
                local def = available(pos)
                if not def or (inside and authorize and not authorize(pos)) then return false end
                if def.walkable then
                    local config = def.collision_box or def.node_box
                    if config and config.type == "connected" then
                        for _, offset in ipairs(connected) do
                            if not available(V.add(pos, offset)) then return false end
                        end
                    end
                    for _, node_box in ipairs(core.get_node_boxes("collision_box", pos)) do
                        local a, b = bounds(pos, node_box)
                        if low.x < b.x - epsilon and high.x > a.x + epsilon
                                and low.y < b.y - epsilon and high.y > a.y + epsilon
                                and low.z < b.z - epsilon and high.z > a.z + epsilon then return false end
                    end
                end
            end
        end
    end
    return true
end

local function standing(pos, box, authorize)
    if not valid_box(box) then return false end
    local low, high = bounds(pos, box)
    return clear(low, high, authorize)
end

local function beside(pose, box, authorize)
    if not valid_box(box) then return end
    local axle_y = (pose.front_axle.y + pose.rear_axle.y) * .5
    local right, forward = pose.axes[1], pose.axes[3]
    for _, offset in ipairs(offsets) do
        for _, side in ipairs({1, -1}) do
            local foot = V.add(pose.position,
                V.add(V.multiply(right, side * offset[1]), V.multiply(forward, offset[2])))
            foot.y = axle_y + .10 + forward.y * offset[2]
            local pos = V.offset(foot, 0, -box[2], 0)
            if standing(pos, box, authorize) then
                -- A low probe across the short lateral path catches intervening
                -- walls without requiring clearance for the attached avatar.
                local from = V.offset(pose.position, 0, foot.y - pose.position.y, 0)
                local low = V.new(math.min(from.x, foot.x) - .08, foot.y + .22, math.min(from.z, foot.z) - .08)
                local high = V.new(math.max(from.x, foot.x) + .08, foot.y + .42, math.max(from.z, foot.z) + .08)
                if clear(low, high) then return pos end
            end
        end
    end
end

return {standing = standing, beside = beside}
