local S = core.get_translator("luantorio")
local conveyor = luantorio.conveyor
local logistics = luantorio.logistics
local storage = core.get_mod_storage()
local lifts = {lines = {}}
luantorio.lifts = lifts

local INV_PREFIX = "luantorio_lift_"
local hash = core.hash_node_position
local node_to_line = {}
local horizontal = {
    vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, 0, 1), vector.new(0, 0, -1),
}
local dirty = false
local save_elapsed = 0

function lifts.is_lift(name)
    return conveyor.get_node_kind(name) == "lift"
end

local get_lift_node = conveyor.get_topology_node

local function line_at(pos)
    local id = node_to_line[hash(pos)]
    return lifts.lines[id], id
end

local function each_member(line)
    local bottom = line.bottom_pos
    local y = bottom.y - 1
    return function()
        y = y + 1
        if y <= line.top_pos.y then return vector.new(bottom.x, y, bottom.z) end
    end
end

local function port_neighbor(pos, node)
    return vector.add(pos, conveyor.get_machine_face_dir(node, "front"))
end

local function register_line(id, line)
    lifts.lines[id] = line
    for pos in each_member(line) do node_to_line[hash(pos)] = id end
end

local function detach_line(id, line)
    lifts.lines[id] = nil
    for pos in each_member(line) do
        local key = hash(pos)
        if node_to_line[key] == id then node_to_line[key] = nil end
    end
end

local saved = storage:get_string("conveyor_lifts")
if saved ~= "" then
    local now = core.get_us_time()
    for id, line in pairs(core.parse_json(saved) or {}) do
        if line.bottom_pos and line.top_pos and line.entry_pos and line.exit_pos and line.source_pos and line.target_pos then
            line.queue = line.queue or {}
            line.height = line.top_pos.y - line.bottom_pos.y + 1
            line.direction = line.direction == -1 and -1 or 1
            conveyor.restore_timing(line, now)
            register_line(id, line)
        end
    end
end

local function mark_dirty()
    dirty = true
end

local function save()
    conveyor.write_lines(storage, "conveyor_lifts", lifts.lines)
    dirty = false
    save_elapsed = 0
end

local function sync_ui(id, line)
    conveyor.sync_queue_inventory(INV_PREFIX .. id, line)
end

local checked = setmetatable({}, {__mode = "k"})
local function inspect_column(id, line)
    for _, dy in ipairs({-1, 1}) do
        local end_pos = dy == -1 and line.bottom_pos or line.top_pos
        local neighbor = get_lift_node(vector.offset(end_pos, 0, dy, 0))
        if lifts.is_lift(neighbor.name) then
            if not conveyor.are_compatible(line.tier, conveyor.get_node_tier(neighbor.name)) then return "mixed" end
            return "rebuild"
        end
    end
    for pos in each_member(line) do
        local node = get_lift_node(pos)
        if node.name == "ignore" then return "unavailable" end
        if not lifts.is_lift(node.name) or node_to_line[hash(pos)] ~= id then return "rebuild" end
        if not conveyor.are_compatible(line.tier, conveyor.get_node_tier(node.name)) then return "mixed" end
    end
    if not vector.equals(port_neighbor(line.entry_pos, get_lift_node(line.entry_pos)), line.source_pos)
            or not vector.equals(port_neighbor(line.exit_pos, get_lift_node(line.exit_pos)), line.target_pos) then
        return "rebuild"
    end
end

local function verify(id, line)
    local now = conveyor.now()
    local previous = checked[line]
    if previous and previous.now == now then return previous.valid end
    local problem = inspect_column(id, line)
    if (problem and problem ~= "unavailable" and (not line.invalid or problem ~= line.block_reason))
            or (not problem and line.invalid) then
        conveyor.defer_rebuild(lifts.rebuild_at, line.bottom_pos)
    end
    if problem == "mixed" and line.block_reason ~= "mixed" then
        for _, item in ipairs(line.queue) do conveyor.retire_visual(item) end
        line.jammed, line.invalid, line.block_reason = true, true, "mixed"
        line.next_input, line.next_output = nil, nil
        mark_dirty()
    end
    local valid = not (problem or line.invalid)
    checked[line] = {now = now, valid = valid}
    return valid
end

