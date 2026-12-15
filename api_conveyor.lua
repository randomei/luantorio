local conveyor = luantorio.conveyor
conveyor.lines, conveyor.node_to_line, conveyor.machine_ports = {}, {}, {}
conveyor.dirty = false

local storage = core.get_mod_storage()
local SAVE_INTERVAL = 5
local save_elapsed = 0
local hash = core.hash_node_position
local NEIGHBORS = {
    vector.new(1, 0, 0), vector.new(-1, 0, 0),
    vector.new(0, 1, 0), vector.new(0, -1, 0),
    vector.new(0, 0, 1), vector.new(0, 0, -1),
}
local legacy_lines = {}
local node_indices = {}
local horizontal = {NEIGHBORS[1], NEIGHBORS[2], NEIGHBORS[5], NEIGHBORS[6]}
local facedir_up = {
    vector.new(0, 1, 0), vector.new(0, 0, 1), vector.new(0, 0, -1),
    vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, -1, 0),
}

function conveyor.is_conveyor(name)
    return conveyor.get_node_kind(name) == "belt"
end

local function get_flow_dir(node)
    return vector.multiply(core.facedir_to_dir(node.param2), -1)
end

function conveyor.get_topology_node(pos)
    local node = core.get_node(pos)
    if node.name == "ignore" then
        core.load_area(pos)
        node = core.get_node(pos)
    end
    return node
end

local get_topology_node = conveyor.get_topology_node

function conveyor.register_machine_ports(name, def)
    conveyor.machine_ports[name] = {
        inputs = def.inputs or {},
        outputs = def.outputs or {},
        reverse_sides = def.reverse_sides,
    }
end

local function flow_dir_to_param2(dir)
    return core.dir_to_facedir(vector.multiply(dir, -1), dir.y ~= 0)
end

local function machine_faces(node)
    local facedir = node.param2 % 32
    if facedir >= 24 then facedir = facedir % 4 end
    local back = core.facedir_to_dir(facedir)
    local up = facedir_up[math.floor(facedir / 4) + 1]
    local right = vector.cross(up, back)
    local ports = conveyor.machine_ports[node.name]
    if ports and ports.reverse_sides then right = vector.multiply(right, -1) end
    return {
        back = back,
        front = vector.multiply(back, -1),
        right = right,
        left = vector.multiply(right, -1),
        top = up,
        bottom = vector.multiply(up, -1),
    }
end

function conveyor.get_machine_face_dir(node, face)
    return machine_faces(node)[face]
end

local function neighbor_role(neighbor, pos, node, tier)
    if tier and conveyor.get_node_kind(node.name)
            and not conveyor.are_compatible(tier, conveyor.get_node_tier(node.name)) then return "solid" end
    local offset = vector.subtract(pos, neighbor)
    if conveyor.is_conveyor(node.name) then
        local flow = get_flow_dir(node)
        if vector.equals(offset, flow) then return "conveyor_in" end
        if vector.equals(offset, vector.multiply(flow, -1)) then return "conveyor_out" end
        return "conveyor_side"
    end

    if luantorio.lifts and luantorio.lifts.is_lift(node.name) then
        return luantorio.lifts.get_neighbor_role(neighbor, pos)
    end

    local multiblock = luantorio.multiblock
    if multiblock and multiblock.node_kind(node.name) == "port" then
        local port = multiblock.get_port(neighbor)
        if port and vector.equals(offset, port.direction) then
            if port.role == "item_input" then return "machine_input" end
            if port.role == "item_output" then return "machine_output" end
        end
        return "solid"
    end

    local ports = conveyor.machine_ports[node.name]
    if ports then
        for face, direction in pairs(machine_faces(node)) do
            if vector.equals(offset, direction) then
                if ports.outputs[face] then return "machine_output" end
                if ports.inputs[face] then return "machine_input" end
                break
            end
        end
        return "solid"
    end
    if luantorio.storage.is_cache(node.name) or node.name == "luantorio:strongbox" then return "storage" end
    return "none"
end

function conveyor.get_neighbor_role(neighbor, pos, tier)
    tier = tier or conveyor.get_node_tier(core.get_node(pos).name)
    return neighbor_role(neighbor, pos, get_topology_node(neighbor), tier)
end

local function has_connected_head(pos, flow)
    local role = conveyor.get_neighbor_role(vector.add(pos, flow), pos)
    return role == "conveyor_out" or role == "conveyor_side" or role == "storage" or role == "machine_input"
