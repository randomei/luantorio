return function(env, codec)
    local decoration = "luantorio:minecart_cargo_display"
    local item_name = "__builtin:item"
    local builtin = core.registered_entities[item_name]
    local set_item, on_punch, pickup = builtin.set_item, builtin.on_punch, core.item_pickup
    local default_pickups = {
        [core.nodedef_default.on_pickup] = true,
        [core.craftitemdef_default.on_pickup] = true,
        [core.tooldef_default.on_pickup] = true,
        [core.noneitemdef_default.on_pickup] = true,
    }
    local projected, locked = {}, setmetatable({}, {__mode = "k"})
    local cursor = ""
    local offsets = {vector.new(0, .35, -1.9), vector.new(-1.35, .35, 1.8), vector.new(1.35, .35, 1.8)}
    local volume = {-.29, -.18, -.37, .29, .46, .37}
    local query_radius = .69
    local clock = 0

    core.register_entity(decoration, {
        initial_properties = {
            visual = "wielditem", wield_item = "", textures = {""}, visual_size = vector.new(.23, .23, .23),
            physical = false, collide_with_objects = false, pointable = false, static_save = false,
        },
    })

    local function remove(child)
        if child and child:get_pos() then child:remove() end
    end

    local function forget(id, parent)
        local entry = projected[id]
        if not entry or entry.parent ~= parent then return end
        projected[id] = nil
        for _, child in pairs(entry.children) do remove(child) end
    end

    local function display(entry, slots)
        if entry.slots ~= slots then
            local totals, names = codec.counts(slots)
            local order = {}
            for i, name in ipairs(names) do order[name] = i end
            table.sort(names, function(a, b)
                if totals[a] == totals[b] then return order[a] < order[b] end
                return totals[a] > totals[b]
            end)
            entry.names, entry.slots = names, slots
        end
        for i, offset in ipairs(offsets) do
            local name, child = entry.names[i], entry.children[i]
            if not name then
                remove(child)
                entry.children[i], entry.displayed[i] = nil, nil
            else
                if not child or child:get_attach() ~= entry.parent then
                    remove(child)
                    child = core.add_entity(entry.parent:get_pos(), decoration)
                    entry.children[i], entry.displayed[i] = child, nil
                    if child then child:set_attach(entry.parent, "", offset, vector.new(0, 0, 18)) end
                end
                if child and entry.displayed[i] ~= name then
                    child:set_properties({wield_item = name, textures = {name}})
                    entry.displayed[i] = name
                end
            end
        end
    end

    local axes_names = {"x", "y", "z"}
    local function crosses(pos, base, nodepos, box)
        local first, last = 0, 1
        for i, axis in ipairs(axes_names) do
            local start = base[axis] - nodepos[axis]
            local delta = pos[axis] - base[axis]
            if math.abs(delta) < 1e-8 then
                if start < box[i] or start > box[i + 3] then return false end
            else
                local a, b = (box[i] - start) / delta, (box[i + 3] - start) / delta
                first, last = math.max(first, math.min(a, b)), math.min(last, math.max(a, b))
                if first > last then return false end
            end
        end
        return true
    end

    local function unobstructed(pos, base)
        local low = vector.round(vector.new(math.min(pos.x, base.x), math.min(pos.y, base.y),
            math.min(pos.z, base.z)))
        local high = vector.round(vector.new(math.max(pos.x, base.x), math.max(pos.y, base.y),
            math.max(pos.z, base.z)))
        -- Include adjacent node boxes such as fences with protruding extensions.
        for x = low.x - 1, high.x + 1 do
            for y = low.y - 1, high.y + 1 do
                for z = low.z - 1, high.z + 1 do
                    local center = vector.new(x, y, z)
                    local node = core.get_node_or_nil(center)
                    local def = node and core.registered_nodes[node.name]
                    if not def or node.name == "ignore" then return false end
                    if def.walkable then
                        for _, box in ipairs(core.get_node_boxes("collision_box", center, node)) do
                            if crosses(pos, base, center, box) then return false end
                        end
                    end
                end
            end
        end
        return true
    end

    local function candidate(object, pose)
        local ent, pos = object:get_luaentity(), object:get_pos()
        if not ent or ent.name ~= item_name or ent.set_item ~= set_item or ent.on_punch ~= on_punch
                or not pos or object:get_attach() or ent.force_out or locked[object] then return end
        local delta = vector.subtract(pos, pose.position)
        local x, y, z = vector.dot(delta, pose.axes[1]), vector.dot(delta, pose.axes[2]), vector.dot(delta, pose.axes[3])
        if x < volume[1] or y < volume[2] or z < volume[3] or x > volume[4] or y > volume[5] or z > volume[6] then
            return
        end
        local ok, stack = pcall(ItemStack, ent.itemstring)
        -- Custom pickup callbacks can require a real player or perform their
        -- own transfer. The stock Minetest Game has no pickup restrictions.
        if not ok or stack:is_empty() or not stack:is_known() or not default_pickups[stack:get_definition().on_pickup]
                or core.item_pickup ~= pickup or #core.registered_on_item_pickups > 0 then return end
        return ent, stack, pos, vector.add(pos, vector.multiply(pose.axes[2], volume[2] - y))
    end

    local function collect(entry, v, g, object, pose)
        local ent, source, pos, base = candidate(object, pose)
        if not ent or not unobstructed(pos, base) then return end
        local original, before = ent.itemstring, v.cargo
        local after, left = codec.insert(before, source)
        if left:get_count() == source:get_count() then return end
        if not env.authorize(v, g, pos) then return end
        local current, group = env.lookup(v.id)
        if current ~= v or group ~= g or v.cargo ~= before or not env.eligible(g)
                or not entry.parent:get_pos() or object:get_luaentity() ~= ent or ent.itemstring ~= original
                or not vector.equals(object:get_pos() or vector.zero(), pos) then return end

        local remainder = left:to_string()
        locked[object] = true
        local function set(raw, expected)
            pcall(set_item, ent, raw)
            if object:get_luaentity() ~= ent then return false end
            local ok, observed = pcall(ItemStack, ent.itemstring)
            return ok and observed:equals(expected)
        end
        local function hold(reason)
            local present = object:get_luaentity() == ent
            local observed = present and type(ent.itemstring) == "string" and core.encode_base64(ent.itemstring)
            env.hold(v, g, {operation = "dropped_item", reason = tostring(reason), position = pos,
                source_before = core.encode_base64(original), source_after = core.encode_base64(remainder),
                source_present = present, source_observed = observed or nil,
                dropped_by = type(ent.dropped_by) == "string" and ent.dropped_by or nil,
                generation = g.generation, before = before, after = after})
        end
        -- Keep a fully accepted source object alive until the checkpoint
        -- outcome is known so an ordinary rejection can restore it exactly.
        if not set(remainder, left) then
            if (object:get_luaentity() == ent and ent.itemstring == original) or set(original, source) then
                locked[object] = nil
            else
                hold("world_item_update_failed")
            end
            return
        end
        local ran, ok, reason = pcall(env.replace, v, after)
        if not ran or reason == "ambiguous_checkpoint" then
            hold(reason or ok)
            return
        end
        if not ok then
            if set(original, source) then locked[object] = nil else hold(reason) end
            return
        end
        if left:is_empty() then object:remove() end
        locked[object] = nil
        return true
    end

    local function has_space(slots)
        local stacks = codec.decode(slots, #slots)
        for _, stack in ipairs(stacks) do
            if stack:is_empty() or stack:get_free_space() > 0 then return true end
        end
        return false
    end

    local function visit(entry, v, g)
        local pos = entry.parent:get_pos()
        if not pos or not core.compare_block_status(vector.round(pos), "active") then
            entry.objects = nil
            return
        end
        local ok, err = pcall(display, entry, v.cargo)
        if not ok and not entry.display_error then
            entry.display_error = true
            core.log("warning", "[Luantorio] Minecart cargo display failed: " .. tostring(err))
        end
        if not env.eligible(g) or not has_space(v.cargo) then entry.objects = nil; return end
        local pose = env.pose(v, g)
        if not pose then return end
        entry.objects = entry.objects or core.objects_in_area(
            vector.offset(pos, -query_radius, -query_radius, -query_radius),
            vector.offset(pos, query_radius, query_radius, query_radius))
        for _ = 1, 16 do
            local object = entry.objects()
            if not object then entry.objects = nil; break end
            local changed = collect(entry, v, g, object, pose)
            if not env.eligible(g) or (changed and not has_space(v.cargo)) then entry.objects = nil; break end
        end
    end

    return {
        show = function(v, parent)
            if v.type ~= "luantorio:minecart_t1" and v.type ~= "luantorio:minecart_t2" then return end
            local old = projected[v.id]
            if old then forget(v.id, old.parent) end
            projected[v.id] = {parent = parent, children = {}, displayed = {}}
        end,
        hide = forget,
        step = function(dt)
            clock = clock + dt
            if clock < .25 then return end
            clock = 0
            local ids = {}
            for id in pairs(projected) do ids[#ids + 1] = id end
            table.sort(ids)
            local first = 1
            while first <= #ids and ids[first] <= cursor do first = first + 1 end
            local started = core.get_us_time()
            for i = 0, math.min(#ids, 12) - 1 do
                local id = ids[(first + i - 1) % #ids + 1]
                local entry = projected[id]
                local v, g = env.lookup(id)
                if entry then
                    if v and env.valid(g) and entry.parent:get_pos() then
                        visit(entry, v, g)
                    else
                        forget(id, entry.parent)
                    end
                end
                cursor = id
                if core.get_us_time() - started > 4000 then break end
            end
        end,
    }
end
