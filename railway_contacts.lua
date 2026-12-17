return function(geometry, definitions, passengers)
    local cooldown = setmetatable({}, {__mode = "k"})
    local impact_interval = 500000
    local damage_threshold = 3

    local function ignores(entity)
        return entity and (passengers.is_projection(entity) or entity.name == "carts:cart"
            or entity.name:match("^advtrains:") or entity.name:match("^minecart:"))
    end

    local function horizontal(v)
        return vector.new(v.x, 0, v.z)
    end

    local function candidates(low, high)
        return core.objects_in_area(vector.offset(low, -2, -2, -2), vector.offset(high, 2, 1, 2))
    end

    local function placement_clear(route, group, member, placer)
        local low, high, touching = geometry.contact_probe(route, group.distance, group.distance,
            member, definitions[member.type])
        if not low then return nil, "external_object" end
        for object in candidates(low, high) do
            local entity = object:get_luaentity()
            if not ignores(entity) and (not entity or entity.name ~= "__builtin:item") then
                local properties, pos = object:get_properties(), object:get_pos()
                if properties and pos and (object:is_player()
                        or (properties.physical and properties.collide_with_objects))
                        and touching(pos, properties.collisionbox) then
                    return nil, object == placer and "placer_on_track" or "external_object"
                end
            end
        end
        return true
    end

    local function impact(route, group, from, to, speed, budget)
        local now = core.get_us_time()
        for _, member in ipairs(group.vehicles) do
            if budget.remaining <= 0 then return end
            local low, high, touching, pose = geometry.contact_probe(route, from, to, member, definitions[member.type])
            if not low then return end
            local ahead = vector.multiply(vector.normalize(horizontal(pose.axes[3])), member.orientation * group.direction)
            local side = vector.new(ahead.z, 0, -ahead.x)
            for object in candidates(low, high) do
                budget.remaining = budget.remaining - 1
                local entity, player = object:get_luaentity(), object:is_player()
                if not ignores(entity) and not object:get_attach() and (cooldown[object] or 0) <= now then
                    local properties, pos = object:get_properties(), object:get_pos()
                    if properties and pos and (player or properties.physical) and object:get_hp() > 0
                            and touching(pos, properties.collisionbox) and not core.is_protected(vector.round(pos), group.owner) then
                        local sign = vector.dot(vector.subtract(pos, pose.position), side) >= 0 and 1 or -1
                        local push = vector.add(vector.multiply(side, sign * (1.7 + speed * .42)),
                            vector.multiply(ahead, .6 + speed * .27))
                        push.y = .3 + speed * .13
                        cooldown[object] = now + impact_interval
                        object:add_velocity(push)
                        if speed > damage_threshold and (not entity or entity.name ~= "__builtin:item") then
                            local amount = math.max(1, math.floor(1 + (speed - damage_threshold) * 2))
                            object:punch(passengers.get_projection(group.id, member.id), 1,
                                {full_punch_interval = 1, damage_groups = {fleshy = amount}}, vector.normalize(push))
                        end
                    end
                end
                if budget.remaining <= 0 then return end
            end
        end
    end
    return {placement_clear = placement_clear, impact = impact}
end
