-- Position-specific visuals share the original node's callbacks and resources.
local visual = {variants = {}}
local by_name = visual.variants
local hash = core.hash_node_position
local pending, queued, warned = {}, {}, {}
local head, tail = 1, 0

local function offset_key(offset)
    return ("%d,%d,%d"):format(offset.x, offset.y, offset.z)
end

function visual.declare(def, integer, identifier)
    local cells, added = {}, {}
    for _, cell in ipairs(def.cells) do cells[offset_key(cell.relative)] = cell end
    for _, entry in ipairs(def.formed_variants or {}) do
        local p = entry.offset
        assert(type(p) == "table" and integer(p.x, -15, 15) and integer(p.y, -15, 15)
            and integer(p.z, -15, 15), "Invalid formed member offset")
        local key = offset_key(p)
        local cell = cells[key]
        local base, idle, active = entry.base_node, entry.formed_node, entry.active_node
        local adjustment = entry.rotation_offset or 0
        assert(cell and cell.symbol.role ~= "air" and table.indexof(cell.symbol.nodes, base) ~= -1,
            "Formed variant needs a physical member and an allowed original node")
        local controller = cell.symbol.role == "controller"
        assert(not controller or (base == def.controller and adjustment == 0),
            "Formed controllers use the construction controller and its rotation")
        assert(active == nil or (controller and active ~= idle), "Expected a distinct working controller visual")
        assert(not controller or (#def.controller_names == 1 and not def.active_controller),
            "Use active_node for a formed controller")
        assert(integer(adjustment, 0, 3), "Expected horizontal visual rotation offset")
        for _, name in ipairs({idle or false, active}) do
            assert(identifier(name) and name:find(":", 1, true) and not by_name[name] and not added[name]
                and name ~= base, "Invalid or duplicate formed node")
        end
        cell.visuals = cell.visuals or {}
        assert(not cell.visuals[base], "Duplicate formed mapping for this offset and original node")
        local variant = {
            base = base, idle = idle, active = active, adjustment = adjustment, offset = vector.copy(p),
            definition = def.id, version = def.version, role = cell.symbol.role,
            port_id = cell.symbol.port_id, face = cell.symbol.face,
        }
        added[idle] = variant
        if active then added[active] = variant end
        cell.visuals[base] = variant
    end
    return added
end

function visual.install(name, variant, api)
    local node, base = core.registered_nodes[name], core.registered_nodes[variant.base]
    if not node or not base or node.paramtype2 ~= "facedir" then return false end
    local groups = table.copy(base.groups or {})
    groups.not_in_creative_inventory = 1
    groups.luantorio_multiblock_member = 1
    local override = {
        groups = groups, description = base.description, drop = variant.base,
        on_place = function(stack) return stack end,
        on_rotate = function() return false end,
        on_construct = function(pos)
            api.notify_node_changed(pos)
            visual.enqueue(pos)
        end,
        can_dig = function(pos, player)
            return api.can_dig_visual(pos) and (not base.can_dig or base.can_dig(pos, player))
        end,
    }
    if variant.face then
        local required = api.rotate_face(variant.face, 0)
        for _, face in ipairs({"front", "right", "back", "left"}) do
            if vector.equals(api.rotate_face(face, variant.adjustment), required) then
                override.connect_sides = {face}
                break
            end
        end
    end
    if variant.role == "controller" then
        for _, name in ipairs({"on_timer", "allow_metadata_inventory_take", "allow_metadata_inventory_put",
                "allow_metadata_inventory_move", "on_metadata_inventory_put", "on_metadata_inventory_take",
                "on_metadata_inventory_move"}) do
            override[name] = base[name]
        end
    else
        override.on_destruct = base.on_destruct or api.node_removed
    end
    core.override_item(name, override)
    return true
end

function visual.clear(meta)
    for _, field in ipairs({"base", "param", "uid", "instance", "generation", "rotation", "controller", "type", "version"}) do
        meta:set_string("mb_visual_" .. field, "")
    end
end

local function old_orientation(variant, param, rotation)
    if variant.role == "controller" then return param == rotation end
    if not variant.face then return param ~= nil and param >= 0 and param <= 255 and param % 1 == 0 end
    local mb = luantorio.multiblock
    return param ~= nil and param >= 0 and param <= 3 and param % 1 == 0
        and vector.equals(mb.rotate_face("front", param), mb.rotate_face(variant.face, rotation))
end

-- Validates both the visual token and the standard binding independently of the registry.
-- This also makes released or separately saved mapblocks recoverable on their next load.
function visual.token(pos, node, variant, meta)
    local rotation = tonumber(meta:get_string("mb_visual_rotation"))
    local param = tonumber(meta:get_string("mb_visual_param"))
    local uid = meta:get_string("mb_visual_uid")
    local id = meta:get_string("mb_visual_instance")
    local generation = meta:get_int("mb_visual_generation")
    local origin = core.string_to_pos(meta:get_string("mb_visual_controller"))
    if not rotation or rotation < 0 or rotation > 3 or rotation % 1 ~= 0
            or node.param2 ~= (rotation + variant.adjustment) % 4
            or not old_orientation(variant, param, rotation)
            or not origin or not vector.equals(pos, vector.add(origin,
                luantorio.multiblock.rotate_offset(variant.offset, rotation)))
            or not uid:match("^controller_%d+$") or not id:match("^mb_%d+$") or generation < 1
            or meta:get_string("mb_visual_base") ~= variant.base
            or meta:get_string("mb_visual_type") ~= variant.definition
            or meta:get_int("mb_visual_version") ~= variant.version
            or meta:get_string("mb_id") ~= id or meta:get_int("mb_generation") ~= generation then return end
    if variant.role == "controller" then
        if meta:get_string("mb_uid") ~= uid or meta:get_string("mb_type") ~= variant.definition
                or meta:get_int("mb_version") ~= variant.version or meta:get_int("mb_rotation") ~= rotation then
            return
        end
    elseif meta:get_string("mb_controller") ~= core.pos_to_string(origin)
            or meta:get_string("mb_role") ~= variant.role
            or meta:get_string("mb_port_id") ~= (variant.port_id or "") then return end
    return {uid = uid, id = id, generation = generation, rotation = rotation, origin = origin, param = param}
end

function visual.matches(record, member, node, meta)
    local variant = by_name[node.name]
    if not record or not variant or not member or not member.visuals or member.visuals[variant.base] ~= variant
            or record.definition ~= variant.definition or record.version ~= variant.version then return false end
    local token = visual.token(member.pos, node, variant, meta)
    return token ~= nil and token.uid == record.uid and token.id == record.id
        and token.generation == record.generation and token.rotation == record.rotation
        and vector.equals(token.origin, record.pos)
end

function visual.swap(record, member, node)
    local variant = member.visuals and member.visuals[node.name]
    if not variant then return end
    local meta = core.get_meta(member.pos)
    meta:set_string("mb_visual_base", node.name)
    meta:set_string("mb_visual_type", variant.definition)
    meta:set_int("mb_visual_version", variant.version)
    meta:set_int("mb_visual_param", node.param2)
    meta:set_string("mb_visual_uid", record.uid)
    meta:set_string("mb_visual_instance", record.id)
    meta:set_int("mb_visual_generation", record.generation)
    meta:set_int("mb_visual_rotation", record.rotation)
    meta:set_string("mb_visual_controller", core.pos_to_string(record.pos))
    core.swap_node(member.pos, {name = variant.idle, param2 = (record.rotation + variant.adjustment) % 4})
end

local function intersection(a, b)
    local box = {math.max(a[1], b[1]), math.max(a[2], b[2]), math.max(a[3], b[3]),
        math.min(a[4], b[4]), math.min(a[5], b[5]), math.min(a[6], b[6])}
    if box[1] < box[4] and box[2] < box[5] and box[3] < box[6] then return box end
end

-- Remove existing collision volume from the space that would newly intersect an object.
local function exposed(box, boxes, first)
    for i = first, #boxes do
        local covered = intersection(box, boxes[i])
        if covered then
            for axis = 1, 3 do
                if box[axis] < covered[axis] then
                    local slab = table.copy(box)
                    slab[axis + 3], box[axis] = covered[axis], covered[axis]
                    if exposed(slab, boxes, i + 1) then return true end
                end
                if box[axis + 3] > covered[axis + 3] then
                    local slab = table.copy(box)
                    slab[axis], box[axis + 3] = covered[axis + 3], covered[axis + 3]
                    if exposed(slab, boxes, i + 1) then return true end
                end
            end
            return false
        end
    end
    return true
end

local function clear_space(pos, current, target)
    if not core.registered_nodes[target.name].walkable then return true end
    local old = core.registered_nodes[current.name].walkable and core.get_node_boxes("collision_box", pos, current)
        or {}
    local new = core.get_node_boxes("collision_box", pos, target)
    -- Object searches are by origin. Include a margin for off-center entities and attachments.
    local reach = 16
    for object in core.objects_in_area(vector.offset(pos, -reach, -reach, -reach),
            vector.offset(pos, reach, reach, reach)) do
        local origin, properties = object:get_pos(), object:get_properties()
        local box = properties and properties.collisionbox
        if origin and box and (object:is_player() or properties.physical) then
            local x, y, z = origin.x - pos.x, origin.y - pos.y, origin.z - pos.z
            local aabb = {x + box[1], y + box[2], z + box[3], x + box[4], y + box[5], z + box[6]}
            for _, solid in ipairs(new) do
                local area = intersection(aabb, solid)
                if area and exposed(area, old, 1) then return false end
            end
        end
    end
    return true
end

function visual.restore(pos, node, token, released)
    local variant = by_name[node.name]
    local target = {name = variant.base, param2 = token.param}
    if not clear_space(pos, node, target) then return false end
    local ok = pcall(core.swap_node, pos, target)
    local current = core.get_node_or_nil(pos)
    if not ok or not current or current.name ~= target.name or current.param2 ~= target.param2 then
        visual.warn(pos, node)
        return false
    end
    local meta = core.get_meta(pos)
    visual.clear(meta)
    if released then
        for _, key in ipairs({"mb_id", "mb_generation", "mb_controller", "mb_role", "mb_port_id"}) do
            meta:set_string(key, "")
        end
        if variant.role == "controller" then
            meta:set_string("mb_state", "unformed")
            meta:set_string("mb_reason", "")
            meta:set_string("mb_accounted_at", "")
        end
    end
    return true
end

function visual.warn(pos, node)
    local key = hash(pos)
    if warned[key] == node.name then return end
    warned[key] = node.name
    core.log("warning", "[Luantorio] Inconsistent formed node " .. node.name .. " at "
        .. core.pos_to_string(pos) .. ". Verify its saved binding and construction identity.")
end

local positions = {}
function visual.enqueue(pos)
    local key = hash(pos)
    positions[key] = vector.copy(pos)
    if queued[key] then return end
    queued[key] = true
    tail = tail + 1
    pending[tail] = key
end

function visual.retry(cleanup)
    for _ = 1, math.min(8, tail - head + 1) do
        local key = pending[head]
        pending[head], queued[key] = nil, nil
        head = head + 1
        local pos = positions[key]
        positions[key] = nil
        if cleanup(pos) == "pending" then visual.enqueue(pos) end
    end
    if head > tail then head, tail = 1, 0 end
end

return visual
