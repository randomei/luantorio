local S = core.get_translator("luantorio")
local drills = {tools = {}, heads = {}, modes = {}}
luantorio.drills = drills

drills.mode_order = {"1x1", "1x3", "2x3", "3x2", "3x3"}
drills.tunnel_order = {"tunnel_horizontal", "tunnel_up", "tunnel_down"}
drills.head_order = {"iron", "steel", "carbide", "diamond"}
local even_width, odd_width = {0, 1}, {-1, 0, 1}
local modes = {
    {"1x1", S("1×1"), 1, {0}, {0}},
    {"1x3", S("1×3"), 1, {0}, {-1, 0, 1}},
    {"2x3", S("2×3"), 2, even_width, {-1, 0, 1}},
    {"3x2", S("3×2"), 2, odd_width, {-1, 0}},
    {"3x3", S("3×3"), 3, odd_width, {-1, 0, 1}},
}
for _, mode in ipairs(modes) do
    drills.modes[mode[1]] = {label = mode[2], tier = mode[3], u = mode[4], v = mode[5]}
end
for _, mode in ipairs({
    {"tunnel_horizontal", S("Horizontal Tunnel"), S("Horizontal"), {-1, 0, 1}},
    {"tunnel_up", S("Ascending Tunnel"), S("Ascending"), {0, 1, 2}},
    {"tunnel_down", S("Descending Tunnel"), S("Descending"), {-2, -1, 0}},
}) do
    drills.modes[mode[1]] = {label = mode[2], short = mode[3], tier = 2, tunnel = true, v = mode[4]}
end

local function register_head(id, name, maximum, lifetime)
    local item = "luantorio:" .. id .. "_drill_head"
    drills.heads[id] = {item = item, label = name, maximum = maximum, lifetime = lifetime}
    core.register_craftitem(item, {
        description = name,
        inventory_image = "luantorio_" .. id .. "_drill_head.png",
    })
end

register_head("iron", S("Iron Drill Head"), 600, 1)
register_head("steel", S("Steel Drill Head"), 1800, 3)
register_head("carbide", S("Carbide Drill Head"), 3600, 6)
register_head("diamond", S("Diamond-Coated Drill Head"), 5400, 9)

drills.energy_per_node = 20
drills.fuel_per_coal = 40
drills.range = 4

local function integer(value, maximum)
    return type(value) == "number" and value >= 0 and value <= maximum and value % 1 == 0
end

function drills.mode_allowed(tool, mode)
    return drills.modes[mode] and drills.modes[mode].tier <= tool.tier
end

local function valid(tool, state, legacy)
    local head = drills.heads[state.head_type]
    local biofuel = tool.tier == 2 and not legacy
    return type(state.id) == "string" and state.id:match("^%d+$")
        and drills.mode_allowed(tool, state.mode) and head
        and integer(state.head_remaining, head.maximum)
        and integer(state.energy, legacy and 8000 or tool.capacity)
        and integer(state.fuel_remaining, tool.tier == 1 and drills.fuel_per_coal or 0)
        and (not biofuel or (integer(state.biofuel, luantorio.tool_fuel.capacity) and type(state.auto_refuel) == "boolean"))
end

function drills.read(stack)
    local tool = drills.tools[stack:get_name()]
    if not tool or stack:get_count() ~= 1 then return nil end
    local meta = stack:get_meta()
    local version = meta:get_string("drill_version")
    if version ~= "1" and (version ~= "2" or tool.tier ~= 2) then return nil end
    local legacy = version == "1" and tool.tier == 2
    local auto = meta:get_string("drill_auto_refuel")
    if version == "2" and auto ~= "0" and auto ~= "1" then return nil end
    local state = {
        id = meta:get_string("drill_id"),
        mode = meta:get_string("drill_mode"),
        head_type = meta:get_string("drill_head"),
        head_remaining = tonumber(meta:get_string("drill_head_remaining")),
        energy = tonumber(meta:get_string("drill_energy")),
        fuel_remaining = tonumber(meta:get_string("drill_fuel")),
        biofuel = tonumber(meta:get_string("drill_ethanol")),
        auto_refuel = auto == "1",
    }
    if not valid(tool,state,legacy) then return nil end
    if legacy then
        state.energy,state.biofuel,state.auto_refuel,state.legacy = 0,0,true,true
    end
    return state,tool
end

function drills.write(stack, state)
    local tool = drills.tools[stack:get_name()]
    if not tool or stack:get_count() ~= 1 or not valid(tool, state) then return nil end
    local updated = ItemStack(stack)
    local meta = updated:get_meta()
    local head = drills.heads[state.head_type]
    meta:set_string("drill_version",tool.tier == 2 and "2" or "1")
    meta:set_string("drill_id", state.id)
    meta:set_string("drill_mode", state.mode)
    meta:set_string("drill_head", state.head_type)
    meta:set_int("drill_head_remaining", state.head_remaining)
    meta:set_int("drill_energy", state.energy)
    meta:set_int("drill_fuel", state.fuel_remaining)
    if tool.tier == 2 then
        meta:set_int("drill_ethanol",state.biofuel)
        meta:set_int("drill_auto_refuel",state.auto_refuel and 1 or 0)
    end
    local description = tool.label .. "\n" .. S("@1: @2/@3",head.label,state.head_remaining,head.maximum)
    if tool.tier == 2 then description = description .. "\n" .. luantorio.tool_fuel.line(state) end
    meta:set_string("description", description)
    updated:set_wear(math.floor((head.maximum - state.head_remaining) * 65535 / head.maximum))
    return updated