end

local function has_connected_tail(pos, flow)
    for _, dir in ipairs(horizontal) do
        local role = conveyor.get_neighbor_role(vector.add(pos, dir), pos)
        if role == "conveyor_in" or role == "machine_output" then return true end
    end
    return conveyor.get_neighbor_role(vector.subtract(pos, flow), pos) == "storage"
end

local function collect_ports(pos, pointed, player_name, tier)
    local sources, targets = {}, {}
    local function add(list, kind, neighbor, dir, priority, aligned)
        local score = vector.equals(neighbor, pointed) and 1 or 0
        if aligned then score = score + 2 end
        list[#list + 1] = {
            kind = kind, pos = neighbor, dir = dir, priority = priority, score = score,
        }
    end

    for _, dir in ipairs(horizontal) do
        local neighbor = vector.add(pos, dir)
        local node = get_topology_node(neighbor)
        local role = neighbor_role(neighbor, pos, node, tier)
        if conveyor.is_conveyor(node.name) and role ~= "solid" then
            local flow = get_flow_dir(node)
            if not has_connected_head(neighbor, flow)
                    and (role == "conveyor_in" or not core.is_protected(neighbor, player_name)) then
                add(sources, "head", neighbor, dir, 3, role == "conveyor_in")
            end
            if not has_connected_tail(neighbor, flow) then
                add(targets, "tail", neighbor, dir, 3, role == "conveyor_out")
            end
        elseif role == "machine_output" then
            add(sources, role, neighbor, dir, 2)
        elseif role == "machine_input" then
            add(targets, role, neighbor, dir, 2)
        elseif role == "storage" then
            add(sources, role, neighbor, dir, 1)
            add(targets, role, neighbor, dir, 1)
        end
    end

    local function preferred(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        if a.score ~= b.score then return a.score > b.score end
        return hash(a.pos) < hash(b.pos)
    end
    table.sort(sources, preferred)
    table.sort(targets, preferred)
    return sources, targets
end

local function choose_placement_flow(sources, targets, default_flow)
    local best_source, best_target, best_score
    for _, source in ipairs(sources) do
        for _, target in ipairs(targets) do
            local score = source.priority + target.priority
            if not vector.equals(source.pos, target.pos) and (not best_score or score > best_score) then
                best_source, best_target, best_score = source, target, score
            end
        end
    end
    if best_source then
        return best_target.dir, best_source.kind == "head" and best_source.pos or nil
    end

    local source, target = sources[1], targets[1]
    if source and source.kind == "head" then return vector.multiply(source.dir, -1), source.pos end
    if target and target.kind == "tail" then return target.dir end
    if source and source.kind == "machine_output" then return vector.multiply(source.dir, -1) end
    if target and target.kind == "machine_input" then return target.dir end
    if source then return vector.multiply(source.dir, -1) end
    return default_flow
end

function conveyor.place(stack, placer, pointed)
    if pointed.type ~= "node" or not placer or not placer:is_player() then
        return core.item_place(stack, placer, pointed)
    end

    local under = core.get_node(pointed.under)
    local under_def = core.registered_nodes[under.name]
    local pos = under_def and under_def.buildable_to and pointed.under or pointed.above
    local name = placer:get_player_name()
    if core.is_protected(pos, name) then
        core.record_protection_violation(pos, name)
        return stack
    end

    local flow = get_flow_dir({param2 = core.dir_to_facedir(placer:get_look_dir())})
    local bend_pos
    if not placer:get_player_control().sneak then
        local sources, targets = collect_ports(pos, pointed.under, name, conveyor.get_node_tier(stack:get_name()))
        flow, bend_pos = choose_placement_flow(sources, targets, flow)
    end

    -- Bend only after placement succeeds, and rebuild once both directions are set.
    local leftover, placed = core.item_place_node(stack, placer, pointed, flow_dir_to_param2(flow), true)
    if placed and conveyor.is_conveyor(core.get_node(placed).name) then
        if bend_pos and vector.equals(placed, pos) then
            local node = get_topology_node(bend_pos)
            local direction = vector.subtract(placed, bend_pos)
            if conveyor.is_conveyor(node.name)
                    and conveyor.are_compatible(conveyor.get_node_tier(node.name),
                        conveyor.get_node_tier(core.get_node(placed).name))
                    and not vector.equals(get_flow_dir(node), direction)
                    and not core.is_protected(bend_pos, name)
                    and not has_connected_head(bend_pos, get_flow_dir(node)) then
                node.param2 = flow_dir_to_param2(direction)
                core.swap_node(bend_pos, node)
            end
        end
        conveyor.on_placed(placed)
    end
    return leftover, placed
end

local function id_at(pos)
    return "line_" .. core.pos_to_string(pos)
end

local function index_node(key, id, index)
    conveyor.node_to_line[key] = id
    node_indices[key] = index
end

local saved = storage:get_string("conveyor_lines")
if saved ~= "" then
    local now = core.get_us_time()
    for id, line in pairs(core.parse_json(saved) or {}) do
        if line.tail_pos and line.head_pos and line.source_pos and line.target_pos then
            line.queue = line.queue or {}
            line.nodes = line.nodes or {}
            if #line.nodes == 0 and line.flow_dir then
                -- Old saves stored a straight line as its start, direction and length.
                for i = 1, line.length do
                    line.nodes[i] = vector.add(line.tail_pos, vector.multiply(line.flow_dir, i - 1))
                end
                legacy_lines[id] = true
            end
            if #line.nodes > 0 then
                line.length = #line.nodes
                line.flow_dir = nil
                conveyor.restore_timing(line, now)
                conveyor.lines[id] = line
                for i, pos in ipairs(line.nodes) do index_node(hash(pos), id, i) end
            end
        end
    end
end

function conveyor.save()
    conveyor.write_lines(storage, "conveyor_lines", conveyor.lines)
    conveyor.dirty = false
    save_elapsed = 0
end

function conveyor.mark_dirty()
    conveyor.dirty = true
end

core.register_on_shutdown(function()
    if conveyor.dirty then conveyor.save() end
end)

function conveyor.spawn_path_visual(lines, id, item, path, spawn_time_us)
    local line = lines[id]
    local interval = line and conveyor.interval(line.tier)
    if not interval then return end
    local object = core.add_entity(path[1], "luantorio:visual_item", core.write_json({item = item.name}))
    if not object then return end
    local entity = object:get_luaentity()
    entity.lines = lines
    entity.line = line
    entity.line_id = id
    entity.waypoints = path
    entity.wp_index = 1
    entity.speed = 1000000 / interval
    entity.distance = 0
    entity.last_step = spawn_time_us
    object:set_velocity(vector.multiply(vector.normalize(vector.subtract(path[2], path[1])), entity.speed))
    conveyor.track_visual(item, object)
end

local function spawn_visual_item(line, item, start_index, spawn_time_us, source_pos)
    local center = line.nodes[start_index]
    local previous = line.nodes[start_index - 1] or line.source_pos
    if source_pos and vector.distance(center, source_pos) == 1 then previous = source_pos end
    local direction = vector.subtract(center, previous)
    local height = vector.new(0, -0.25, 0)
    local inset = line.tier == 1 and 0.35 or 0.5
    local path = {vector.add(vector.subtract(center, vector.multiply(direction, inset)), height)}
    for i = start_index, line.length do
        path[#path + 1] = vector.add(line.nodes[i], height)
    end
    path[#path + 1] = vector.add(vector.multiply(vector.add(line.head_pos, line.target_pos), 0.5), height)
    conveyor.spawn_path_visual(conveyor.lines, id_at(line.tail_pos), item, path, spawn_time_us)
end

local function enqueue(line, name, start_index, now, source_pos)
    local item = {
        name = name,
        count = 1,
        ready_time = now + (line.length - start_index + 1) * conveyor.interval(line.tier),
        start_index = start_index,
        spawn_time = now,
    }
    -- A side-loaded item can arrive before items that entered farther upstream.
    local index = #line.queue + 1
    while index > 1 and line.queue[index - 1].ready_time > item.ready_time do index = index - 1 end
    table.insert(line.queue, index, item)
    spawn_visual_item(line, item, start_index, now, source_pos)
    conveyor.mark_dirty()
end

-- Check a known path before mutating its queue. Cached validation lasts
-- only for one scheduler pass. Unknown members retain their old ownership.
local checked = setmetatable({}, {__mode = "k"})
local function verify(id, line)
    local now = conveyor.now()
    local previous = checked[line]
    if previous and previous.now == now then return previous.valid end
    local result = {now = now, valid = false}
    checked[line] = result
    if line.invalid then return false end
    for i, pos in ipairs(line.nodes) do
        local node = get_topology_node(pos)
        if node.name == "ignore" then return false end
        local target = line.nodes[i + 1] or line.target_pos
        if not conveyor.is_conveyor(node.name)
                or not conveyor.are_compatible(line.tier, conveyor.get_node_tier(node.name))
                or conveyor.node_to_line[hash(pos)] ~= id
                or not vector.equals(vector.add(pos, get_flow_dir(node)), target)
                or (i == 1 and not vector.equals(vector.subtract(pos, get_flow_dir(node)), line.source_pos)) then
            conveyor.defer_rebuild(conveyor.reconcile, pos)
            return false
        end
    end
    result.valid = true
    return true
end

function conveyor.insert_at(pos, name, count, source_pos)
    if count < 1 then return count end
    local key = hash(pos)
    local id = conveyor.node_to_line[key]
    local line = conveyor.lines[id]
    local now = conveyor.now()
    local logical = line and conveyor.admission_time(line, now)
    if not logical then return count end

    local node = core.get_node(pos)
    if not conveyor.is_conveyor(node.name)
            or not conveyor.are_compatible(line.tier, conveyor.get_node_tier(node.name)) then
        conveyor.defer_rebuild(conveyor.reconcile, pos)
        return count
    end
    if source_pos then
        local source = core.get_node(source_pos)
        local entry = vector.subtract(pos, source_pos)
        local flow = get_flow_dir(node)
        if conveyor.connection_problem(source.name, node.name) or vector.distance(pos, source_pos) ~= 1
                or vector.equals(entry, vector.multiply(flow, -1))
                or ((entry.y ~= 0 or flow.y ~= 0) and not vector.equals(entry, flow))
                or (conveyor.is_conveyor(source.name) and not vector.equals(get_flow_dir(source), entry))
                or (conveyor.get_node_kind(source.name) == "lift"
                    and luantorio.lifts.get_neighbor_role(source_pos, pos) ~= "machine_output") then
            return count
        end
        if conveyor.node_to_line[hash(source_pos)] == id then return count end
    end
    if not verify(id, line) then return count end

    conveyor.record_admission(line, logical)
    enqueue(line, name, node_indices[key], logical, source_pos)
    conveyor.sync_ui(id)
    return count - 1
end

function conveyor.sync_queue_inventory(inv_name, line)
    local inv = core.get_inventory({type = "detached", name = inv_name})
    if not inv or not line then return end

    local item_counts = {}
    local item_order = {}
    for _, item in ipairs(line.queue) do
        if not item_counts[item.name] then
            item_counts[item.name] = 0
            table.insert(item_order, item.name)
        end
        item_counts[item.name] = item_counts[item.name] + item.count
    end

    local stacks_to_show = {}
    for _, name in ipairs(item_order) do
        local count = item_counts[name]
        local max_stack = core.registered_items[name] and core.registered_items[name].stack_max or 99
        while count > 0 do
            local take = math.min(count, max_stack)
            table.insert(stacks_to_show, name .. " " .. take)
            count = count - take
        end
    end

    local rows = math.max(1, math.ceil(#stacks_to_show / 8))
    local inv_size = rows * 8
    inv:set_size("main", inv_size)

    for i = 1, inv_size do
        inv:set_stack("main", i, stacks_to_show[i] or "")
    end
end

function conveyor.sync_ui(line_id)
    conveyor.sync_queue_inventory("luantorio_line_" .. line_id, conveyor.lines[line_id])
end

-- An edge into a horizontal turn is valid only when both belts are horizontal.
-- Preserve existing straight vertical lines and keep facing pairs separate.
local function feeds(from, to)
    return conveyor.are_compatible(from.tier, to.tier)
        and vector.equals(from.target, to.pos) and not vector.equals(to.target, from.pos)
        and (vector.equals(from.flow, to.flow) or (from.flow.y == 0 and to.flow.y == 0))
end

local function prefer_feeder(entry, candidate)
    local current = entry.previous
    if not current then return true end
    local straight = vector.equals(entry.flow, candidate.flow)
    if straight ~= vector.equals(entry.flow, current.flow) then return straight end
    return candidate.key < current.key
end

-- Include former line members so a junction change can reassign both feeders
-- and a split can reclaim items without rebuilding either half twice.
local function collect(seeds, removed_id)
    local entries, queue, old_lines = {}, {}, {}
    local unavailable
    local function add(entry)
        if entry and not entry.queued then
            entry.queued = true
            queue[#queue + 1] = entry
        end
    end
    local function get(pos)
        local key = hash(pos)
        if entries[key] == nil then
            local node = get_topology_node(pos)
            entries[key] = false
            if conveyor.is_conveyor(node.name) then
                local flow = get_flow_dir(node)
                entries[key] = {pos = pos, key = key, node = node, flow = flow, target = vector.add(pos, flow),
                    tier = conveyor.get_node_tier(node.name)}
            end
        end
        return entries[key]
    end
    local function include_old(id)
        local line = conveyor.lines[id]
        if line and not old_lines[id] then
            old_lines[id] = line
            for _, pos in ipairs(line.nodes) do
                local entry = get(pos)
                if entry then
                    add(entry)
                elseif get_topology_node(pos).name == "ignore" then
                    unavailable = true
                end
            end
        end
    end

    include_old(removed_id)
    for _, pos in ipairs(seeds) do
        include_old(conveyor.node_to_line[hash(pos)])
        add(get(pos))
    end
    local index = 1
    while index <= #queue do
        local entry = queue[index]
        index = index + 1
        include_old(conveyor.node_to_line[entry.key])
        for _, dir in ipairs(NEIGHBORS) do
            local neighbor = get(vector.add(entry.pos, dir))
            if neighbor then
                if feeds(neighbor, entry) then
                    add(neighbor)
                    if prefer_feeder(entry, neighbor) then entry.previous = neighbor end
                elseif feeds(entry, neighbor) then
                    add(neighbor)
                end
            end
        end
    end
    return queue, old_lines, unavailable
end

local function visual_variant(entry, previous)
    local style = "straight"
    if previous then
        local incoming, outgoing = previous.flow, entry.flow
        local cross = incoming.x * outgoing.z - incoming.z * outgoing.x
        if cross ~= 0 then
            local target = get_topology_node(entry.target).name
            local connected_lift = conveyor.get_node_kind(target) == "lift"
            if connected_lift then
                connected_lift = neighbor_role(entry.target, entry.pos, {name = target}, entry.tier) == "machine_input"
            end
            if entry.next or (target ~= "air" and not conveyor.connection_problem(entry.node.name, target)
                    and (conveyor.get_node_kind(target) ~= "lift" or connected_lift)) then
                style = cross > 0 and "left" or "right"
            end
        end
    end
    return conveyor.transport_variant("belt", entry.tier, style)
end

local function trace(entries)
    local paths, at = {}, {}
    for _, entry in ipairs(entries) do
        if entry.previous then entry.previous.next = entry end
    end
    table.sort(entries, function(a, b) return a.key < b.key end)

    local function trace_from(tail)
        local path = {entries = {}, nodes = {}, queue = {}, last_pull_time = 0, jammed = false, tier = tail.tier}
        local entry = tail
        while entry and not at[entry.key] do
            at[entry.key] = path
            path.entries[#path.entries + 1] = entry
            path.nodes[#path.nodes + 1] = entry.pos
            entry = entry.next
        end
        local head = path.entries[#path.entries]
        path.tail_pos = tail.pos
        path.head_pos = head.pos
        path.source_pos = vector.subtract(tail.pos, tail.flow)
        path.target_pos = head.target
        path.length = #path.nodes
        path.id = id_at(tail.pos)
        paths[#paths + 1] = path
    end

    for _, entry in ipairs(entries) do
        if not entry.previous then trace_from(entry) end
    end
    -- A loop has no tail. Anchor it consistently and let its exit jam on itself.
    for _, entry in ipairs(entries) do
        if not at[entry.key] then trace_from(entry) end
    end
    return paths, at
end

local function same_path(old, path)
    if not old or not conveyor.are_compatible(old.tier, path.tier) or old.length ~= path.length
            or not vector.equals(old.source_pos, path.source_pos)
            or not vector.equals(old.target_pos, path.target_pos) then
        return false
    end
    for i, pos in ipairs(path.nodes) do
        if not vector.equals(pos, old.nodes[i]) then return false end
    end
    return true
end

local function reclaim(old_lines, at, drop_pos)
    local pools = {}
    for id, line in pairs(old_lines) do
        local pool = {line = line, id = id, destinations = {}}
        local seen = {}
        for _, pos in ipairs(line.nodes) do
            local path = at[hash(pos)]
            if path and conveyor.are_compatible(line.tier, path.tier) and not seen[path] then
                seen[path] = true
                pool.destinations[#pool.destinations + 1] = path
            end
        end
        pools[#pools + 1] = pool
    end
    -- Reclaim lines with fewer surviving paths before sharing split capacity.
    table.sort(pools, function(a, b)
        if #a.destinations == #b.destinations then return a.id < b.id end
        return #a.destinations < #b.destinations
    end)

    local now = core.get_us_time()
    for _, pool in ipairs(pools) do
        local destination = 1
        for _, item in ipairs(pool.line.queue) do
            conveyor.retire_visual(item)
            local path = pool.destinations[destination]
            while path and #path.queue >= path.length do
                destination = destination + 1
                path = pool.destinations[destination]
            end
            if path then
                item.start_index = 1
                item.spawn_time = now
                item.ready_time = now + (path.length + #path.queue) * conveyor.interval(path.tier)
                path.queue[#path.queue + 1] = item
                path.received_salvage = true
            else
                core.add_item(drop_pos, item.name .. " " .. item.count)
            end
        end
    end
end

local function rebuild(seeds, changed_pos, removed_id)
    if conveyor.transferring() then
        conveyor.defer_rebuild(conveyor.reconcile, changed_pos)
        return
    end
    local entries, old_lines, unavailable = collect(seeds, removed_id)
    if unavailable then return end
    local paths, at = trace(entries)
    local changed = false
    for _, path in ipairs(paths) do
        local id = path.id
        if same_path(old_lines[id], path) then
            path.unchanged = true
            path.queue = old_lines[id].queue
            checked[old_lines[id]] = nil
            changed = changed or legacy_lines[id] == true
            old_lines[id] = nil
        else
            changed = true
        end
        legacy_lines[id] = nil
    end
    for id, line in pairs(old_lines) do
        for _, pos in ipairs(line.nodes) do
            local key = hash(pos)
            if conveyor.node_to_line[key] == id then index_node(key, nil, nil) end
        end
        conveyor.lines[id] = nil
        legacy_lines[id] = nil
        changed = true
    end

    reclaim(old_lines, at, changed_pos)
    for _, path in ipairs(paths) do
        local id = path.id
        for i, entry in ipairs(path.entries) do
            local name = visual_variant(entry, path.entries[i - 1])
            if entry.node.name ~= name then
                core.swap_node(entry.pos, {name = name, param2 = entry.node.param2})
            end
            index_node(entry.key, id, i)
            local meta = core.get_meta(entry.pos)
            if meta:get_string("line_id") ~= id then meta:set_string("line_id", id) end
            if meta:get_int("line_index") ~= i then meta:set_int("line_index", i) end
        end
        if not path.unchanged then
            -- Only persist position arrays and queue data, never graph pointers.
            path.entries, path.id, path.received_salvage = nil, nil, nil
            conveyor.lines[id] = path
            conveyor.sync_ui(id)
        elseif path.received_salvage then
            conveyor.sync_ui(id)
        end
    end
    for id in pairs(old_lines) do
        if not conveyor.lines[id] then
            core.remove_detached_inventory("luantorio_line_" .. id)
        end
    end
    if changed then conveyor.save() end
end

function conveyor.rebuild_line_at(pos)
    if conveyor.is_conveyor(get_topology_node(pos).name) then rebuild({pos}, pos) end
end

function conveyor.reconcile(pos)
    if conveyor.is_conveyor(get_topology_node(pos).name) then
        conveyor.rebuild_line_at(pos)
    else
        conveyor.update_adjacent(pos, conveyor.node_to_line[hash(pos)])
    end
end

function conveyor.member_changed(pos)
    local key = hash(pos)
    local line = conveyor.lines[conveyor.node_to_line[key]]
    local index = node_indices[key]
    local node = core.get_node(pos)
    if line and index and conveyor.is_conveyor(node.name)
            and conveyor.are_compatible(line.tier, conveyor.get_node_tier(node.name)) then
        local flow = get_flow_dir(node)
        if vector.equals(vector.add(pos, flow), line.nodes[index + 1] or line.target_pos)
                and (index ~= 1 or vector.equals(vector.subtract(pos, flow), line.source_pos)) then return end
    end
    conveyor.reconcile(pos)
end

function conveyor.update_adjacent(pos, removed_id)
    local seeds = {}
    for _, dir in ipairs(NEIGHBORS) do
        local neighbor = vector.add(pos, dir)
        local node = get_topology_node(neighbor)
        if conveyor.is_conveyor(node.name) then
            local line = conveyor.lines[conveyor.node_to_line[hash(neighbor)]]
            if not line or vector.equals(line.source_pos, pos) or vector.equals(line.target_pos, pos) then
                seeds[#seeds + 1] = neighbor
            end
        end
    end
    rebuild(seeds, pos, removed_id)
end

function conveyor.remove_at(pos, oldmetadata)
    local key = hash(pos)
    local fields = oldmetadata and oldmetadata.fields
    local id = conveyor.node_to_line[key] or (fields and fields.line_id)
    conveyor.update_adjacent(pos, id)
end

function conveyor.notify_side_feeders(pos)
    local id = conveyor.node_to_line[hash(pos)]
    for _, dir in ipairs(NEIGHBORS) do
        local neighbor = vector.add(pos, dir)
        local node = get_topology_node(neighbor)
        if conveyor.is_conveyor(node.name)
                and conveyor.are_compatible(conveyor.get_node_tier(node.name),
                    conveyor.get_node_tier(core.get_node(pos).name))
                and vector.equals(vector.add(neighbor, get_flow_dir(node)), pos) then
            local feeder_id = conveyor.node_to_line[hash(neighbor)]
            local feeder = conveyor.lines[feeder_id]
            if feeder_id ~= id and (not feeder or not vector.equals(feeder.target_pos, pos)) then
                conveyor.rebuild_line_at(neighbor)
            end
        end
    end
end

function conveyor.on_placed(pos)
    conveyor.rebuild_line_at(pos)
    conveyor.notify_side_feeders(pos)
end

function conveyor.reverse_line_at(pos, player_name)
    if conveyor.transferring() then return false end
    local line = conveyor.lines[conveyor.node_to_line[hash(pos)]]
    if not line or not verify(conveyor.node_to_line[hash(pos)], line) then return false end
    player_name = player_name or ""

    local nodes = {}
    for i, member in ipairs(line.nodes) do
        if core.is_protected(member, player_name) then
            core.record_protection_violation(member, player_name)
            return false
        end
        local node = get_topology_node(member)
        if not conveyor.is_conveyor(node.name)
                or not conveyor.are_compatible(line.tier, conveyor.get_node_tier(node.name)) then return false end
        nodes[i] = node
    end

    for i = #nodes, 1, -1 do
        local member, node = line.nodes[i], nodes[i]
        local direction = i > 1 and vector.subtract(line.nodes[i - 1], member)
            or vector.multiply(get_flow_dir(node), -1)
        node.param2 = flow_dir_to_param2(direction)
        core.swap_node(member, node)
    end
    conveyor.rebuild_line_at(pos)
    return true
end

function conveyor.restore(pos)
    local key = hash(pos)
    local id = conveyor.node_to_line[key]
    local line = conveyor.lines[id]
    if legacy_lines[id] or not line or line.invalid or not verify(id, line) then
        conveyor.rebuild_line_at(pos)
        return
    end
    local meta = core.get_meta(pos)
    local index = node_indices[key]
    if meta:get_string("line_id") ~= id then meta:set_string("line_id", id) end
    if meta:get_int("line_index") ~= index then meta:set_int("line_index", index) end
end

local function push(line, id, item)
    local source, target = core.get_node(line.head_pos), core.get_node(line.target_pos)
    local reason = conveyor.connection_problem(source.name, target.name)
    if reason then return false, reason end
    if conveyor.is_conveyor(target.name) then
        local target_id = conveyor.node_to_line[hash(line.target_pos)]
        if target_id == id or vector.equals(vector.add(line.target_pos, get_flow_dir(target)), line.head_pos) then
            return false
        end
    end
    return luantorio.storage.insert(line.target_pos, item.name, 1, line.head_pos) == 0
end

local function pull_into_line(line, _, name, logical)
    enqueue(line, name, 1, logical)
end

conveyor.register_transport_step(function(now, elapsed)
    save_elapsed = save_elapsed + elapsed
    for id, line in pairs(conveyor.lines) do
        conveyor.simulate_queue(id, line, now, verify, push, pull_into_line, conveyor.sync_ui, conveyor.mark_dirty)
    end
    if save_elapsed >= SAVE_INTERVAL then
        save_elapsed = 0
        if conveyor.dirty then conveyor.save() end
    end
end)
