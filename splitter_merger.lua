local S = core.get_translator("luantorio")
local conveyor = luantorio.conveyor
local storage = core.get_mod_storage()
local logistics = {mergers = {}, inserters = {}, extractors = {}}
luantorio.logistics = logistics

local SPLITTER = "luantorio:splitter"
local MERGER = "luantorio:merger"
local TICK_US = 250000
local input_faces = {"left", "back", "right"}
local output_faces = {"left", "front", "right"}
local active_splitters = {}
local dirty = false
local save_elapsed = 0

local function next_slot(index)
    return index % 3 + 1
end

local function port_pos(pos, node, face)
    return vector.add(pos, conveyor.get_machine_face_dir(node, face))
end

local saved = storage:get_string("merger_latches")
if saved ~= "" then
    for _, state in ipairs(core.parse_json(saved) or {}) do
        if state.pos then
            local latch = {}
            for i = 1, 3 do
                local item = (state.latch or {})[i]
                if type(item) == "string" and item ~= "" then latch[i] = item end
            end
            logistics.mergers[core.hash_node_position(state.pos)] = {
                pos = state.pos, latch = latch, rr_index = next_slot((state.rr_index or 1) - 1), last_push_time = 0,
            }
        end
    end
end

local function save()
    local states = {}
    for _, state in pairs(logistics.mergers) do
        -- Encode empty slots explicitly so indices survive serialization.
        states[#states + 1] = {
            pos = state.pos,
            rr_index = state.rr_index,
            latch = {state.latch[1] or "", state.latch[2] or "", state.latch[3] or ""},
        }
    end
    storage:set_string("merger_latches", core.write_json(states))
    dirty = false
    save_elapsed = 0
end

function logistics.can_access(pos, name)
    if not core.is_protected(pos, name) then return true end
    core.record_protection_violation(pos, name)
    return false
end

function logistics.placement_pos(pointed)
    local def = core.registered_nodes[core.get_node(pointed.under).name]
    return def and def.buildable_to and pointed.under or pointed.above
end

function logistics.can_dig(pos, player)
    if not player or not player:is_player() or not logistics.can_access(pos, player:get_player_name()) then
        return false
    end
    local caps = player:get_wielded_item():get_tool_capabilities()
    return caps and caps.groupcaps and caps.groupcaps.cracky ~= nil or false
end

local route_depth = 0
function logistics.route_junction(key, count, route)
    if active_splitters[key] or route_depth >= 32 then return count end
    active_splitters[key], route_depth = true, route_depth + 1
    local ok, leftover = pcall(route)
    active_splitters[key], route_depth = nil, route_depth - 1
    if not ok then error(leftover) end
    return leftover
end

logistics.inserters[SPLITTER] = function(pos, node, item_name, count, from_pos)
    if from_pos and not vector.equals(from_pos, port_pos(pos, node, "back")) then return count end
    return logistics.route_junction(core.hash_node_position(pos), count, function()
        local meta = core.get_meta(pos)
        local index = meta:get_int("rr_index")
        if index < 1 or index > 3 then index = 1 end
        for _ = 1, 3 do
            local target = port_pos(pos, node, output_faces[index])
            if luantorio.storage.insert(target, item_name, 1, pos) == 0 then
                meta:set_int("rr_index", next_slot(index))
                return count - 1
            end
            index = next_slot(index)
        end
        return count
    end)
end

logistics.inserters[MERGER] = function(pos, node, item_name, count, from_pos)
    local side
    if from_pos then
        for i, face in ipairs(input_faces) do
            if vector.equals(from_pos, port_pos(pos, node, face)) then side = i break end
        end
        if not side then return count end
    end

    local key = core.hash_node_position(pos)
    local state = logistics.mergers[key]
    if not state then
        state = {pos = vector.new(pos), latch = {}, rr_index = 1, last_push_time = 0}
        logistics.mergers[key] = state
    end

    if not side then
        -- Nondirectional API callers can use any free input slot.
        local candidate = state.rr_index
        for _ = 1, 3 do
            if not state.latch[candidate] then side = candidate break end
            candidate = next_slot(candidate)
        end
    end
    if not side or state.latch[side] then return count end
    state.latch[side] = item_name
    dirty = true
    return count - 1
end

local definition = {
    paramtype2 = "facedir",
    groups = {cracky = 2},
    on_place = function(stack, player, pointed)
        if pointed.type == "node" and player
                and not logistics.can_access(logistics.placement_pos(pointed), player:get_player_name()) then
            return stack
        end
        return core.item_place(stack, player, pointed)
    end,
    can_dig = logistics.can_dig,
    after_place_node = function(pos) conveyor.update_adjacent(pos) end,
    after_dig_node = function(pos) conveyor.update_adjacent(pos) end,
}

local splitter_def = table.copy(definition)
splitter_def.description = S("Conveyor Splitter")
splitter_def.tiles = {
    "luantorio_splitter_top.png", "luantorio_splitter_side.png",
    "luantorio_splitter_output.png", "luantorio_splitter_output.png",
    "luantorio_splitter_input.png", "luantorio_splitter_output.png",
}
core.register_node(SPLITTER, splitter_def)
conveyor.register_machine_ports(SPLITTER, {
    inputs = {back = true}, outputs = {left = true, front = true, right = true}, reverse_sides = true,
})

local merger_def = table.copy(definition)
merger_def.description = S("Conveyor Merger")
merger_def.tiles = {
    "luantorio_merger_top.png", "luantorio_merger_side.png",
    "luantorio_merger_input.png", "luantorio_merger_input.png",
    "luantorio_merger_input.png", "luantorio_merger_output.png",
}
merger_def.after_dig_node = function(pos)
    local key = core.hash_node_position(pos)
    local state = logistics.mergers[key]
    if state then
        for _, name in pairs(state.latch) do core.add_item(pos, name) end
        logistics.mergers[key] = nil
        save()
    end
    conveyor.update_adjacent(pos)
end
core.register_node(MERGER, merger_def)
conveyor.register_machine_ports(MERGER, {
    inputs = {left = true, back = true, right = true}, outputs = {front = true}, reverse_sides = true,
})

conveyor.register_transport_step(function(now, elapsed)
    save_elapsed = save_elapsed + elapsed
    local ready = {}
    for _, state in pairs(logistics.mergers) do
        if now >= state.last_push_time + TICK_US and next(state.latch) then
            ready[#ready + 1] = state
        end
    end
    -- Routing can create a latch in a downstream merger.
    for _, state in ipairs(ready) do
        local node = core.get_node(state.pos)
        if node.name == MERGER then
            local side = state.rr_index
            for _ = 1, 3 do
                local name = state.latch[side]
                if name then
                    local target = port_pos(state.pos, node, "front")
                    if luantorio.storage.insert(target, name, 1, state.pos) == 0 then
                        state.latch[side] = nil
                        state.rr_index = next_slot(side)
                        state.last_push_time = now
                        dirty = true
                    end
                    break
                end
                side = next_slot(side)
            end
        end
    end
    if dirty and save_elapsed >= 5 then save() end
end)

core.register_on_shutdown(function()
    if dirty then save() end
end)
