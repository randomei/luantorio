local S = core.get_translator("luantorio")
local conveyor = luantorio.conveyor
local logistics = luantorio.logistics
local storage = core.get_mod_storage()
local lifts = {lines = {}}
luantorio.lifts = lifts

local BASE = "luantorio:conveyor_lift"
local SHAFT = "luantorio:conveyor_lift_shaft"
local TOP = "luantorio:conveyor_lift_top"
local TICK_US = 250000
local INV_PREFIX = "luantorio_lift_"
local hash = core.hash_node_position
local node_to_line = {}
local horizontal = {
    vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, 0, 1), vector.new(0, 0, -1),
}
local dirty = false
local step_elapsed, save_elapsed = 0, 0

function lifts.is_lift(name)
    return name == BASE or name == SHAFT or name == TOP
end

local function get_lift_node(pos)
    local node = core.get_node(pos)
    if node.name == "ignore" then
        core.load_area(pos)
        node = core.get_node(pos)
    end
    return node
end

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
            line.last_pull_time = 0
            line.direction = line.direction == -1 and -1 or 1
            line.jammed = line.jammed or false
            for i, item in ipairs(line.queue) do item.ready_time = now + i * TICK_US end
            register_line(id, line)
        end
    end
end

local function mark_dirty()
    dirty = true
end

local function save()
    storage:set_string("conveyor_lifts", core.write_json(lifts.lines))
    dirty = false
    save_elapsed = 0
end

local function sync_ui(id, line)
    conveyor.sync_queue_inventory(INV_PREFIX .. id, line)
end

function lifts.get_neighbor_role(pos, neighbor)
    local line = line_at(pos)
    if not line then return "solid" end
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
    local name = SHAFT
    if vector.equals(pos, line.bottom_pos) then
        name = BASE
    elseif vector.equals(pos, line.top_pos) then
        name = TOP
    end
    if node.name ~= name then
        node.name = name
        core.swap_node(pos, node)
    end
end

-- Rebuild the column and all surviving sections of affected old columns together.
local function rebuild(seeds, changed_pos, direction, removed_id)
    local old_lines, new_lines, at = {}, {}, {}
    local affected_ports = {}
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

    include_old(removed_id)
    local index = 1
    while index <= #seeds do
        local start = seeds[index]
        index = index + 1
        if not at[hash(start)] and lifts.is_lift(get_lift_node(start).name) then
            local line = {
                bottom_pos = trace_end(start, -1), top_pos = trace_end(start, 1),
                queue = {}, last_pull_time = 0, jammed = false,
            }
            line.height = line.top_pos.y - line.bottom_pos.y + 1
            local previous_direction
            for pos in each_member(line) do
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
            if line and line.height >= 2 and not seen[line] then
                survivors[#survivors + 1] = line
                seen[line] = true
            end
        end
        local destination = 1
        for _, item in ipairs(old.queue) do
            local line = survivors[destination]
            while line and #line.queue >= line.height do
                destination = destination + 1
                line = survivors[destination]
            end
            if line then
                item.ready_time = now + (line.height + #line.queue) * TICK_US
                line.queue[#line.queue + 1] = item
            else
                core.add_item(changed_pos, item.name .. " " .. item.count)
            end
        end
    end

    for _, line in ipairs(new_lines) do
        local id = "lift_" .. core.pos_to_string(line.bottom_pos)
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
    line.queue[#line.queue + 1] = {name = name, count = 1, ready_time = now + line.height * TICK_US}
    local half = 0.5 * line.direction
    conveyor.spawn_path_visual(lifts.lines, id, name, {
        vector.offset(line.entry_pos, 0, -half, 0),
        vector.offset(line.exit_pos, 0, half, 0),
    }, now)
    mark_dirty()
    sync_ui(id, line)
end

function lifts.insert_at(pos, name, count, from_pos)
    if count < 1 then return count end
    local line, id = line_at(pos)
    if not line or line.height < 2 or line.jammed or #line.queue >= line.height
            or not vector.equals(pos, line.entry_pos)
            or (from_pos and not vector.equals(from_pos, line.source_pos)) then
        return count
    end

    enqueue(line, id, name, core.get_us_time())
    return count - 1
end

function lifts.reverse_at(pos, player_name)
    local line = line_at(pos)
    if not line then return end
    player_name = player_name or ""
    for member in each_member(line) do
        if not logistics.can_access(member, player_name) then return end
        if not lifts.is_lift(get_lift_node(member).name) then return end
    end

    local direction = -line.direction
    lifts.rebuild_at(pos, direction)
    return direction
end

function lifts.rotate_port(pos, node)
    local line = line_at(pos)
    if not line or (not vector.equals(pos, line.bottom_pos) and not vector.equals(pos, line.top_pos)) then return end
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
    if pointed.type ~= "node" or not player or not player:is_player() then
        return core.item_place(stack, player, pointed)
    end
    local pos = logistics.placement_pos(pointed)
    if not logistics.can_access(pos, player:get_player_name()) then return stack end

    local facedir = core.dir_to_facedir(player:get_look_dir())
    if not player:get_player_control().sneak then
        local best_score = 0
        for _, dir in ipairs(horizontal) do
            local neighbor = vector.add(pos, dir)
            local role = conveyor.get_neighbor_role(neighbor, pos)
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
        if not line then return stack end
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
core.register_node(BASE, table.copy(definition))

local top = table.copy(definition)
top.groups.not_in_creative_inventory = 1
top.drop = BASE
core.register_node(TOP, top)

local shaft = table.copy(top)
shaft.node_box = {type = "fixed", fixed = housing}
shaft.tiles = {
    "luantorio_lift_cap.png", "luantorio_lift_cap.png",
    {
        name = "luantorio_lift_shaft_animated.png",
        animation = {type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 0.5},
    },
}
core.register_node(SHAFT, shaft)

core.register_lbm({
    name = "luantorio:restore_conveyor_lift",
    nodenames = {"group:luantorio_conveyor_lift"},
    run_at_every_load = true,
    action = function(pos)
        if not line_at(pos) then lifts.rebuild_at(pos) end
    end,
})

local function simulate(id, line, now)
    local first = line.queue[1]
    local changed = false
    local was_jammed = line.jammed
    if first and now >= first.ready_time then
        if luantorio.storage.insert(line.target_pos, first.name, 1, line.exit_pos) == 0 then
            first.count = first.count - 1
            if first.count == 0 then table.remove(line.queue, 1) end
            line.jammed = false
            changed = true
        else
            line.jammed = true
        end
    elseif not first then
        line.jammed = false
    end
    if changed then sync_ui(id, line) end
    if changed or was_jammed ~= line.jammed then mark_dirty() end

    if not line.jammed and #line.queue < line.height and now >= line.last_pull_time + TICK_US then
        local name, count = luantorio.storage.extract_any(line.source_pos, 1, line.entry_pos)
        if name and count == 1 then
            line.last_pull_time = now
            enqueue(line, id, name, now)
        end
    end
end

core.register_globalstep(function(dtime)
    step_elapsed = step_elapsed + dtime
    save_elapsed = save_elapsed + dtime
    if step_elapsed < 0.05 then return end
    step_elapsed = 0

    local now = core.get_us_time()
    for id, line in pairs(lifts.lines) do
        if line.height >= 2 and lifts.is_lift(core.get_node(line.entry_pos).name)
                and lifts.is_lift(core.get_node(line.exit_pos).name) then
            simulate(id, line, now)
        end
    end
    if dirty and save_elapsed >= 5 then save() end
end)

core.register_on_shutdown(function()
    if dirty then save() end
end)