end

-- The allocator stores only the most recent identity. All drill balances live in stacks.
local storage = core.get_mod_storage()
function drills.new_state(prediction)
    local serial = (tonumber(storage:get_string("drill_last_id")) or 0) + 1
    local id = ("%.0f"):format(serial)
    if not prediction then storage:set_string("drill_last_id", id) end
    return {id = id, mode = "1x3", head_type = "iron", head_remaining = 600, energy = 0, fuel_remaining = 0}
end

function drills.is_uninitialized_electric(stack)
    local tool = drills.tools[stack:get_name()]
    return tool and tool.tier == 3 and stack:get_count() == 1
        and luantorio.storage.is_plain_stack(stack)
end

function drills.initialize_empty_electric(stack)
    if not drills.is_uninitialized_electric(stack) then return nil end
    local state = drills.new_state(false)
    state.head_remaining = 0
    return drills.write(stack, state)
end

local up = vector.new(0, 1, 0)
function drills.prepare_maintenance(stack)
    local state = drills.read(stack)
    if state and state.legacy then return drills.write(stack,state) end
    local tool = drills.tools[stack:get_name()]
    if tool and tool.tier == 2 and stack:get_count() == 1 and luantorio.storage.is_plain_stack(stack) then
        state = drills.new_state(false)
        state.head_remaining,state.biofuel,state.auto_refuel = 0,0,true
        return drills.write(stack,state)
    end
    return drills.initialize_empty_electric(stack)
end

function drills.pattern(pos, normal, direction, mode_id, tier)
    local result = {pos}
    local mode = drills.modes[mode_id]
    local cardinal = normal and math.abs(normal.x) + math.abs(normal.y) + math.abs(normal.z) == 1
        and math.max(math.abs(normal.x), math.abs(normal.y), math.abs(normal.z)) == 1
    if mode and mode.tunnel then
        if not cardinal or normal.y ~= 0 or (tier ~= 2 and tier ~= 3) then return {} end
    end
    if not mode or not cardinal then return result end
    local across = mode.tunnel and (tier == 2 and even_width or odd_width) or mode.u
    local right, forward
    if normal.y == 0 then
        forward = up
        right = vector.cross(up, vector.multiply(normal, -1))
    else
        if math.abs(direction.x) > math.abs(direction.z) + 1e-8 then
            forward = vector.new(direction.x >= 0 and 1 or -1, 0, 0)
        else
            forward = vector.new(0, 0, direction.z >= 0 and 1 or -1)
        end
        right = vector.cross(up, forward)
    end
    for _, v in ipairs(mode.v) do
        for _, u in ipairs(across) do
            if u ~= 0 or v ~= 0 then
                result[#result + 1] = vector.add(pos, vector.add(vector.multiply(right, u), vector.multiply(forward, v)))
            end
        end
    end
    return result
end

function drills.find_plain(inv, item)
    local first, count = nil, 0
    for index, stack in ipairs(inv:get_list("main") or {}) do
        if stack:get_name() == item and luantorio.storage.is_plain_stack(stack) then
            first = first or index
            count = count + stack:get_count()
        end
    end
    return first, count
end

-- InvRef writes do not run inventory callbacks. Restore only stacks still
-- owned by this transaction if a write fails.
function drills.commit_slots(inv, changes)
    for _, change in ipairs(changes) do
        if not inv:get_stack(change.list, change.index):equals(change.before) then return false end
    end
    local written = 0
    local ok, err = pcall(function()
        for i, change in ipairs(changes) do
            written = i
            inv:set_stack(change.list, change.index, change.after)
            assert(inv:get_stack(change.list, change.index):equals(change.after), "Inventory slot write failed")
        end
    end)
    if ok then return true end
    core.log("error", "[Luantorio] Drill resource update failed: " .. tostring(err))
    for i = written, 1, -1 do
        local change = changes[i]
        if inv:get_stack(change.list, change.index):equals(change.after) then
            local restored, detail = pcall(inv.set_stack, inv, change.list, change.index, change.before)
            if not restored or not inv:get_stack(change.list, change.index):equals(change.before) then
                core.log("error", "[Luantorio] Drill resource rollback failed: " .. tostring(detail))
            end
        end
    end
    return false
end

function drills.replace_head(inv, list, index, expected, head_id)
    local state = drills.read(expected)
    local head = drills.heads[head_id]
    if not state or not head then return nil end
    local source = drills.find_plain(inv, head.item)
    if not source then return nil end
    local before = inv:get_stack("main", source)
    local remaining = ItemStack(before)
    remaining:take_item(1)
    state.head_type, state.head_remaining = head_id, head.maximum
    local updated = drills.write(expected, state)
    if drills.commit_slots(inv, {
        {list = "main", index = source, before = before, after = remaining},
        {list = list, index = index, before = expected, after = updated},
    }) then return updated end
end