function lifts.get_neighbor_role(pos, neighbor)
    local line, id = line_at(pos)
    if not line or not verify(id, line) then return "solid" end
    local tier = conveyor.get_node_tier(core.get_node(neighbor).name)
    if tier and not conveyor.are_compatible(tier, line.tier) then return "solid" end
    if line.height == 1 then
        if not vector.equals(neighbor, line.source_pos) then return "solid" end
        return line.direction == 1 and "machine_input" or "machine_output"
    end
    if vector.equals(pos, line.entry_pos) and vector.equals(neighbor, line.source_pos) then return "machine_input" end
    if vector.equals(pos, line.exit_pos) and vector.equals(neighbor, line.target_pos) then return "machine_output" end
    return "solid"
end

local function trace_end(pos, dy)
    while true do
        local next_pos = vector.offset(pos, 0, dy, 0)
        if not lifts.is_lift(get_lift_node(next_pos).name) then return pos end
        pos = next_pos
    end
end

local function update_variant(pos, line)
    local node = get_lift_node(pos)
    local style = line.tier == 2 and line.direction == -1 and "shaft_down" or "shaft"
    if vector.equals(pos, line.bottom_pos) then
        style = "base"
    elseif vector.equals(pos, line.top_pos) then
        style = "top"
    end
    local name = conveyor.transport_variant("lift", line.tier, style)
    if node.name ~= name then
        node.name = name
        core.swap_node(pos, node)
    end
end

-- Rebuild the column and all surviving sections of affected old columns together.
local function rebuild(seeds, changed_pos, direction, removed_id)
    if conveyor.transferring() then
        conveyor.defer_rebuild(lifts.rebuild_at, changed_pos)
        return
    end
    local old_lines, new_lines, at = {}, {}, {}
    local affected_ports, problem = {}, nil
    local function remember_ports(line)
        affected_ports[hash(line.bottom_pos)] = line.bottom_pos
        affected_ports[hash(line.top_pos)] = line.top_pos
    end
    local function include_old(id)
        local line = lifts.lines[id]
        if not line or old_lines[id] then return end
        old_lines[id] = line
        remember_ports(line)
        for pos in each_member(line) do seeds[#seeds + 1] = pos end
    end

    include_old(removed_id or node_to_line[hash(changed_pos)])
    local index = 1
    while index <= #seeds do
        local start = seeds[index]
        index = index + 1
        local start_node = get_lift_node(start)
        if start_node.name == "ignore" and node_to_line[hash(start)] then problem = problem or "unavailable" end
        if not at[hash(start)] and lifts.is_lift(start_node.name) then
            local line = {
                tier = conveyor.get_node_tier(start_node.name),
                bottom_pos = trace_end(start, -1), top_pos = trace_end(start, 1),
                queue = {}, last_pull_time = 0, jammed = false,
            }
            line.height = line.top_pos.y - line.bottom_pos.y + 1
            local previous_direction
            for pos in each_member(line) do
                if not conveyor.are_compatible(line.tier, conveyor.get_node_tier(get_lift_node(pos).name)) then
                    problem = "mixed"
                end
                local old_id = node_to_line[hash(pos)]
                include_old(old_id)
                if old_lines[old_id] and not previous_direction then
                    previous_direction = old_lines[old_id].direction
                end
                at[hash(pos)] = line
            end
            line.direction = direction or previous_direction or 1
            line.entry_pos = line.direction == 1 and line.bottom_pos or line.top_pos
            line.exit_pos = line.direction == 1 and line.top_pos or line.bottom_pos
            line.source_pos = port_neighbor(line.entry_pos, get_lift_node(line.entry_pos))
            line.target_pos = port_neighbor(line.exit_pos, get_lift_node(line.exit_pos))
            new_lines[#new_lines + 1] = line
            remember_ports(line)
        end
    end

    if problem then
        for _, old in pairs(old_lines) do
            for _, item in ipairs(old.queue) do conveyor.retire_visual(item) end
            old.invalid, old.jammed, old.block_reason = true, true, problem
            old.next_input, old.next_output = nil, nil
        end
        if next(old_lines) then save() end
        for _, pos in pairs(affected_ports) do conveyor.update_adjacent(pos) end
        return
    end

    for _, line in ipairs(new_lines) do
        local id = "lift_" .. core.pos_to_string(line.bottom_pos)
        local old = old_lines[id]
        if old and conveyor.are_compatible(old.tier, line.tier)
                and vector.equals(old.top_pos, line.top_pos) and old.direction == line.direction
                and vector.equals(old.source_pos, line.source_pos)
                and vector.equals(old.target_pos, line.target_pos) then
            line.queue, line.last_pull_time = old.queue, old.last_pull_time
            line.jammed = old.jammed and not old.invalid
            if not old.invalid then line.block_reason = old.block_reason end
            line.next_input, line.next_output = old.next_input, old.next_output
            old_lines[id] = nil
        end
    end

    local ordered_old = {}
    for id, line in pairs(old_lines) do
        detach_line(id, line)
        ordered_old[#ordered_old + 1] = line
    end
    table.sort(ordered_old, function(a, b) return a.bottom_pos.y < b.bottom_pos.y end)

    local now = core.get_us_time()
    for _, old in ipairs(ordered_old) do
        local survivors, seen = {}, {}
        for pos in each_member(old) do
            local line = at[hash(pos)]
            if line and line.height >= 2 and conveyor.are_compatible(line.tier, old.tier) and not seen[line] then
                survivors[#survivors + 1] = line
                seen[line] = true
            end
        end
        local destination = 1
        for _, item in ipairs(old.queue) do
            conveyor.retire_visual(item)
            local line = survivors[destination]
            while line and #line.queue >= line.height do
                destination = destination + 1
                line = survivors[destination]
            end
            if line then
                item.ready_time = now + (line.height + #line.queue) * conveyor.interval(line.tier)
                item.spawn_time, item.start_index = now, 1
                line.queue[#line.queue + 1] = item
            else
                core.add_item(changed_pos, item.name .. " " .. item.count)
            end
        end
    end

    for _, line in ipairs(new_lines) do
        local id = "lift_" .. core.pos_to_string(line.bottom_pos)
        if lifts.lines[id] then
            for _, item in ipairs(lifts.lines[id].queue) do conveyor.retire_visual(item) end
        end
        register_line(id, line)
        for pos in each_member(line) do update_variant(pos, line) end
        sync_ui(id, line)
    end
    for id in pairs(old_lines) do
        if not lifts.lines[id] then core.remove_detached_inventory(INV_PREFIX .. id) end
    end
    if #new_lines > 0 or next(old_lines) then save() end
    for _, pos in pairs(affected_ports) do conveyor.update_adjacent(pos) end
end

function lifts.rebuild_at(pos, direction)
    rebuild({pos}, pos, direction)
    return line_at(pos)
end

local function enqueue(line, id, name, now)
    local item = {name = name, count = 1, ready_time = now + line.height * conveyor.interval(line.tier),
        spawn_time = now, start_index = 1}
    line.queue[#line.queue + 1] = item
    local half = 0.5 * line.direction
    conveyor.spawn_path_visual(lifts.lines, id, item, {
        vector.offset(line.entry_pos, 0, -half, 0),
        vector.offset(line.exit_pos, 0, half, 0),
    }, now)
    mark_dirty()
end

function lifts.insert_at(pos, name, count, from_pos)
    if count < 1 then return count end
    local line, id = line_at(pos)
    if not line or line.height < 2 or not vector.equals(pos, line.entry_pos)
            or (from_pos and not vector.equals(from_pos, line.source_pos))
            or not verify(id, line) then return count end
    if from_pos then
        local source, node = core.get_node(from_pos), core.get_node(pos)
        if conveyor.connection_problem(source.name, node.name) then return count end
        if conveyor.is_conveyor(source.name)
                and conveyor.get_neighbor_role(from_pos, pos, line.tier) ~= "conveyor_in" then return count end
        if lifts.is_lift(source.name) and lifts.get_neighbor_role(from_pos, pos) ~= "machine_output" then return count end
    end
    local logical = conveyor.admission_time(line, conveyor.now())
    if not logical then return count end
    conveyor.record_admission(line, logical)
    enqueue(line, id, name, logical)
    sync_ui(id, line)
    return count - 1
end

function lifts.reverse_at(pos, player_name)
    if conveyor.transferring() then return end
    local line, id = line_at(pos)
    if not line or not verify(id, line) then return end
    player_name = player_name or ""
    for member in each_member(line) do
        if not logistics.can_access(member, player_name) then return end
    end
    local direction = -line.direction
    lifts.rebuild_at(pos, direction)
    return direction
end

function lifts.rotate_port(pos, node)
    if conveyor.transferring() then return end
    local line, id = line_at(pos)
    if not line or not verify(id, line) or (not vector.equals(pos, line.bottom_pos)
            and not vector.equals(pos, line.top_pos)) then return end
    node.param2 = (node.param2 + 1) % 4
    core.swap_node(pos, node)
    lifts.rebuild_at(pos)
end

local function on_placed(pos)
    local below = lifts.is_lift(get_lift_node(vector.offset(pos, 0, -1, 0)).name)
    local above = lifts.is_lift(get_lift_node(vector.offset(pos, 0, 1, 0)).name)
    if below and above then
        lifts.rebuild_at(pos)
        return
    end

    local direction = above and -1 or 1
    local neighbor = port_neighbor(pos, core.get_node(pos))
    local role = conveyor.get_neighbor_role(neighbor, pos)
    if role == "conveyor_in" or role == "machine_output" then
        direction = below and -1 or 1
    elseif role == "conveyor_out" or role == "machine_input" then
        direction = below and 1 or -1
    end
    lifts.rebuild_at(pos, direction)
end

local function place(stack, player, pointed)
    if pointed.type ~= "node" then return core.item_place(stack, player, pointed) end
    local pos = logistics.placement_pos(pointed)
    local name = player and player:get_player_name() or ""
    if not logistics.can_access(pos, name) then return stack end

    local tier = conveyor.get_node_tier(stack:get_name())
    for _, dy in ipairs({-1, 1}) do
        local neighbor = get_lift_node(vector.offset(pos, 0, dy, 0))
        if lifts.is_lift(neighbor.name) and not conveyor.are_compatible(tier, conveyor.get_node_tier(neighbor.name)) then
            if player and player:is_player() then
                core.chat_send_player(name, S("Lift blocks in a column must use the same transportation tier."))
            end
            return stack
        end
    end
    if not player or not player:is_player() then return core.item_place(stack, player, pointed) end

    local facedir = core.dir_to_facedir(player:get_look_dir())
    if not player:get_player_control().sneak then
        local best_score = 0
        for _, dir in ipairs(horizontal) do
            local neighbor = vector.add(pos, dir)
            local role = conveyor.get_neighbor_role(neighbor, pos, tier)
            local score = 0
            if role == "conveyor_in" or role == "machine_output" or role == "conveyor_out" or role == "machine_input" then
                score = 2
            elseif role == "storage" then
                score = 1
            end
            if score > 0 and vector.equals(neighbor, pointed.under) then score = score + 2 end
            if score > best_score then
                best_score = score
                facedir = core.dir_to_facedir(vector.multiply(dir, -1))
            end
        end
    end
    return core.item_place_node(stack, player, pointed, facedir)
end

local function member_changed(pos)
    local line, id = line_at(pos)
    if line and verify(id, line) then return end
    rebuild({pos, vector.offset(pos, 0, -1, 0), vector.offset(pos, 0, 1, 0)}, pos, nil, id)
end

local housing = {-0.375, -0.5, -0.375, 0.375, 0.5, 0.375}
local definition = {
    description = S("Conveyor Lift"),
    drawtype = "nodebox",
    paramtype = "light",
    paramtype2 = "facedir",
    use_texture_alpha = "blend",
    groups = {cracky = 2, luantorio_conveyor_lift = 1},
    tiles = {
        "luantorio_lift_cap.png", "luantorio_lift_cap.png",
        "luantorio_lift_cap.png", "luantorio_lift_cap.png",
        "luantorio_lift_cap.png", "luantorio_lift_port.png",
    },
    node_box = {
        type = "fixed",
        fixed = {housing, {-0.25, -0.375, -0.5, 0.25, 0.375, -0.375}},
    },
    on_place = place,
    on_construct = function(pos) conveyor.defer_rebuild(member_changed, pos) end,
    on_destruct = function(pos) conveyor.defer_rebuild(member_changed, pos) end,
    after_place_node = on_placed,
    can_dig = logistics.can_dig,
    after_dig_node = function(pos)
        local line, id = line_at(pos)
        rebuild({vector.offset(pos, 0, -1, 0), vector.offset(pos, 0, 1, 0)}, pos, line and line.direction, id)
        conveyor.update_adjacent(pos)
    end,
    on_rightclick = function(pos, _, player, stack)
        if not player or not player:is_player() or not logistics.can_access(pos, player:get_player_name()) then
            return stack
        end
        local line, id = line_at(pos)
        if not line then
            local bottom, top = trace_end(pos, -1), trace_end(pos, 1)
            if bottom.y ~= top.y then
                core.chat_send_player(player:get_player_name(), S("Mixed transportation lift column"))
            end
            return stack
        end
        verify(id, line)
        core.chat_send_player(player:get_player_name(), conveyor.describe_line(line))
        if line.jammed then
            conveyor.show_jammed_inventory(INV_PREFIX, id, lifts.lines, player, S("Conveyor Lift (Jammed)"), mark_dirty)
        elseif line.height == 1 then
            core.chat_send_player(player:get_player_name(), S("Extend the conveyor lift to connect both ports."))
        else
            local direction = line.direction == 1 and S("Up") or S("Down")
            core.chat_send_player(player:get_player_name(), S("Conveyor Lift: @1 (@2 blocks)", direction, line.height))
        end
        return stack
    end,
}
local guided_housing = {
    {-.334, -.5, -.334, .334, .5, .334},
    {-.375, -.5, -.375, -.269, .5, -.269},
    {.269, -.5, -.375, .375, .5, -.269},
    {-.375, -.5, .269, -.269, .5, .375},
    {.269, -.5, .269, .375, .5, .375},
}

local function register_lift(tier, ids)
    local base = table.copy(definition)
    local animated = "luantorio_lift_shaft_animated.png"
    local frame_size, duration = 16, 0.5
    if tier == 2 then
        base.description = S("Conveyor Lift T2")
        for i = 1, 5 do base.tiles[i] = "luantorio_lift_t2_cap.png" end
        base.tiles[6] = "luantorio_lift_t2_port.png"
        base.collision_box = table.copy(base.node_box)
        base.selection_box = table.copy(base.node_box)
        base.node_box.fixed = table.copy(guided_housing)
        base.node_box.fixed[#base.node_box.fixed + 1] = definition.node_box.fixed[2]
        animated = "luantorio_lift_t2_shaft_animated.png"
        frame_size, duration = 32, 0.25
    end
    core.register_node(ids.base, base)

    local top = table.copy(base)
    top.groups.not_in_creative_inventory = 1
    top.drop = ids.base
    core.register_node(ids.top, top)

    local shaft = table.copy(top)
    shaft.node_box = {type = "fixed", fixed = tier == 2 and guided_housing or housing}
    if tier == 2 then
        shaft.collision_box = {type = "fixed", fixed = housing}
        shaft.selection_box = {type = "fixed", fixed = housing}
    end
    shaft.tiles = {base.tiles[1], base.tiles[2], {
        name = animated,
        animation = {type = "vertical_frames", aspect_w = frame_size, aspect_h = frame_size, length = duration},
    }}
    core.register_node(ids.shaft, shaft)
    if ids.shaft_down then
        local down = table.copy(shaft)
        down.tiles[3].name = animated .. "^[transformFY"
        core.register_node(ids.shaft_down, down)
    end
    conveyor.register_transport_nodes("lift", tier, ids)
end

register_lift(1, {
    base = "luantorio:conveyor_lift", top = "luantorio:conveyor_lift_top", shaft = "luantorio:conveyor_lift_shaft",
})
register_lift(2, {
    base = "luantorio:conveyor_lift_t2", top = "luantorio:conveyor_lift_t2_top",
    shaft = "luantorio:conveyor_lift_t2_shaft", shaft_down = "luantorio:conveyor_lift_t2_shaft_down",
})

core.register_lbm({
    name = "luantorio:restore_conveyor_lift",
    nodenames = {"group:luantorio_conveyor_lift"},
    run_at_every_load = true,
    action = member_changed,
})

local function push(line, _, item)
    local source, target = core.get_node(line.exit_pos), core.get_node(line.target_pos)
    local reason = conveyor.connection_problem(source.name, target.name)
    if reason then return false, reason end
    return luantorio.storage.insert(line.target_pos, item.name, 1, line.exit_pos) == 0
end

conveyor.register_transport_step(function(now, elapsed)
    save_elapsed = save_elapsed + elapsed
    for id, line in pairs(lifts.lines) do
        if line.invalid then
            verify(id, line)
        elseif line.height >= 2 then
            conveyor.simulate_queue(id, line, now, verify, push, enqueue, sync_ui, mark_dirty)
        end
    end
    if dirty and save_elapsed >= 5 then save() end
end)

core.register_on_shutdown(function()
    if dirty then save() end
end)
